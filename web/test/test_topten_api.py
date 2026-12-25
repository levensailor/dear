from __future__ import annotations

import json
import sys
import time
from pathlib import Path

from fastapi.testclient import TestClient

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "api"))

import topten  # noqa: E402

TOKEN = "11111111-2222-3333-4444-555555555555"
FIXTURES = json.loads((ROOT.parent / "shared" / "topten-social-fixtures.json").read_text(encoding="utf-8"))


class FakeDB:
    def __init__(self, challenge: dict | None = None, response_count: int = 0):
        self.challenge = challenge
        self.response_count = response_count
        self.created: list[dict] = []
        self.deleted: list[str] = []

    def lookup(self, record_name: str):
        return self.challenge if record_name == TOKEN else None

    def count_responses(self, token: str, limit: int = 20) -> int:
        return self.response_count

    def create_response(self, token: str, display_name: str, order: list[str], score: int, created_ms: int) -> str:
        self.created.append({"token": token, "displayName": display_name, "order": order, "score": score})
        self.response_count += 1
        return "resp-1"

    def expired_challenges(self, now_ms: int, marker: str | None):
        return ([TOKEN], None)

    def response_names_for(self, token: str) -> list[str]:
        return ["resp-1", "resp-2"]

    def delete(self, record_names: list[str]) -> list[str]:
        self.deleted.extend(record_names)
        return list(record_names)


def make_challenge(items=None, mode="guess_mine", revoked=0, expires_offset_ms=60_000, max_responses=20):
    return {
        "recordType": "DearTopTenChallenge",
        "recordName": TOKEN,
        "fields": {
            "title": {"value": "Concerts"},
            "items": {"value": items or ["Radiohead", "Bjork", "Robyn"]},
            "mode": {"value": mode},
            "ownerName": {"value": "Jeff"},
            "expires": {"value": int(time.time() * 1000) + expires_offset_ms},
            "maxResponses": {"value": max_responses},
            "revoked": {"value": revoked},
        },
    }


def setup_env(monkeypatch, db: FakeDB):
    monkeypatch.setenv("CLOUDKIT_CONTAINER", "iCloud.com.example.dear")
    monkeypatch.setenv("CLOUDKIT_ENVIRONMENT", "production")
    monkeypatch.setenv("CLOUDKIT_KEY_ID", "kid")
    monkeypatch.setenv("CLOUDKIT_PRIVATE_KEY", "pem")
    monkeypatch.setenv("CRON_SECRET", "secret")
    monkeypatch.setattr(topten, "database_factory", lambda _s: db)
    topten.rate_limiter = topten.RateLimiter(limit=20, window=60.0)


def test_python_scoring_matches_shared_fixtures():
    for row in FIXTURES["rankOff"]:
        assert topten.compute_rank_off_score(row["owner"], row["friend"]) == row["score"], row["name"]


def test_get_challenge_returns_shuffled_items_without_answer_key(monkeypatch):
    owner_items = ["Radiohead", "Bjork", "Robyn", "Daft Punk"]
    db = FakeDB(make_challenge(items=owner_items))
    setup_env(monkeypatch, db)
    client = TestClient(topten.app)

    res = client.get(f"/api/topten/challenge?t={TOKEN}")
    assert res.status_code == 200
    data = res.json()
    assert data["state"] == "ready"
    assert data["title"] == "Concerts"
    assert data["ownerName"] == "Jeff"
    assert sorted(data["items"]) == sorted(owner_items)
    assert data["items"] != owner_items
    assert data["items"] != list(reversed(owner_items))


def test_challenge_states_expired_revoked_full_missing(monkeypatch):
    client = TestClient(topten.app)

    setup_env(monkeypatch, FakeDB(None))
    assert client.get(f"/api/topten/challenge?t={TOKEN}").json()["state"] == "missing"

    setup_env(monkeypatch, FakeDB(make_challenge(expires_offset_ms=-1000)))
    assert client.get(f"/api/topten/challenge?t={TOKEN}").json()["state"] == "expired"

    setup_env(monkeypatch, FakeDB(make_challenge(revoked=1)))
    assert client.get(f"/api/topten/challenge?t={TOKEN}").json()["state"] == "revoked"

    setup_env(monkeypatch, FakeDB(make_challenge(), response_count=20))
    assert client.get(f"/api/topten/challenge?t={TOKEN}").json()["state"] == "full"


def test_respond_validates_and_scores_server_side(monkeypatch):
    db = FakeDB(make_challenge(items=["Radiohead", "Bjork", "Robyn"]))
    setup_env(monkeypatch, db)
    client = TestClient(topten.app)

    # Foreign item rejected
    bad = client.post("/api/topten/respond", json={"token": TOKEN, "displayName": "Sam", "order": ["Radiohead", "Bjork", "Evil"]})
    assert bad.status_code == 422

    # Valid submission
    ok = client.post("/api/topten/respond", json={"token": TOKEN, "displayName": "  Sam  ", "order": ["Radiohead", "Bjork", "Robyn"]})
    assert ok.status_code == 200
    data = ok.json()
    assert data["state"] == "ready"
    assert data["score"] == 100
    assert data["ownerItems"] == ["Radiohead", "Bjork", "Robyn"]
    assert db.created[0]["displayName"] == "Sam"
    assert db.created[0]["score"] == 100


def test_og_image_and_page_escape_title_and_omit_items(monkeypatch):
    db = FakeDB(make_challenge(items=["SecretItem1", "SecretItem2", "SecretItem3"]))
    db.challenge["fields"]["title"]["value"] = 'Concerts <script>"x"</script>'
    setup_env(monkeypatch, db)
    client = TestClient(topten.app)

    img_res = client.get(f"/api/topten/og?t={TOKEN}")
    assert img_res.status_code == 200
    assert img_res.headers["content-type"] == "image/png"
    assert "max-age=300" in img_res.headers["cache-control"]
    assert img_res.content[:8] == b"\x89PNG\r\n\x1a\n"

    page_res = client.get(f"/api/topten/page?topten={TOKEN}")
    assert page_res.status_code == 200
    assert "<script>" not in page_res.text
    assert "SecretItem1" not in page_res.text
    assert "og:title" in page_res.text
    assert "og:image" in page_res.text


def test_sweep_deletes_expired_challenges_and_responses(monkeypatch):
    db = FakeDB()
    setup_env(monkeypatch, db)
    client = TestClient(topten.app)

    assert client.get("/api/topten/sweep").status_code == 401
    res = client.get("/api/topten/sweep", headers={"Authorization": "Bearer secret"})
    assert res.status_code == 200
    assert res.json() == {"state": "done", "found": 1, "deleted": 3}
    assert set(db.deleted) == {TOKEN, "resp-1", "resp-2"}

from __future__ import annotations

import json
import re
import sys
import time
import uuid
from pathlib import Path

import httpx
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "api"))

import topten  # noqa: E402

TOKEN = "11111111-2222-3333-4444-555555555555"
OTHER_TOKEN = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
RESP_1 = "22222222-3333-4444-5555-666666666666"
RESP_2 = "33333333-4444-5555-6666-777777777777"
OTHER_RESP = "99999999-8888-7777-6666-555555555555"
FIXTURES = json.loads((ROOT.parent / "shared" / "topten-social-fixtures.json").read_text(encoding="utf-8"))


class FakeDB:
    def __init__(self, challenge: dict | None = None, responses: list[dict] | None = None, response_count: int | None = None):
        self.challenge = challenge
        self.responses: list[dict] = list(responses or [])
        self._response_count = response_count
        self.created: list[dict] = []
        self.deleted: list[str] = []

    def lookup(self, record_name: str):
        if self.challenge and record_name == self.challenge.get("recordName", TOKEN):
            return self.challenge
        for r in self.responses:
            if r.get("recordName") == record_name:
                return r
        return None

    def count_responses(self, token: str, limit: int = 20) -> int:
        if self._response_count is not None:
            return self._response_count
        return sum(1 for r in self.responses if topten.field(r, "challenge") == token)

    def create_response(self, token: str, display_name: str, order: list[str], score: int, created_ms: int) -> str:
        resp_id = RESP_1 if not self.created else str(uuid.uuid4())
        rec = {
            "recordType": topten.RESPONSE_TYPE,
            "recordName": resp_id,
            "fields": {
                "challenge": {"value": token},
                "displayName": {"value": display_name},
                "order": {"value": order},
                "score": {"value": score},
                "created": {"value": created_ms},
            },
        }
        self.responses.append(rec)
        self.created.append({"id": resp_id, "token": token, "displayName": display_name, "order": order, "score": score})
        return resp_id

    def list_responses(self, token: str, limit: int = 20) -> list[dict]:
        out = []
        for r in self.responses:
            if topten.field(r, "challenge") != token:
                continue
            out.append(
                {
                    "id": r["recordName"],
                    "displayName": topten.field(r, "displayName"),
                    "order": list(topten.field(r, "order") or []),
                    "score": int(topten.field(r, "score") or 0),
                    "created": int(topten.field(r, "created") or 0),
                }
            )
        out.sort(key=lambda x: x["created"], reverse=True)
        return out[:limit]

    def expired_challenges(self, now_ms: int, marker: str | None):
        return ([TOKEN], None)

    def response_names_for(self, token: str) -> list[str]:
        return [RESP_1, RESP_2]

    def delete(self, record_names: list[str]) -> list[str]:
        self.deleted.extend(record_names)
        return list(record_names)


def make_challenge(items=None, mode="rank_yours", revoked=0, expires_offset_ms=60_000, max_responses=20):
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


def make_response_record(record_name: str, challenge_token: str, display_name: str, order: list[str], score: int, created: int):
    return {
        "recordType": "DearTopTenResponse",
        "recordName": record_name,
        "fields": {
            "challenge": {"value": challenge_token},
            "displayName": {"value": display_name},
            "order": {"value": order},
            "score": {"value": score},
            "created": {"value": created},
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
    for row in FIXTURES["tasteMatch"]:
        assert topten.compute_taste_match_percent(row["owner"], row["friend"]) == row["percent"], row["name"]


def test_get_challenge_never_leaks_owner_items_or_responses(monkeypatch):
    owner_items = ["SecretConcertAlpha", "SecretConcertBeta", "SecretConcertGamma", "SecretConcertDelta"]
    existing_resp = make_response_record(RESP_2, TOKEN, "Alex", ["OtherFriendPick1", "OtherFriendPick2", "OtherFriendPick3"], 42, 1000)
    db = FakeDB(make_challenge(items=owner_items), responses=[existing_resp])
    setup_env(monkeypatch, db)
    client = TestClient(topten.app)

    res = client.get(f"/api/topten/challenge?t={TOKEN}")
    assert res.status_code == 200
    data = res.json()
    assert data["state"] == "ready"
    assert data["title"] == "Concerts"
    assert data["ownerName"] == "Jeff"
    assert data["itemCount"] == 4
    assert data["minItems"] == 3
    assert data["maxItems"] == 10
    assert "items" not in data
    assert "ownerItems" not in data
    assert "responses" not in data
    for secret in owner_items + ["OtherFriendPick1", "Alex"]:
        assert secret not in res.text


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


def test_respond_accepts_free_text_list_and_returns_owner_and_other_friends(monkeypatch):
    existing_resp = make_response_record(RESP_2, TOKEN, "Alex", ["Bjork", "Frank Ocean", "Robyn"], 60, 1000)
    db = FakeDB(make_challenge(items=["Radiohead", "Bjork", "Robyn"]), responses=[existing_resp])
    setup_env(monkeypatch, db)
    client = TestClient(topten.app)

    # Fewer than 3 items rejected
    assert client.post("/api/topten/respond", json={"token": TOKEN, "displayName": "Sam", "order": ["One", "Two"]}).status_code == 422

    # Duplicate normalized entries rejected
    assert client.post("/api/topten/respond", json={"token": TOKEN, "displayName": "Sam", "order": ["The Beatles", "Beatles!", "Robyn"]}).status_code == 422

    # Overlong entry rejected
    assert client.post("/api/topten/respond", json={"token": TOKEN, "displayName": "Sam", "order": ["A" * 121, "Beta", "Gamma"]}).status_code == 422

    # Valid free-text submission with items not on owner's list
    ok = client.post(
        "/api/topten/respond",
        json={"token": TOKEN, "displayName": "  Sam  ", "order": ["Radiohead", "Daft Punk", "Outkast", "Robyn"]},
    )
    assert ok.status_code == 200
    data = ok.json()
    assert data["state"] == "ready"
    assert data["responseId"] == RESP_1
    assert data["ownerItems"] == ["Radiohead", "Bjork", "Robyn"]
    assert data["order"] == ["Radiohead", "Daft Punk", "Outkast", "Robyn"]
    assert db.created[0]["displayName"] == "Sam"
    names = {r["displayName"] for r in data["responses"]}
    assert names == {"Sam", "Alex"}


def test_results_endpoint_gated_by_submission_and_hidden_when_revoked(monkeypatch):
    resp_sam = make_response_record(RESP_1, TOKEN, "Sam", ["Radiohead", "Daft Punk", "Outkast"], 55, 2000)
    resp_alex = make_response_record(RESP_2, TOKEN, "Alex", ["Bjork", "Frank Ocean", "Robyn"], 60, 1000)
    resp_other = make_response_record(OTHER_RESP, OTHER_TOKEN, "Eve", ["X", "Y", "Z"], 10, 1500)
    db = FakeDB(make_challenge(items=["Radiohead", "Bjork", "Robyn"]), responses=[resp_sam, resp_alex, resp_other])
    setup_env(monkeypatch, db)
    client = TestClient(topten.app)

    # Unsubmitted user (missing or unknown responseId) sees nothing
    unauth = client.get(f"/api/topten/results?t={TOKEN}")
    assert unauth.status_code == 403
    assert "Radiohead" not in unauth.text
    assert "Alex" not in unauth.text

    # Response from a different Rank Off is rejected
    wrong = client.get(f"/api/topten/results?t={TOKEN}&r={OTHER_RESP}")
    assert wrong.status_code == 403
    assert "Radiohead" not in wrong.text
    assert "Alex" not in wrong.text

    # Submitted friend sees owner's list and every other submitted friend's list for this Rank Off
    ok = client.get(f"/api/topten/results?t={TOKEN}&r={RESP_1}")
    assert ok.status_code == 200
    data = ok.json()
    assert data["state"] == "ready"
    assert data["ownerItems"] == ["Radiohead", "Bjork", "Robyn"]
    assert {r["displayName"] for r in data["responses"]} == {"Sam", "Alex"}

    # Revoking the Rank Off hides all results
    db.challenge["fields"]["revoked"]["value"] = 1
    revoked = client.get(f"/api/topten/results?t={TOKEN}&r={RESP_1}")
    assert revoked.status_code == 410
    assert revoked.json()["state"] == "revoked"
    assert "Radiohead" not in revoked.text
    assert "Alex" not in revoked.text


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
    assert set(db.deleted) == {TOKEN, RESP_1, RESP_2}


SCHEMA = (ROOT.parent / "cloudkit" / "Schema.ckdb").read_text(encoding="utf-8")
CK_TYPES = {"STRING": "STRING", "STRING_LIST": "LIST<STRING>", "INT64": "INT64", "TIMESTAMP": "TIMESTAMP"}
CHALLENGE_FIELDS = {
    "title": "STRING",
    "items": "LIST<STRING>",
    "mode": "STRING",
    "ownerName": "STRING",
    "expires": "TIMESTAMP",
    "maxResponses": "INT64",
    "revoked": "INT64",
    "listID": "STRING",
}


def schema_record_type(name: str) -> dict:
    match = re.search(rf"RECORD TYPE {name} \((.*?)\n    \);", SCHEMA, re.S)
    assert match, f"cloudkit/Schema.ckdb has no RECORD TYPE {name}; Production cannot save or find it"
    fields, grants = {}, []
    for line in match.group(1).strip().splitlines():
        line = line.strip().rstrip(",")
        if line.startswith("GRANT"):
            grants.append(line)
        elif line and not line.startswith('"___'):
            parts = line.split()
            fields[parts[0]] = parts[1:]
    return {"fields": fields, "grants": grants}


def captured_cloudkit_requests() -> list[dict]:
    """Runs the real PublicDatabase request builders against a mock CloudKit and returns each JSON body."""
    key = ec.generate_private_key(ec.SECP256R1())
    pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()).decode()
    settings = topten.Settings(container="iCloud.com.example.dear", environment="production", key_id="kid", private_key_pem=pem)
    bodies: list[dict] = []

    def handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content)
        bodies.append(body)
        if "operations" in body:
            return httpx.Response(200, json={"records": [{"recordName": op["record"]["recordName"]} for op in body["operations"]]})
        return httpx.Response(200, json={"records": []})

    client = httpx.Client(base_url=topten.CLOUDKIT_HOST, transport=httpx.MockTransport(handler))
    db = topten.PublicDatabase(settings, client=client)
    db.count_responses(TOKEN)
    db.create_response(TOKEN, "Sam", ["Radiohead", "Bjork", "Robyn"], 100, int(time.time() * 1000))
    db.list_responses(TOKEN)
    db.response_names_for(TOKEN)
    db.expired_challenges(int(time.time() * 1000), None)
    return bodies


def test_schema_declares_every_record_field_and_query_index_the_api_uses():
    checked = 0
    for body in captured_cloudkit_requests():
        for op in body.get("operations") or []:
            record = op["record"]
            schema = schema_record_type(record["recordType"])
            for name, value in record["fields"].items():
                assert name in schema["fields"], f"{record['recordType']}.{name} missing from schema"
                assert schema["fields"][name][0] == CK_TYPES[value["type"]], f"{record['recordType']}.{name} type"
                checked += 1
        query = body.get("query")
        if query:
            schema = schema_record_type(query["recordType"])
            for clause in query.get("filterBy") or []:
                decl = schema["fields"].get(clause["fieldName"])
                assert decl and "QUERYABLE" in decl, f"{query['recordType']}.{clause['fieldName']} must be QUERYABLE"
                checked += 1
    assert checked >= 8


def test_schema_declares_challenge_fields_written_by_mac_iphone_and_web():
    schema = schema_record_type(topten.CHALLENGE_TYPE)
    for name, ck_type in CHALLENGE_FIELDS.items():
        assert schema["fields"].get(name, [None])[0] == ck_type, f"{topten.CHALLENGE_TYPE}.{name}"


def test_schema_lets_the_server_key_read_challenges_without_world_read():
    challenge = schema_record_type(topten.CHALLENGE_TYPE)
    response = schema_record_type(topten.RESPONSE_TYPE)
    assert any(g.startswith("GRANT READ") and "DearShareService" in g for g in challenge["grants"])
    assert not any('"_world"' in g for g in challenge["grants"]), "challenge items must not be listable by anyone"
    assert any("CREATE" in g and "DearShareService" in g for g in response["grants"])


def test_results_hides_data_when_challenge_expired(monkeypatch):
    monkeypatch.setenv("CLOUDKIT_CONTAINER", "iCloud.com.example.dear")
    monkeypatch.setenv("CLOUDKIT_ENVIRONMENT", "production")
    monkeypatch.setenv("CLOUDKIT_KEY_ID", "kid")
    monkeypatch.setenv("CLOUDKIT_PRIVATE_KEY", "pem")
    expired_challenge = make_challenge(expires_offset_ms=-1_000)
    resp_rec = {
        "recordType": topten.RESPONSE_TYPE,
        "recordName": RESP_1,
        "fields": {
            "challenge": {"value": TOKEN},
            "displayName": {"value": "Sam"},
            "order": {"value": ["Radiohead", "Bjork", "Robyn"]},
            "score": {"value": 100},
            "created": {"value": int(time.time() * 1000)},
        },
    }
    monkeypatch.setattr(topten, "database_factory", lambda _s: FakeDB(expired_challenge, [resp_rec]))
    monkeypatch.setattr(topten, "read_rate_limiter", topten.RateLimiter(limit=60, window=60.0))
    client = TestClient(topten.app)
    res = client.get(f"/api/topten/results?t={TOKEN}&r={RESP_1}")
    assert res.status_code == 410
    assert res.json() == {"state": "expired"}


def test_control_characters_stripped_from_name_and_entries():
    assert topten.clean_display_name("Sam\x00\x1f\x7f\u2028Lee") == "Sam Lee"
    assert topten.clean_entry("Radiohead\x00\x07Live") == "Radiohead Live"


def test_results_rate_limit(monkeypatch):
    monkeypatch.setenv("CLOUDKIT_CONTAINER", "iCloud.com.example.dear")
    monkeypatch.setenv("CLOUDKIT_ENVIRONMENT", "production")
    monkeypatch.setenv("CLOUDKIT_KEY_ID", "kid")
    monkeypatch.setenv("CLOUDKIT_PRIVATE_KEY", "pem")
    monkeypatch.setattr(topten, "database_factory", lambda _s: FakeDB(make_challenge(), []))
    monkeypatch.setattr(topten, "read_rate_limiter", topten.RateLimiter(limit=1, window=60.0))
    client = TestClient(topten.app)
    headers = {"x-vercel-forwarded-for": "203.0.113.10", "x-forwarded-for": "198.51.100.1"}
    r1 = client.get(f"/api/topten/results?t={TOKEN}&r={RESP_1}", headers=headers)
    assert r1.status_code == 403
    # Spoofing x-forwarded-for must not bypass x-vercel-forwarded-for rate limit
    r2 = client.get(
        f"/api/topten/results?t={TOKEN}&r={RESP_1}",
        headers={"x-vercel-forwarded-for": "203.0.113.10", "x-forwarded-for": "198.51.100.2"},
    )
    assert r2.status_code == 429
    assert r2.json() == {"state": "rate_limited"}

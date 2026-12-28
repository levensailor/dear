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
OWNER_KEY = "0f" * 32
VIEWER_KEY_1 = "1a" * 32
VIEWER_KEY_2 = "2b" * 32
WRONG_KEY = "ee" * 32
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

    def create_response(
        self, token: str, display_name: str, order: list[str], score: int, created_ms: int, viewer_key_hash: str
    ) -> str:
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
                "viewerKeyHash": {"value": viewer_key_hash},
            },
        }
        self.responses.append(rec)
        self.created.append(
            {"id": resp_id, "token": token, "displayName": display_name, "order": order, "score": score, "viewerKeyHash": viewer_key_hash}
        )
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


def make_challenge(items=None, mode="rank_yours", revoked=0, expires_offset_ms=60_000, max_responses=20, owner_key: str | None = OWNER_KEY):
    fields = {
        "title": {"value": "Concerts"},
        "items": {"value": items or ["Radiohead", "Bjork", "Robyn"]},
        "mode": {"value": mode},
        "ownerName": {"value": "Jeff"},
        "expires": {"value": int(time.time() * 1000) + expires_offset_ms},
        "maxResponses": {"value": max_responses},
        "revoked": {"value": revoked},
    }
    if owner_key:
        fields["ownerKeyHash"] = {"value": topten.key_hash(owner_key)}
    return {"recordType": "DearTopTenChallenge", "recordName": TOKEN, "fields": fields}


def make_response_record(
    record_name: str, challenge_token: str, display_name: str, order: list[str], score: int, created: int, viewer_key: str | None = None
):
    fields = {
        "challenge": {"value": challenge_token},
        "displayName": {"value": display_name},
        "order": {"value": order},
        "score": {"value": score},
        "created": {"value": created},
    }
    if viewer_key:
        fields["viewerKeyHash"] = {"value": topten.key_hash(viewer_key)}
    return {"recordType": "DearTopTenResponse", "recordName": record_name, "fields": fields}


def setup_env(monkeypatch, db: FakeDB):
    monkeypatch.setenv("CLOUDKIT_CONTAINER", "iCloud.com.example.dear")
    monkeypatch.setenv("CLOUDKIT_ENVIRONMENT", "production")
    monkeypatch.setenv("CLOUDKIT_KEY_ID", "kid")
    monkeypatch.setenv("CLOUDKIT_PRIVATE_KEY", "pem")
    monkeypatch.setenv("CRON_SECRET", "secret")
    monkeypatch.setattr(topten, "database_factory", lambda _s: db)
    topten.rate_limiter = topten.RateLimiter(limit=20, window=60.0)
    monkeypatch.setattr(topten, "read_rate_limiter", topten.RateLimiter(limit=60, window=60.0))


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
    assert re.fullmatch(r"[0-9a-f]{64}", data["viewerKey"])
    assert db.created[0]["viewerKeyHash"] == topten.key_hash(data["viewerKey"])
    assert data["viewerKey"] not in json.dumps(db.responses), "only the viewer key's hash is stored"
    assert all("viewerKeyHash" not in r for r in data["responses"])


def viewer(key: str) -> dict[str, str]:
    return {"X-Dear-Viewer-Key": key}


def owner(key: str) -> dict[str, str]:
    return {"X-Dear-Owner-Key": key}


def assert_no_leak(res, secrets_: list[str]) -> None:
    for secret in secrets_:
        assert secret not in res.text, secret


def test_results_endpoint_gated_by_submission_and_hidden_when_revoked(monkeypatch):
    resp_sam = make_response_record(RESP_1, TOKEN, "Sam", ["Radiohead", "Daft Punk", "Outkast"], 55, 2000, VIEWER_KEY_1)
    resp_alex = make_response_record(RESP_2, TOKEN, "Alex", ["Bjork", "Frank Ocean", "Robyn"], 60, 1000, VIEWER_KEY_2)
    resp_other = make_response_record(OTHER_RESP, OTHER_TOKEN, "Eve", ["X", "Y", "Z"], 10, 1500, WRONG_KEY)
    db = FakeDB(make_challenge(items=["Radiohead", "Bjork", "Robyn"]), responses=[resp_sam, resp_alex, resp_other])
    setup_env(monkeypatch, db)
    client = TestClient(topten.app)
    hidden = ["Radiohead", "Alex", "Frank Ocean"]

    # Unsubmitted user (missing or unknown responseId) sees nothing
    unauth = client.get(f"/api/topten/results?t={TOKEN}")
    assert unauth.status_code == 403
    assert_no_leak(unauth, hidden)

    # Response from a different Rank Off is rejected, even with that response's own key
    wrong = client.get(f"/api/topten/results?t={TOKEN}&r={OTHER_RESP}", headers=viewer(WRONG_KEY))
    assert wrong.status_code == 403
    assert_no_leak(wrong, hidden)

    # Submitted friend sees owner's list and every other submitted friend's list for this Rank Off
    ok = client.get(f"/api/topten/results?t={TOKEN}&r={RESP_1}", headers=viewer(VIEWER_KEY_1))
    assert ok.status_code == 200
    data = ok.json()
    assert data["state"] == "ready"
    assert data["ownerItems"] == ["Radiohead", "Bjork", "Robyn"]
    assert {r["displayName"] for r in data["responses"]} == {"Sam", "Alex"}
    assert "viewerKeyHash" not in ok.text

    # Revoking the Rank Off hides all results
    db.challenge["fields"]["revoked"]["value"] = 1
    revoked = client.get(f"/api/topten/results?t={TOKEN}&r={RESP_1}", headers=viewer(VIEWER_KEY_1))
    assert revoked.status_code == 410
    assert revoked.json()["state"] == "revoked"
    assert_no_leak(revoked, hidden)


def test_results_rejects_a_valid_response_id_without_its_viewer_key(monkeypatch):
    """LEVE-409 Defect #2: knowing a response's record name must not reveal the owner's list."""
    resp_alex = make_response_record(RESP_2, TOKEN, "Alex", ["Bjork", "Frank Ocean", "Robyn"], 60, 1000, VIEWER_KEY_2)
    legacy = make_response_record(RESP_1, TOKEN, "Sam", ["Radiohead", "Daft Punk", "Outkast"], 55, 2000)
    setup_env(monkeypatch, FakeDB(make_challenge(items=["SecretOwnerA", "SecretOwnerB", "SecretOwnerC"]), responses=[resp_alex, legacy]))
    client = TestClient(topten.app)
    hidden = ["SecretOwnerA", "Frank Ocean", "Daft Punk"]

    for headers in ({}, viewer(""), viewer("not-a-key"), viewer(WRONG_KEY), viewer(VIEWER_KEY_1), owner(OWNER_KEY)):
        res = client.get(f"/api/topten/results?t={TOKEN}&r={RESP_2}", headers=headers)
        assert res.status_code == 403, headers
        assert res.json() == {"state": "unauthorized"}
        assert_no_leak(res, hidden)

    # A response saved before viewer keys has no hash, so no key opens it
    res = client.get(f"/api/topten/results?t={TOKEN}&r={RESP_1}", headers=viewer(VIEWER_KEY_1))
    assert res.status_code == 403
    assert_no_leak(res, hidden)

    # The key in the URL instead of the header is not accepted
    res = client.get(f"/api/topten/results?t={TOKEN}&r={RESP_2}&k={VIEWER_KEY_2}")
    assert res.status_code == 403


def test_owner_endpoint_requires_the_owner_key(monkeypatch):
    resp_sam = make_response_record(RESP_1, TOKEN, "Sam", ["Radiohead", "Daft Punk", "Outkast"], 55, 2000, VIEWER_KEY_1)
    resp_alex = make_response_record(RESP_2, TOKEN, "Alex", ["Bjork", "Frank Ocean", "Robyn"], 60, 1000, VIEWER_KEY_2)
    db = FakeDB(make_challenge(), responses=[resp_sam, resp_alex])
    setup_env(monkeypatch, db)
    monkeypatch.setattr(topten, "read_rate_limiter", topten.RateLimiter(limit=60, window=60.0))
    client = TestClient(topten.app)
    hidden = ["Sam", "Alex", "Daft Punk", "Frank Ocean"]

    # A friend holding the link, a response ID, or their own viewer key still sees nothing
    for headers in ({}, owner(""), owner("not-a-key"), owner(WRONG_KEY), owner(VIEWER_KEY_1), owner(OWNER_KEY.upper()), viewer(OWNER_KEY)):
        res = client.get(f"/api/topten/owner?t={TOKEN}", headers=headers)
        assert res.status_code == 403, headers
        assert res.json() == {"state": "unauthorized"}
        assert_no_leak(res, hidden)

    ok = client.get(f"/api/topten/owner?t={TOKEN}", headers=owner(OWNER_KEY))
    assert ok.status_code == 200
    assert ok.headers["cache-control"] == "no-store"
    data = ok.json()
    assert data["state"] == "ready"
    assert [r["displayName"] for r in data["responses"]] == ["Sam", "Alex"]
    assert data["responses"][0]["order"] == ["Radiohead", "Daft Punk", "Outkast"]
    assert "viewerKeyHash" not in ok.text and "ownerKeyHash" not in ok.text

    # The owner keeps their history after ending or outliving the Rank-Off
    db.challenge["fields"]["revoked"]["value"] = 1
    assert client.get(f"/api/topten/owner?t={TOKEN}", headers=owner(OWNER_KEY)).status_code == 200
    db.challenge["fields"]["expires"]["value"] = 0
    assert client.get(f"/api/topten/owner?t={TOKEN}", headers=owner(OWNER_KEY)).status_code == 200

    # Unknown token
    setup_env(monkeypatch, FakeDB(None))
    assert client.get(f"/api/topten/owner?t={TOKEN}", headers=owner(OWNER_KEY)).status_code == 404


def test_owner_endpoint_refuses_challenges_without_an_owner_key_hash(monkeypatch):
    resp_sam = make_response_record(RESP_1, TOKEN, "Sam", ["Radiohead", "Daft Punk", "Outkast"], 55, 2000, VIEWER_KEY_1)
    setup_env(monkeypatch, FakeDB(make_challenge(owner_key=None), responses=[resp_sam]))
    monkeypatch.setattr(topten, "read_rate_limiter", topten.RateLimiter(limit=60, window=60.0))
    client = TestClient(topten.app)
    res = client.get(f"/api/topten/owner?t={TOKEN}", headers=owner(OWNER_KEY))
    assert res.status_code == 403
    assert_no_leak(res, ["Sam", "Daft Punk"])


def test_owner_key_hash_matches_shared_fixture():
    assert topten.key_hash(FIXTURES["ownerKey"]["key"]) == FIXTURES["ownerKey"]["hash"]
    assert topten.key_matches(FIXTURES["ownerKey"]["key"], FIXTURES["ownerKey"]["hash"])
    assert not topten.key_matches(FIXTURES["ownerKey"]["key"], "")
    assert not topten.key_matches(FIXTURES["ownerKey"]["key"], None)


def make_group_challenge(items=None):
    challenge = make_challenge(mode="group")
    if items is None:
        del challenge["fields"]["items"]
    else:
        challenge["fields"]["items"]["value"] = items
    return challenge


def test_group_list_without_owner_items_is_playable_and_reports_mode(monkeypatch):
    db = FakeDB(make_group_challenge())
    setup_env(monkeypatch, db)
    client = TestClient(topten.app)

    res = client.get(f"/api/topten/challenge?t={TOKEN}")
    assert res.status_code == 200
    assert res.json() == {"state": "ready", "title": "Concerts", "ownerName": "Jeff", "mode": "group", "itemCount": 0, "minItems": 3, "maxItems": 10}

    ok = client.post("/api/topten/respond", json={"token": TOKEN, "displayName": "Sam", "order": ["Radiohead", "Bjork", "Robyn"]})
    assert ok.status_code == 200
    data = ok.json()
    assert data["mode"] == "group"
    assert data["ownerItems"] == []
    assert data["score"] == 0

    assert client.get(f"/api/topten/results?t={TOKEN}&r={data['responseId']}").status_code == 403
    results = client.get(f"/api/topten/results?t={TOKEN}&r={data['responseId']}", headers=viewer(data["viewerKey"]))
    assert results.status_code == 200
    assert results.json()["mode"] == "group"
    assert [r["displayName"] for r in results.json()["responses"]] == ["Sam"]

    owner_view = client.get(f"/api/topten/owner?t={TOKEN}", headers=owner(OWNER_KEY))
    assert owner_view.status_code == 200
    assert [r["displayName"] for r in owner_view.json()["responses"]] == ["Sam"]


def test_group_list_hides_every_member_list_before_submit(monkeypatch):
    owner = ["SecretOwnerA", "SecretOwnerB", "SecretOwnerC"]
    member = make_response_record(RESP_2, TOKEN, "Alex", ["SecretMemberA", "SecretMemberB", "SecretMemberC"], 0, 1000)
    db = FakeDB(make_group_challenge(owner), responses=[member])
    setup_env(monkeypatch, db)
    client = TestClient(topten.app)

    res = client.get(f"/api/topten/challenge?t={TOKEN}")
    assert res.json()["mode"] == "group"
    for secret in owner + ["SecretMemberA", "Alex"]:
        assert secret not in res.text
    assert client.get(f"/api/topten/results?t={TOKEN}&r={OTHER_RESP}").status_code == 403

    ok = client.post("/api/topten/respond", json={"token": TOKEN, "displayName": "Sam", "order": ["SecretOwnerA", "Other", "Third"]})
    assert ok.json()["ownerItems"] == owner
    assert ok.json()["score"] > 0


def test_group_list_keeps_response_cap_and_rank_off_still_needs_owner_items(monkeypatch):
    client = TestClient(topten.app)
    setup_env(monkeypatch, FakeDB(make_group_challenge(), response_count=20))
    assert client.get(f"/api/topten/challenge?t={TOKEN}").json()["state"] == "full"
    assert client.post("/api/topten/respond", json={"token": TOKEN, "displayName": "Sam", "order": ["A1", "B1", "C1"]}).json()["state"] == "full"

    rank_off = make_challenge()
    del rank_off["fields"]["items"]
    setup_env(monkeypatch, FakeDB(rank_off))
    assert client.get(f"/api/topten/challenge?t={TOKEN}").json()["state"] == "missing"

    setup_env(monkeypatch, FakeDB(make_group_challenge(["Only", "Two"])))
    assert client.get(f"/api/topten/challenge?t={TOKEN}").json()["state"] == "missing"


def test_group_list_preview_page_says_group_list(monkeypatch):
    setup_env(monkeypatch, FakeDB(make_group_challenge()))
    client = TestClient(topten.app)
    page = client.get(f"/api/topten/page?topten={TOKEN}")
    assert "Group list: Concerts" in page.text
    assert client.get(f"/api/topten/og?t={TOKEN}").content[:8] == b"\x89PNG\r\n\x1a\n"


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
    "ownerKeyHash": "STRING",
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
    db.create_response(TOKEN, "Sam", ["Radiohead", "Bjork", "Robyn"], 100, int(time.time() * 1000), topten.key_hash(VIEWER_KEY_1))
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


def grantees(grant: str) -> list[str]:
    return [name.strip().strip('"') for name in grant.split(" TO ", 1)[1].split(",")]


def granted(record_type: str, permission: str, role: str) -> bool:
    for grant in schema_record_type(record_type)["grants"]:
        permissions = grant.removeprefix("GRANT").split(" TO ", 1)[0]
        if permission in [p.strip() for p in permissions.split(",")] and role in grantees(grant):
            return True
    return False


def test_schema_lets_only_the_server_read_or_create_rank_off_responses():
    """LEVE-409 Defect #2: a signed-in friend must not query other friends' lists or forge a response."""
    for role in ("_icloud", "_world"):
        assert not granted(topten.RESPONSE_TYPE, "READ", role), f"{topten.RESPONSE_TYPE} must not grant READ to {role}"
        assert not granted(topten.RESPONSE_TYPE, "CREATE", role), f"{topten.RESPONSE_TYPE} must not grant CREATE to {role}"
        assert not granted(topten.CHALLENGE_TYPE, "READ", role), f"{topten.CHALLENGE_TYPE} must not grant READ to {role}"
    assert granted(topten.RESPONSE_TYPE, "READ", "DearShareService")
    assert granted(topten.RESPONSE_TYPE, "CREATE", "DearShareService")
    assert granted(topten.CHALLENGE_TYPE, "READ", "DearShareService")
    assert schema_record_type(topten.RESPONSE_TYPE)["fields"].get("viewerKeyHash", [None])[0] == "STRING"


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
            "viewerKeyHash": {"value": topten.key_hash(VIEWER_KEY_1)},
        },
    }
    monkeypatch.setattr(topten, "database_factory", lambda _s: FakeDB(expired_challenge, [resp_rec]))
    monkeypatch.setattr(topten, "read_rate_limiter", topten.RateLimiter(limit=60, window=60.0))
    client = TestClient(topten.app)
    res = client.get(f"/api/topten/results?t={TOKEN}&r={RESP_1}", headers=viewer(VIEWER_KEY_1))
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


def test_sweep_retains_challenge_until_all_responses_are_deleted(monkeypatch):
    class PartialDB(FakeDB):
        refuse = True

        def expired_challenges(self, now_ms, marker):
            return [TOKEN, OTHER_TOKEN], None

        def response_names_for(self, token):
            if token == OTHER_TOKEN:
                return [OTHER_RESP]
            return [name for name in (RESP_1, RESP_2) if name not in self.deleted]

        def delete(self, record_names):
            removed = [name for name in record_names if not (self.refuse and name == RESP_2)]
            self.deleted.extend(removed)
            return removed

    db = PartialDB()
    setup_env(monkeypatch, db)
    client = TestClient(topten.app)
    headers = {"Authorization": "Bearer secret"}
    first = client.get("/api/topten/sweep", headers=headers)
    assert first.status_code == 502
    assert first.json() == {"state": "error", "found": 2, "deleted": 3}
    assert set(db.deleted) == {RESP_1, OTHER_RESP, OTHER_TOKEN}

    db.refuse = False
    monkeypatch.setattr(db, "expired_challenges", lambda now_ms, marker: ([TOKEN], None))
    second = client.get("/api/topten/sweep", headers=headers)
    assert second.status_code == 200
    assert second.json() == {"state": "done", "found": 1, "deleted": 2}
    assert db.deleted[-2:] == [RESP_2, TOKEN]


def mock_cloudkit(handler):
    key = ec.generate_private_key(ec.SECP256R1())
    pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()).decode()
    settings = topten.Settings(container="iCloud.com.example.dear", environment="production", key_id="kid", private_key_pem=pem)
    return topten.PublicDatabase(settings, client=httpx.Client(base_url=topten.CLOUDKIT_HOST, transport=httpx.MockTransport(handler)))


def test_topten_malformed_cloudkit_response_is_unavailable(monkeypatch):
    import pytest

    for body in ([], {}, {"records": [None]}, {"records": [{"recordName": TOKEN, "fields": ["bad"]}]}):
        db = mock_cloudkit(lambda request, body=body: httpx.Response(200, json=body))
        setup_env(monkeypatch, db)
        client = TestClient(topten.app)
        response = client.get(f"/api/topten/challenge?t={TOKEN}")
        assert response.status_code == 503
        assert response.json() == {"state": "unavailable"}
        with pytest.raises(topten.CloudKitError):
            db.response_names_for(TOKEN)


def test_topten_requires_confirmation_that_response_was_created():
    import pytest

    for records in ([], [{}]):
        db = mock_cloudkit(lambda request, records=records: httpx.Response(200, json={"records": records}))
        with pytest.raises(topten.CloudKitError):
            db.create_response(TOKEN, "Sam", ["One", "Two", "Three"], 50, 1000, topten.key_hash(VIEWER_KEY_1))


def test_sweep_follows_response_pages_and_limits_delete_batches(monkeypatch):
    response_names = [f"response-{i}" for i in range(201)]
    batches = []

    def handler(request):
        body = json.loads(request.content)
        if request.url.path.endswith("records/modify"):
            names = [op["record"]["recordName"] for op in body["operations"]]
            batches.append(names)
            return httpx.Response(200, json={"records": [{"recordName": name, "deleted": True} for name in names]})
        if body["query"]["recordType"] == topten.CHALLENGE_TYPE:
            return httpx.Response(200, json={"records": [{"recordName": TOKEN}]})
        if body.get("continuationMarker") == "next":
            return httpx.Response(200, json={"records": [{"recordName": response_names[-1]}]})
        return httpx.Response(200, json={"records": [{"recordName": name} for name in response_names[:-1]], "continuationMarker": "next"})

    setup_env(monkeypatch, mock_cloudkit(handler))
    result = TestClient(topten.app).get("/api/topten/sweep", headers={"Authorization": "Bearer secret"})
    assert result.status_code == 200
    assert result.json() == {"state": "done", "found": 1, "deleted": 202}
    assert [len(batch) for batch in batches] == [200, 1, 1]
    assert batches[-1] == [TOKEN]


def test_sweep_keeps_challenge_when_response_query_reports_an_error(monkeypatch):
    modified = []

    def handler(request):
        body = json.loads(request.content)
        if request.url.path.endswith("records/modify"):
            modified.append(body)
            return httpx.Response(200, json={"records": []})
        if body["query"]["recordType"] == topten.CHALLENGE_TYPE:
            return httpx.Response(200, json={"records": [{"recordName": TOKEN}]})
        return httpx.Response(200, json={"records": [{"recordName": RESP_1, "serverErrorCode": "THROTTLED"}]})

    setup_env(monkeypatch, mock_cloudkit(handler))
    result = TestClient(topten.app).get("/api/topten/sweep", headers={"Authorization": "Bearer secret"})
    assert result.status_code == 502
    assert result.json() == {"state": "error", "found": 1, "deleted": 0}
    assert modified == []


def test_response_queries_do_not_hide_cloudkit_errors():
    import pytest

    key = ec.generate_private_key(ec.SECP256R1())
    pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()).decode()
    settings = topten.Settings(container="iCloud.com.example.dear", environment="production", key_id="kid", private_key_pem=pem)
    for code in ("THROTTLED", "ACCESS_DENIED", "NOT_FOUND"):
        def handler(request: httpx.Request, code=code) -> httpx.Response:
            return httpx.Response(200, json={"records": [{"recordName": RESP_1, "serverErrorCode": code}]})

        with httpx.Client(base_url=topten.CLOUDKIT_HOST, transport=httpx.MockTransport(handler)) as client:
            db = topten.PublicDatabase(settings, client=client)
            if code == "NOT_FOUND":
                assert db.count_responses(TOKEN) == 0
                assert db.list_responses(TOKEN) == []
            else:
                for query in (db.count_responses, db.list_responses):
                    with pytest.raises(topten.CloudKitError) as error:
                        query(TOKEN)
                    assert error.value.code == code

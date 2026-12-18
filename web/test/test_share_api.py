import base64
import hashlib
import importlib.util
import json
import sys
import time
from pathlib import Path

import httpx
import pytest
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient

SOURCE = Path(__file__).resolve().parents[1] / "api" / "share.py"
spec = importlib.util.spec_from_file_location("share_api", SOURCE)
share = importlib.util.module_from_spec(spec)
sys.modules["share_api"] = share
spec.loader.exec_module(share)

TOKEN = "0D3F5C2A-6B1E-4C7D-9A8B-1234567890AB"
CONTAINER = "iCloud.com.example.test"


def private_pem() -> tuple[str, ec.EllipticCurvePublicKey]:
    key = ec.generate_private_key(ec.SECP256R1())
    pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.TraditionalOpenSSL, serialization.NoEncryption())
    return pem.decode("ascii"), key.public_key()


@pytest.fixture
def configured(monkeypatch):
    pem, public = private_pem()
    monkeypatch.setenv("CLOUDKIT_CONTAINER", CONTAINER)
    monkeypatch.setenv("CLOUDKIT_ENVIRONMENT", "development")
    monkeypatch.setenv("CLOUDKIT_KEY_ID", "key-id")
    monkeypatch.setenv("CLOUDKIT_PRIVATE_KEY", pem.replace("\n", "\\n"))
    monkeypatch.setenv("CRON_SECRET", "cron-secret-value")
    return public


class FakeDatabase:
    def __init__(self, records: dict, refuse_delete: bool = False):
        self.records = records
        self.refuse_delete = refuse_delete
        self.deleted: list[str] = []

    def lookup(self, name):
        return self.records.get(name)

    def delete(self, names):
        if self.refuse_delete:
            return []
        for name in names:
            self.records.pop(name, None)
        self.deleted.extend(names)
        return list(names)

    def expired(self, now_ms, marker):
        names = [name for name, record in self.records.items() if record["fields"]["expires"]["value"] < now_ms]
        return names, None


def record(expires_ms: int, used: int = 0) -> dict:
    return {
        "recordName": TOKEN,
        "recordType": "DearShare",
        "fields": {
            "title": {"value": "Groceries"},
            "body": {"value": "# Groceries\n\n- Eggs"},
            "expires": {"value": expires_ms, "type": "TIMESTAMP"},
            "used": {"value": used, "type": "INT64"},
        },
    }


def use(monkeypatch, fake: FakeDatabase) -> TestClient:
    monkeypatch.setattr(share, "database_factory", lambda settings: fake)
    return TestClient(share.app)


def later() -> int:
    return int(time.time() * 1000) + 60_000


def test_signing_message_matches_the_cloudkit_format():
    body = b'{"records":[]}'
    digest = base64.b64encode(hashlib.sha256(body).digest()).decode()
    subpath = f"/database/1/{CONTAINER}/development/public/records/lookup"
    assert share.signing_message("2026-12-18T17:00:00Z", body, subpath) == f"2026-12-18T17:00:00Z:{digest}:{subpath}".encode()


def test_signature_verifies_with_the_public_key():
    pem, public = private_pem()
    key = serialization.load_pem_private_key(pem.encode(), password=None)
    body = b"{}"
    subpath = f"/database/1/{CONTAINER}/production/public/records/query"
    signature = base64.b64decode(share.sign(key, "2026-12-18T17:00:00Z", body, subpath))
    public.verify(signature, share.signing_message("2026-12-18T17:00:00Z", body, subpath), ec.ECDSA(hashes.SHA256()))


def test_iso_date_has_no_milliseconds():
    assert share.iso_date(1_766_077_200.987) == "2025-12-18T17:00:00Z"


def test_public_database_signs_each_request(configured):
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen["path"] = request.url.path
        seen["headers"] = request.headers
        seen["body"] = request.content
        return httpx.Response(200, json={"records": [{"recordName": TOKEN, "serverErrorCode": "NOT_FOUND"}]})

    settings = share.Settings.from_env()
    client = httpx.Client(base_url=share.CLOUDKIT_HOST, transport=httpx.MockTransport(handler))
    database = share.PublicDatabase(settings, client)
    assert database.lookup(TOKEN) is None
    subpath = f"/database/1/{CONTAINER}/development/public/records/lookup"
    assert seen["path"] == subpath
    assert json.loads(seen["body"]) == {"records": [{"recordName": TOKEN}]}
    assert seen["headers"]["X-Apple-CloudKit-Request-KeyID"] == "key-id"
    date = seen["headers"]["X-Apple-CloudKit-Request-ISO8601Date"]
    signature = base64.b64decode(seen["headers"]["X-Apple-CloudKit-Request-SignatureV1"])
    configured.verify(signature, share.signing_message(date, seen["body"], subpath), ec.ECDSA(hashes.SHA256()))


def test_delete_uses_force_delete_and_reports_refusals(configured):
    def handler(request: httpx.Request) -> httpx.Response:
        payload = json.loads(request.content)
        assert payload["operations"] == [{"operationType": "forceDelete", "record": {"recordName": TOKEN}}]
        return httpx.Response(200, json={"records": [{"recordName": TOKEN, "serverErrorCode": "ACCESS_DENIED"}]})

    client = httpx.Client(base_url=share.CLOUDKIT_HOST, transport=httpx.MockTransport(handler))
    database = share.PublicDatabase(share.Settings.from_env(), client)
    assert database.delete([TOKEN]) == []


def test_open_serves_once_and_deletes(monkeypatch, configured):
    fake = FakeDatabase({TOKEN: record(later())})
    client = use(monkeypatch, fake)
    first = client.post("/api/share/open", json={"token": TOKEN})
    assert first.status_code == 200
    assert first.json() == {"state": "ready", "title": "Groceries", "body": "# Groceries\n\n- Eggs"}
    assert first.headers["cache-control"] == "no-store"
    assert fake.deleted == [TOKEN]
    second = client.post("/api/share/open", json={"token": TOKEN})
    assert second.status_code == 404
    assert second.json() == {"state": "missing"}


def test_open_refuses_to_serve_when_delete_fails(monkeypatch, configured):
    client = use(monkeypatch, FakeDatabase({TOKEN: record(later())}, refuse_delete=True))
    response = client.post("/api/share/open", json={"token": TOKEN})
    assert response.status_code == 503
    assert "body" not in response.json()


def test_open_expired_link_deletes_it(monkeypatch, configured):
    fake = FakeDatabase({TOKEN: record(int(time.time() * 1000) - 1)})
    response = use(monkeypatch, fake).post("/api/share/open", json={"token": TOKEN})
    assert response.status_code == 410
    assert response.json() == {"state": "expired"}
    assert fake.deleted == [TOKEN]


def test_open_used_link(monkeypatch, configured):
    response = use(monkeypatch, FakeDatabase({TOKEN: record(later(), used=1)})).post("/api/share/open", json={"token": TOKEN})
    assert response.status_code == 410
    assert response.json() == {"state": "used"}


def test_open_rejects_a_malformed_token(monkeypatch, configured):
    client = use(monkeypatch, FakeDatabase({}))
    assert client.post("/api/share/open", json={"token": "x" * 36}).status_code == 404
    assert client.post("/api/share/open", json={"token": "short"}).status_code == 422


def test_open_without_configuration_is_unavailable(monkeypatch):
    for name in ("CLOUDKIT_CONTAINER", "CLOUDKIT_ENVIRONMENT", "CLOUDKIT_KEY_ID", "CLOUDKIT_PRIVATE_KEY"):
        monkeypatch.delenv(name, raising=False)
    response = TestClient(share.app).post("/api/share/open", json={"token": TOKEN})
    assert response.status_code == 503


def test_sweep_needs_the_cron_secret(monkeypatch, configured):
    client = use(monkeypatch, FakeDatabase({}))
    assert client.get("/api/share/sweep").status_code == 401
    assert client.get("/api/share/sweep", headers={"Authorization": "Bearer wrong"}).status_code == 401


def test_sweep_deletes_only_expired_links(monkeypatch, configured):
    other = "11111111-2222-4333-8444-555555555555"
    fake = FakeDatabase({TOKEN: record(int(time.time() * 1000) - 1), other: record(later())})
    response = use(monkeypatch, fake).get("/api/share/sweep", headers={"Authorization": "Bearer cron-secret-value"})
    assert response.status_code == 200
    assert response.json() == {"state": "done", "found": 1, "deleted": 1}
    assert other in fake.records


def test_log_file_rotates_at_one_megabyte(tmp_path):
    share.log.handlers.clear()
    share.configure_logging(tmp_path)
    handlers = [handler for handler in share.log.handlers if hasattr(handler, "maxBytes")]
    assert handlers and handlers[0].maxBytes == 1_000_000 and handlers[0].backupCount == 3
    share.log.info("checked")
    assert "test_log_file_rotates_at_one_megabyte:" in (tmp_path / share.LOG_FILE).read_text()

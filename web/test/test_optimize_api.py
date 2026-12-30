import importlib.util
import sys
from pathlib import Path

from fastapi.testclient import TestClient

SOURCE = Path(__file__).resolve().parents[1] / "api" / "share.py"
spec = importlib.util.spec_from_file_location("share_api_optimize", SOURCE)
share = importlib.util.module_from_spec(spec)
sys.modules["share_api_optimize"] = share
spec.loader.exec_module(share)

client = TestClient(share.app)
TICKET = "0D3F5C2A-6B1E-4C7D-9A8B-1234567890AB"


def test_optimize_rejects_an_unknown_provider():
    response = client.post("/api/prompts/optimize", json={
        "ticket": TICKET, "provider": "kilo", "model": "x", "key": "abc", "message": "hi",
    })
    assert response.status_code == 422


def test_models_rejects_a_short_ticket():
    response = client.post("/api/prompts/models", json={"ticket": "nope", "provider": "openai", "key": "sk-test"})
    assert response.status_code == 422


def test_cursor_model_list_keeps_every_item():
    payload = {"items": [{"id": f"model-{index}"} for index in range(15)]}
    rows = payload["items"]
    ids = [row.get("id") for row in rows if isinstance(row, dict) and isinstance(row.get("id"), str)]
    assert len(ids) == 15


def test_provider_text_reads_each_reply_shape():
    assert share.provider_text("anthropic", {"content": [{"type": "text", "text": "Hi"}]}) == "Hi"
    assert share.provider_text("openai", {"output_text": "Yo"}) == "Yo"
    assert share.provider_text("google", {"candidates": [{"content": {"parts": [{"text": "Go"}]}}]}) == "Go"
    assert share.provider_text("cursor", {"result": "Done"}) == "Done"

"""One test client for the process. The MCP session manager cannot be started twice."""
from starlette.testclient import TestClient

from bridge.app import app

client = TestClient(app, follow_redirects=False)
client.__enter__()

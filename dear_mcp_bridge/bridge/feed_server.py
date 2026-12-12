"""Local entry kept so `python -m bridge.feed_server` starts the one app.

The read feed and the MCP endpoint are both served by bridge.app.
"""
from .app import main

if __name__ == "__main__":
    main()

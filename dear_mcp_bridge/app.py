"""Vercel loads this module and routes every request to the Starlette app."""
from bridge.app import app

__all__ = ["app"]

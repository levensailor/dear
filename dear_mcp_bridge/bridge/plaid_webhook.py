"""Verify Plaid-Verification JWTs. Reject unsigned or stale webhooks."""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import time
from typing import Any

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ec import ECDSA, SECP256R1, EllipticCurvePublicNumbers
from cryptography.hazmat.primitives.hashes import SHA256

from . import plaid_api

_keys: dict[str, dict[str, Any]] = {}
verify_override = None


def _b64url(raw: str) -> bytes:
    pad = "=" * ((4 - len(raw) % 4) % 4)
    return base64.urlsafe_b64decode(raw + pad)


def _jwk_key(jwk: dict[str, Any]):
    x = int.from_bytes(_b64url(str(jwk["x"])), "big")
    y = int.from_bytes(_b64url(str(jwk["y"])), "big")
    return EllipticCurvePublicNumbers(x, y, SECP256R1()).public_key()


def verify(body: bytes, header: str) -> bool:
    if verify_override is not None:
        return verify_override(body, header)
    if not header or header.count(".") != 2:
        return False
    head_b64, payload_b64, sig_b64 = header.split(".")
    try:
        head = json.loads(_b64url(head_b64))
        payload = json.loads(_b64url(payload_b64))
    except (ValueError, json.JSONDecodeError):
        return False
    if head.get("alg") != "ES256" or not head.get("kid"):
        return False
    kid = str(head["kid"])
    if kid not in _keys:
        try:
            fetched = plaid_api.call("/webhook_verification_key/get", {"key_id": kid})
        except plaid_api.PlaidError:
            return False
        key = fetched.get("key")
        if not isinstance(key, dict):
            return False
        _keys[kid] = key
    try:
        public = _jwk_key(_keys[kid])
        public.verify(_b64url(sig_b64), f"{head_b64}.{payload_b64}".encode("ascii"), ECDSA(SHA256()))
    except (InvalidSignature, KeyError, ValueError):
        return False
    issued = payload.get("iat")
    if not isinstance(issued, (int, float)) or abs(time.time() - issued) > 300:
        return False
    claimed = str(payload.get("request_body_sha256") or "")
    digest = hashlib.sha256(body).hexdigest()
    return hmac.compare_digest(digest, claimed)

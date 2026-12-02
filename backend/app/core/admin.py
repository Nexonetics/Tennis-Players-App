import hmac
import os
from typing import Optional

from fastapi import Header, HTTPException


def admin_key_ok(provided: Optional[str]) -> bool:
    """True when `provided` matches ADMIN_API_KEY. Fails closed when the key isn't configured."""
    expected = os.getenv("ADMIN_API_KEY", "")
    if not expected or not provided:
        return False
    return hmac.compare_digest(provided.encode(), expected.encode())


def require_admin(x_admin_key: Optional[str] = Header(None)) -> None:
    """FastAPI dependency for admin-only routes: send the admin password in the X-Admin-Key header."""
    if not admin_key_ok(x_admin_key):
        raise HTTPException(status_code=401, detail="Wrong or missing admin password")

from typing import Optional

from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app.db.session import get_db
from app.models.user import User
from app.services import auth_service

_bearer = HTTPBearer(auto_error=False)


def bearer_token(credentials: Optional[HTTPAuthorizationCredentials] = Depends(_bearer)) -> Optional[str]:
    """The session token from `Authorization: Bearer <token>`, or None."""
    return credentials.credentials if credentials else None


def require_user(token: Optional[str] = Depends(bearer_token), db: Session = Depends(get_db)) -> User:
    """FastAPI dependency for signed-in routes: send the token from /auth/login as a Bearer token."""
    user = auth_service.user_for_token(db, token) if token else None
    if user is None:
        raise HTTPException(
            status_code=401,
            detail="Your session has expired. Please log in again." if token else "Not signed in.",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return user

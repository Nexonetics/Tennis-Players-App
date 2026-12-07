"""Website sign-up and sign-in.

The website (web/src/lib/auth.ts) keeps the session token and sends it as
`Authorization: Bearer <token>`. Tokens rather than cookies because the site and this
API are on different domains, where browsers increasingly block cookies.
"""
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Response
from sqlalchemy.orm import Session

from app.core.auth import bearer_token, require_user
from app.db.session import get_db
from app.models.user import User
from app.schemas.auth import LoginRequest, RegisterRequest, SessionOut, UserOut
from app.services import auth_service
from app.services.auth_service import AuthError

router = APIRouter()


def _session_out(db: Session, user: User, remember: bool) -> SessionOut:
    token, expires_at = auth_service.start_session(db, user, remember)
    return SessionOut(token=token, expires_at=expires_at, user=UserOut.from_user(user))


@router.post("/register", response_model=SessionOut, status_code=201)
def register(body: RegisterRequest, db: Session = Depends(get_db)) -> SessionOut:
    """Create an account and sign it in."""
    try:
        user = auth_service.register(db, body.name, body.email, body.password)
    except AuthError as e:
        raise HTTPException(status_code=e.status, detail=e.message)
    return _session_out(db, user, remember=False)


@router.post("/login", response_model=SessionOut)
def login(body: LoginRequest, db: Session = Depends(get_db)) -> SessionOut:
    """Sign in. `remember` keeps the session for 30 days instead of 24 hours."""
    try:
        user = auth_service.authenticate(db, body.email, body.password)
    except AuthError as e:
        raise HTTPException(status_code=e.status, detail=e.message)
    return _session_out(db, user, body.remember)


@router.get("/me", response_model=UserOut)
def me(user: User = Depends(require_user)) -> UserOut:
    return UserOut.from_user(user)


@router.post("/logout", status_code=204)
def logout(token: Optional[str] = Depends(bearer_token), db: Session = Depends(get_db)) -> Response:
    """End the session. Succeeds even if it had already expired."""
    if token:
        auth_service.end_session(db, token)
    return Response(status_code=204)

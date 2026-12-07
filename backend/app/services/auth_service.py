"""Website accounts and sign-in sessions (the /auth endpoints).

Passwords are bcrypt hashes in the same format the earlier auth system wrote, so the
accounts it created can still sign in. bcrypt only reads the first 72 bytes: longer
passwords are refused when registering, and truncated when checking (the old system
truncated when hashing).

A session is a random token handed to the browser once; the database keeps only its
SHA-256. Signing out deletes the row, so the token stops working immediately.
"""
import hashlib
import re
import secrets
from datetime import datetime, timedelta, timezone
from typing import Optional

import bcrypt
from sqlalchemy import func
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.models.user import AuthSession, User

BCRYPT_ROUNDS = 12
BCRYPT_MAX_BYTES = 72
MIN_PASSWORD_LENGTH = 8
NAME_LENGTH = (2, 100)
MAX_EMAIL_LENGTH = 254
SESSION_LIFETIME = timedelta(hours=24)
REMEMBER_ME_LIFETIME = timedelta(days=30)

EMAIL_RE = re.compile(r"^[^\s@]+@[^\s@]+\.[^\s@]+$")
# Checked against when the email is unknown, so a failed login takes as long whether or
# not the account exists. A constant: hashing it at import would slow every cold start.
_UNKNOWN_USER_HASH = "$2b$12$UstcRJrIRsTEsGHguuSFB.NZqDsVtUjDYhdmWrXm2xi3C3FFX4/5O"

WRONG_CREDENTIALS = "Incorrect email or password."
EMAIL_TAKEN = "An account with this email already exists."


class AuthError(Exception):
    """A request the user can fix; `status` and `message` go straight into the HTTP response."""

    def __init__(self, status: int, message: str):
        super().__init__(message)
        self.status = status
        self.message = message


def normalize_email(email: str) -> str:
    return email.strip().lower()


def hash_password(password: str) -> str:
    return bcrypt.hashpw(password.encode()[:BCRYPT_MAX_BYTES], bcrypt.gensalt(rounds=BCRYPT_ROUNDS)).decode()


def verify_password(password: str, hashed: str) -> bool:
    try:
        return bcrypt.checkpw(password.encode()[:BCRYPT_MAX_BYTES], hashed.encode())
    except ValueError:  # malformed stored hash
        return False


def _hash_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def find_user_by_email(db: Session, email: str) -> Optional[User]:
    return db.query(User).filter(func.lower(User.email) == normalize_email(email)).first()


def _unique_username(db: Session, email: str) -> str:
    """`users.username` is required and unique; derive one from the email's local part."""
    base = re.sub(r"[^a-z0-9_.]", "", email.split("@", 1)[0])[:24] or "user"
    candidate = base
    for _ in range(10):
        if not db.query(User.id).filter(func.lower(User.username) == candidate).first():
            return candidate
        candidate = f"{base}{secrets.randbelow(10_000):04d}"
    return f"{base}{secrets.token_hex(4)}"


def register(db: Session, name: str, email: str, password: str) -> User:
    name = " ".join(name.split())
    email = normalize_email(email)
    if not NAME_LENGTH[0] <= len(name) <= NAME_LENGTH[1]:
        raise AuthError(422, "Enter your full name.")
    if len(email) > MAX_EMAIL_LENGTH or not EMAIL_RE.match(email):
        raise AuthError(422, "Enter a valid email address.")
    if len(password) < MIN_PASSWORD_LENGTH:
        raise AuthError(422, f"Use at least {MIN_PASSWORD_LENGTH} characters for your password.")
    if len(password.encode()) > BCRYPT_MAX_BYTES:
        raise AuthError(422, f"Use at most {BCRYPT_MAX_BYTES} characters for your password.")
    if find_user_by_email(db, email):
        raise AuthError(409, EMAIL_TAKEN)

    user = User(
        email=email,
        username=_unique_username(db, email),
        full_name=name,
        hashed_password=hash_password(password),
        is_active=True,
        is_superuser=False,
        is_verified=False,  # nothing sends verification emails yet
    )
    db.add(user)
    try:
        db.commit()
    except IntegrityError:
        # Two sign-ups with the same email at once; the unique index lets only one through.
        db.rollback()
        raise AuthError(409, EMAIL_TAKEN)
    db.refresh(user)
    return user


def authenticate(db: Session, email: str, password: str) -> User:
    user = find_user_by_email(db, email)
    if user is None:
        verify_password(password, _UNKNOWN_USER_HASH)
        raise AuthError(401, WRONG_CREDENTIALS)
    if not verify_password(password, user.hashed_password):
        raise AuthError(401, WRONG_CREDENTIALS)
    if not user.is_active:
        raise AuthError(403, "This account has been disabled.")
    return user


def start_session(db: Session, user: User, remember: bool) -> tuple[str, datetime]:
    """Create a session; returns the token (shown to the browser once) and its expiry."""
    now = datetime.now(timezone.utc)
    expires_at = now + (REMEMBER_ME_LIFETIME if remember else SESSION_LIFETIME)
    token = secrets.token_urlsafe(32)
    # Clear this user's expired sessions while we're here, so the table doesn't grow forever.
    db.query(AuthSession).filter(AuthSession.user_id == user.id, AuthSession.expires_at <= now).delete(
        synchronize_session=False
    )
    db.add(AuthSession(user_id=user.id, token_hash=_hash_token(token), created_at=now, expires_at=expires_at))
    db.commit()
    return token, expires_at


def user_for_token(db: Session, token: str) -> Optional[User]:
    """The active user a session token belongs to, or None if it's unknown, expired or disabled."""
    user = (
        db.query(User)
        .join(AuthSession, AuthSession.user_id == User.id)
        .filter(AuthSession.token_hash == _hash_token(token), AuthSession.expires_at > datetime.now(timezone.utc))
        .first()
    )
    return user if user is not None and user.is_active else None


def end_session(db: Session, token: str) -> None:
    db.query(AuthSession).filter(AuthSession.token_hash == _hash_token(token)).delete(synchronize_session=False)
    db.commit()

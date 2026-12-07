"""Website accounts and sign-in sessions.

`users` predates this module: the earlier auth system (branch feature/authentication)
created it, it already holds accounts, and the chat tables reference it. This model
matches that table column for column, so don't change it without a migration.

`auth_sessions` is new; create it with `python create_auth_tables.py`.
"""
from sqlalchemy import Boolean, Column, DateTime, ForeignKey, Index, Integer, String, func

from app.db.session import Base


class User(Base):
    __tablename__ = "users"

    id = Column(Integer, primary_key=True, index=True)
    # New accounts store the email lowercased; older ones may not, so look up by lower(email).
    email = Column(String, unique=True, index=True, nullable=False)
    # Required by the existing table. The website signs in by email; new accounts get one
    # generated from the email (see auth_service).
    username = Column(String, unique=True, index=True, nullable=False)
    full_name = Column(String, nullable=True)
    hashed_password = Column(String, nullable=False)
    is_active = Column(Boolean, default=True, nullable=False)
    is_superuser = Column(Boolean, default=False, nullable=False)
    is_verified = Column(Boolean, default=False, nullable=False)
    created_at = Column(DateTime, server_default=func.now(), nullable=False)
    updated_at = Column(DateTime, server_default=func.now(), onupdate=func.now(), nullable=False)

    __table_args__ = (
        Index("ix_users_email_lower", func.lower(email)),
        Index("ix_users_username_lower", func.lower(username)),
    )


class AuthSession(Base):
    """One signed-in browser. The token itself only ever lives in the browser; this keeps
    its SHA-256, so reading the table doesn't hand out working sessions."""
    __tablename__ = "auth_sessions"

    id = Column(Integer, primary_key=True)
    user_id = Column(Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    token_hash = Column(String(64), nullable=False, unique=True)
    created_at = Column(DateTime(timezone=True), nullable=False)
    expires_at = Column(DateTime(timezone=True), nullable=False, index=True)

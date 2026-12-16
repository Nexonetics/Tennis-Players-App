"""FCM device tokens of the mobile app (see app/services/push_service.py).

Create the table with `python create_device_token_tables.py`.
"""
from sqlalchemy import JSON, Boolean, CheckConstraint, Column, DateTime, ForeignKey, Integer, String, func, true

from app.db.session import Base


class DeviceToken(Base):
    """One row per app install. `user_id` is set only while a signed-in user registers it."""
    __tablename__ = "device_tokens"

    id = Column(Integer, primary_key=True)
    token = Column(String(512), nullable=False, unique=True, index=True)
    platform = Column(String(20), nullable=False)  # android | ios
    topics = Column(JSON, nullable=True)  # topics the app reports it is subscribed to
    user_id = Column(Integer, ForeignKey("users.id", ondelete="SET NULL"), nullable=True, index=True)
    # False once FCM reports the token unregistered/invalid, or the app unregisters it.
    is_active = Column(Boolean, nullable=False, default=True, server_default=true(), index=True)
    created_at = Column(DateTime(timezone=True), nullable=False, server_default=func.now())
    updated_at = Column(DateTime(timezone=True), nullable=False, server_default=func.now(), onupdate=func.now())

    __table_args__ = (CheckConstraint("platform IN ('android', 'ios')", name="ck_device_tokens_platform"),)

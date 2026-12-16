"""Push notification endpoints for the mobile app (mounted at /api/notifications)."""
import logging
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from app.core.admin import require_admin
from app.core.auth import bearer_token
from app.db.session import get_db
from app.schemas.notification import RegisterToken, SendNotification, UnregisterToken
from app.services import auth_service, push_service

logger = logging.getLogger(__name__)
router = APIRouter()


@router.post("/register-token")
def register_token(
    body: RegisterToken, token: Optional[str] = Depends(bearer_token), db: Session = Depends(get_db)
) -> dict:
    """Called by the app on startup and on token refresh. A valid Bearer session links the
    device to that user for personal alerts; without one the device is anonymous."""
    user = auth_service.user_for_token(db, token) if token else None
    push_service.register_token(db, body.token, body.platform, body.topics, user.id if user else None)
    return {"status": "registered"}


@router.delete("/unregister-token")
def unregister_token(body: UnregisterToken, db: Session = Depends(get_db)) -> dict:
    push_service.deactivate_tokens(db, [body.token])
    return {"status": "unregistered"}


@router.post("/send", dependencies=[Depends(require_admin)])
def send(body: SendNotification) -> dict:
    """Admin only (X-Admin-Key): broadcast to a topic."""
    if not push_service.is_configured():
        raise HTTPException(status_code=503, detail="Push notifications are not configured")
    try:
        message_id = push_service.send_to_topic(body.topic, body.title, body.body, body.data)
    except Exception:
        logger.exception("FCM send to topic %s failed", body.topic)
        raise HTTPException(status_code=502, detail="Firebase rejected the notification")
    return {"status": "sent", "message_id": message_id}

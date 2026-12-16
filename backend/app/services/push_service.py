"""Firebase Cloud Messaging: device token registry and push sends.

Credentials come from FIREBASE_SERVICE_ACCOUNT_JSON (the service account JSON, raw or
base64) or GOOGLE_APPLICATION_CREDENTIALS (path to that file). Never commit the file.
firebase_admin is imported lazily so requests that never push don't pay for it on a
Lambda cold start.
"""
import base64
import json
import logging
import os
import threading
from typing import Optional

from sqlalchemy import func
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.models.device_token import DeviceToken

logger = logging.getLogger(__name__)

TOPIC_ODDS = "college_odds_updates"
ANDROID_CHANNEL_ID = "sports_updates_channel"  # must match the channel the Flutter app creates
MULTICAST_LIMIT = 500  # FCM cap per send_each_for_multicast call

_init_lock = threading.Lock()


def is_configured() -> bool:
    return bool(os.getenv("FIREBASE_SERVICE_ACCOUNT_JSON") or os.getenv("GOOGLE_APPLICATION_CREDENTIALS"))


def _app():
    """The firebase_admin app, initialised once per process (warm Lambdas reuse it)."""
    import firebase_admin
    from firebase_admin import credentials

    with _init_lock:
        if firebase_admin._apps:
            return firebase_admin.get_app()
        raw = os.getenv("FIREBASE_SERVICE_ACCOUNT_JSON", "").strip()
        if raw:
            if not raw.startswith("{"):
                raw = base64.b64decode(raw).decode()
            cred = credentials.Certificate(json.loads(raw))
        else:
            cred = credentials.Certificate(os.environ["GOOGLE_APPLICATION_CREDENTIALS"])
        return firebase_admin.initialize_app(cred)


def _parts(title: str, body: str, data: Optional[dict]) -> dict:
    from firebase_admin import messaging

    return {
        "notification": messaging.Notification(title=title, body=body),
        "data": {str(k): str(v) for k, v in (data or {}).items()},  # FCM data values must be strings
        "android": messaging.AndroidConfig(
            priority="high", notification=messaging.AndroidNotification(channel_id=ANDROID_CHANNEL_ID)
        ),
        "apns": messaging.APNSConfig(payload=messaging.APNSPayload(aps=messaging.Aps(sound="default"))),
    }


# --- Token registry ----------------------------------------------------------


def register_token(db: Session, token: str, platform: str, topics: list[str], user_id: Optional[int]) -> None:
    """Upsert by token. An anonymous registration unlinks the device from any user, so a
    signed-out phone stops getting that user's personal alerts."""
    values = {"platform": platform, "topics": topics, "user_id": user_id, "is_active": True}
    if db.query(DeviceToken.id).filter(DeviceToken.token == token).first() is None:
        db.add(DeviceToken(token=token, **values))
        try:
            db.commit()
            return
        except IntegrityError:
            db.rollback()  # registered concurrently: update that row instead
    db.query(DeviceToken).filter(DeviceToken.token == token).update(
        {**values, "updated_at": func.now()}, synchronize_session=False
    )
    db.commit()


def deactivate_tokens(db: Session, tokens: list[str]) -> int:
    if not tokens:
        return 0
    count = db.query(DeviceToken).filter(DeviceToken.token.in_(tokens)).update(
        {"is_active": False, "updated_at": func.now()}, synchronize_session=False
    )
    db.commit()
    return count


# --- Sending -----------------------------------------------------------------


def send_to_topic(topic: str, title: str, body: str, data: Optional[dict] = None) -> str:
    """Broadcast to a topic. Returns the FCM message id; raises on failure."""
    from firebase_admin import messaging

    message_id = messaging.send(messaging.Message(topic=topic, **_parts(title, body, data)), app=_app())
    logger.info("FCM topic=%s message_id=%s", topic, message_id)
    return message_id


def send_to_tokens(db: Session, tokens: list[str], title: str, body: str, data: Optional[dict] = None) -> int:
    """Push to specific devices. Returns how many were delivered to FCM. Never raises:
    failures are logged, and tokens FCM reports dead are deactivated."""
    from firebase_admin import messaging
    from firebase_admin.exceptions import InvalidArgumentError

    sent = failed = 0
    dead: list[str] = []
    for i in range(0, len(tokens), MULTICAST_LIMIT):
        batch = tokens[i:i + MULTICAST_LIMIT]
        try:
            resp = messaging.send_each_for_multicast(
                messaging.MulticastMessage(tokens=batch, **_parts(title, body, data)), app=_app()
            )
        except Exception:
            logger.exception("FCM multicast to %d devices failed", len(batch))
            failed += len(batch)
            continue
        sent += resp.success_count
        failed += resp.failure_count
        invalid = [t for t, r in zip(batch, resp.responses) if isinstance(r.exception, InvalidArgumentError)]
        dead += [t for t, r in zip(batch, resp.responses) if isinstance(r.exception, messaging.UnregisteredError)]
        # Every token "invalid" at once points at our payload, not the tokens: keep them.
        if len(invalid) < len(batch):
            dead += invalid
    if dead:
        try:
            deactivate_tokens(db, dead)
        except Exception:
            logger.exception("Could not deactivate %d dead FCM tokens", len(dead))
            db.rollback()
    logger.info("FCM multicast sent=%d failed=%d deactivated=%d", sent, failed, len(dead))
    return sent


def send_to_user(db: Session, user_id: int, title: str, body: str, data: Optional[dict] = None) -> int:
    """Push to every active device of a user. Returns devices reached; never raises."""
    try:
        tokens = [t for (t,) in db.query(DeviceToken.token).filter(
            DeviceToken.user_id == user_id, DeviceToken.is_active.is_(True)
        ).all()]
    except Exception:
        logger.exception("Could not load device tokens for user %s", user_id)
        db.rollback()
        return 0
    return send_to_tokens(db, tokens, title, body, data) if tokens else 0

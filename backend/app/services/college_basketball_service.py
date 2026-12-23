import hmac
import logging
import os
import sys

from sqlalchemy.orm import Session

from app.models.college_basketball import CollegeBasketballSnapshot

try:
    # In the Lambda zip, deploy_lambda.sh copies the module next to app/.
    import college_basketball_odds as cbb
except ImportError:
    # Local dev: the module lives in <repo>/scraper.
    sys.path.append(os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "..", "scraper")))
    import college_basketball_odds as cbb

logger = logging.getLogger(__name__)

LATEST_KEY = "latest"
COLLEGE = "college-basketball"
# Other sports on the same pipeline (cbb.SPORTS), each stored in its own row keyed by sport.
PRO_SPORTS = ("nba", "nfl", "tennis")
# A second press within this window returns the data just pulled instead of spending credits again.
MIN_SECONDS_BETWEEN_PULLS = 120


def _row_key(sport: str) -> str:
    return LATEST_KEY if sport == COLLEGE else sport


class RefreshError(Exception):
    pass


def admin_key_ok(provided: str | None) -> bool:
    expected = os.getenv("ADMIN_API_KEY", "")
    if not expected or not provided:
        return False
    return hmac.compare_digest(provided.encode(), expected.encode())


def get_latest(db: Session, sport: str = COLLEGE) -> dict | None:
    row = db.get(CollegeBasketballSnapshot, _row_key(sport))
    return row.payload if row else None


def save_latest(db: Session, payload: dict, sport: str = COLLEGE) -> None:
    key = _row_key(sport)
    row = db.get(CollegeBasketballSnapshot, key)
    if row:
        row.payload = payload
    else:
        db.add(CollegeBasketballSnapshot(key=key, payload=payload))
    db.commit()


def refresh(db: Session, sport: str = COLLEGE, scheduled: bool = False) -> dict:
    """Pull fresh odds (~3 Odds API credits per league with games) and ESPN records, store and return them.

    The scheduled pull skips leagues with no game soon (NFL midweek); a manual press always pulls.
    """
    api_key = os.getenv("ODDS_API_KEY", "").strip()
    if not api_key:
        raise RefreshError("ODDS_API_KEY is not configured on the server")

    previous = get_latest(db, sport) or {}
    age_hours = cbb.hours_since(cbb.last_odds_pull(previous))
    if age_hours is not None and age_hours * 3600 < MIN_SECONDS_BETWEEN_PULLS:
        return previous

    try:
        payload = cbb.build_payload(
            previous, cbb.OddsClient(api_key), leagues=cbb.SPORTS[sport], use_pull_window=scheduled
        )
    except cbb.FetchError as exc:  # message already has the API key scrubbed
        raise RefreshError(str(exc)) from None

    save_latest(db, payload, sport)
    if sport == COLLEGE:
        _send_odds_alerts(db, payload)
    return payload


def _send_odds_alerts(db: Session, payload: dict) -> None:
    """Email users whose moneyline alerts the new odds meet. A failure here is logged and
    swallowed: the odds were saved, and the next pull retries anything not sent."""
    from app.services import odds_alert_service  # imported here: it imports this module

    try:
        print(f"Odds alerts: {odds_alert_service.notify(db, payload)}")  # CloudWatch Logs
    except Exception:
        logger.exception("Odds alerts failed after the odds refresh")
        db.rollback()

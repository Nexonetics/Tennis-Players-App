"""Moneyline alerts on College Odds teams, for signed-in users (Authorization: Bearer)."""
from fastapi import APIRouter, Depends, HTTPException, Response
from sqlalchemy.orm import Session

from app.core.auth import require_user
from app.db.session import get_db
from app.models.user import User
from app.schemas.odds_alert import OddsAlertCreate, OddsAlertOut, OddsAlertsCreated
from app.services import college_basketball_service, mailer
from app.services import odds_alert_service as service
from app.services.odds_alert_service import AlertError

router = APIRouter()


@router.get("", response_model=list[OddsAlertOut])
def list_alerts(user: User = Depends(require_user), db: Session = Depends(get_db)) -> list[OddsAlertOut]:
    return [OddsAlertOut.from_alert(alert, last) for alert, last in service.list_alerts(db, user)]


@router.post("", response_model=OddsAlertsCreated, status_code=201)
def create_alerts(
    body: OddsAlertCreate, user: User = Depends(require_user), db: Session = Depends(get_db)
) -> OddsAlertsCreated:
    """Alert on one or more teams at one price. Games in the current odds that already
    match are emailed straight away."""
    try:
        saved = service.create_alerts(db, user, body.league, body.team_ids, body.min_moneyline)
    except AlertError as e:
        raise HTTPException(status_code=e.status, detail=e.message)
    saved_ids = [alert.id for alert in saved]
    sent = service.notify(db, college_basketball_service.get_latest(db) or {}, user_id=user.id)
    current = {alert.id: (alert, last) for alert, last in service.list_alerts(db, user)}
    return OddsAlertsCreated(
        alerts=[OddsAlertOut.from_alert(*current[i]) for i in saved_ids if i in current],
        emailed_games=sent["emailed_games"],
        email_enabled=mailer.is_configured(),
    )


@router.delete("/{alert_id}", status_code=204)
def delete_alert(alert_id: int, user: User = Depends(require_user), db: Session = Depends(get_db)) -> Response:
    try:
        service.delete_alert(db, user, alert_id)
    except AlertError as e:
        raise HTTPException(status_code=e.status, detail=e.message)
    return Response(status_code=204)

from datetime import datetime, timezone
from typing import Annotated, Literal, Optional

from pydantic import BaseModel, Field

from app.models.odds_alert import OddsAlert


def _utc(dt: Optional[datetime]) -> Optional[datetime]:
    """Times are stored in UTC; SQLite drops the zone, so put it back. Without it,
    browsers would read the timestamp as local time."""
    return dt.replace(tzinfo=timezone.utc) if dt is not None and dt.tzinfo is None else dt


class OddsAlertCreate(BaseModel):
    league: Literal["men", "women"]
    team_ids: list[Annotated[str, Field(max_length=16)]] = Field(min_length=1, max_length=50)
    min_moneyline: int  # American odds; rules and messages in odds_alert_service


class OddsAlertOut(BaseModel):
    id: int
    league: str
    team_id: str
    team_name: str
    min_moneyline: int
    created_at: datetime
    last_notified_at: Optional[datetime]

    @classmethod
    def from_alert(cls, alert: OddsAlert, last_notified_at: Optional[datetime]) -> "OddsAlertOut":
        return cls(
            id=alert.id,
            league=alert.league,
            team_id=alert.team_id,
            team_name=alert.team_name,
            min_moneyline=alert.min_moneyline,
            created_at=_utc(alert.created_at),
            last_notified_at=_utc(last_notified_at),
        )


class OddsAlertsCreated(BaseModel):
    alerts: list[OddsAlertOut]
    # Games that already matched and were emailed just now.
    emailed_games: int
    # False until GMAIL_USER / GMAIL_APP_PASSWORD are set on the server.
    email_enabled: bool

"""Moneyline alerts on College Odds teams (see app/services/odds_alert_service.py).

Create the tables with `python create_odds_alert_tables.py`.
"""
from sqlalchemy import CheckConstraint, Column, DateTime, ForeignKey, Integer, String, UniqueConstraint

from app.db.session import Base


class OddsAlert(Base):
    """"Email me when this team's best moneyline is at least `min_moneyline`." One row per team."""
    __tablename__ = "odds_alerts"

    id = Column(Integer, primary_key=True)
    user_id = Column(Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    league = Column(String(8), nullable=False)  # men | women
    # ESPN team id. The men's and women's teams of a school share it, hence `league`.
    team_id = Column(String(16), nullable=False)
    team_name = Column(String(128), nullable=False)  # as listed when the alert was saved
    min_moneyline = Column(Integer, nullable=False)  # American odds: +100 is 100, -120 is -120
    created_at = Column(DateTime(timezone=True), nullable=False)

    __table_args__ = (
        UniqueConstraint("user_id", "league", "team_id", name="uq_odds_alerts_user_league_team"),
        CheckConstraint("league IN ('men', 'women')", name="ck_odds_alerts_league"),
        CheckConstraint("min_moneyline <= -100 OR min_moneyline >= 100", name="ck_odds_alerts_moneyline"),
    )


class OddsAlertNotification(Base):
    """An alert emailed for one game. The unique key is the guard against double emails:
    a run claims the row before sending, and deletes it again if the send fails."""
    __tablename__ = "odds_alert_notifications"

    id = Column(Integer, primary_key=True)
    alert_id = Column(Integer, ForeignKey("odds_alerts.id", ondelete="CASCADE"), nullable=False)
    game_id = Column(String(64), nullable=False)  # Odds API event id
    price = Column(Integer, nullable=False)
    book = Column(String(64), nullable=True)
    sent_at = Column(DateTime(timezone=True), nullable=False)

    __table_args__ = (UniqueConstraint("alert_id", "game_id", name="uq_odds_alert_notifications_alert_game"),)

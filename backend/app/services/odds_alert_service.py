"""Moneyline alerts on College Odds teams, sent by email.

A signed-in user picks teams and a price ("+100"). When the odds snapshot has that
team's best moneyline at that price or better for a game that hasn't started, they get
an email. Alerts are checked after every odds pull (college_basketball_service.refresh)
and right after they're saved. Each alert emails at most once per game, and one user's
matches from a run go out as a single email.
"""
import html
import logging
import os
from collections import defaultdict
from contextlib import nullcontext
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Optional
from zoneinfo import ZoneInfo

from sqlalchemy import func
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.models.odds_alert import OddsAlert, OddsAlertNotification
from app.models.user import User
from app.services import college_basketball_service, mailer, push_service

logger = logging.getLogger(__name__)

LEAGUES = ("men", "women")
MAX_ALERTS_PER_USER = 50
MAX_MONEYLINE = 100_000
EASTERN = ZoneInfo("America/New_York")
INDIA = ZoneInfo("Asia/Kolkata")


class AlertError(Exception):
    """A request the user can fix; `status` and `message` go straight into the HTTP response."""

    def __init__(self, status: int, message: str):
        super().__init__(message)
        self.status = status
        self.message = message


# --- Prices ------------------------------------------------------------------

def american_to_decimal(price: float) -> float:
    """Total return per 1 staked: +150 -> 2.5, -120 -> 1.83. Makes -100 and +100 equal."""
    return 1 + price / 100 if price > 0 else 1 + 100 / -price


def price_meets(price: float, minimum: int) -> bool:
    """True when `price` pays at least as well as `minimum` (+150 meets +100, -110 meets -120)."""
    return american_to_decimal(price) >= american_to_decimal(minimum) - 1e-9


def format_moneyline(price: int) -> str:
    return f"+{price}" if price > 0 else str(price)


# --- Saving alerts -----------------------------------------------------------

def list_alerts(db: Session, user: User) -> list[tuple[OddsAlert, Optional[datetime]]]:
    """The user's alerts, newest first, each with when it last emailed (or None)."""
    last_sent = (
        db.query(OddsAlertNotification.alert_id, func.max(OddsAlertNotification.sent_at).label("sent_at"))
        .group_by(OddsAlertNotification.alert_id)
        .subquery()
    )
    return (
        db.query(OddsAlert, last_sent.c.sent_at)
        .outerjoin(last_sent, last_sent.c.alert_id == OddsAlert.id)
        .filter(OddsAlert.user_id == user.id)
        .order_by(OddsAlert.created_at.desc(), OddsAlert.id.desc())
        .all()
    )


def create_alerts(db: Session, user: User, league: str, team_ids: list[str], min_moneyline: int) -> list[OddsAlert]:
    """Save one alert per team. A team that already has an alert gets the new price instead."""
    if league not in LEAGUES:
        raise AlertError(422, "Unknown league.")
    if not 100 <= abs(min_moneyline) <= MAX_MONEYLINE:
        raise AlertError(422, "Enter a moneyline of at least 100 either way, like +150 or -120.")
    team_ids = list(dict.fromkeys(t.strip() for t in team_ids if t.strip()))
    if not team_ids:
        raise AlertError(422, "Pick at least one team.")

    league_data = ((college_basketball_service.get_latest(db) or {}).get("leagues") or {}).get(league) or {}
    teams = {str(t.get("id")): t for t in league_data.get("teams") or []}
    if any(t not in teams for t in team_ids):
        raise AlertError(422, "Some of those teams aren't in the current team list. Reload the page and try again.")

    existing = {
        a.team_id: a
        for a in db.query(OddsAlert).filter(
            OddsAlert.user_id == user.id, OddsAlert.league == league, OddsAlert.team_id.in_(team_ids)
        )
    }
    adding = sum(1 for t in team_ids if t not in existing)
    have = db.query(func.count(OddsAlert.id)).filter(OddsAlert.user_id == user.id).scalar() or 0
    if have + adding > MAX_ALERTS_PER_USER:
        raise AlertError(422, f"You can have up to {MAX_ALERTS_PER_USER} alerts. Delete some first.")

    now = datetime.now(timezone.utc)
    saved = []
    for team_id in team_ids:
        alert = existing.get(team_id)
        if alert is None:
            alert = OddsAlert(user_id=user.id, league=league, team_id=team_id, created_at=now)
            db.add(alert)
        alert.team_name = (teams[team_id].get("name") or team_id)[:128]
        alert.min_moneyline = min_moneyline
        saved.append(alert)
    try:
        db.commit()
    except IntegrityError:
        # The same team was saved from another tab at the same moment.
        db.rollback()
        raise AlertError(409, "That alert was just changed in another tab. Reload and try again.")
    for alert in saved:
        db.refresh(alert)
    return saved


def delete_alert(db: Session, user: User, alert_id: int) -> None:
    alert = db.query(OddsAlert).filter(OddsAlert.id == alert_id, OddsAlert.user_id == user.id).first()
    if alert is None:
        raise AlertError(404, "Alert not found.")
    # The foreign key cascades on Postgres; deleting explicitly also covers SQLite.
    db.query(OddsAlertNotification).filter(OddsAlertNotification.alert_id == alert.id).delete(synchronize_session=False)
    db.delete(alert)
    db.commit()


# --- Matching and emailing ---------------------------------------------------

@dataclass(frozen=True)
class Match:
    """An alert whose team is at or better than its price for one upcoming game.
    Plain values only, so it stays usable after the session rolls back."""
    alert_id: int
    user_id: int
    user_email: str
    user_name: str
    min_moneyline: int
    league_title: str
    team: str
    opponent: str
    home: bool
    game_id: str
    tipoff: datetime
    price: int
    book: str


def _parse_time(value: object) -> Optional[datetime]:
    try:
        parsed = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
    except ValueError:
        return None
    return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)


def find_matches(db: Session, payload: dict, now: datetime, user_id: Optional[int] = None) -> list[Match]:
    """Matches in `payload` that haven't been emailed yet, for active users (optionally one)."""
    query = db.query(OddsAlert, User).join(User, User.id == OddsAlert.user_id).filter(User.is_active.is_(True))
    if user_id is not None:
        query = query.filter(OddsAlert.user_id == user_id)
    by_team: dict[tuple[str, str], list[tuple[OddsAlert, User]]] = defaultdict(list)
    for alert, user in query:
        by_team[(alert.league, alert.team_id)].append((alert, user))
    if not by_team:
        return []

    alert_ids = [alert.id for subs in by_team.values() for alert, _ in subs]
    emailed = set(
        db.query(OddsAlertNotification.alert_id, OddsAlertNotification.game_id)
        .filter(OddsAlertNotification.alert_id.in_(alert_ids))
        .all()
    )

    matches = []
    for league_key, league in (payload.get("leagues") or {}).items():
        for game in (league or {}).get("games") or []:
            tipoff = _parse_time(game.get("commence_time"))
            if tipoff is None or tipoff <= now or not game.get("id"):
                continue  # lines on a game in progress can't be bet
            for side, other in (("home", "away"), ("away", "home")):
                team = game.get(side) or {}
                quote = (game.get("best_moneyline") or {}).get(side) or {}
                subscribers = by_team.get((league_key, str(team.get("team_id")))) if team.get("team_id") else None
                if not subscribers or not isinstance(quote.get("price"), (int, float)):
                    continue
                for alert, user in subscribers:
                    if (alert.id, game["id"]) in emailed or not price_meets(quote["price"], alert.min_moneyline):
                        continue
                    opponent = game.get(other) or {}
                    matches.append(Match(
                        alert_id=alert.id,
                        user_id=user.id,
                        user_email=user.email,
                        user_name=user.full_name or user.username,
                        min_moneyline=alert.min_moneyline,
                        league_title=league.get("title") or league_key.title(),
                        team=team.get("short_name") or team.get("name") or alert.team_name,
                        opponent=opponent.get("short_name") or opponent.get("name") or "TBD",
                        home=side == "home",
                        game_id=str(game["id"]),
                        tipoff=tipoff,
                        price=int(quote["price"]),
                        book=str(quote.get("book") or "a sportsbook"),
                    ))
    return matches


def _claim(db: Session, matches: list[Match]) -> list[tuple[Match, int]]:
    """Record each match as emailed before sending. The unique (alert, game) key means a
    run that overlaps this one can't claim, and so can't email, the same match."""
    claimed = []
    now = datetime.now(timezone.utc)
    for m in matches:
        row = OddsAlertNotification(alert_id=m.alert_id, game_id=m.game_id, price=m.price, book=m.book[:64], sent_at=now)
        db.add(row)
        try:
            db.commit()
        except IntegrityError:  # already claimed elsewhere, or the alert was just deleted
            db.rollback()
            continue
        claimed.append((m, row.id))
    return claimed


def _release(db: Session, notification_ids: list[int]) -> None:
    """Undo claims after a failed send, so the next run tries again."""
    db.query(OddsAlertNotification).filter(OddsAlertNotification.id.in_(notification_ids)).delete(
        synchronize_session=False
    )
    db.commit()


def notify(db: Session, payload: dict, user_id: Optional[int] = None, now: Optional[datetime] = None) -> dict:
    """Email and push everyone whose alerts match `payload` (or just `user_id`). Never raises
    for mail/push problems: the odds refresh that calls this must not fail because of them."""
    result = {"emailed_users": 0, "emailed_games": 0, "pushed_devices": 0, "failed_users": 0}
    email_on, push_on = mailer.is_configured(), push_service.is_configured()
    if not (email_on or push_on):
        return {**result, "skipped": "neither GMAIL_USER / GMAIL_APP_PASSWORD nor Firebase credentials set"}
    matches = find_matches(db, payload or {}, now or datetime.now(timezone.utc), user_id)
    if not matches:
        return result

    by_user: dict[int, list[Match]] = defaultdict(list)
    for m in matches:
        by_user[m.user_id].append(m)

    try:
        with (mailer.connect() if email_on else nullcontext()) as outbox:
            for user_matches in by_user.values():
                claimed = _claim(db, user_matches)
                if not claimed:
                    continue
                items = [m for m, _ in claimed]
                emailed = False
                if outbox is not None:
                    try:
                        subject, text, body_html = render_email(items)
                        outbox.send(items[0].user_email, subject, text, body_html)
                        emailed = True
                    except Exception:
                        logger.exception("Odds alert email to user %s failed", items[0].user_id)
                pushed = push_service.send_to_user(db, items[0].user_id, *render_push(items)) if push_on else 0
                if not (emailed or pushed):
                    _release(db, [nid for _, nid in claimed])  # nothing reached the user: retry next run
                    result["failed_users"] += 1
                    continue
                if emailed:
                    result["emailed_users"] += 1
                    result["emailed_games"] += len(items)
                result["pushed_devices"] += pushed
    except Exception:
        # Connecting or logging in to Gmail failed; nothing was claimed after that point.
        logger.exception("Could not send odds alert emails")
        result["error"] = "mail server unavailable"
    return result


# --- Email content -----------------------------------------------------------

def _clock(dt: datetime) -> str:
    return f"{dt:%a} {dt.day} {dt:%b}, {dt:%I:%M %p}".replace(", 0", ", ")


def format_tipoff(tipoff: datetime) -> str:
    return f"{_clock(tipoff.astimezone(EASTERN))} ET · {_clock(tipoff.astimezone(INDIA))} IST"


def render_push(matches: list[Match]) -> tuple[str, str, dict]:
    """Title, body and FCM data for one user's matches (opens the College Odds tab)."""
    first = matches[0]
    if len(matches) == 1:
        title = f"Odds alert: {first.team} {format_moneyline(first.price)}"
        body = f"{first.team} {'vs' if first.home else 'at'} {first.opponent} · {format_tipoff(first.tipoff)}"
    else:
        title = f"Odds alert: {len(matches)} games hit your moneyline"
        body = ", ".join(f"{m.team} {format_moneyline(m.price)}" for m in matches[:3])
        body += f" +{len(matches) - 3} more" if len(matches) > 3 else ""
    return title, body, {"type": "odds_update"}


def render_email(matches: list[Match]) -> tuple[str, str, str]:
    """Subject, plain-text body and HTML body for one user's matches."""
    first = matches[0]
    if len(matches) == 1:
        subject = f"Odds alert: {first.team} {format_moneyline(first.price)} vs {first.opponent}"
    else:
        subject = f"Odds alert: {len(matches)} games hit your moneyline"
    subject = " ".join(subject.split())  # no line breaks in a header
    site = os.getenv("SITE_URL", "").rstrip("/")
    odds_url = f"{site}/college-basketball/" if site else ""
    manage_url = f"{odds_url}#alerts" if site else ""

    def matchup(m: Match) -> str:
        return f"{m.opponent} at {m.team}" if m.home else f"{m.team} at {m.opponent}"

    text_items = [
        f"- {m.team} {format_moneyline(m.price)} at {m.book} (your alert: {format_moneyline(m.min_moneyline)} or better)\n"
        f"  {matchup(m)} · {m.league_title}\n"
        f"  Tip-off: {format_tipoff(m.tipoff)}"
        for m in sorted(matches, key=lambda m: m.tipoff)
    ]
    text = "\n".join([
        f"Hi {first.user_name},",
        "",
        "These teams are at or better than the moneyline you asked for:",
        "",
        *text_items,
        "",
        "Odds move quickly, so check the current price with the sportsbook before betting.",
        *([f"Today's lines: {odds_url}", f"Manage your alerts: {manage_url}"] if site else []),
        "",
        "You're getting this because you set odds alerts on SportsSearch.",
    ])

    e = html.escape
    rows = "".join(
        f"""<tr><td style="padding:14px 0;border-top:1px solid #f1f5f9">
<div style="font-size:16px;font-weight:700;color:#0f172a">{e(m.team)}
<span style="color:#e02263">{e(format_moneyline(m.price))}</span>
<span style="font-size:13px;font-weight:500;color:#64748b">at {e(m.book)}</span></div>
<div style="font-size:13px;color:#475569;margin-top:2px">{e(matchup(m))} · {e(m.league_title)}</div>
<div style="font-size:13px;color:#475569">Tip-off: {e(format_tipoff(m.tipoff))}</div>
<div style="font-size:12px;color:#94a3b8;margin-top:2px">Your alert: {e(format_moneyline(m.min_moneyline))} or better</div>
</td></tr>"""
        for m in sorted(matches, key=lambda m: m.tipoff)
    )
    links = (
        f"""<p style="margin:20px 0 0"><a href="{e(odds_url)}" style="display:inline-block;background:#fa2e72;color:#fff;
text-decoration:none;font-weight:700;font-size:14px;padding:10px 18px;border-radius:999px">See today's lines</a></p>
<p style="font-size:12px;color:#94a3b8;margin:16px 0 0">You're getting this because you set odds alerts on SportsSearch.
<a href="{e(manage_url)}" style="color:#e02263">Manage your alerts</a></p>"""
        if site
        else '<p style="font-size:12px;color:#94a3b8;margin:16px 0 0">You\'re getting this because you set odds alerts on SportsSearch.</p>'
    )
    body_html = f"""<!doctype html><html><body style="margin:0;background:#f8fafc;font-family:-apple-system,Segoe UI,Roboto,Arial,sans-serif">
<div style="max-width:560px;margin:0 auto;padding:24px 16px">
<div style="background:#fff;border:1px solid #e2e8f0;border-radius:20px;padding:24px">
<div style="font-size:13px;font-weight:700;color:#fa2e72;letter-spacing:.04em;text-transform:uppercase">Odds alert</div>
<p style="font-size:15px;color:#0f172a;margin:12px 0 4px">Hi {e(first.user_name)},</p>
<p style="font-size:15px;color:#334155;margin:0 0 8px">These teams are at or better than the moneyline you asked for:</p>
<table role="presentation" width="100%" cellspacing="0" cellpadding="0">{rows}</table>
<p style="font-size:13px;color:#64748b;margin:12px 0 0">Odds move quickly, so check the current price with the sportsbook before betting.</p>
{links}
</div></div></body></html>"""
    return subject, text, body_html

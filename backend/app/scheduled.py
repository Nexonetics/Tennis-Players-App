"""Jobs run by Amazon EventBridge Scheduler (backend/schedule_odds_refresh.sh).

The scheduler invokes the Lambda directly with {"task": "<name>"} instead of calling the
public function URL, so these jobs need no admin key: only AWS principals allowed to
invoke the function can send that event. app.main.handler routes it here.
"""

import logging

from app.db.session import SessionLocal
from app.services import college_basketball_service, push_service

logger = logging.getLogger(__name__)

REFRESH_COLLEGE_BASKETBALL = "refresh_college_basketball"


def _push_odds_update(games: int) -> str:
    """Tell the college_odds_updates topic new odds are in. Never fails the job: the odds are saved."""
    if not games or not push_service.is_configured():
        return "skipped"
    try:
        return push_service.send_to_topic(
            push_service.TOPIC_ODDS,
            "College basketball odds updated",
            f"Fresh moneylines for {games} game{'s' if games != 1 else ''} are live.",
            {"type": "odds_update"},
        )
    except Exception:
        logger.exception("FCM odds update push failed")
        return "failed"


def refresh_college_basketball() -> dict:
    """Daily odds pull: the same work as the College Odds page's "Fetch latest odds" button."""
    db = SessionLocal()
    try:
        payload = college_basketball_service.refresh(db)
    finally:
        db.close()
    games = {name: len(league.get("games", [])) for name, league in payload.get("leagues", {}).items()}
    return {
        "task": REFRESH_COLLEGE_BASKETBALL,
        "odds_pulled_at": payload.get("odds_pulled_at"),
        "games": games,
        "credits_remaining": (payload.get("odds_api_credits") or {}).get("remaining"),
        "push": _push_odds_update(sum(games.values())),
    }


def _refresh_pro_sport(sport: str) -> dict:
    """NBA / NFL pull. Never fails the job, so one sport's outage can't block the others."""
    db = SessionLocal()
    try:
        payload = college_basketball_service.refresh(db, sport, scheduled=True)
        return {
            "odds_updated_at": [lg.get("odds_updated_at") for lg in payload.get("leagues", {}).values()],
            "games": sum(len(lg.get("games", [])) for lg in payload.get("leagues", {}).values()),
            "credits_remaining": (payload.get("odds_api_credits") or {}).get("remaining"),
        }
    except Exception as exc:
        logger.exception("Scheduled %s odds pull failed", sport)
        return {"error": str(exc)}
    finally:
        db.close()


def refresh_all_odds() -> dict:
    """Daily pull for every sport (the schedule keeps the college task name)."""
    result = refresh_college_basketball()
    for sport in college_basketball_service.PRO_SPORTS:
        result[sport] = _refresh_pro_sport(sport)
    return result


TASKS = {REFRESH_COLLEGE_BASKETBALL: refresh_all_odds}


def run(task: object) -> dict:
    """Run a scheduled job. Errors propagate so the invocation fails and shows up in CloudWatch."""
    job = TASKS.get(task) if isinstance(task, str) else None
    if job is None:
        raise ValueError(f"Unknown scheduled task: {task!r}")
    result = job()
    print(f"Scheduled task done: {result}")  # CloudWatch Logs
    return result

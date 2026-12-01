"""Jobs run by Amazon EventBridge Scheduler (backend/schedule_odds_refresh.sh).

The scheduler invokes the Lambda directly with {"task": "<name>"} instead of calling the
public function URL, so these jobs need no admin key: only AWS principals allowed to
invoke the function can send that event. app.main.handler routes it here.
"""

from app.db.session import SessionLocal
from app.services import college_basketball_service

REFRESH_COLLEGE_BASKETBALL = "refresh_college_basketball"


def refresh_college_basketball() -> dict:
    """Daily odds pull: the same work as the College Odds page's "Fetch latest odds" button."""
    db = SessionLocal()
    try:
        payload = college_basketball_service.refresh(db)
    finally:
        db.close()
    return {
        "task": REFRESH_COLLEGE_BASKETBALL,
        "odds_pulled_at": payload.get("odds_pulled_at"),
        "games": {name: len(league.get("games", [])) for name, league in payload.get("leagues", {}).items()},
        "credits_remaining": (payload.get("odds_api_credits") or {}).get("remaining"),
    }


TASKS = {REFRESH_COLLEGE_BASKETBALL: refresh_college_basketball}


def run(task: object) -> dict:
    """Run a scheduled job. Errors propagate so the invocation fails and shows up in CloudWatch."""
    job = TASKS.get(task) if isinstance(task, str) else None
    if job is None:
        raise ValueError(f"Unknown scheduled task: {task!r}")
    result = job()
    print(f"Scheduled task done: {result}")  # CloudWatch Logs
    return result

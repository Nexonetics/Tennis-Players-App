import logging
import time
from datetime import datetime, timedelta, timezone
from typing import Literal

from fastapi import APIRouter, Depends
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.db.session import get_db
from app.services import college_basketball_service as service
from app.services import kalshi_service

logger = logging.getLogger(__name__)
router = APIRouter()

SAVED_KEY = "kalshi-tennis"  # row in the odds snapshots table
SAVE_EVERY_SECONDS = 60
SAVED_MAX_AGE = timedelta(hours=12)
_last_saved = 0.0


def _save(db: Session, board: dict) -> None:
    """Keep the board for /tennis/saved. Never fails the request; skips empty boards (Kalshi unreachable)."""
    global _last_saved
    if time.time() - _last_saved < SAVE_EVERY_SECONDS or not any(t["matches"] for t in board["tours"]):
        return
    try:
        service.save_latest(db, board, SAVED_KEY)
        _last_saved = time.time()
    except SQLAlchemyError:
        db.rollback()
        logger.exception("Couldn't save the Kalshi tennis board")


@router.get("/tennis")
def kalshi_tennis(part: Literal["all", "open", "finished"] = "all", db: Session = Depends(get_db)):
    """Every open or recently finished Kalshi tennis match (all tours), and tournament-winner markets.

    part=open is much faster on a cold start: it skips the finished matches (part=finished).
    """
    board = kalshi_service.tennis_board(service.get_latest(db, "tennis"), part)
    if part == "open":
        _save(db, board)
    return board


@router.get("/tennis/saved")
def saved_kalshi_tennis(db: Session = Depends(get_db)):
    """The last open board anyone loaded, without asking Kalshi: shown while live prices load. Null if too old."""
    board = service.get_latest(db, SAVED_KEY)
    if not board or datetime.now(timezone.utc) - datetime.fromisoformat(board["fetched_at"]) > SAVED_MAX_AGE:
        return None
    return board

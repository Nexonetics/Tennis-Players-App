from typing import Optional

from fastapi import APIRouter, Depends, Header, HTTPException
from sqlalchemy.orm import Session

from app.db.session import get_db
from app.services import college_basketball_service as service
from app.services import kalshi_service

router = APIRouter()


def _check_sport(sport: str) -> str:
    if sport not in service.PRO_SPORTS:
        raise HTTPException(status_code=404, detail=f"Unknown sport: {sport}")
    return sport


@router.get("/{sport}")
def get_odds(sport: str, db: Session = Depends(get_db)):
    """NBA / NFL odds and team records, in the same shape as /college-basketball."""
    payload = service.get_latest(db, _check_sport(sport))
    if payload is None:
        raise HTTPException(status_code=404, detail=f"No {sport.upper()} data yet")
    return payload


@router.get("/{sport}/kalshi")
def get_kalshi(sport: str, db: Session = Depends(get_db)):
    """Kalshi win prices for the games on a sport's odds board (college-basketball, nba, nfl, tennis)."""
    if sport != service.COLLEGE:
        _check_sport(sport)
    payload = service.get_latest(db, sport)
    return kalshi_service.prices_for(payload) if payload else {"fetched_at": None, "leagues": {}}


@router.get("/{sport}/kalshi/{game_id}")
def get_kalshi_game(sport: str, game_id: str, db: Session = Depends(get_db)):
    """Kalshi price history (pre-game hourly, in-game by the minute) and player props for one game."""
    if sport != service.COLLEGE:
        _check_sport(sport)
    payload = service.get_latest(db, sport)
    detail = kalshi_service.game_detail(payload, game_id) if payload else None
    if detail is None:
        raise HTTPException(status_code=404, detail="Kalshi doesn't list this game")
    return detail


@router.post("/{sport}/refresh")
def refresh_odds(
    sport: str,
    x_admin_key: Optional[str] = Header(None),
    db: Session = Depends(get_db),
):
    """Admin-only: pull fresh odds now. Each pull costs ~3 of the 500 monthly Odds API credits."""
    _check_sport(sport)
    if not service.admin_key_ok(x_admin_key):
        raise HTTPException(status_code=401, detail="Wrong or missing admin password")
    try:
        return service.refresh(db, sport)
    except service.RefreshError as exc:
        raise HTTPException(status_code=502, detail=str(exc))

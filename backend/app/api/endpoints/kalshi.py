from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.db.session import get_db
from app.services import college_basketball_service as service
from app.services import kalshi_service

router = APIRouter()


@router.get("/tennis")
def kalshi_tennis(db: Session = Depends(get_db)):
    """Every open or recently finished Kalshi tennis match (all tours), and tournament-winner markets."""
    return kalshi_service.tennis_board(service.get_latest(db, "tennis"))

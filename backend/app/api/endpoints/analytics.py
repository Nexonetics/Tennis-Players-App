"""Website analytics.

POST /analytics/collect is public: the website's tracker sends page views, clicks and
time-on-page here. Everything under /analytics/admin needs the X-Admin-Key header.
"""
import json
import logging
from typing import Literal, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response
from pydantic import ValidationError
from sqlalchemy.orm import Session
from starlette.concurrency import run_in_threadpool

from app.core.admin import require_admin
from app.db.session import get_db
from app.schemas.analytics import CollectPayload
from app.services import analytics_service as service

logger = logging.getLogger(__name__)

router = APIRouter()
admin = APIRouter(dependencies=[Depends(require_admin)])

MAX_BODY_BYTES = 64 * 1024


def _client_ip(request: Request) -> Optional[str]:
    # On Lambda, Mangum fills request.client from the function URL's requestContext.sourceIp,
    # which AWS sets; X-Forwarded-For is client-controlled there, so it is not used.
    return request.client.host if request.client else None


@router.post("/collect", status_code=204)
async def collect(request: Request, db: Session = Depends(get_db)) -> Response:
    """Receive a batch of tracker events. Accepts JSON sent as text/plain, which is what
    navigator.sendBeacon uses, so browsers don't need a CORS preflight."""
    body = await request.body()
    if len(body) > MAX_BODY_BYTES:
        raise HTTPException(status_code=413, detail="Payload too large")
    try:
        payload = CollectPayload.model_validate(json.loads(body))
    except (ValueError, ValidationError) as exc:
        # ValidationError subclasses ValueError; report both as 422 without echoing the payload.
        raise HTTPException(status_code=422, detail=f"Invalid analytics payload: {exc.__class__.__name__}")

    await run_in_threadpool(
        service.ingest, db, payload, _client_ip(request), request.headers.get("user-agent")
    )
    return Response(status_code=204)


def _range(days: int, tz: str) -> service.Range:
    try:
        return service.make_range(days, tz)
    except service.InvalidQuery as exc:
        raise HTTPException(status_code=400, detail=str(exc))


Days = Query(7, ge=1, le=service.MAX_RANGE_DAYS, description="Look back this many days")
Tz = Query("UTC", max_length=64, description="IANA timezone for chart buckets, e.g. Asia/Kolkata")


@admin.get("/overview")
def overview(days: int = Days, tz: str = Tz, db: Session = Depends(get_db)):
    """Headline numbers, traffic over time, and top pages / sources / locations / devices / clicks."""
    return service.overview(db, _range(days, tz))


@admin.get("/sessions")
def sessions(
    days: int = Days,
    q: Optional[str] = Query(None, max_length=100, description="Search IP, city, country, page, browser, ..."),
    live: bool = Query(False, description="Only visitors active in the last 5 minutes"),
    include_bots: bool = False,
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
    db: Session = Depends(get_db),
):
    """Visits (sessions), most recently active first, with IP, location and device."""
    return service.list_sessions(
        db, days=days, search=q, limit=limit, offset=offset, live_only=live, include_bots=include_bots
    )


@admin.get("/sessions/{session_id}")
def session_detail(session_id: str, db: Session = Depends(get_db)):
    """One visit with every page view and click in order, plus the visitor's other visits."""
    detail = service.session_detail(db, session_id)
    if detail is None:
        raise HTTPException(status_code=404, detail="Session not found")
    return detail


@admin.get("/events")
def events(
    days: int = Days,
    type: Optional[Literal["pageview", "click", "engagement", "custom"]] = None,
    path: Optional[str] = Query(None, max_length=512),
    q: Optional[str] = Query(None, max_length=100),
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
    db: Session = Depends(get_db),
):
    """Raw event log (newest first) with the visitor's IP and location on each row."""
    return service.list_events(
        db, days=days, event_type=type, path=path, search=q, limit=limit, offset=offset
    )


router.include_router(admin, prefix="/admin")

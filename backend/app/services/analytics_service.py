"""Website analytics: store what the tracker sends, and answer the admin dashboard's questions.

Bot sessions (crawlers, headless browsers) are kept so they can be counted, but their
events are not stored and every statistic below excludes them.
"""
from dataclasses import dataclass
from datetime import date, datetime, timedelta, timezone
from typing import Any, Optional
from urllib.parse import urlsplit
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from sqlalchemy import and_, case, desc, distinct, func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, aliased
from user_agents import parse as parse_user_agent

from app.models.analytics import AnalyticsEvent, AnalyticsSession
from app.schemas.analytics import CollectPayload, TrackedEvent
from app.services import geoip

GEO_REUSE_DAYS = 30
MAX_EVENT_AGE = timedelta(hours=24)
LIVE_WINDOW = timedelta(minutes=5)
MAX_RANGE_DAYS = 365
TOP_N = 10

S = AnalyticsSession
E = AnalyticsEvent

GEO_FIELDS = ("country", "country_code", "region", "city", "latitude", "longitude", "geo_timezone", "isp")


class InvalidQuery(ValueError):
    """A bad admin query parameter (unknown timezone, out-of-range days, ...)."""


# --------------------------------------------------------------------------- helpers

def utcnow() -> datetime:
    return datetime.now(timezone.utc)


def as_utc(dt: Optional[datetime]) -> Optional[datetime]:
    """SQLite hands back naive datetimes; everything stored here is UTC."""
    if dt is None:
        return None
    return dt.replace(tzinfo=timezone.utc) if dt.tzinfo is None else dt.astimezone(timezone.utc)


def iso(dt: Optional[datetime]) -> Optional[str]:
    dt = as_utc(dt)
    return dt.isoformat() if dt else None


def _clip(value: Optional[str], limit: int) -> Optional[str]:
    if value is None:
        return None
    text = str(value).strip()
    return text[:limit] or None


def _like(term: str) -> str:
    escaped = term.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return f"%{escaped}%"


# --------------------------------------------------------------------------- ingest

def describe_device(user_agent: Optional[str]) -> dict[str, Any]:
    if not user_agent:
        return {"device_type": "other", "is_bot": False}
    ua = parse_user_agent(user_agent)
    is_bot = bool(ua.is_bot) or "headless" in user_agent.lower()
    if is_bot:
        kind = "bot"
    elif ua.is_tablet:
        kind = "tablet"
    elif ua.is_mobile:
        kind = "mobile"
    elif ua.is_pc:
        kind = "desktop"
    else:
        kind = "other"
    return {
        "browser": _clip(ua.browser.family, 64),
        "browser_version": _clip(ua.browser.version_string, 32),
        "os": _clip(ua.os.family, 64),
        "os_version": _clip(ua.os.version_string, 32),
        "device_type": kind,
        "device_brand": _clip(ua.device.brand, 64),
        "device_model": _clip(ua.device.model, 64),
        "is_bot": is_bot,
    }


def referrer_domain(referrer: Optional[str]) -> Optional[str]:
    if not referrer:
        return None
    try:
        host = urlsplit(referrer).hostname
    except ValueError:
        return None
    if not host:
        return None
    host = host.lower()
    return host[4:] if host.startswith("www.") else host


def _event_time(now: datetime, sent_at: Optional[int], ts: Optional[int]) -> datetime:
    """Server time minus how long the event waited in the browser's queue, so a skewed
    client clock can't move events around. Capped at 24h old and never in the future."""
    if sent_at is None or ts is None:
        return now
    waited = timedelta(milliseconds=sent_at - ts)
    return now - min(max(waited, timedelta(0)), MAX_EVENT_AGE)


def _recent_location(db: Session, ip: Optional[str], now: datetime) -> Optional[dict[str, Any]]:
    """Location already found for this IP in the last 30 days, to save a lookup."""
    if not ip:
        return None
    row = db.execute(
        select(*(getattr(S, f) for f in GEO_FIELDS))
        .where(S.ip == ip, S.country_code.is_not(None), S.started_at >= now - timedelta(days=GEO_REUSE_DAYS))
        .order_by(S.started_at.desc())
        .limit(1)
    ).first()
    return dict(zip(GEO_FIELDS, row)) if row else None


def _new_session(db: Session, payload: CollectPayload, ip: Optional[str], user_agent: Optional[str],
                 first_seen: datetime, now: datetime) -> AnalyticsSession:
    ctx = payload.context
    landing = next((e for e in payload.events if e.type == "pageview"), payload.events[0])
    session = AnalyticsSession(
        id=payload.session_id,
        visitor_id=payload.visitor_id,
        started_at=first_seen,
        last_seen_at=first_seen,
        ip=ip,
        user_agent=_clip(user_agent, 512),
        language=ctx.language,
        client_timezone=ctx.timezone,
        screen=ctx.screen,
        viewport=ctx.viewport,
        referrer=ctx.referrer,
        referrer_domain=_clip(referrer_domain(ctx.referrer), 255),
        utm_source=ctx.utm_source,
        utm_medium=ctx.utm_medium,
        utm_campaign=ctx.utm_campaign,
        utm_term=ctx.utm_term,
        utm_content=ctx.utm_content,
        landing_path=landing.path,
        pageviews=0,
        clicks=0,
        event_count=0,
        engaged_ms=0,
        **describe_device(user_agent),
    )
    location = _recent_location(db, ip, now)
    if location is None:
        # Don't hold a database transaction open across the HTTP call.
        db.rollback()
        location = geoip.lookup(ip)
    for field, value in (location or {}).items():
        setattr(session, field, value)
    return session


def _event_row(session: AnalyticsSession, event: TrackedEvent, occurred_at: datetime) -> AnalyticsEvent:
    target = event.target
    data: dict[str, Any] = {}
    if target is not None:
        extras = {
            "x": target.x,
            "y": target.y,
            "viewport_width": target.viewport_width,
            "page_height": target.page_height,
            "element_id": target.id,
            "label": target.label,
            "outbound": target.outbound,
        }
        data.update({k: v for k, v in extras.items() if v is not None})
    if event.scroll_depth is not None:
        data["scroll_depth"] = event.scroll_depth
    if event.name:
        data["name"] = event.name
    if event.props:
        data["props"] = event.props
    return AnalyticsEvent(
        session_id=session.id,
        visitor_id=session.visitor_id,
        type=event.type,
        occurred_at=occurred_at,
        path=event.path or "/",
        query=event.query,
        title=event.title,
        target_tag=target.tag if target else None,
        target_text=target.text if target else None,
        target_href=target.href if target else None,
        target_selector=target.selector if target else None,
        duration_ms=event.duration_ms if event.type == "engagement" else None,
        data=data or None,
    )


def ingest(db: Session, payload: CollectPayload, ip: Optional[str], user_agent: Optional[str],
           now: Optional[datetime] = None) -> int:
    """Store one batch from the tracker. Returns how many events were stored."""
    now = now or utcnow()
    ip = geoip.normalize_public_ip(ip) or _clip(ip, 45)
    times = [_event_time(now, payload.sent_at, e.ts) for e in payload.events]

    session = db.get(AnalyticsSession, payload.session_id)
    if session is None:
        session = _new_session(db, payload, ip, user_agent, min(times), now)
        db.add(session)
        try:
            db.flush()
        except IntegrityError:
            # Two batches of a brand-new session raced; the other one created it.
            db.rollback()
            session = db.get(AnalyticsSession, payload.session_id)
            if session is None:
                raise

    stored = 0
    if not session.is_bot:
        db.add_all(_event_row(session, e, t) for e, t in zip(payload.events, times))
        stored = len(payload.events)

    previous_last_seen = as_utc(session.last_seen_at)
    pageviews = sorted((t, e.path) for e, t in zip(payload.events, times) if e.type == "pageview")
    engaged = sum(e.duration_ms or 0 for e in payload.events if e.type == "engagement")

    # SQL-side increments so concurrent batches for one session don't lose counts.
    session.pageviews = S.pageviews + len(pageviews)
    session.clicks = S.clicks + sum(1 for e in payload.events if e.type == "click")
    session.event_count = S.event_count + len(payload.events)
    session.engaged_ms = S.engaged_ms + engaged
    if max(times) > previous_last_seen:
        session.last_seen_at = max(times)
    if pageviews and pageviews[-1][0] >= previous_last_seen:
        session.exit_path = pageviews[-1][1]

    db.commit()
    return stored


# --------------------------------------------------------------------------- reporting

@dataclass(frozen=True)
class Range:
    start: datetime
    end: datetime
    tz: ZoneInfo
    bucket: str  # "hour" | "day"

    @property
    def previous(self) -> "Range":
        span = self.end - self.start
        return Range(self.start - span, self.start, self.tz, self.bucket)


def make_range(days: int, tz_name: str, now: Optional[datetime] = None) -> Range:
    if not 1 <= days <= MAX_RANGE_DAYS:
        raise InvalidQuery(f"days must be between 1 and {MAX_RANGE_DAYS}")
    try:
        tz = ZoneInfo(tz_name)
    except (ZoneInfoNotFoundError, ValueError):
        raise InvalidQuery(f"Unknown timezone: {tz_name}")
    now = now or utcnow()
    return Range(now - timedelta(days=days), now, tz, "hour" if days <= 2 else "day")


def _sessions_in(rng: Range):
    return and_(S.started_at >= rng.start, S.started_at < rng.end, S.is_bot.is_(False))


def _events_in(rng: Range, event_type: str):
    return and_(E.type == event_type, E.occurred_at >= rng.start, E.occurred_at < rng.end)


def summary(db: Session, rng: Range) -> dict[str, Any]:
    sessions, visitors, bounces, avg_engaged_ms = db.execute(
        select(
            func.count(),
            func.count(distinct(S.visitor_id)),
            func.coalesce(func.sum(case((S.pageviews <= 1, 1), else_=0)), 0),
            func.coalesce(func.avg(S.engaged_ms), 0),
        ).where(_sessions_in(rng))
    ).one()

    earlier = aliased(AnalyticsSession)
    seen_before = (
        select(earlier.id)
        .where(earlier.visitor_id == S.visitor_id, earlier.started_at < rng.start, earlier.is_bot.is_(False))
        .exists()
    )
    new_visitors = db.scalar(
        select(func.count(distinct(S.visitor_id))).where(_sessions_in(rng), ~seen_before)
    ) or 0

    counts = dict(
        db.execute(
            select(E.type, func.count())
            .where(E.type.in_(("pageview", "click")), E.occurred_at >= rng.start, E.occurred_at < rng.end)
            .group_by(E.type)
        ).all()
    )
    pageviews = counts.get("pageview", 0)
    return {
        "visitors": visitors,
        "new_visitors": new_visitors,
        "returning_visitors": max(visitors - new_visitors, 0),
        "sessions": sessions,
        "pageviews": pageviews,
        "clicks": counts.get("click", 0),
        "bounce_rate": round(bounces / sessions, 4) if sessions else 0,
        "avg_engaged_seconds": round(float(avg_engaged_ms) / 1000, 1),
        "pages_per_session": round(pageviews / sessions, 2) if sessions else 0,
    }


def _bucket_key(db: Session, column, rng: Range):
    """Expression giving each row's local-time bucket as 'YYYY-MM-DDTHH:00'."""
    if db.get_bind().dialect.name == "postgresql":
        local = func.timezone(rng.tz.key, column)
        return func.to_char(func.date_trunc(rng.bucket, local), 'YYYY-MM-DD"T"HH24:00')
    # SQLite (local development): shift by the zone's current offset; DST changes are ignored.
    offset = int(rng.end.astimezone(rng.tz).utcoffset().total_seconds() // 60)
    fmt = "%Y-%m-%dT%H:00" if rng.bucket == "hour" else "%Y-%m-%dT00:00"
    return func.strftime(fmt, column, f"{offset:+d} minutes")


def _all_buckets(rng: Range) -> list[str]:
    keys: list[str] = []
    if rng.bucket == "hour":
        t = rng.start.replace(minute=0, second=0, microsecond=0)
        while t < rng.end:
            key = t.astimezone(rng.tz).strftime("%Y-%m-%dT%H:00")
            if not keys or keys[-1] != key:
                keys.append(key)
            t += timedelta(hours=1)
    else:
        day: date = rng.start.astimezone(rng.tz).date()
        last: date = rng.end.astimezone(rng.tz).date()
        while day <= last:
            keys.append(f"{day.isoformat()}T00:00")
            day += timedelta(days=1)
    return keys


def timeseries(db: Session, rng: Range) -> list[dict[str, Any]]:
    session_bucket = _bucket_key(db, S.started_at, rng).label("bucket")
    sessions = {
        bucket: (count, visitors)
        for bucket, count, visitors in db.execute(
            select(session_bucket, func.count(), func.count(distinct(S.visitor_id)))
            .where(_sessions_in(rng))
            .group_by(session_bucket)
        ).all()
    }
    event_bucket = _bucket_key(db, E.occurred_at, rng).label("bucket")
    pageviews = dict(
        db.execute(
            select(event_bucket, func.count()).where(_events_in(rng, "pageview")).group_by(event_bucket)
        ).all()
    )
    return [
        {
            "bucket": key,
            "visitors": sessions.get(key, (0, 0))[1],
            "sessions": sessions.get(key, (0, 0))[0],
            "pageviews": pageviews.get(key, 0),
        }
        for key in _all_buckets(rng)
    ]


def _top_by_session(db: Session, rng: Range, *columns, extra_filter=None, limit: int = TOP_N):
    query = (
        select(*columns, func.count(distinct(S.visitor_id)).label("visitors"), func.count().label("sessions"))
        .where(_sessions_in(rng))
        .group_by(*columns)
        .order_by(desc("visitors"), desc("sessions"))
        .limit(limit)
    )
    if extra_filter is not None:
        query = query.where(extra_filter)
    return db.execute(query).all()


def breakdowns(db: Session, rng: Range) -> dict[str, list[dict[str, Any]]]:
    def rows(*columns, extra_filter=None):
        return _top_by_session(db, rng, *columns, extra_filter=extra_filter)

    pages = db.execute(
        select(E.path, func.count().label("views"), func.count(distinct(E.visitor_id)).label("visitors"))
        .where(_events_in(rng, "pageview"))
        .group_by(E.path)
        .order_by(desc("views"))
        .limit(TOP_N)
    ).all()
    clicks = db.execute(
        select(
            E.target_tag, E.target_text, E.target_href,
            func.count().label("clicks"), func.count(distinct(E.visitor_id)).label("visitors"),
            func.count(distinct(E.path)).label("pages"),
        )
        .where(_events_in(rng, "click"))
        .group_by(E.target_tag, E.target_text, E.target_href)
        .order_by(desc("clicks"))
        .limit(15)
    ).all()

    return {
        "pages": [{"path": p, "views": v, "visitors": u} for p, v, u in pages],
        "entry_pages": [{"path": p or "/", "visitors": v, "sessions": s} for p, v, s in rows(S.landing_path)],
        "exit_pages": [{"path": p or "/", "visitors": v, "sessions": s} for p, v, s in rows(S.exit_path)],
        "referrers": [{"source": r or "Direct / none", "visitors": v, "sessions": s} for r, v, s in rows(S.referrer_domain)],
        "campaigns": [
            {"source": src, "medium": med, "campaign": camp, "visitors": v, "sessions": s}
            for src, med, camp, v, s in rows(
                S.utm_source, S.utm_medium, S.utm_campaign,
                extra_filter=or_(S.utm_source.is_not(None), S.utm_campaign.is_not(None)),
            )
        ],
        "countries": [
            {"country_code": cc, "country": c or "Unknown", "visitors": v, "sessions": s}
            for cc, c, v, s in rows(S.country_code, S.country)
        ],
        "cities": [
            {"city": city or "Unknown", "region": region, "country_code": cc, "visitors": v, "sessions": s}
            for city, region, cc, v, s in rows(S.city, S.region, S.country_code)
        ],
        "browsers": [{"name": n or "Unknown", "visitors": v, "sessions": s} for n, v, s in rows(S.browser)],
        "os": [{"name": n or "Unknown", "visitors": v, "sessions": s} for n, v, s in rows(S.os)],
        "devices": [{"name": n or "Unknown", "visitors": v, "sessions": s} for n, v, s in rows(S.device_type)],
        "languages": [{"name": n or "Unknown", "visitors": v, "sessions": s} for n, v, s in rows(S.language)],
        "screens": [{"name": n or "Unknown", "visitors": v, "sessions": s} for n, v, s in rows(S.screen)],
        "clicks": [
            {"tag": tag, "text": text, "href": href, "clicks": c, "visitors": v, "pages": p}
            for tag, text, href, c, v, p in clicks
        ],
    }


def live_count(db: Session, now: Optional[datetime] = None) -> int:
    since = (now or utcnow()) - LIVE_WINDOW
    return db.scalar(
        select(func.count(distinct(S.visitor_id))).where(S.last_seen_at >= since, S.is_bot.is_(False))
    ) or 0


def overview(db: Session, rng: Range) -> dict[str, Any]:
    return {
        "range": {"start": iso(rng.start), "end": iso(rng.end), "timezone": rng.tz.key, "bucket": rng.bucket},
        "summary": summary(db, rng),
        "previous": summary(db, rng.previous),
        "live_visitors": live_count(db, rng.end),
        "timeseries": timeseries(db, rng),
        **breakdowns(db, rng),
    }


# --------------------------------------------------------------------------- visitors & events

def serialize_session(s: AnalyticsSession) -> dict[str, Any]:
    started, last_seen = as_utc(s.started_at), as_utc(s.last_seen_at)
    return {
        "id": s.id,
        "visitor_id": s.visitor_id,
        "started_at": iso(started),
        "last_seen_at": iso(last_seen),
        "duration_seconds": int((last_seen - started).total_seconds()) if started and last_seen else 0,
        "engaged_seconds": round((s.engaged_ms or 0) / 1000, 1),
        "ip": s.ip,
        "location": {
            "country": s.country,
            "country_code": s.country_code,
            "region": s.region,
            "city": s.city,
            "latitude": s.latitude,
            "longitude": s.longitude,
            "timezone": s.geo_timezone,
            "isp": s.isp,
        },
        "device": {
            "type": s.device_type,
            "browser": s.browser,
            "browser_version": s.browser_version,
            "os": s.os,
            "os_version": s.os_version,
            "brand": s.device_brand,
            "model": s.device_model,
            "is_bot": s.is_bot,
            "user_agent": s.user_agent,
            "screen": s.screen,
            "viewport": s.viewport,
            "language": s.language,
            "timezone": s.client_timezone,
        },
        "source": {
            "referrer": s.referrer,
            "referrer_domain": s.referrer_domain,
            "utm_source": s.utm_source,
            "utm_medium": s.utm_medium,
            "utm_campaign": s.utm_campaign,
            "utm_term": s.utm_term,
            "utm_content": s.utm_content,
        },
        "landing_path": s.landing_path,
        "exit_path": s.exit_path,
        "pageviews": s.pageviews,
        "clicks": s.clicks,
        "events": s.event_count,
    }


def serialize_event(e: AnalyticsEvent) -> dict[str, Any]:
    return {
        "id": e.id,
        "session_id": e.session_id,
        "visitor_id": e.visitor_id,
        "type": e.type,
        "occurred_at": iso(e.occurred_at),
        "path": e.path,
        "query": e.query,
        "title": e.title,
        "target": {
            "tag": e.target_tag,
            "text": e.target_text,
            "href": e.target_href,
            "selector": e.target_selector,
        } if e.type == "click" else None,
        "duration_ms": e.duration_ms,
        "data": e.data or {},
    }


def list_sessions(db: Session, *, days: int, search: Optional[str], limit: int, offset: int,
                  live_only: bool = False, include_bots: bool = False,
                  now: Optional[datetime] = None) -> dict[str, Any]:
    now = now or utcnow()
    since = now - (LIVE_WINDOW if live_only else timedelta(days=days))
    filters = [S.last_seen_at >= since]
    if not include_bots:
        filters.append(S.is_bot.is_(False))
    if search:
        pattern = _like(search.strip())
        filters.append(or_(*(
            col.ilike(pattern, escape="\\")
            for col in (S.ip, S.city, S.region, S.country, S.country_code, S.visitor_id, S.id,
                        S.referrer_domain, S.landing_path, S.browser, S.os, S.isp)
        )))
    total = db.scalar(select(func.count()).select_from(S).where(*filters)) or 0
    sessions = db.scalars(
        select(S).where(*filters).order_by(S.last_seen_at.desc()).limit(limit).offset(offset)
    ).all()
    return {"total": total, "items": [serialize_session(s) for s in sessions]}


def session_detail(db: Session, session_id: str) -> Optional[dict[str, Any]]:
    session = db.get(AnalyticsSession, session_id)
    if session is None:
        return None
    events = db.scalars(
        select(E).where(E.session_id == session_id).order_by(E.occurred_at, E.id).limit(2000)
    ).all()
    visits = db.scalars(
        select(S).where(S.visitor_id == session.visitor_id).order_by(S.started_at.desc()).limit(20)
    ).all()
    visit_count = db.scalar(select(func.count()).select_from(S).where(S.visitor_id == session.visitor_id)) or 0
    return {
        "session": serialize_session(session),
        "events": [serialize_event(e) for e in events],
        "visitor": {
            "visit_count": visit_count,
            "first_seen_at": iso(db.scalar(select(func.min(S.started_at)).where(S.visitor_id == session.visitor_id))),
            "recent_visits": [
                {"id": v.id, "started_at": iso(v.started_at), "pageviews": v.pageviews,
                 "landing_path": v.landing_path, "city": v.city, "country_code": v.country_code}
                for v in visits
            ],
        },
    }


def list_events(db: Session, *, days: int, event_type: Optional[str], path: Optional[str],
                search: Optional[str], limit: int, offset: int,
                now: Optional[datetime] = None) -> dict[str, Any]:
    now = now or utcnow()
    filters = [E.occurred_at >= now - timedelta(days=days)]
    if event_type:
        filters.append(E.type == event_type)
    if path:
        filters.append(E.path == path)
    if search:
        pattern = _like(search.strip())
        filters.append(or_(*(
            col.ilike(pattern, escape="\\")
            for col in (E.path, E.title, E.target_text, E.target_href, S.ip, S.city, S.country)
        )))
    base = select(E, S).join(S, S.id == E.session_id).where(*filters)
    total = db.scalar(select(func.count()).select_from(base.subquery())) or 0
    rows = db.execute(base.order_by(E.occurred_at.desc(), E.id.desc()).limit(limit).offset(offset)).all()
    items = []
    for event, session in rows:
        item = serialize_event(event)
        item["visitor"] = {
            "ip": session.ip,
            "city": session.city,
            "region": session.region,
            "country": session.country,
            "country_code": session.country_code,
            "browser": session.browser,
            "os": session.os,
            "device_type": session.device_type,
        }
        items.append(item)
    return {"total": total, "items": items}

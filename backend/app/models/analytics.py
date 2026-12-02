from sqlalchemy import (
    BigInteger,
    Boolean,
    CheckConstraint,
    Column,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    JSON,
    String,
)
from sqlalchemy.dialects.postgresql import JSONB

from app.db.session import Base

EVENT_TYPES = ("pageview", "click", "engagement", "custom")


class AnalyticsSession(Base):
    """One visit to the website: everything we know about the visitor when it started,
    plus running counters updated as events arrive.

    The id is generated in the browser (web/src/lib/analytics/tracker.ts), which starts a
    new session after 30 minutes of inactivity. visitor_id is a random id kept in the
    browser's localStorage, so it identifies a returning browser, not a person.
    """
    __tablename__ = "analytics_sessions"

    id = Column(String(64), primary_key=True)
    visitor_id = Column(String(64), nullable=False, index=True)
    started_at = Column(DateTime(timezone=True), nullable=False, index=True)
    last_seen_at = Column(DateTime(timezone=True), nullable=False, index=True)

    # Network + location (location is looked up from the IP when the session starts)
    ip = Column(String(45), index=True)
    country = Column(String(64))
    country_code = Column(String(2))
    region = Column(String(128))
    city = Column(String(128))
    latitude = Column(Float)
    longitude = Column(Float)
    geo_timezone = Column(String(64))
    isp = Column(String(256))

    # Device (parsed from the User-Agent header)
    user_agent = Column(String(512))
    browser = Column(String(64))
    browser_version = Column(String(32))
    os = Column(String(64))
    os_version = Column(String(32))
    device_type = Column(String(16))  # desktop | mobile | tablet | bot | other
    device_brand = Column(String(64))
    device_model = Column(String(64))
    is_bot = Column(Boolean, nullable=False, default=False)

    # Browser context reported by the tracker
    language = Column(String(32))
    client_timezone = Column(String(64))
    screen = Column(String(16))
    viewport = Column(String(16))

    # Acquisition
    referrer = Column(String(1024))
    referrer_domain = Column(String(255))
    utm_source = Column(String(128))
    utm_medium = Column(String(128))
    utm_campaign = Column(String(128))
    utm_term = Column(String(128))
    utm_content = Column(String(128))

    landing_path = Column(String(512))
    exit_path = Column(String(512))

    pageviews = Column(Integer, nullable=False, default=0)
    clicks = Column(Integer, nullable=False, default=0)
    event_count = Column(Integer, nullable=False, default=0)
    engaged_ms = Column(BigInteger, nullable=False, default=0)

    __table_args__ = (
        CheckConstraint("pageviews >= 0 AND clicks >= 0 AND event_count >= 0 AND engaged_ms >= 0",
                        name="ck_analytics_sessions_counters"),
    )


class AnalyticsEvent(Base):
    """A single thing that happened during a session: a page view, a click, time spent on
    a page (engagement, sent when the visitor leaves it), or a custom event."""
    __tablename__ = "analytics_events"

    id = Column(BigInteger().with_variant(Integer, "sqlite"), primary_key=True, autoincrement=True)
    session_id = Column(String(64), ForeignKey("analytics_sessions.id", ondelete="CASCADE"), nullable=False)
    visitor_id = Column(String(64), nullable=False)
    type = Column(String(16), nullable=False)
    occurred_at = Column(DateTime(timezone=True), nullable=False, index=True)

    path = Column(String(512), nullable=False)
    query = Column(String(1024))
    title = Column(String(256))

    # Clicks: what was clicked
    target_tag = Column(String(32))
    target_text = Column(String(200))
    target_href = Column(String(1024))
    target_selector = Column(String(256))

    # Engagement: active (visible) time on the page
    duration_ms = Column(Integer)

    # Click coordinates, scroll depth, custom event name/props, ...
    data = Column(JSON().with_variant(JSONB(), "postgresql"))

    __table_args__ = (
        CheckConstraint("type IN ('pageview', 'click', 'engagement', 'custom')", name="ck_analytics_events_type"),
        Index("ix_analytics_events_type_occurred_at", "type", "occurred_at"),
        Index("ix_analytics_events_session_occurred_at", "session_id", "occurred_at"),
    )

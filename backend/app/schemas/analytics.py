"""Payload sent by the website's tracker (web/src/lib/analytics/tracker.ts) to POST /analytics/collect.

The endpoint is public, so every field is untrusted: ids must look like ids, lists are
capped, and free-text strings (page titles, clicked text, ...) are cut to the column size
instead of rejecting the whole batch.
"""
from typing import Annotated, Any, Literal, Optional

from pydantic import BaseModel, BeforeValidator, ConfigDict, Field

MAX_EVENTS_PER_BATCH = 50


def _truncate(limit: int):
    def clip(value: Any) -> Optional[str]:
        if value is None:
            return None
        text = str(value).strip()
        return text[:limit] or None

    return BeforeValidator(clip)


def Text(limit: int):
    return Annotated[Optional[str], _truncate(limit)]


Id = Annotated[str, Field(pattern=r"^[A-Za-z0-9_-]{8,64}$")]
EpochMs = Annotated[int, Field(ge=0, le=10**14)]


class _Model(BaseModel):
    # Unknown fields are ignored, so newer trackers keep working against older backends.
    model_config = ConfigDict(extra="ignore")


class ClickTarget(_Model):
    tag: Text(32) = None
    text: Text(200) = None
    href: Text(1024) = None
    selector: Text(256) = None
    id: Text(128) = None
    label: Text(200) = None
    x: Optional[int] = Field(None, ge=0, le=100_000)
    y: Optional[int] = Field(None, ge=0, le=1_000_000)
    viewport_width: Optional[int] = Field(None, ge=0, le=100_000)
    page_height: Optional[int] = Field(None, ge=0, le=1_000_000)
    outbound: Optional[bool] = None


class TrackedEvent(_Model):
    type: Literal["pageview", "click", "engagement", "custom"]
    ts: Optional[EpochMs] = None  # client clock, ms since epoch
    path: Annotated[str, _truncate(512)] = "/"
    query: Text(1024) = None
    title: Text(256) = None
    target: Optional[ClickTarget] = None
    duration_ms: Optional[int] = Field(None, ge=0, le=24 * 3600 * 1000)
    scroll_depth: Optional[int] = Field(None, ge=0, le=100)
    name: Text(64) = None  # custom events
    props: Optional[dict[str, Any]] = None


class TrackerContext(_Model):
    language: Text(32) = None
    timezone: Text(64) = None
    screen: Text(16) = None
    viewport: Text(16) = None
    referrer: Text(1024) = None
    utm_source: Text(128) = None
    utm_medium: Text(128) = None
    utm_campaign: Text(128) = None
    utm_term: Text(128) = None
    utm_content: Text(128) = None


class CollectPayload(_Model):
    visitor_id: Id
    session_id: Id
    sent_at: Optional[EpochMs] = None
    context: TrackerContext = Field(default_factory=TrackerContext)
    events: list[TrackedEvent] = Field(min_length=1, max_length=MAX_EVENTS_PER_BATCH)

"""Look up an approximate location (country / region / city / ISP) for a visitor's IP.

Uses free HTTPS services that need no API key: ipapi.co (about 1,000 lookups/day) and
ipwho.is as a fallback. A lookup only happens when a new session starts, and an IP that
was located in the last 30 days reuses that result (see analytics_service), so the
free quotas go a long way.

Set GEOIP_ENABLED=0 to switch lookups off; sessions are then stored without a location.
"""
import ipaddress
import logging
import os
import time
from typing import Callable, Optional

import httpx

logger = logging.getLogger(__name__)

# Total time a lookup may take across all providers. The visitor never waits for this
# (the tracker sends events in the background), but it does keep the Lambda running.
TIMEOUT_BUDGET_SECONDS = float(os.getenv("GEOIP_TIMEOUT_SECONDS", "2.5"))
HEADERS = {"User-Agent": "sports-search-analytics/1.0", "Accept": "application/json"}

GeoResult = dict[str, object]


def enabled() -> bool:
    return os.getenv("GEOIP_ENABLED", "1") == "1"


def normalize_public_ip(ip: Optional[str]) -> Optional[str]:
    """The IP in canonical form, or None for missing / private / loopback / reserved addresses."""
    if not ip:
        return None
    try:
        addr = ipaddress.ip_address(ip.strip())
    except ValueError:
        return None
    return str(addr) if addr.is_global else None


def _float(value: object) -> Optional[float]:
    try:
        return float(value) if value is not None else None
    except (TypeError, ValueError):
        return None


def _str(value: object, limit: int) -> Optional[str]:
    if value is None:
        return None
    text = str(value).strip()
    return text[:limit] or None


def _parse_ipapi_co(data: dict) -> Optional[GeoResult]:
    if data.get("error"):
        return None
    return {
        "country": _str(data.get("country_name"), 64),
        "country_code": _str(data.get("country_code"), 2),
        "region": _str(data.get("region"), 128),
        "city": _str(data.get("city"), 128),
        "latitude": _float(data.get("latitude")),
        "longitude": _float(data.get("longitude")),
        "geo_timezone": _str(data.get("timezone"), 64),
        "isp": _str(data.get("org"), 256),
    }


def _parse_ipwho_is(data: dict) -> Optional[GeoResult]:
    if not data.get("success"):
        return None
    tz = data.get("timezone") if isinstance(data.get("timezone"), dict) else {}
    conn = data.get("connection") if isinstance(data.get("connection"), dict) else {}
    return {
        "country": _str(data.get("country"), 64),
        "country_code": _str(data.get("country_code"), 2),
        "region": _str(data.get("region"), 128),
        "city": _str(data.get("city"), 128),
        "latitude": _float(data.get("latitude")),
        "longitude": _float(data.get("longitude")),
        "geo_timezone": _str(tz.get("id"), 64),
        "isp": _str(conn.get("isp") or conn.get("org"), 256),
    }


PROVIDERS: tuple[tuple[str, str, Callable[[dict], Optional[GeoResult]]], ...] = (
    ("ipapi.co", "https://ipapi.co/{ip}/json/", _parse_ipapi_co),
    ("ipwho.is", "https://ipwho.is/{ip}", _parse_ipwho_is),
)


def lookup(ip: Optional[str]) -> Optional[GeoResult]:
    """Location for a public IP, or None when it is private, lookups are off, or every
    provider failed. Never raises: a missing location must not lose the visit."""
    public_ip = normalize_public_ip(ip)
    if public_ip is None or not enabled():
        return None

    deadline = time.monotonic() + TIMEOUT_BUDGET_SECONDS
    with httpx.Client(headers=HEADERS) as client:
        for name, url, parse in PROVIDERS:
            remaining = deadline - time.monotonic()
            if remaining < 0.2:
                logger.warning("geoip: time budget used up before trying %s", name)
                break
            try:
                response = client.get(url.format(ip=public_ip), timeout=remaining)
                if response.status_code != 200:
                    logger.warning("geoip: %s returned HTTP %s", name, response.status_code)
                    continue
                result = parse(response.json())
            except (httpx.HTTPError, ValueError) as exc:
                logger.warning("geoip: %s failed: %s", name, exc.__class__.__name__)
                continue
            if result and result.get("country_code"):
                return result
            logger.warning("geoip: %s had no location for this IP", name)
    return None

"""Kalshi prediction-market prices for the games on the odds board.

Kalshi's market data is public (no key, no credits), but its API refuses browser
requests, so the site reads it through GET /odds/{sport}/kalshi. Each game has one
market per side; a "yes" contract pays $1 if that side wins, so its price is the
market's win probability.
"""
import logging
import re
import time
import unicodedata
from datetime import date, datetime, timedelta, timezone

import httpx

logger = logging.getLogger(__name__)

API_URL = "https://api.elections.kalshi.com/trade-api/v2/markets"
MARKET_URL = "https://kalshi.com/markets/{series}"

# Game-winner series, keyed by the league's Odds API sport key.
SERIES = {
    "basketball_ncaab": "KXNCAAMBGAME",
    "basketball_wncaab": "KXNCAAWBGAME",
    "basketball_nba": "KXNBAGAME",
    "americanfootball_nfl": "KXNFLGAME",
    "tennis_atp": "KXATPMATCH",
    "tennis_wta": "KXWTAMATCH",
}

CACHE_SECONDS = 60
MAX_PAGES = 10
_cache: dict[str, tuple[float, list[dict]]] = {}

_MONTHS = {m: i for i, m in enumerate("JAN FEB MAR APR MAY JUN JUL AUG SEP OCT NOV DEC".split(), 1)}
_EVENT_DATE = re.compile(r"-(\d{2})([A-Z]{3})(\d{2})")
# Odds API vs Kalshi spellings ("Miss Valley St" / "Mississippi Valley St.", "UL Monroe" / "Louisiana-Monroe").
_SYNONYMS = {"miss": "mississippi", "ul": "louisiana", "state": "st", "saint": "st"}


def _fetch_series(series: str) -> list[dict]:
    """Open markets in a series, cached for CACHE_SECONDS; the last good copy if Kalshi fails."""
    hit = _cache.get(series)
    if hit and time.time() - hit[0] < CACHE_SECONDS:
        return hit[1]
    try:
        markets = _download_series(series)
    except (httpx.HTTPError, ValueError):
        if hit:
            logger.warning("Kalshi %s fetch failed; serving prices from %.0fs ago", series, time.time() - hit[0])
            return hit[1]
        raise
    _cache[series] = (time.time(), markets)
    return markets


def _download_series(series: str) -> list[dict]:
    markets: list[dict] = []
    cursor = ""
    with httpx.Client(timeout=10) as client:
        for _ in range(MAX_PAGES):
            params = {"series_ticker": series, "status": "open", "limit": 1000}
            if cursor:
                params["cursor"] = cursor
            for attempt in range(3):
                try:
                    resp = client.get(API_URL, params=params)
                    if resp.status_code != 429 and resp.status_code < 500:
                        break
                except httpx.TransportError:
                    if attempt == 2:
                        raise
                time.sleep(1 + attempt)
            resp.raise_for_status()
            data = resp.json()
            markets.extend(data.get("markets") or [])
            cursor = data.get("cursor") or ""
            if not cursor:
                break
    return markets


def _tokens(name: str) -> list[str]:
    folded = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode().lower()
    words = re.sub(r"[^a-z0-9]+", " ", folded.replace("&", " and ")).split()
    return [_SYNONYMS.get(w, w) for w in words]


def _name_score(kalshi: str, full: str) -> int:
    """How well a Kalshi side ("Portland", "Los Angeles L", "J. Sinner") names a team or player."""
    k, f = _tokens(kalshi), _tokens(full)
    if not k or not f:
        return 0
    n = len(k)
    if len(f) >= n and f[: n - 1] == k[:-1] and f[n - 1].startswith(k[-1]):
        return 3  # "Portland" → Portland Trail Blazers, "Los Angeles L" → Los Angeles Lakers
    if k == f[-n:] or (n > 1 and k[-1] == f[-1] and f[0].startswith(k[0])):
        return 2  # surname, or initial + surname
    return 1 if k[0] == f[0] else 0


def _price(value) -> float | None:
    try:
        price = float(value)
    except (TypeError, ValueError):
        return None
    return price if 0 < price < 1 else None


def _side(market: dict) -> dict:
    bid, ask, last = (_price(market.get(k)) for k in ("yes_bid_dollars", "yes_ask_dollars", "last_price_dollars"))
    return {
        "name": market.get("yes_sub_title"),
        "bid": bid,
        "ask": ask,
        "last": last,
        "prob": round((bid + ask) / 2, 4) if bid and ask else last,
    }


def _event_date(event_ticker: str) -> date | None:
    m = _EVENT_DATE.search(event_ticker)
    if not m or m.group(2) not in _MONTHS:
        return None
    return date(2000 + int(m.group(1)), _MONTHS[m.group(2)], int(m.group(3)))


def match_games(games: list[dict], markets: list[dict], series: str) -> dict[str, dict]:
    """Pair each game with its Kalshi event: same US date and both sides' names match."""
    events: dict[str, list[dict]] = {}
    for market in markets:
        events.setdefault(market.get("event_ticker", ""), []).append(market)
    events = {k: v for k, v in events.items() if len(v) == 2 and _event_date(k)}

    result: dict[str, dict] = {}
    used: set[str] = set()
    for game in games:
        try:
            start = datetime.fromisoformat(game["commence_time"].replace("Z", "+00:00")).astimezone(timezone.utc)
        except (KeyError, ValueError):
            continue
        # Kalshi dates games by their US local day: the UTC day or the one before.
        days = {start.date(), start.date() - timedelta(days=1)}
        home, away = game.get("home", {}).get("name", ""), game.get("away", {}).get("name", "")
        scored = []
        for ticker, (a, b) in events.items():
            if ticker in used or _event_date(ticker) not in days:
                continue
            for h, w in ((a, b), (b, a)):
                hs, ws = _name_score(h.get("yes_sub_title", ""), home), _name_score(w.get("yes_sub_title", ""), away)
                if hs and ws:
                    scored.append((hs + ws, ticker, h, w))
        if not scored:
            continue
        scored.sort(key=lambda s: s[0], reverse=True)
        if len(scored) > 1 and scored[1][0] == scored[0][0] and scored[1][1] != scored[0][1]:
            continue  # two events fit equally well: skip rather than guess
        _, ticker, h, w = scored[0]
        used.add(ticker)
        result[game["id"]] = {
            "event": ticker,
            "url": MARKET_URL.format(series=series.lower()),
            "home": _side(h),
            "away": _side(w),
        }
    return result


def prices_for(payload: dict) -> dict:
    """Kalshi prices for every league in an odds payload, keyed by league then game id."""
    leagues: dict[str, dict] = {}
    for key, league in (payload.get("leagues") or {}).items():
        series = SERIES.get(league.get("odds_sport_key", ""))
        games = league.get("games") or []
        if not series or not games:
            continue
        try:
            leagues[key] = match_games(games, _fetch_series(series), series)
        except (httpx.HTTPError, ValueError) as exc:
            logger.warning("Kalshi %s fetch failed: %s", series, exc)
    return {"fetched_at": datetime.now(timezone.utc).isoformat(), "leagues": leagues}

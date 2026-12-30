"""Kalshi prediction-market data for the games on the odds board.

Kalshi's market data is public (no key, no credits), but its API refuses browser
requests, so the site reads it through the backend:

- GET /odds/{sport}/kalshi: per game, the win price of each side, Kalshi's spread and
  total ladders, each team's title-futures price, and for started / finished games the
  price at tip-off and the result.
- GET /odds/{sport}/kalshi/{game_id}: price history (pre-game hourly, in-game by the
  minute) and player props, loaded when a card's Kalshi section is opened.

A "yes" contract pays $1 if it comes true, so its price is the market's probability.
"""
import logging
import random
import re
import time
import unicodedata
from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, timedelta, timezone

import httpx

logger = logging.getLogger(__name__)

API_URL = "https://api.elections.kalshi.com/trade-api/v2"
MARKET_URL = "https://kalshi.com/markets/{series}"

# Kalshi series per league, keyed by the league's Odds API sport key.
LEAGUES = {
    "basketball_ncaab": {
        "game": "KXNCAAMBGAME", "spread": "KXNCAAMBSPREAD", "total": "KXNCAAMBTOTAL",
        "futures": ("KXMARMAD", "National title"),
    },
    "basketball_wncaab": {
        "game": "KXNCAAWBGAME", "spread": "KXNCAAWBSPREAD", "total": "KXNCAAWBTOTAL",
        "futures": ("KXWMARMAD", "National title"),
    },
    "basketball_nba": {
        "game": "KXNBAGAME", "spread": "KXNBASPREAD", "total": "KXNBATOTAL",
        "props": {"Points": "KXNBAPTS", "Rebounds": "KXNBAREB", "Assists": "KXNBAAST", "Threes": "KXNBA3PT"},
        "futures": ("KXNBA", "NBA title"),
    },
    "americanfootball_nfl": {
        "game": "KXNFLGAME", "spread": "KXNFLSPREAD", "total": "KXNFLTOTAL",
        "props": {
            "Anytime TD": "KXNFLANYTD", "Passing yds": "KXNFLPASSYDS", "Rushing yds": "KXNFLRSHYDS",
            "Receiving yds": "KXNFLRECYDS", "Receptions": "KXNFLREC",
        },
        "futures": ("KXSB", "Super Bowl"),
    },
    "tennis_atp": {"game": "KXATPMATCH"},
    "tennis_wta": {"game": "KXWTAMATCH"},
}

PRICE_TTL = 60  # winner, spread and total prices
SLOW_TTL = 300  # props, futures and finished games
SETTLED_DAYS = 5  # how far back finished games are looked up
MAX_PAGES = 10
PREGAME_HOURS = 7 * 24  # price history shown before tip-off

_cache: dict[tuple, tuple[float, object]] = {}

_MONTHS = {m: i for i, m in enumerate("JAN FEB MAR APR MAY JUN JUL AUG SEP OCT NOV DEC".split(), 1)}
_EVENT_DATE = re.compile(r"-(\d{2})([A-Z]{3})(\d{2})")
# Odds API vs Kalshi spellings ("Miss Valley St" / "Mississippi Valley St.", "UL Monroe" / "Louisiana-Monroe").
_SYNONYMS = {"miss": "mississippi", "ul": "louisiana", "state": "st", "saint": "st"}


# --- Kalshi API -------------------------------------------------------------------------------------------------


def _rate_limit_wait(headers: httpx.Headers, attempt: int) -> float:
    """Seconds until Kalshi will take another request, from its x-ratelimit-* headers.

    Callers get a budget (600, refilled over a few seconds) and most requests cost 100 of it. The random part
    keeps parallel requests from all retrying at the same moment.
    """
    try:
        limit, left, cost = (float(headers[f"x-ratelimit-{k}"]) for k in ("limit", "remaining", "cost"))
        refill_per_second = (limit - left) / float(headers["x-ratelimit-reset"])
        return max(0.0, cost - left) / refill_per_second + random.uniform(0.1, 0.6)
    except (KeyError, ValueError, ZeroDivisionError):
        return float(headers.get("retry-after") or 2 * (attempt + 1))


def _get(client: httpx.Client, path: str, params: dict) -> dict:
    for attempt in range(10):
        wait = 1 + attempt
        try:
            resp = client.get(API_URL + path, params=params)
            if resp.status_code != 429 and resp.status_code < 500:
                break
            if resp.status_code == 429:
                wait = _rate_limit_wait(resp.headers, attempt)
            elif attempt >= 3:
                break
        except httpx.TransportError:
            if attempt >= 3:
                raise
        time.sleep(min(wait, 8))
    resp.raise_for_status()
    return resp.json()


def _cached(key: tuple, ttl: float, load):
    """load() cached for ttl seconds; the last good copy if a reload fails."""
    hit = _cache.get(key)
    if hit and time.time() - hit[0] < ttl:
        return hit[1]
    try:
        value = load()
    except (httpx.HTTPError, ValueError):
        if hit:
            logger.warning("Kalshi %s failed; serving data from %.0fs ago", key, time.time() - hit[0])
            return hit[1]
        raise
    _cache[key] = (time.time(), value)
    return value


def _markets(series: str, status: str = "open", ttl: float = PRICE_TTL) -> list[dict]:
    """Markets in a series: open ones, or (status="settled") those settled in the last SETTLED_DAYS."""

    def load() -> list[dict]:
        params: dict = {"series_ticker": series, "status": status, "limit": 1000}
        if status == "settled":
            params["min_close_ts"] = int(time.time()) - SETTLED_DAYS * 86400
        markets: list[dict] = []
        with httpx.Client(timeout=10) as client:
            for _ in range(MAX_PAGES):
                data = _get(client, "/markets", params)
                markets.extend(data.get("markets") or [])
                params["cursor"] = data.get("cursor") or ""
                if not params["cursor"]:
                    break
        return markets

    return _cached(("markets", series, status), ttl, load)


def _candles(series: str, ticker: str, start: int, end: int, period: int) -> list[list]:
    """[[unix time, yes probability]] for one market. Ranges that ended an hour ago never change."""

    def load() -> list[list]:
        with httpx.Client(timeout=10) as client:
            data = _get(
                client,
                f"/series/{series}/markets/{ticker}/candlesticks",
                {"start_ts": start, "end_ts": end, "period_interval": period},
            )
        points = []
        for c in data.get("candlesticks") or []:
            bid = _price((c.get("yes_bid") or {}).get("close_dollars"))
            ask = _price((c.get("yes_ask") or {}).get("close_dollars"))
            prob = (bid + ask) / 2 if bid and ask else _price((c.get("price") or {}).get("close_dollars"))
            if prob is not None:
                points.append([c.get("end_period_ts"), round(prob, 4)])
        return points

    settled = end < time.time() - 3600
    return _cached(("candles", ticker, start, end, period), 10**9 if settled else PRICE_TTL, load)


# --- Matching ---------------------------------------------------------------------------------------------------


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


def _prob(market: dict) -> float | None:
    bid, ask = _price(market.get("yes_bid_dollars")), _price(market.get("yes_ask_dollars"))
    return round((bid + ask) / 2, 4) if bid and ask else _price(market.get("last_price_dollars"))


def _side(market: dict) -> dict:
    return {
        "name": market.get("yes_sub_title"),
        "ticker": market.get("ticker"),
        "bid": _price(market.get("yes_bid_dollars")),
        "ask": _price(market.get("yes_ask_dollars")),
        "last": _price(market.get("last_price_dollars")),
        "prob": _prob(market) if market.get("status") == "active" else None,
    }


def _event_date(event_ticker: str) -> date | None:
    m = _EVENT_DATE.search(event_ticker)
    if not m or m.group(2) not in _MONTHS:
        return None
    return date(2000 + int(m.group(1)), _MONTHS[m.group(2)], int(m.group(3)))


def _start(game: dict) -> datetime | None:
    try:
        return datetime.fromisoformat(game["commence_time"].replace("Z", "+00:00")).astimezone(timezone.utc)
    except (KeyError, ValueError):
        return None


def match_games(games: list[dict], markets: list[dict], series: str) -> dict[str, dict]:
    """Pair each game with its Kalshi event: same US date and both sides' names match."""
    events: dict[str, list[dict]] = {}
    for market in markets:
        events.setdefault(market.get("event_ticker", ""), []).append(market)
    events = {k: v for k, v in events.items() if len(v) == 2 and _event_date(k)}

    result: dict[str, dict] = {}
    used: set[str] = set()
    for game in games:
        start = _start(game)
        if start is None:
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
        winner = "home" if h.get("result") == "yes" else "away" if w.get("result") == "yes" else None
        result[game["id"]] = {
            "event": ticker,
            "code": ticker.split("-", 1)[1],
            "url": MARKET_URL.format(series=series.lower()),
            "status": "final" if winner else "open",
            "winner": winner,
            "home": _side(h),
            "away": _side(w),
            "open_time": min(filter(None, (h.get("open_time"), w.get("open_time"))), default=None),
        }
    return result


# --- Per-game extras --------------------------------------------------------------------------------------------


def _by_event(markets: list[dict]) -> dict[str, list[dict]]:
    out: dict[str, list[dict]] = {}
    for m in markets:
        out.setdefault(m.get("event_ticker", ""), []).append(m)
    return out


def _spread_ladder(markets: list[dict], game: dict) -> list[list]:
    """[[side, line, probability that side wins by more than line]] from "<Team> wins by over N points" markets."""
    ladder = []
    for m in markets:
        team = (m.get("yes_sub_title") or m.get("title") or "").split(" wins by", 1)[0]
        scores = {side: _name_score(team, game[side].get("name", "")) for side in ("home", "away")}
        side = max(scores, key=scores.get)
        prob, line = _prob(m), m.get("floor_strike")
        if scores[side] and scores["home"] != scores["away"] and prob is not None and line is not None:
            ladder.append([side, float(line), prob])
    return sorted(ladder, key=lambda r: (r[0], r[1]))


def _total_ladder(markets: list[dict]) -> list[list]:
    """[[line, probability of more than line points]]."""
    ladder = [[float(m["floor_strike"]), p] for m in markets if m.get("floor_strike") is not None and (p := _prob(m)) is not None]
    return sorted(ladder)


def _futures(markets: list[dict], game: dict, label: str) -> dict | None:
    """Each team's title price, when Kalshi names the team unambiguously."""
    out: dict = {"label": label}
    for side in ("home", "away"):
        full = game[side].get("name", "")
        scored = sorted(((_name_score(m.get("yes_sub_title", ""), full), m) for m in markets), key=lambda s: s[0], reverse=True)
        if scored and scored[0][0] >= 2 and (len(scored) == 1 or scored[1][0] < scored[0][0]):
            out[side] = _prob(scored[0][1])
    return out if out.get("home") is not None or out.get("away") is not None else None


def _pregame(series: str, market: dict, start: datetime) -> float | None:
    """The home side's price in the last hour before tip-off."""
    if not market.get("ticker"):
        return None
    t = int(start.timestamp())
    points = _candles(series, market["ticker"], t - 6 * 3600, t, 60)
    return points[-1][1] if points else None


def _safe(load, default):
    try:
        return load()
    except (httpx.HTTPError, ValueError) as exc:
        logger.warning("Kalshi fetch failed: %s", exc)
        return default


def _league_prices(league: dict, cfg: dict) -> dict[str, dict]:
    games = league.get("games") or []
    series = cfg["game"]
    futures_series, futures_label = cfg.get("futures") or (None, None)
    # Warm the cache in parallel; the reads below then hit it.
    wanted = [(series, "open", PRICE_TTL), (series, "settled", SLOW_TTL)]
    wanted += [(cfg[k], "open", PRICE_TTL) for k in ("spread", "total") if cfg.get(k)]
    wanted += [(s, "open", SLOW_TTL) for s in (cfg.get("props") or {}).values()]
    wanted += [(futures_series, "open", SLOW_TTL)] if futures_series else []
    with ThreadPoolExecutor(max_workers=8) as pool:
        list(pool.map(lambda w: _safe(lambda: _markets(*w), []), wanted))

    markets = _markets(series) + _safe(lambda: _markets(series, "settled", SLOW_TTL), [])
    matched = match_games(games, markets, series)
    if not matched:
        return {}

    spreads = _by_event(_safe(lambda: _markets(cfg["spread"]), [])) if cfg.get("spread") else {}
    totals = _by_event(_safe(lambda: _markets(cfg["total"]), [])) if cfg.get("total") else {}
    props = {name: _by_event(_safe(lambda s=s: _markets(s, ttl=SLOW_TTL), [])) for name, s in (cfg.get("props") or {}).items()}
    futures = _safe(lambda: _markets(futures_series, ttl=SLOW_TTL), []) if futures_series else []

    now = datetime.now(timezone.utc)
    by_id = {g["id"]: g for g in games}
    started = []
    for game_id, k in matched.items():
        game, code = by_id[game_id], k["code"]
        if cfg.get("spread"):
            k["spread"] = _spread_ladder(spreads.get(f"{cfg['spread']}-{code}", []), game)
        if cfg.get("total"):
            k["total"] = _total_ladder(totals.get(f"{cfg['total']}-{code}", []))
        k["props"] = sum(len(props[name].get(f"{s}-{code}", [])) for name, s in (cfg.get("props") or {}).items())
        k["futures"] = _futures(futures, game, futures_label) if futures else None
        start = _start(game)
        if start and start <= now:
            started.append((game_id, start))

    # Price at tip-off for started / finished games (one candlestick call each, cached for good).
    with ThreadPoolExecutor(max_workers=8) as pool:
        pre = list(pool.map(lambda gs: _safe(lambda: _pregame(series, matched[gs[0]]["home"], gs[1]), None), started))
    for (game_id, _), home in zip(started, pre):
        matched[game_id]["pregame"] = {"home": home, "away": round(1 - home, 4)} if home is not None else None
    return matched


def prices_for(payload: dict) -> dict:
    """Kalshi data for every league in an odds payload, keyed by league then game id."""
    leagues: dict[str, dict] = {}
    for key, league in (payload.get("leagues") or {}).items():
        cfg = LEAGUES.get(league.get("odds_sport_key", ""))
        if not cfg or not league.get("games"):
            continue
        try:
            leagues[key] = _league_prices(league, cfg)
        except (httpx.HTTPError, ValueError) as exc:
            logger.warning("Kalshi %s fetch failed: %s", cfg["game"], exc)
    return {"fetched_at": datetime.now(timezone.utc).isoformat(), "leagues": leagues}


def _parse_prop(market: dict) -> tuple[str, str] | None:
    """("Rudy Gobert", "20+") from "Rudy Gobert: 20+ points"."""
    title = market.get("yes_sub_title") or market.get("title") or ""
    if ":" not in title:
        return (title.strip(), "Yes") if title else None
    player, rest = title.split(":", 1)
    return player.strip(), rest.strip().split(" ")[0] or "Yes"


def game_detail(payload: dict, game_id: str) -> dict | None:
    """Price history and player props for one game, or None when Kalshi doesn't list it."""
    for league in (payload.get("leagues") or {}).values():
        cfg = LEAGUES.get(league.get("odds_sport_key", ""))
        game = next((g for g in league.get("games") or [] if g.get("id") == game_id), None)
        if not cfg or not game:
            continue
        k = _league_prices(league, cfg).get(game_id)
        start = _start(game)
        if not k or not start or not k["home"].get("ticker"):
            return None
        series, ticker = cfg["game"], k["home"]["ticker"]
        # Minute-rounded so repeat opens within a minute share the cached history.
        now, tip = int(time.time()) // 60 * 60, int(start.timestamp())
        opened = int(datetime.fromisoformat(k["open_time"].replace("Z", "+00:00")).timestamp()) if k.get("open_time") else tip - PREGAME_HOURS * 3600
        pre_from = max(opened, tip - PREGAME_HOURS * 3600)
        history = _safe(lambda: _candles(series, ticker, pre_from, min(now, tip), 60), []) if pre_from < min(now, tip) else []
        # In-game, by the minute.
        live_to = min(now, tip + 5 * 3600)
        live = _safe(lambda: _candles(series, ticker, tip, live_to, 1), []) if now > tip else []

        props = []
        for name, s in (cfg.get("props") or {}).items():
            players: dict[str, list] = {}
            for m in _safe(lambda s=s: _markets(s, ttl=SLOW_TTL), []):
                if m.get("event_ticker") != f"{s}-{k['code']}" or (parsed := _parse_prop(m)) is None:
                    continue
                prob = _prob(m)
                if prob is not None:
                    players.setdefault(parsed[0], []).append([parsed[1], m.get("floor_strike"), prob])
            if players:
                props.append({
                    "category": name,
                    "players": [
                        {"name": p, "lines": sorted(lines, key=lambda l: l[1] if l[1] is not None else 0)}
                        for p, lines in sorted(players.items())
                    ],
                })
        return {"tipoff": tip, "history": history, "live": live, "props": props}
    return None


# --- Tennis board (every Kalshi tennis match, not just the odds board) -------------------------------------------

TENNIS_TOURS = [
    ("atp", "ATP", ["KXATPMATCH"]),
    ("wta", "WTA", ["KXWTAMATCH"]),
    ("atp-challenger", "ATP Challenger", ["KXATPCHALLENGERMATCH", "KXCHALLENGERMATCH"]),
    ("wta-challenger", "WTA Challenger", ["KXWTACHALLENGERMATCH"]),
    ("itf-men", "ITF Men", ["KXITFMATCH"]),
    ("itf-women", "ITF Women", ["KXITFWMATCH"]),
    ("doubles", "Doubles", ["KXATPDOUBLES", "KXWTADOUBLES", "KXATPCHALLENGERDOUBLES", "KXITFDOUBLES", "KXITFWDOUBLES"]),
]
TENNIS_FUTURES = [("atp", "KXATP"), ("wta", "KXWTA"), ("atp", "KXATP1RANK"), ("wta", "KXWTA1RANK")]
TENNIS_FINISHED_DAYS = 3
TENNIS_MILESTONES = ("tennis_tournament_singles", "tennis_tournament_doubles")
LIVE_TTL = 15  # scores of open matches
LIVE_BATCH = 100  # matches per live-data request


def _events(client: httpx.Client, series: str, status: str, ttl: float) -> list[dict]:
    """Events with their markets: open ones, or those settled in the last TENNIS_FINISHED_DAYS."""

    def load() -> list[dict]:
        params: dict = {"series_ticker": series, "status": status, "with_nested_markets": "true", "limit": 200}
        if status == "settled":
            params["min_close_ts"] = int(time.time()) - TENNIS_FINISHED_DAYS * 86400
        events: list[dict] = []
        for _ in range(MAX_PAGES):
            data = _get(client, "/events", params)
            events.extend(data.get("events") or [])
            params["cursor"] = data.get("cursor") or ""
            if not params["cursor"]:
                break
        return events

    return _cached(("events", series, status), ttl, load)


def _tennis_milestones(client: httpx.Client) -> dict[str, dict]:
    """Kalshi's "milestone" for each match by event ticker: its id (for the live data), start time and status."""

    def load() -> dict[str, dict]:
        since = datetime.now(timezone.utc) - timedelta(days=TENNIS_FINISHED_DAYS + 1)
        found: dict[str, dict] = {}
        for kind in TENNIS_MILESTONES:
            params = {"type": kind, "limit": 500, "minimum_start_date": since.strftime("%Y-%m-%dT%H:%M:%SZ")}
            for _ in range(MAX_PAGES):
                data = _get(client, "/milestones", params)
                for m in data.get("milestones") or []:
                    for ticker in m.get("primary_event_tickers") or []:
                        found[ticker] = {
                            "id": m["id"], "start": m.get("start_date"), "status": (m.get("details") or {}).get("status"),
                        }
                params["cursor"] = data.get("cursor") or ""
                if not params["cursor"]:
                    break
        return found

    return _cached(("tennis-milestones",), SLOW_TTL, load)


def _tennis_live(client: httpx.Client, ids: list[str], part: str) -> dict[str, dict]:
    """Live data (status, set and game scores, server, winner) by milestone id."""
    found: dict[str, dict] = {}
    for i in range(0, len(ids), LIVE_BATCH):
        batch = ids[i : i + LIVE_BATCH]

        def load(batch=batch) -> dict[str, dict]:
            data = _get(client, "/live_data/batch", {"milestone_ids": batch})
            return {d["milestone_id"]: d.get("details") or {} for d in data.get("live_datas") or []}

        ttl = LIVE_TTL if part == "open" else SLOW_TTL
        found.update(_safe(lambda: _cached(("tennis-live", part, i), ttl, load), {}))
    return found


def _tennis_score(live: dict, competitors: list[str | None]) -> dict | None:
    """Score with the sides in the order of competitors; None before the first game or without scoring."""
    sides = {live.get("competitor1_id"): "competitor1", live.get("competitor2_id"): "competitor2"}
    if not all(c and c in sides for c in competitors):
        return None
    a, b = (sides[c] for c in competitors)
    rounds = list(zip(live.get(f"{a}_round_scores") or [], live.get(f"{b}_round_scores") or []))
    if not rounds:
        return None
    game = None
    if live.get("status") == "started":
        advantage = live.get("advantage")
        if advantage in competitors:
            game = ["AD" if c == advantage else "40" for c in competitors]
        else:
            game = [str(live.get(f"{s}_current_round_score") or 0) for s in (a, b)]
    server = live.get("server")
    return {
        "sets": [[x.get("score"), y.get("score")] for x, y in rounds],
        "tiebreaks": [
            [x["tiebreak_score"], y["tiebreak_score"]] if "tiebreak_score" in x and "tiebreak_score" in y else None
            for x, y in rounds
        ],
        "game": game,
        "server": competitors.index(server) if game and server in competitors else None,
        "note": live.get("match_status") or None,  # e.g. "retired"
    }


def _rank_index(payload: dict | None) -> dict[str, dict]:
    """Folded player name → rank, points, country, flag from the stored ESPN rankings."""
    index: dict[str, dict] = {}
    for league in ((payload or {}).get("leagues") or {}).values():
        for t in league.get("teams") or []:
            if t.get("rank"):
                index[" ".join(_tokens(t.get("name", "")))] = {
                    "rank": t["rank"], "points": t.get("points"), "country": t.get("conference"), "flag": t.get("logo"),
                }
    return index


def _tennis_match(
    event: dict, series: str, ranks: dict[str, dict], now: float, milestone: dict | None = None, live: dict | None = None
) -> dict | None:
    markets = event.get("markets") or []
    if len(markets) != 2:
        return None
    milestone, live = milestone or {}, live or {}
    # The market's own times are when the match should be over, up to three hours after it starts.
    start = milestone.get("start") or markets[0].get("occurrence_datetime") or markets[0].get("expected_expiration_time")
    try:
        start_ts = datetime.fromisoformat(start.replace("Z", "+00:00")).timestamp()
    except (AttributeError, ValueError):
        return None
    winner = next((i for i, m in enumerate(markets) if m.get("result") == "yes"), None)
    competitors = [(m.get("custom_strike") or {}).get("tennis_competitor") for m in markets]
    if winner is None and live.get("status") == "closed" and live.get("winner") in competitors:
        winner = competitors.index(live["winner"])  # over, but Kalshi hasn't settled the market yet
    if winner is None and (live.get("status") == "closed" or any(m.get("status") != "active" for m in markets)):
        return None  # closed but not settled yet, or voided
    if live:
        in_play = live.get("status") == "started"
    elif milestone:
        in_play = milestone.get("status") in ("P", "live")
    else:
        in_play = start_ts <= now
    players = []
    for m in markets:
        name = m.get("yes_sub_title") or ""
        player = {"name": name, "prob": _prob(m) if winner is None else None, "ask": _price(m.get("yes_ask_dollars"))}
        player.update(ranks.get(" ".join(_tokens(name)), {}))
        players.append(player)
    return {
        "event": event.get("event_ticker"),
        "url": MARKET_URL.format(series=series.lower()),
        "tournament": (event.get("product_metadata") or {}).get("competition") or "",
        "start": start,
        "state": "final" if winner is not None else "live" if in_play else "upcoming",
        "winner": winner,
        "score": _tennis_score(live, competitors),
        "players": players,
    }


def _futures_prob(market: dict) -> float | None:
    """Bid/ask mid; the last trade only when the spread is wide and the trade sits inside it (old trades mislead)."""
    bid, ask = _price(market.get("yes_bid_dollars")) or 0.0, _price(market.get("yes_ask_dollars"))
    last = _price(market.get("last_price_dollars"))
    if ask is None:
        return last if last is not None and last >= bid else (bid or None)
    if ask - bid > 0.1 and last is not None and bid <= last <= ask:
        return last
    return round((bid + ask) / 2, 4)


def tennis_board(rankings_payload: dict | None, part: str = "all") -> dict:
    """Every open or recently finished Kalshi tennis match, by tour, plus tournament-winner and #1-ranking markets.

    part="open" leaves out finished matches, part="finished" has only those. Asking Kalshi for everything at once
    trips its rate limit, and the retries make a cold load take 10+ seconds, so the site loads the parts in turn.
    """
    statuses = {"open": ("open",), "finished": ("settled",)}.get(part, ("open", "settled"))
    futures_list = [] if part == "finished" else TENNIS_FUTURES
    ranks = _rank_index(rankings_payload)
    jobs = [(s, st, PRICE_TTL if st == "open" else SLOW_TTL) for _, _, ss in TENNIS_TOURS for s in ss for st in statuses]
    jobs += [(s, "open", SLOW_TTL) for _, s in futures_list]
    # Kalshi rate-limits bursts. One shared client, so connections are reused.
    with httpx.Client(timeout=10) as client, ThreadPoolExecutor(max_workers=4) as pool:
        milestones_job = pool.submit(lambda: _safe(lambda: _tennis_milestones(client), {}))
        fetched = dict(zip(jobs, pool.map(lambda j: _safe(lambda: _events(client, *j), []), jobs)))
        milestones = milestones_job.result()
        tickers = {e.get("event_ticker") for events in fetched.values() for e in events}
        live = _tennis_live(client, sorted(m["id"] for t, m in milestones.items() if t in tickers), part)

    now = time.time()

    def match_of(event: dict, series: str) -> dict | None:
        milestone = milestones.get(event.get("event_ticker"), {})
        return _tennis_match(event, series, ranks, now, milestone, live.get(milestone.get("id")))

    tours = []
    for key, label, series_list in TENNIS_TOURS:
        matches = [
            m
            for s in series_list
            for st in statuses
            for e in fetched[(s, st, PRICE_TTL if st == "open" else SLOW_TTL)]
            if (m := match_of(e, s))
        ]
        tours.append({"key": key, "label": label, "matches": sorted(matches, key=lambda m: m["start"])})

    futures = []
    for tour, s in futures_list:
        for e in fetched[(s, "open", SLOW_TTL)]:
            players = sorted(
                ({"name": m.get("yes_sub_title"), "prob": p} for m in e.get("markets") or [] if (p := _futures_prob(m)) is not None),
                key=lambda p: p["prob"],
                reverse=True,
            )
            if players:
                close = (e.get("markets") or [{}])[0].get("expected_expiration_time")
                futures.append({
                    "event": e.get("event_ticker"), "tour": tour, "title": e.get("title"), "subtitle": e.get("sub_title"),
                    "close": close, "url": MARKET_URL.format(series=s.lower()), "players": players,
                })
    futures.sort(key=lambda f: f.get("close") or "")
    return {"fetched_at": datetime.now(timezone.utc).isoformat(), "tours": tours, "futures": futures}

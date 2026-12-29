"""Tennis players listed on Kalshi that our ATP / WTA data doesn't have (mostly unranked ITF players).

Writes web/src/data/json/kalshi_tennis_players.json:
  players: name, country and gender of each missing player, so search, player details and Compare find them,
           plus birth date (ESPN, Wikidata), height, playing hand and photo (Wikidata) where those have them
  form:    [wins, losses, last five as "WLWWL", newest first] in ITF singles matches settled on Kalshi in the
           last FORM_DAYS, by player id (players.json ids as well as the "k-..." ids of the players above)
  no_bio:  ids already looked up on ESPN without a result, so they aren't looked up again
and web/src/data/json/kalshi_tennis_results.json: each player's latest matches, for the player page.

All sources are public: no keys needed. Run again to pick up new players and results (about 40 seconds, plus up to
BIO_SECONDS while there are players ESPN hasn't been asked about; anything left over is done by the next run):
  python3 scripts/fetch_kalshi_tennis_players.py
"""
import json
import re
import time
import unicodedata
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path

import requests

API_URL = "https://api.elections.kalshi.com/trade-api/v2"
DATA_DIR = Path(__file__).resolve().parent.parent / "web" / "src" / "data" / "json"
OUT_FILE = DATA_DIR / "kalshi_tennis_players.json"
RESULTS_FILE = DATA_DIR / "kalshi_tennis_results.json"
RESULTS_SHOWN = 10
BIO_SECONDS = 60
BIO_FIELDS = ("birth_date", "height", "playing_style", "image_url")
ESPN_SEARCH_URL = "https://site.web.api.espn.com/apis/search/v2"
ESPN_ATHLETE_URL = "https://sports.core.api.espn.com/v2/sports/tennis/leagues/{league}/athletes/{id}"
WIKIDATA_URL = "https://query.wikidata.org/sparql"
WIKIDATA_QUERY = """
SELECT ?p ?name ?gender ?dob ?height ?img ?hand ?country WHERE {
  ?p wdt:P106 wd:Q10833314; wdt:P569 ?dob; wdt:P21 ?gender; rdfs:label ?name.
  FILTER(YEAR(?dob) >= 1980 && LANG(?name) = "en")
  OPTIONAL { ?p wdt:P2048 ?height }
  OPTIONAL { ?p wdt:P18 ?img }
  OPTIONAL { ?p wdt:P741/rdfs:label ?hand. FILTER(LANG(?hand) = "en") }
  OPTIONAL { ?p wdt:P27/wdt:P984 ?country }
}"""
FORM_DAYS = 90
FORM_SERIES = ["KXITFMATCH", "KXITFWMATCH"]
OPEN_SERIES = [*FORM_SERIES, "KXITFDOUBLES", "KXITFWDOUBLES"]
GENDERS = {"men": "M", "male": "M", "women": "F", "female": "F"}
# Kalshi's flag codes are ISO; players.json uses the tours' (IOC) codes.
ISO_TO_IOC = {
    "DEU": "GER", "NLD": "NED", "CHE": "SUI", "HRV": "CRO", "GRC": "GRE", "BGR": "BUL", "DNK": "DEN", "PRT": "POR",
    "SVN": "SLO", "LVA": "LAT", "ZAF": "RSA", "CHL": "CHI", "PRY": "PAR", "URY": "URU", "TWN": "TPE", "IDN": "INA",
    "MYS": "MAS", "PHL": "PHI", "IRN": "IRI", "DZA": "ALG", "LBN": "LBN", "SAU": "KSA", "ARE": "UAE", "KWT": "KUW",
    "ZWE": "ZIM", "NGA": "NGR", "GTM": "GUA", "SLV": "ESA", "HND": "HON", "CRI": "CRC", "PRI": "PUR", "MCO": "MON",
    "LKA": "SRI", "VNM": "VIE", "MNG": "MGL", "BHS": "BAH", "BRB": "BAR", "HTI": "HAI", "LBY": "LBA", "MDG": "MAD",
    "TZA": "TAN", "ZMB": "ZAM", "BWA": "BOT", "TGO": "TOG", "OMN": "OMA", "KHM": "CAM", "XKX": "KOS",
}


def fetch_all(path: str, key: str, params: dict) -> list[dict]:
    rows: list[dict] = []
    params = dict(params)
    session = requests.Session()
    while True:
        for attempt in range(8):
            try:
                resp = session.get(API_URL + path, params=params, timeout=30)
                if resp.status_code != 429 and resp.status_code < 500:
                    break
            except requests.ConnectionError:  # dropped connection: try again
                if attempt == 7:
                    raise
            time.sleep(2 * (attempt + 1))
        resp.raise_for_status()
        data = resp.json()
        rows.extend(data.get(key) or [])
        params["cursor"] = data.get("cursor") or ""
        if not params["cursor"]:
            return rows


def tokens(name: str) -> tuple[str, ...]:
    """Same folding as nameTokens() in web/src/lib/kalshiPlayers.ts."""
    folded = "".join(c for c in unicodedata.normalize("NFKD", name) if not unicodedata.combining(c)).lower()
    return tuple(t for t in re.split(r"[^a-z0-9]+", folded) if t)


def build_lookup(players: list[dict]):
    """Same matching rules as buildPlayerLookup() in web/src/lib/kalshiPlayers.ts."""
    exact, any_order, ends = {}, {}, defaultdict(list)
    for p in sorted(players, key=lambda p: p.get("ranking") or 9999):
        t = tokens(p["name"])
        if not t:
            continue
        exact.setdefault((p["gender"], t), p)
        any_order.setdefault((p["gender"], tuple(sorted(t))), p)
        if len(t) > 1:
            ends[(p["gender"], t[0], t[-1])].append((p, t))

    def lookup(name: str, gender: str) -> dict | None:
        t = tokens(name)
        if not t:
            return None
        found = exact.get((gender, t)) or any_order.get((gender, tuple(sorted(t))))
        if found:
            return found
        fits = [p for p, pt in ends.get((gender, t[0], t[-1]), []) if set(pt) <= set(t)]
        return fits[0] if len(fits) == 1 else None

    return lookup


def country_of(details: dict) -> str:
    match = re.search(r"FLAG_([A-Z]{3})\.", details.get("image_url") or "")
    code = match.group(1) if match else ""
    return "" if code == "NEU" else ISO_TO_IOC.get(code, code)


def plausible_birth_date(value: str | None) -> str | None:
    date = (value or "")[:10]
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", date):
        return None
    return date if 11 <= datetime.now().year - int(date[:4]) <= 55 else None


def format_height(cm: float) -> str | None:
    if cm < 3:  # some are in metres
        cm *= 100
    if not 140 <= cm <= 220:
        return None
    inches = round(cm / 2.54)
    return f"{inches // 12}'{inches % 12}\" ({round(cm)}cm)"


def fetch_wikidata() -> dict[tuple, list[dict]]:
    """(gender, name tokens) -> the tennis players on Wikidata with that name."""
    resp = requests.get(
        WIKIDATA_URL, params={"query": WIKIDATA_QUERY, "format": "json"},
        headers={"User-Agent": "sports-search-data-script/1.0"}, timeout=60,
    )
    resp.raise_for_status()
    people: dict[str, dict] = {}
    for row in resp.json()["results"]["bindings"]:
        v = {k: x["value"] for k, x in row.items()}
        gender = {"Q6581072": "F", "Q6581097": "M"}.get(v["gender"].rsplit("/", 1)[-1])
        if not gender:
            continue
        person = people.setdefault(v["p"], {"key": (gender, tokens(v["name"])), "countries": set(), "bio": {}})
        if v.get("country"):
            person["countries"].add(v["country"])
        bio = person["bio"]
        if date := plausible_birth_date(v["dob"]):
            bio.setdefault("birth_date", date)
        if v.get("height") and (height := format_height(float(v["height"]))):
            bio.setdefault("height", height)
        if v.get("img"):
            bio.setdefault("image_url", v["img"].replace("http://", "https://") + "?width=330")
        side = re.match(r"(left|right)-hand", v.get("hand", ""))
        if side:
            bio.setdefault("playing_style", f"{side.group(1).title()}-Handed")
    index: dict[tuple, list[dict]] = defaultdict(list)
    for person in people.values():
        index[person["key"]].append(person)
    return index


def fetch_espn_bio(player: dict) -> dict:
    """Birth date (and height / hand when listed) from ESPN; {} unless exactly one player there has this name."""
    resp = requests.get(ESPN_SEARCH_URL, params={"query": player["name"], "limit": 5, "type": "player"}, timeout=15)
    resp.raise_for_status()
    league = "wta" if player["gender"] == "F" else "atp"
    found = {
        c["uid"].rsplit("a:", 1)[-1]
        for group in resp.json().get("results") or []
        for c in group.get("contents") or []
        if c.get("sport") == "tennis" and c.get("defaultLeagueSlug") == league
        and tokens(c.get("displayName") or "") == tokens(player["name"])
    }
    if len(found) != 1:
        return {}
    resp = requests.get(ESPN_ATHLETE_URL.format(league=league, id=found.pop()), timeout=15)
    resp.raise_for_status()
    data = resp.json()
    bio = {}
    if date := plausible_birth_date(data.get("dateOfBirth")):
        bio["birth_date"] = date
    if data.get("height") and (height := format_height(data["height"] * 2.54)):
        bio["height"] = height
    hand = (data.get("hand") or {}).get("type")
    if hand in ("LEFT", "RIGHT"):
        bio["playing_style"] = f"{hand.title()}-Handed"
    return bio


def add_bios(players: list[dict], active_ids: set[str], previous: dict) -> list[str]:
    """Fill in BIO_FIELDS; returns the ids ESPN was asked about without a result."""
    old = {p["id"]: p for p in previous.get("players") or []}
    no_bio = set(previous.get("no_bio") or [])
    for p in players:
        p.update({f: old[p["id"]][f] for f in BIO_FIELDS if p["id"] in old and f in old[p["id"]]})

    deadline = time.time() + BIO_SECONDS

    def ask_espn(p: dict) -> tuple[dict, dict | None]:
        if time.time() > deadline:
            return p, None
        try:
            return p, fetch_espn_bio(p)
        except (requests.RequestException, ValueError):
            return p, None  # ask again next run

    # Only players with recent or open matches: the rest are rarely looked at.
    todo = [p for p in players if p["id"] in active_ids and p["id"] not in no_bio and "birth_date" not in p]
    left = 0
    with ThreadPoolExecutor(8) as pool:
        for p, bio in pool.map(ask_espn, todo):
            if bio is None:
                left += 1
            elif bio:
                p.update(bio)
            else:
                no_bio.add(p["id"])

    try:
        wikidata = fetch_wikidata()
    except (requests.RequestException, ValueError) as err:
        print(f"Wikidata unavailable, keeping earlier details: {err}")
        wikidata = {}
    for p in players:
        # Same name, gender and country, and only one such person.
        fits = [w for w in wikidata.get((p["gender"], tokens(p["name"])), []) if p["country"] in w["countries"]]
        if len(fits) == 1:
            for field, value in fits[0]["bio"].items():
                p.setdefault(field, value)
    print(f"details: {sum('birth_date' in p for p in players)} with birth date; {left} left to look up on the next run")
    return sorted(no_bio & {p["id"] for p in players})


def main() -> None:
    previous = json.loads(OUT_FILE.read_text(encoding="utf-8")) if OUT_FILE.exists() else {}
    known = json.loads((DATA_DIR / "players.json").read_text(encoding="utf-8"))
    lookup = build_lookup(known)
    since = int(time.time()) - FORM_DAYS * 86400
    settled = {"status": "settled", "min_close_ts": since, "limit": 200, "with_nested_markets": "true"}
    with ThreadPoolExecutor(4) as pool:
        open_jobs = pool.submit(lambda: [
            e for s in OPEN_SERIES
            for e in fetch_all("/events", "events", {"series_ticker": s, "status": "open", "limit": 200, "with_nested_markets": "true"})
        ])
        targets = pool.submit(
            fetch_all, "/structured_targets", "structured_targets", {"type": "tennis_competitor", "page_size": 2000}
        )
        event_jobs = [pool.submit(fetch_all, "/events", "events", {**settled, "series_ticker": s}) for s in FORM_SERIES]
        competitors = targets.result()
        events = [e for job in event_jobs for e in job.result()]
        open_events = open_jobs.result()

    player_ids: dict[str, str] = {}  # Kalshi competitor id -> our player id
    added: dict[tuple, dict] = {}
    for c in sorted(competitors, key=lambda c: c["id"]):
        d = c.get("details") or {}
        name = " ".join((c.get("name") or "").split())
        gender = GENDERS.get(d.get("gender") or "")
        # Full names only: a lone surname can't be told apart from other players.
        if d.get("is_doubles_team") or "/" in name or not gender or len(tokens(name)) < 2:
            continue
        match = lookup(name, gender)
        if match:
            player_ids[c["id"]] = str(match["id"])
            continue
        country = country_of(d)
        entry = added.setdefault(
            (gender, tokens(name)), {"id": f"k-{c['id']}", "name": name, "country": country, "gender": gender, "source": "Kalshi"}
        )
        entry["country"] = entry["country"] or country
        player_ids[c["id"]] = entry["id"]

    names = {str(p["id"]): p["name"] for p in known} | {p["id"]: p["name"] for p in added.values()}
    competitor = lambda m: (m.get("custom_strike") or {}).get("tennis_competitor")  # noqa: E731
    history: dict[str, list[tuple]] = defaultdict(list)
    for event in events:
        markets = event.get("markets") or []
        # Cancelled matches and walkovers settle at 50c, without a "yes" side.
        if len(markets) != 2 or sorted(m.get("result") or "" for m in markets) != ["no", "yes"]:
            continue
        where = re.search(r" in the (?:\d{4} )?(.+?),? (?:then|after)", markets[0].get("rules_primary") or "")
        for m, other in (markets, markets[::-1]):
            player_id, opponent_id = player_ids.get(competitor(m)), player_ids.get(competitor(other), "")
            if player_id:
                history[player_id].append((
                    m.get("occurrence_datetime") or m.get("close_time") or "", "W" if m["result"] == "yes" else "L",
                    names.get(opponent_id) or other.get("yes_sub_title") or "", opponent_id, where.group(1) if where else "",
                ))
    form, results = {}, {}
    for player_id, matches in sorted(history.items()):
        matches.sort(key=lambda m: m[0], reverse=True)
        outcomes = "".join(m[1] for m in matches)
        form[player_id] = [outcomes.count("W"), outcomes.count("L"), outcomes[:5]]
        results[player_id] = [[m[0][:10], *m[1:]] for m in matches[:RESULTS_SHOWN]]

    # Players in open matches, including both halves of doubles teams.
    team_members = {c["id"]: (c.get("details") or {}).get("player_ids") or [] for c in competitors}
    active_ids = set(form)
    for m in (m for e in open_events for m in e.get("markets") or []):
        for cid in (competitor(m), *team_members.get(competitor(m), [])):
            if cid in player_ids:
                active_ids.add(player_ids[cid])

    players = sorted(added.values(), key=lambda p: (p["name"].lower(), p["id"]))
    if not players or not form:
        raise SystemExit("Kalshi returned no players or results; keeping the existing file.")
    no_bio = add_bios(players, active_ids, previous)
    out = {
        "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "form_days": FORM_DAYS,
        "players": players,
        "form": form,
        "no_bio": no_bio,
    }
    OUT_FILE.write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    RESULTS_FILE.write_text(json.dumps(results, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"{len(players)} players not in players.json, form for {len(form)} players from {len(events)} matches -> {OUT_FILE.name}")


if __name__ == "__main__":
    main()

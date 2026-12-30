#!/usr/bin/env python3
"""
Full official rankings scraper & synchronizer for Tennis (ATP, WTA) and Table Tennis (WTT).
Scrapes all available ranks without limits, updates SQLite & Neon PostgreSQL,
and updates frontend/web caches.
"""
import os
import sys
import json
import re
import time
import urllib.parse
from datetime import datetime, date
from collections import defaultdict
import requests
from bs4 import BeautifulSoup
from playwright.sync_api import sync_playwright
import sqlite3
import psycopg2
from psycopg2.extras import execute_batch
from dotenv import load_dotenv

if sys.platform == "win32":
    try:
        sys.stdout.reconfigure(encoding="utf-8")
        sys.stderr.reconfigure(encoding="utf-8")
    except Exception:
        pass

# Paths
BASE_DIR = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
SQLITE_PATH = os.path.join(BASE_DIR, "tennis.db")
load_dotenv(os.path.join(BASE_DIR, "scraper", ".env"))
REMOTE_DB_URL = os.getenv("REMOTE_DATABASE_URL") or os.getenv("DATABASE_URL") or "postgresql://neondb_owner:npg_XtYn0dK3OPRV@ep-damp-resonance-anwqigab.c-6.us-east-1.aws.neon.tech/neondb?sslmode=require"
FRONTEND_DATA_DIR = os.path.join(BASE_DIR, "frontend", "assets", "data")
WEB_SRC_DATA_DIR = os.path.join(BASE_DIR, "web", "src", "data", "json")
WEB_PUB_DATA_DIR = os.path.join(BASE_DIR, "web", "public", "data", "json")
WEB_OUT_DATA_DIR = os.path.join(BASE_DIR, "web", "out", "data", "json")

TARGET_YEAR = 2026
TARGET_MONTH = 12
TARGET_DAY = 28
TARGET_DATE_STR = f"{TARGET_YEAR}-{TARGET_MONTH:02d}-{TARGET_DAY:02d}"
CACHE_FILE = os.path.join(BASE_DIR, "scratch", f"scraped_{TARGET_YEAR}{TARGET_MONTH:02d}{TARGET_DAY:02d}_data.json")

# WTT API
WTT_PLAYER_API_URL = "https://wtt-website-api-prod-3-frontdoor-bddnb2haduafdze9.a01.azurefd.net/api/cms/GetPlayersDataByID/"


# ==============================================================================
# 1. SCRAPING FUNCTIONS
# ==============================================================================

def scrape_all_atp():
    """Scrape all singles rankings from official ATP site (no limits)."""
    print(f"\n[1/4] 🎾 Scraping all official ATP Men's Singles rankings...")
    url = "https://www.atptour.com/en/rankings/singles?rankRange=0-5000"
    players = []
    
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True)
        page = browser.new_page(
            user_agent="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
        )
        print("  Navigating to ATP rankings page (rankRange=0-5000)...")
        page.goto(url, wait_until="domcontentloaded", timeout=45000)
        page.wait_for_timeout(3500)
        soup = BeautifulSoup(page.content(), "html.parser")
        browser.close()

    rows = soup.select("table.rankings-table tbody tr") or soup.select("table tbody tr")
    print(f"  Parsed {len(rows)} table rows from ATP page.")

    seen_hrefs = set()
    for r in rows:
        rank_td = r.select_one("td.rank")
        name_a = r.select_one(".name a")
        if not rank_td or not name_a:
            continue
        r_txt = rank_td.text.strip().replace("T", "")
        if not r_txt.isdigit():
            continue
        rank = int(r_txt)

        href = name_a.get("href", "")
        if href in seen_hrefs:
            continue
        seen_hrefs.add(href)

        raw_name = name_a.text.strip()
        name = " ".join(raw_name.split()).strip()
        name = re.sub(r"\s+[A-Z]{3}$", "", name)

        if "/players/" in href:
            parts = href.split("/")
            try:
                slug = parts[parts.index("players") + 1]
                name_from_slug = " ".join(slug.split("-")).title()
                if "." in name or len(name) < len(name_from_slug):
                    name = name_from_slug
            except (ValueError, IndexError):
                pass

        pts = 0
        pts_td = r.select_one("td.points") or r.select_one(".points-cell")
        if pts_td:
            pt = pts_td.text.strip().replace(",", "")
            if pt.isdigit():
                pts = int(pt)

        country = "Unknown"
        flag = r.select_one("use")
        if flag and flag.get("href") and "#flag-" in flag.get("href"):
            country = flag.get("href").split("#flag-")[1].upper()

        players.append({
            "name": name,
            "rank": rank,
            "points": pts,
            "country": country,
            "href": href,
            "gender": "M",
            "gender_int": 0,
        })

    print(f"  ✅ Successfully scraped {len(players)} ATP players (Ranks {players[0]['rank']} - {players[-1]['rank']}).")
    return players


def scrape_all_wta():
    """Scrape all singles rankings from official WTA API (no limits)."""
    print(f"\n[2/4] 🎾 Scraping all official WTA Women's Singles rankings...")
    headers = {"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"}
    page = 0
    page_size = 100
    players = []

    while True:
        url = f"https://api.wtatennis.com/tennis/players/ranked?metric=SINGLES&type=rankSingles&sort=asc&pageSize={page_size}&page={page}"
        try:
            res = requests.get(url, headers=headers, timeout=15)
            if res.status_code != 200:
                print(f"  WTA API returned status {res.status_code} at page {page}")
                break
            data = res.json()
            if not data or not isinstance(data, list):
                break

            for item in data:
                p_info = item.get("player", {})
                fn = p_info.get("firstName", "").strip()
                ln = p_info.get("lastName", "").strip()
                name = f"{fn} {ln}".strip()
                rank = item.get("ranking", 0)
                pts = item.get("points", 0)
                country = p_info.get("countryCode", "Unknown")
                dob = p_info.get("dateOfBirth")

                if name and rank > 0:
                    players.append({
                        "name": name,
                        "first_name": fn,
                        "last_name": ln,
                        "wta_id": p_info.get("id"),
                        "rank": rank,
                        "points": pts,
                        "country": country,
                        "dob": dob,
                        "gender": "F",
                        "gender_int": 1,
                    })

            page += 1
            if len(data) < page_size:
                break
        except Exception as e:
            print(f"  Error scraping WTA page {page}: {e}")
            break

    print(f"  ✅ Successfully scraped {len(players)} WTA players (Ranks {players[0]['rank']} - {players[-1]['rank']}).")
    return players


def scrape_all_wtt():
    """Scrape all table tennis rankings from World Table Tennis (WTT) (no limits)."""
    print(f"\n[3/4] 🏓 Scraping all official WTT Table Tennis rankings (Men's & Women's Singles)...")
    all_tt_players = []

    categories = [
        ("MEN'S SINGLES", "M", 0),
        ("WOMEN'S SINGLES", "F", 1)
    ]

    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True)
        page = browser.new_page(
            user_agent="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
        )

        for tab_name, gender_code, gender_int in categories:
            print(f"\n  Fetching WTT {tab_name}...")
            encoded_tab = urllib.parse.quote(tab_name)
            rank_start = 1
            cat_players = []
            consecutive_empty = 0

            while consecutive_empty < 2 and rank_start <= 2500:
                url = f"https://www.worldtabletennis.com/allplayersranking?selectedTab={encoded_tab}&Age=SENIOR&Rank={rank_start}"
                page_players = []

                for attempt in range(3):
                    try:
                        page.goto(url, wait_until="domcontentloaded", timeout=30000)
                        try:
                            page.wait_for_selector("tr.cursor_move", timeout=15000)
                        except Exception:
                            page.wait_for_timeout(2500)

                        soup = BeautifulSoup(page.content(), "html.parser")
                        rows = soup.select("tr.cursor_move") or soup.select("table tbody tr")

                        seen_keys = set()
                        for row in rows:
                            rank_cell = row.select_one(".player-rank") or row.select_one("td:nth-child(1)")
                            name_cell = row.select_one(".player_name") or row.select_one("td:nth-child(2)")
                            country_cell = row.select_one(".country_name") or row.select_one("td:nth-child(3)")
                            pts_cell = row.select_one(".points") or row.select_one("td:nth-child(4)")

                            if not rank_cell or not name_cell:
                                continue

                            raw_rank = rank_cell.text.strip()
                            m = re.search(r"^\s*(\d+)", raw_rank) or re.search(r"(\d+)", raw_rank)
                            if not m:
                                continue
                            rank = int(m.group(1))

                            raw_name = name_cell.text.replace("^^", " ").strip()
                            name = " ".join(raw_name.split()).strip()
                            country = country_cell.text.strip() if country_cell else "Unknown"

                            pts = 0
                            if pts_cell:
                                p_str = re.sub(r"\D", "", pts_cell.text.strip())
                                if p_str:
                                    pts = int(p_str)

                            player_id = None
                            link = name_cell.select_one("a[href*='playerId=']")
                            if link:
                                href = link.get("href", "")
                                id_m = re.search(r"playerId=(\d+)", href)
                                if id_m:
                                    player_id = id_m.group(1)

                            row_key = player_id if player_id else f"{name.lower()}_{rank}"
                            if row_key in seen_keys:
                                continue
                            seen_keys.add(row_key)

                            page_players.append({
                                "rank": rank,
                                "name": name,
                                "country": country,
                                "points": pts,
                                "wtt_player_id": player_id,
                                "gender": gender_code,
                                "gender_int": gender_int,
                            })

                        if page_players:
                            break
                        elif rank_start == 1:
                            print(f"    Retry {attempt + 1}/3 for {tab_name} Rank={rank_start}...")
                            page.wait_for_timeout(3000)

                    except Exception as ex:
                        print(f"    Error on attempt {attempt + 1} for {tab_name} Rank={rank_start}: {ex}")
                        page.wait_for_timeout(3000)

                if not page_players:
                    consecutive_empty += 1
                else:
                    consecutive_empty = 0
                    cat_players.extend(page_players)
                    print(f"    Rank {rank_start:4d}: Scraped {len(page_players)} players ({page_players[0]['name']} #{page_players[0]['rank']} to {page_players[-1]['name']} #{page_players[-1]['rank']})")

                rank_start += 100

            print(f"  ✅ Completed {tab_name}: {len(cat_players)} players scraped.")
            all_tt_players.extend(cat_players)

        browser.close()

    print(f"  ✅ Total WTT players scraped: {len(all_tt_players)}")
    return all_tt_players


def _fetch_wiki_prize_money(session, name):
    """Fetch career prize money from Wikipedia infobox, formatted as $XX,XXX,XXX."""
    for suffix in ("", "_(tennis)"):
        slug = name.replace(" ", "_") + suffix
        url = f"https://en.wikipedia.org/wiki/{slug}"
        try:
            r = session.get(url, timeout=8)
            if r.status_code != 200:
                continue
            soup = BeautifulSoup(r.text, "html.parser")
            infobox = soup.select_one(".infobox")
            if not infobox:
                continue
            for row in infobox.select("tr"):
                lbl = row.select_one(".infobox-label")
                dat = row.select_one(".infobox-data")
                if lbl and dat and "prize" in lbl.text.lower():
                    txt = dat.get_text(" ", strip=True)
                    m = re.search(r"\$\s*([\d,]+)", txt)
                    if m:
                        val = int(m.group(1).replace(",", ""))
                        if val > 0:
                            return f"${val:,}"
        except Exception:
            pass
    return None


def _fetch_wta_prize_money(session, wta_id, name):
    """Fetch career prize money from official WTA player page HTML JSON."""
    if not wta_id:
        return None
    slug = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")
    url = f"https://www.wtatennis.com/players/{wta_id}/{slug}"
    try:
        r = session.get(url, timeout=8)
        if r.status_code == 200:
            matches = re.findall(r"prizeMoney&quot;:&quot;(\d+)&quot;", r.text)
            if len(matches) >= 2:
                val = int(matches[-1])
                if val > 0:
                    return f"${val:,}"
            elif len(matches) == 1:
                val = int(matches[0])
                if val > 0:
                    return f"${val:,}"
    except Exception:
        pass
    return None


def _fetch_atp_prize_money_batch(atp_targets):
    """Fetch official career prize money for ATP players via ATP hero JSON API."""
    id_to_player = {}
    for p in atp_targets:
        href = p.get("href", "")
        parts = [x for x in href.split("/") if x]
        if "players" in parts:
            idx = parts.index("players")
            if idx + 2 < len(parts):
                id_to_player[parts[idx + 2]] = p

    if not id_to_player:
        return 0

    ids = list(id_to_player.keys())
    results = {}
    try:
        with sync_playwright() as pw:
            browser = pw.chromium.launch(headless=True)
            page = browser.new_page(
                user_agent="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
            )
            page.goto(f"https://www.atptour.com/en/-/www/players/hero/{ids[0]}?v=1", timeout=30000)
            batch_size = 20
            for i in range(0, len(ids), batch_size):
                chunk = ids[i:i + batch_size]
                batch_res = page.evaluate("""async (chunkIds) => {
                    const out = {};
                    await Promise.all(chunkIds.map(async (id) => {
                        try {
                            const r = await fetch('/en/-/www/players/hero/' + id + '?v=1');
                            if (!r.ok) return;
                            const d = await r.json();
                            if (d && d.CareerPrizeFormatted) {
                                out[id] = d.CareerPrizeFormatted;
                            }
                        } catch (e) {}
                    }));
                    return out;
                }""", chunk)
                if isinstance(batch_res, dict):
                    results.update(batch_res)
            browser.close()
    except Exception as e:
        print(f"  ⚠️ Official ATP prize money batch fetch error: {e}")

    updated = 0
    for pid, pm in results.items():
        if pm and str(pm).startswith("$") and pid in id_to_player:
            id_to_player[pid]["prize_money"] = str(pm).strip()
            updated += 1
    return updated


def enrich_tennis_prize_money(atp_players, wta_players, max_rank=300):
    """Concurrently enrich career prize money for top ATP & WTA players from official sources."""
    from concurrent.futures import ThreadPoolExecutor, as_completed

    print(f"\n💰 Enriching career prize money for Top {max_rank} ATP & WTA players...")
    atp_targets = [p for p in atp_players if p.get("rank", 9999) <= max_rank]
    wta_targets = [p for p in wta_players if p.get("rank", 9999) <= max_rank]

    # 1. Official ATP API batch fetch
    atp_official_count = _fetch_atp_prize_money_batch(atp_targets)
    print(f"  ✅ Official ATP Tour API prize money fetched for {atp_official_count}/{len(atp_targets)} ATP players.")

    session = requests.Session()
    session.headers.update({"User-Agent": "Mozilla/5.0 (compatible; TennisApp/1.0)"})

    remaining_targets = [p for p in atp_targets if not p.get("prize_money")] + wta_targets

    def worker(player):
        pm = None
        if player.get("gender") == "F" and player.get("wta_id"):
            pm = _fetch_wta_prize_money(session, player["wta_id"], player["name"])
        if not pm:
            pm = _fetch_wiki_prize_money(session, player["name"])
        if pm:
            player["prize_money"] = pm
        return bool(pm)

    found_count = atp_official_count
    with ThreadPoolExecutor(max_workers=15) as executor:
        futures = [executor.submit(worker, p) for p in remaining_targets]
        for f in as_completed(futures):
            try:
                if f.result():
                    found_count += 1
            except Exception:
                pass

    total_targets = len(atp_targets) + len(wta_targets)
    print(f"  ✅ Enriched career prize money for {found_count}/{total_targets} top tennis players.")


def get_all_scraped_data():
    """Load from local scratch cache or scrape live."""
    if os.path.exists(CACHE_FILE):
        try:
            print(f"Loading cached scrape data from {CACHE_FILE}...")
            with open(CACHE_FILE, "r", encoding="utf-8") as f:
                cached = json.load(f)
            if cached.get("atp") and cached.get("wta") and cached.get("tt"):
                print(f"  Loaded {len(cached['atp'])} ATP, {len(cached['wta'])} WTA, {len(cached['tt'])} TT from cache.")
                if not cached["atp"][0].get("prize_money"):
                    enrich_tennis_prize_money(cached["atp"], cached["wta"])
                    with open(CACHE_FILE, "w", encoding="utf-8") as fw:
                        json.dump(cached, fw, ensure_ascii=False)
                return cached["atp"], cached["wta"], cached["tt"]
        except Exception as e:
            print(f"  Error loading cache: {e}")

    atp_players = scrape_all_atp()
    wta_players = scrape_all_wta()
    enrich_tennis_prize_money(atp_players, wta_players)
    tt_players = scrape_all_wtt()

    os.makedirs(os.path.dirname(CACHE_FILE), exist_ok=True)
    with open(CACHE_FILE, "w", encoding="utf-8") as f:
        json.dump({"atp": atp_players, "wta": wta_players, "tt": tt_players}, f, ensure_ascii=False)
    print(f"Cached scrape data saved to {CACHE_FILE}.")

    return atp_players, wta_players, tt_players


# ==============================================================================
# 2. DATABASE PERSISTENCE (SQLite & Neon PostgreSQL)
# ==============================================================================

def persist_rankings_to_dbs(atp_players, wta_players, tt_players):
    """Persist all scraped rankings to SQLite and Neon PostgreSQL."""
    print(f"\n[4/4] 💾 Persisting rankings to databases (SQLite & Neon) for snapshot {TARGET_DATE_STR}...")

    sconn = sqlite3.connect(SQLITE_PATH)
    pconn = psycopg2.connect(
        REMOTE_DB_URL,
        keepalives=1,
        keepalives_idle=30,
        keepalives_interval=10,
        keepalives_count=5
    )

    try:
        _persist_tennis(sconn, pconn, atp_players, wta_players)
        _persist_table_tennis(sconn, pconn, tt_players)
    finally:
        sconn.close()
        pconn.close()


def _persist_tennis(sconn, pconn, atp_players, wta_players):
    print("  Updating Tennis Historical Players and Rankings...")
    scur = sconn.cursor()
    pcur = pconn.cursor()

    # Load existing tennis historical players
    scur.execute("SELECT id, first_name, last_name, gender, country, birth_year, birth_month, birth_date, picture, prize_money FROM tennis_players_historical")
    s_hist = {r[0]: r for r in scur.fetchall()}

    pcur.execute("SELECT id, first_name, last_name, gender, country, birth_year, birth_month, birth_date, picture, prize_money FROM tennis_players_historical")
    p_hist = {r[0]: r for r in pcur.fetchall()}

    # Sync missing historical players from SQLite to Neon
    missing_in_p = [r for pid, r in s_hist.items() if pid not in p_hist]
    if missing_in_p:
        print(f"    Syncing {len(missing_in_p)} tennis historical players from SQLite to Neon...")
        execute_batch(pcur, """
            INSERT INTO tennis_players_historical (id, first_name, last_name, gender, country, birth_year, birth_month, birth_date, picture, prize_money, last_updated)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, NOW())
            ON CONFLICT (id) DO UPDATE SET
                first_name = EXCLUDED.first_name,
                last_name = EXCLUDED.last_name,
                gender = EXCLUDED.gender,
                country = EXCLUDED.country
        """, missing_in_p)
        pconn.commit()
        # Reset sequence
        pcur.execute("SELECT setval(pg_get_serial_sequence('tennis_players_historical', 'id'), COALESCE((SELECT MAX(id) FROM tennis_players_historical), 1))")
        pconn.commit()

    # Build name lookup for Tennis
    scur.execute("SELECT id, LOWER(first_name), LOWER(last_name), gender, country FROM tennis_players_historical")
    t_lookup_by_name_g_c = defaultdict(list)
    t_lookup_by_name_g = defaultdict(list)
    t_countries = {}
    for r in scur.fetchall():
        pid, fn, ln, g, c = r
        fl = f"{fn} {ln}".strip()
        lf = f"{ln} {fn}".strip()
        t_countries[pid] = c or ''
        if c:
            t_lookup_by_name_g_c[(fl, g, c.upper())].append(pid)
            t_lookup_by_name_g_c[(lf, g, c.upper())].append(pid)
        t_lookup_by_name_g[(fl, g)].append(pid)
        t_lookup_by_name_g[(lf, g)].append(pid)

    used_tennis_pids = set()
    scur.execute("SELECT COALESCE(MAX(id), 0) FROM tennis_players_historical")
    max_s = scur.fetchone()[0]
    pcur.execute("SELECT COALESCE(MAX(id), 0) FROM tennis_players_historical")
    max_p = pcur.fetchone()[0]
    next_pid = max(max_s, max_p)
    new_tennis_players = []

    def resolve_tennis_hist_id(name, fn, ln, gender_int, country, dob_str):
        nonlocal next_pid
        key_c = (name.lower(), gender_int, (country or '').upper())
        key = (name.lower(), gender_int)

        pid = None
        if key_c in t_lookup_by_name_g_c:
            for cand in t_lookup_by_name_g_c[key_c]:
                if cand not in used_tennis_pids:
                    pid = cand
                    break
        if not pid and key in t_lookup_by_name_g:
            for cand in t_lookup_by_name_g[key]:
                if cand not in used_tennis_pids:
                    cand_c = t_countries.get(cand, '')
                    if not cand_c or not country or cand_c.upper()[:3] == country.upper()[:3]:
                        pid = cand
                        break

        if pid:
            used_tennis_pids.add(pid)
            return pid

        by, bm, bd = None, None, None
        if dob_str:
            try:
                d_obj = datetime.strptime(dob_str, "%Y-%m-%d").date()
                by, bm, bd = d_obj.year, d_obj.month, d_obj.day
            except Exception:
                pass

        next_pid += 1
        new_pid = next_pid
        now_str = datetime.now().isoformat()
        new_tennis_players.append((new_pid, fn, ln, gender_int, country, by, bm, bd, now_str))

        t_lookup_by_name_g[key].append(new_pid)
        t_lookup_by_name_g_c[key_c].append(new_pid)
        t_countries[new_pid] = country or ''
        used_tennis_pids.add(new_pid)
        return new_pid

    # Prepare rankings
    tennis_rankings = []
    active_tennis_updates = []
    prize_money_hist_updates = []
    prize_money_active_updates = []

    # ATP
    for p in atp_players:
        parts = p["name"].split()
        fn = parts[0] if parts else p["name"]
        ln = " ".join(parts[1:]) if len(parts) > 1 else ""
        pid = resolve_tennis_hist_id(p["name"], fn, ln, 0, p["country"], None)
        tennis_rankings.append((pid, p["points"], p["rank"], TARGET_YEAR, TARGET_MONTH, TARGET_DAY))
        active_tennis_updates.append((p["rank"], p["points"], p["country"], datetime.now().isoformat(), p["name"].lower(), "M"))
        if p.get("prize_money"):
            prize_money_hist_updates.append((p["prize_money"], pid))
            prize_money_active_updates.append((p["prize_money"], p["name"].lower(), "M"))

    # WTA
    for p in wta_players:
        pid = resolve_tennis_hist_id(p["name"], p["first_name"], p["last_name"], 1, p["country"], p.get("dob"))
        tennis_rankings.append((pid, p["points"], p["rank"], TARGET_YEAR, TARGET_MONTH, TARGET_DAY))
        active_tennis_updates.append((p["rank"], p["points"], p["country"], datetime.now().isoformat(), p["name"].lower(), "F"))
        if p.get("prize_money"):
            prize_money_hist_updates.append((p["prize_money"], pid))
            prize_money_active_updates.append((p["prize_money"], p["name"].lower(), "F"))

    if new_tennis_players:
        print(f"    Inserting {len(new_tennis_players)} new tennis historical players in batch...")
        scur.executemany("""
            INSERT INTO tennis_players_historical (id, first_name, last_name, gender, country, birth_year, birth_month, birth_date, last_updated)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, new_tennis_players)
        sconn.commit()

        execute_batch(pcur, """
            INSERT INTO tennis_players_historical (id, first_name, last_name, gender, country, birth_year, birth_month, birth_date, last_updated)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, NOW())
            ON CONFLICT (id) DO UPDATE SET country = EXCLUDED.country
        """, [(r[0], r[1], r[2], r[3], r[4], r[5], r[6], r[7]) for r in new_tennis_players])
        pconn.commit()

        pcur.execute("SELECT setval(pg_get_serial_sequence('tennis_players_historical', 'id'), COALESCE((SELECT MAX(id) FROM tennis_players_historical), 1))")
        pconn.commit()

    # Verify no duplicate player_ids in tennis_rankings
    unique_tennis_pids = {r[0] for r in tennis_rankings}
    if len(unique_tennis_pids) != len(tennis_rankings):
        raise ValueError(f"CRITICAL: Found duplicate player IDs in Tennis rankings! {len(tennis_rankings)} total vs {len(unique_tennis_pids)} unique.")

    # Clean existing snapshot rows for this target date first
    print(f"    Cleaning existing Tennis rankings for {TARGET_DATE_STR}...")
    scur.execute("DELETE FROM tennis_rankings_historical WHERE ranking_year = ? AND ranking_month = ? AND ranking_date = ?", (TARGET_YEAR, TARGET_MONTH, TARGET_DAY))
    pcur.execute("DELETE FROM tennis_rankings_historical WHERE ranking_year = %s AND ranking_month = %s AND ranking_date = %s", (TARGET_YEAR, TARGET_MONTH, TARGET_DAY))
    sconn.commit()
    pconn.commit()

    print(f"    Inserting {len(tennis_rankings)} Tennis rankings for {TARGET_DATE_STR} into SQLite...")
    scur.executemany("""
        INSERT INTO tennis_rankings_historical (player_id, points, rank, ranking_year, ranking_month, ranking_date)
        VALUES (?, ?, ?, ?, ?, ?)
    """, tennis_rankings)
    sconn.commit()

    print(f"    Inserting {len(tennis_rankings)} Tennis rankings for {TARGET_DATE_STR} into Neon...")
    execute_batch(pcur, """
        INSERT INTO tennis_rankings_historical (player_id, points, rank, ranking_year, ranking_month, ranking_date)
        VALUES (%s, %s, %s, %s, %s, %s)
        ON CONFLICT (player_id, ranking_year, ranking_month, ranking_date) DO UPDATE SET
            points = EXCLUDED.points,
            rank = EXCLUDED.rank
    """, tennis_rankings)
    pconn.commit()

    # Update active players table
    print("    Updating active 'players' table in SQLite and Neon...")
    scur.executemany("""
        UPDATE players
        SET ranking = ?, country = ?, last_updated = ?
        WHERE LOWER(name) = ? AND gender = ?
    """, [(r[0], r[2], r[3], r[4], r[5]) for r in active_tennis_updates])
    if prize_money_hist_updates:
        scur.executemany("UPDATE tennis_players_historical SET prize_money = ? WHERE id = ?", prize_money_hist_updates)
    if prize_money_active_updates:
        scur.executemany("UPDATE players SET prize_money = ? WHERE LOWER(name) = ? AND gender = ?", prize_money_active_updates)
    scur.execute("UPDATE tennis_players_historical SET prize_money = NULL WHERE prize_money LIKE ',%'")
    scur.execute("UPDATE players SET prize_money = NULL WHERE prize_money LIKE ',%'")
    sconn.commit()

    execute_batch(pcur, """
        UPDATE players
        SET ranking = %s, country = %s, last_updated = NOW()
        WHERE LOWER(name) = %s AND gender = %s
    """, [(r[0], r[2], r[4], r[5]) for r in active_tennis_updates], page_size=500)
    if prize_money_hist_updates:
        print(f"    Updating prize_money for {len(prize_money_hist_updates)} tennis historical players in Neon...")
        execute_batch(pcur, "UPDATE tennis_players_historical SET prize_money = %s WHERE id = %s", prize_money_hist_updates, page_size=500)
    if prize_money_active_updates:
        execute_batch(pcur, "UPDATE players SET prize_money = %s WHERE LOWER(name) = %s AND gender = %s", prize_money_active_updates, page_size=500)
    pcur.execute("UPDATE tennis_players_historical SET prize_money = NULL WHERE prize_money LIKE ',%%'")
    pcur.execute("UPDATE players SET prize_money = NULL WHERE prize_money LIKE ',%%'")
    pconn.commit()
    print("    ✅ Tennis persistence complete.")


def _persist_table_tennis(sconn, pconn, tt_players):
    print("  Updating Table Tennis Historical Players and Rankings...")
    scur = sconn.cursor()
    pcur = pconn.cursor()

    # First, make sure BOTH Lee Daeun records exist with their exact distinct attributes in SQLite and Neon:
    # 1. Younger Lee Daeun (born 2005-03-20, WTT ID 135391, blue uniform) -> ID 14373
    # 2. Older Lee Daeun (born 2002-12-30 / 2003, WTT ID 132702, red uniform) -> ID 3341
    ld_records = [
        (14373, "Lee", "Daeun", 1, "Korea Republic", 2005, 3, 20, "https://wttsimfiles.blob.core.windows.net/wtt-media/photos/400px/135391_HEADSHOT_R_LEE_Daeun.png"),
        (3341, "Lee", "Daeun", 1, "Korea Republic", 2002, 12, 30, "https://wttsimfiles.blob.core.windows.net/wtt-media/photos/400px/132702_HEADSHOT_R_LEE_Daeun.png")
    ]

    for pid, fn, ln, g, c, by, bm, bd, pic in ld_records:
        # SQLite
        scur.execute("DELETE FROM tt_players_historical WHERE id = ?", (pid,))
        scur.execute("""
            INSERT INTO tt_players_historical (id, first_name, last_name, gender, country, birth_year, birth_month, birth_date, picture, last_updated)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, (pid, fn, ln, g, c, by, bm, bd, pic, datetime.now().isoformat()))

        # Neon
        pcur.execute("""
            INSERT INTO tt_players_historical (id, first_name, last_name, gender, country, birth_year, birth_month, birth_date, picture, last_updated)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, NOW())
            ON CONFLICT (id) DO UPDATE SET
                first_name = EXCLUDED.first_name,
                last_name = EXCLUDED.last_name,
                gender = EXCLUDED.gender,
                country = EXCLUDED.country,
                birth_year = EXCLUDED.birth_year,
                birth_month = EXCLUDED.birth_month,
                birth_date = EXCLUDED.birth_date,
                picture = EXCLUDED.picture
        """, (pid, fn, ln, g, c, by, bm, bd, pic))

    sconn.commit()
    pconn.commit()

    # Sync any other missing historical TT players between SQLite and Neon
    scur.execute("SELECT id, first_name, last_name, gender, country, birth_year, birth_month, birth_date, picture FROM tt_players_historical")
    s_tt_hist = {r[0]: r for r in scur.fetchall()}

    pcur.execute("SELECT id FROM tt_players_historical")
    p_tt_ids = {r[0] for r in pcur.fetchall()}

    missing_in_p = [r for pid, r in s_tt_hist.items() if pid not in p_tt_ids]
    if missing_in_p:
        print(f"    Syncing {len(missing_in_p)} TT historical players from SQLite to Neon...")
        execute_batch(pcur, """
            INSERT INTO tt_players_historical (id, first_name, last_name, gender, country, birth_year, birth_month, birth_date, picture, last_updated)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, NOW())
            ON CONFLICT (id) DO UPDATE SET
                first_name = EXCLUDED.first_name,
                last_name = EXCLUDED.last_name,
                gender = EXCLUDED.gender,
                country = EXCLUDED.country
        """, missing_in_p)
        pconn.commit()

    # Sync historical rankings for 3341, 14373, 14835 from SQLite to Neon if missing
    scur.execute("""
        SELECT player_id, points, rank, ranking_year, ranking_month, ranking_date
        FROM tt_rankings_historical
        WHERE player_id IN (3341, 14373, 14835) AND NOT (ranking_year = ? AND ranking_month = ? AND ranking_date = ?)
    """, (TARGET_YEAR, TARGET_MONTH, TARGET_DAY))
    ld_hist_rankings = [(r[0], r[1] or 0, r[2], r[3], r[4], r[5]) for r in scur.fetchall()]
    if ld_hist_rankings:
        execute_batch(pcur, """
            INSERT INTO tt_rankings_historical (player_id, points, rank, ranking_year, ranking_month, ranking_date)
            VALUES (%s, %s, %s, %s, %s, %s)
            ON CONFLICT (player_id, ranking_year, ranking_month, ranking_date) DO NOTHING
        """, ld_hist_rankings)
        pconn.commit()

    # Build TT lookup table
    scur.execute("SELECT id, LOWER(first_name), LOWER(last_name), gender, country, picture FROM tt_players_historical")
    tt_lookup_by_photo_id = {}
    tt_lookup_by_name_g_c = defaultdict(list)
    tt_lookup_by_name_g = defaultdict(list)
    tt_countries = {}
    for r in scur.fetchall():
        pid, fn, ln, g, c, pic = r
        fl = f"{fn} {ln}".strip()
        lf = f"{ln} {fn}".strip()
        tt_countries[pid] = c or ''
        if c:
            tt_lookup_by_name_g_c[(fl, g, c.upper())].append(pid)
            tt_lookup_by_name_g_c[(lf, g, c.upper())].append(pid)
        tt_lookup_by_name_g[(fl, g)].append(pid)
        tt_lookup_by_name_g[(lf, g)].append(pid)
        if pic:
            m = re.search(r"/(\d+)_", pic)
            if m:
                tt_lookup_by_photo_id[m.group(1)] = pid

    used_tt_pids = set()
    scur.execute("SELECT COALESCE(MAX(id), 0) FROM tt_players_historical")
    max_tt_s = scur.fetchone()[0]
    pcur.execute("SELECT COALESCE(MAX(id), 0) FROM tt_players_historical")
    max_tt_p = pcur.fetchone()[0]
    next_tt_id = max(max_tt_s, max_tt_p)
    new_tt_players = []

    def resolve_tt_hist_id(player):
        nonlocal next_tt_id
        name = player["name"]
        g = player["gender_int"]
        c = player["country"]
        wtt_id = player.get("wtt_player_id")

        # Explicit check for Korean Lee Daeuns
        if "daeun" in name.lower() and "lee" in name.lower():
            if (wtt_id == "135391" or player["rank"] <= 180):
                if 14373 not in used_tt_pids:
                    used_tt_pids.add(14373)
                    return 14373
            elif (wtt_id == "132702" or (180 < player["rank"] <= 500)):
                if 3341 not in used_tt_pids:
                    used_tt_pids.add(3341)
                    return 3341
            elif (wtt_id == "213349" or player["rank"] > 500):
                scur.execute("SELECT id FROM tt_players_historical WHERE (birth_year=2009 AND birth_month=2 AND birth_date=8) OR id = 14835")
                r3 = scur.fetchone()
                if r3 and r3[0] not in used_tt_pids:
                    used_tt_pids.add(r3[0])
                    return r3[0]

        if wtt_id and wtt_id in tt_lookup_by_photo_id and tt_lookup_by_photo_id[wtt_id] not in used_tt_pids:
            pid = tt_lookup_by_photo_id[wtt_id]
            used_tt_pids.add(pid)
            return pid

        cleaned = " ".join(name.replace("^^", " ").split()).strip().lower()
        key_c = (cleaned, g, (c or "").upper())
        key = (cleaned, g)

        pid = None
        if key_c in tt_lookup_by_name_g_c:
            for cand in tt_lookup_by_name_g_c[key_c]:
                if cand not in used_tt_pids:
                    pid = cand
                    break
        if not pid and key in tt_lookup_by_name_g:
            for cand in tt_lookup_by_name_g[key]:
                if cand not in used_tt_pids:
                    cand_c = tt_countries.get(cand, '')
                    if not cand_c or not c or cand_c.upper()[:3] == c.upper()[:3] or len(tt_lookup_by_name_g[key]) == 1:
                        pid = cand
                        break

        if pid:
            used_tt_pids.add(pid)
            return pid

        # Create new historical player
        parts = name.split()
        fn = parts[0] if parts else name
        ln = " ".join(parts[1:]) if len(parts) > 1 else ""

        by, bm, bd, pic = None, None, None, None
        if wtt_id == "213349":
            by, bm, bd = 2009, 2, 8
            pic = "https://wttwebcmsprod.blob.core.windows.net/websitefiles/images/general/men_default_left.png"

        next_tt_id += 1
        new_id = next_tt_id
        now_str = datetime.now().isoformat()
        new_tt_players.append((new_id, fn, ln, g, c, by, bm, bd, pic, now_str))

        tt_lookup_by_name_g[key].append(new_id)
        tt_lookup_by_name_g_c[key_c].append(new_id)
        tt_countries[new_id] = c or ''
        if wtt_id:
            tt_lookup_by_photo_id[wtt_id] = new_id
        used_tt_pids.add(new_id)
        return new_id

    # Prepare rankings
    tt_rankings = []
    active_tt_updates = []

    for p in tt_players:
        pid = resolve_tt_hist_id(p)
        tt_rankings.append((pid, p["points"], p["rank"], TARGET_YEAR, TARGET_MONTH, TARGET_DAY))
        active_tt_updates.append((pid, p["name"], p["country"], p["rank"], p["gender"], p.get("wtt_player_id")))

    if new_tt_players:
        print(f"    Inserting {len(new_tt_players)} new TT historical players in batch...")
        scur.executemany("""
            INSERT INTO tt_players_historical (id, first_name, last_name, gender, country, birth_year, birth_month, birth_date, picture, last_updated)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, new_tt_players)
        sconn.commit()

        execute_batch(pcur, """
            INSERT INTO tt_players_historical (id, first_name, last_name, gender, country, birth_year, birth_month, birth_date, picture, last_updated)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, NOW())
            ON CONFLICT (id) DO UPDATE SET country = EXCLUDED.country
        """, [(r[0], r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8]) for r in new_tt_players])
        pconn.commit()

        pcur.execute("SELECT setval(pg_get_serial_sequence('tt_players_historical', 'id'), COALESCE((SELECT MAX(id) FROM tt_players_historical), 1))")
        pconn.commit()

    # Verify no duplicate player_ids in tt_rankings
    unique_tt_pids = {r[0] for r in tt_rankings}
    if len(unique_tt_pids) != len(tt_rankings):
        raise ValueError(f"CRITICAL: Found duplicate player IDs in TT rankings! {len(tt_rankings)} total vs {len(unique_tt_pids)} unique.")

    # Clean existing snapshot rows for this target date first
    print(f"    Cleaning existing TT rankings for {TARGET_DATE_STR}...")
    scur.execute("DELETE FROM tt_rankings_historical WHERE ranking_year = ? AND ranking_month = ? AND ranking_date = ?", (TARGET_YEAR, TARGET_MONTH, TARGET_DAY))
    pcur.execute("DELETE FROM tt_rankings_historical WHERE ranking_year = %s AND ranking_month = %s AND ranking_date = %s", (TARGET_YEAR, TARGET_MONTH, TARGET_DAY))
    sconn.commit()
    pconn.commit()

    print(f"    Inserting {len(tt_rankings)} TT rankings for {TARGET_DATE_STR} into SQLite...")
    scur.executemany("""
        INSERT INTO tt_rankings_historical (player_id, points, rank, ranking_year, ranking_month, ranking_date)
        VALUES (?, ?, ?, ?, ?, ?)
    """, tt_rankings)
    sconn.commit()

    print(f"    Inserting {len(tt_rankings)} TT rankings for {TARGET_DATE_STR} into Neon...")
    execute_batch(pcur, """
        INSERT INTO tt_rankings_historical (player_id, points, rank, ranking_year, ranking_month, ranking_date)
        VALUES (%s, %s, %s, %s, %s, %s)
        ON CONFLICT (player_id, ranking_year, ranking_month, ranking_date) DO UPDATE SET
            points = EXCLUDED.points,
            rank = EXCLUDED.rank
    """, tt_rankings)
    pconn.commit()

    # Update active table_tennis_players table by player ID
    print("    Updating active 'table_tennis_players' table in SQLite and Neon...")
    scur.executemany("""
        UPDATE table_tennis_players
        SET ranking = ?, country = ?, last_updated = ?
        WHERE id = ?
    """, [(r[3], r[2], datetime.now().isoformat(), r[0]) for r in active_tt_updates])
    sconn.commit()

    execute_batch(pcur, """
        UPDATE table_tennis_players
        SET ranking = %s, country = %s, last_updated = NOW()
        WHERE id = %s
    """, [(r[3], r[2], r[0]) for r in active_tt_updates], page_size=500)
    pconn.commit()

    # Also update country in tt_players_historical in SQLite and Neon to ensure official countries
    print("    Updating official countries in 'tt_players_historical' in SQLite and Neon...")
    scur.executemany("""
        UPDATE tt_players_historical
        SET country = ?, last_updated = ?
        WHERE id = ?
    """, [(r[2], datetime.now().isoformat(), r[0]) for r in active_tt_updates])
    sconn.commit()

    execute_batch(pcur, """
        UPDATE tt_players_historical
        SET country = %s, last_updated = NOW()
        WHERE id = %s
    """, [(r[2], r[0]) for r in active_tt_updates], page_size=500)
    pconn.commit()

    # Ensure all 3 Lee Daeuns specifically exist with exact rankings, birth dates, and images
    pid_to_rank = {r[0]: r[2] for r in tt_rankings}
    ld_3_records = [
        (14373, pid_to_rank.get(14373, 105), date(2005, 3, 20), "https://wttsimfiles.blob.core.windows.net/wtt-media/photos/400px/135391_HEADSHOT_R_LEE_Daeun.png"),
        (3341, pid_to_rank.get(3341, 231), date(2002, 12, 30), "https://wttsimfiles.blob.core.windows.net/wtt-media/photos/400px/132702_HEADSHOT_R_LEE_Daeun.png")
    ]
    # Check if 3rd Lee Daeun exists
    scur.execute("SELECT id FROM tt_players_historical WHERE (birth_year=2009 AND birth_month=2 AND birth_date=8) OR picture LIKE '%213349%' OR id = 14835")
    r3 = scur.fetchone()
    if r3:
        ld_3_records.append((r3[0], pid_to_rank.get(r3[0], 962), date(2009, 2, 8), "https://wttwebcmsprod.blob.core.windows.net/websitefiles/images/general/men_default_left.png"))

    for pid, rnk, b_date, pic in ld_3_records:
        for conn_type, c, p_obj in [("SQLite", scur, sconn), ("Neon", pcur, pconn)]:
            if conn_type == "SQLite":
                c.execute("DELETE FROM table_tennis_players WHERE id = ?", (pid,))
                c.execute("""
                    INSERT INTO table_tennis_players (id, name, country, ranking, birth_date, image_url, source, gender, last_updated)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, (pid, "Lee Daeun", "Korea Republic", rnk, b_date.isoformat(), pic, "WTT Official", "F", datetime.now().isoformat()))
            else:
                c.execute("""
                    INSERT INTO table_tennis_players (id, name, country, ranking, birth_date, image_url, source, gender, last_updated)
                    VALUES (%s, %s, %s, %s, %s, %s, %s, %s, NOW())
                    ON CONFLICT (id) DO UPDATE SET
                        name = EXCLUDED.name,
                        country = EXCLUDED.country,
                        ranking = EXCLUDED.ranking,
                        birth_date = EXCLUDED.birth_date,
                        image_url = EXCLUDED.image_url,
                        last_updated = NOW()
                """, (pid, "Lee Daeun", "Korea Republic", rnk, b_date, pic, "WTT Official", "F"))
            p_obj.commit()

    sconn.commit()
    pconn.commit()
    print("    ✅ Table Tennis persistence complete.")


# ==============================================================================
# MAIN ENTRY POINT
# ==============================================================================

def main():
    print("=" * 70)
    print("🚀 COMPREHENSIVE OFFICIAL RANKINGS SCRAPER & SYNCHRONIZER")
    print(f"Target Snapshot Date: {TARGET_DATE_STR}")
    print("=" * 70)

    # 1. Scrape all ranks from official sources without limits (or load from cache)
    atp_players, wta_players, tt_players = get_all_scraped_data()

    # 2. Persist to SQLite and Neon PostgreSQL
    persist_rankings_to_dbs(atp_players, wta_players, tt_players)

    print("\n" + "=" * 70)
    print("🎉 ALL OFFICIAL DATA SCRAPED AND PERSISTED TO LOCAL & REMOTE DATABASES!")
    print("=" * 70)

    # 3. Export fresh database rankings to local frontend/web caches
    print("\n📦 Exporting fresh database rankings to frontend & web caches...")
    sys.path.insert(0, os.path.join(BASE_DIR, 'scripts'))
    from export_all_frontend_cache import export_all
    export_all()

    # 4. Run intelligent player deduplication & verify sequential ranks
    print("\n🔍 Running intelligent player deduplication & sequential re-ranking...")
    sys.path.insert(0, BASE_DIR)
    import deduplicate_players
    deduplicate_players.main()

    print("\n" + "=" * 70)
    print("🎉 END-TO-END SCRAPING, PERSISTENCE, CACHE EXPORT & DEDUPLICATION COMPLETE!")
    print("=" * 70)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""
Comprehensive Official Football & Basketball Rankings Scraper & Synchronizer
=============================================================================
1. Scrapes official FIFA rankings (Men & Women) from FIFA API.
2. Scrapes official FIBA rankings (Men & Women) from FIBA official pages.
3. Persists new ranking snapshots & updates active teams in:
   - Local SQLite database (tennis.db)
   - Remote Neon PostgreSQL database
4. Syncs all historical checkpoints from SQLite to Neon if any were missing.
5. Exports fresh rankings to local frontend/web caches via scripts/export_all_frontend_cache.py.
6. Runs intelligent deduplication & sequential re-ranking via deduplicate_players.py.
7. Verifies zero duplicate ranks across all datasets.
"""

import os
import sys
import json
import time
import re
import requests
from bs4 import BeautifulSoup
from datetime import datetime, date
from collections import defaultdict

if sys.platform == "win32":
    try:
        sys.stdout.reconfigure(encoding="utf-8")
        sys.stderr.reconfigure(encoding="utf-8")
    except Exception:
        pass

# Paths
BASE_DIR = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
SQLITE_PATH = os.path.join(BASE_DIR, "tennis.db")

from dotenv import load_dotenv
load_dotenv(os.path.join(BASE_DIR, "scraper", ".env"))
REMOTE_DB_URL = os.getenv("REMOTE_DATABASE_URL") or os.getenv("DATABASE_URL") or "postgresql://neondb_owner:npg_XtYn0dK3OPRV@ep-damp-resonance-anwqigab.c-6.us-east-1.aws.neon.tech/neondb?sslmode=require"

import sqlite3
import psycopg2
from psycopg2.extras import execute_batch, execute_values

FIFA_API_BASE = "https://api.fifa.com/api/v3/fifarankings/rankings/rankingsbyschedule"
FIFA_HEADERS = {
    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
    "Origin": "https://www.fifa.com",
    "Referer": "https://www.fifa.com/"
}

FIBA_HEADERS = {
    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
    "Referer": "https://www.fiba.basketball/"
}

NAME_MAPPINGS = {
    "USA": "United States",
    "IR Iran": "Iran",
    "Korea Republic": "South Korea",
    "Korea DPR": "North Korea",
    "Côte d'Ivoire": "Ivory Coast",
    "Cabo Verde": "Cape Verde",
    "Czechia": "Czech Republic",
    "St. Kitts and Nevis": "Saint Kitts and Nevis",
    "St. Vincent and the Grenadines": "Saint Vincent and the Grenadines",
    "St. Lucia": "Saint Lucia",
    "China PR": "China",
}

def clean_team_name(name: str) -> str:
    if not name:
        return ""
    n = name.strip()
    return NAME_MAPPINGS.get(n, n)


# ==============================================================================
# 1. SCRAPING FUNCTIONS
# ==============================================================================

def scrape_fifa_schedules_and_rankings():
    """Extract FIFA schedules and fetch latest rankings for Men & Women."""
    print("\n[1/4] ⚽ Scraping official FIFA Football World Rankings...")
    fifa_data = {}

    for cat in ["men", "women"]:
        url = f"https://inside.fifa.com/fifa-world-ranking/{cat}"
        print(f"  Fetching FIFA {cat}'s schedules from {url}...")
        resp = requests.get(url, headers=FIFA_HEADERS, timeout=15)
        soup = BeautifulSoup(resp.text, 'html.parser')
        script = soup.find('script', id='__NEXT_DATA__')
        if not script:
            print(f"  ❌ Could not find __NEXT_DATA__ for {cat}")
            continue

        data = json.loads(script.string)
        page_data = data.get('props', {}).get('pageProps', {}).get('pageData', {})
        dates_by_year = page_data.get('ranking', {}).get('dates', [])

        all_schedules = []
        for y_entry in dates_by_year:
            for d in y_entry.get('dates', []):
                sid = d.get('id')
                iso_str = d.get('iso') or d.get('matchWindowEndDate')
                if not sid or not iso_str:
                    continue
                try:
                    dt = datetime.fromisoformat(iso_str.replace('Z', '+00:00'))
                except Exception:
                    dt = datetime.strptime(iso_str[:10], '%Y-%m-%d')

                all_schedules.append({
                    'id': sid,
                    'iso': iso_str,
                    'year': dt.year,
                    'month': dt.month,
                    'day': dt.day,
                    'dt': dt
                })

        # Sort chronologically (oldest to newest)
        all_schedules.sort(key=lambda x: x['dt'])
        print(f"  Found {len(all_schedules)} total historical schedules for {cat}.")

        # We want to fetch the recent 2 schedules (to catch latest and previous new snapshot)
        recent_schedules = all_schedules[-2:] if len(all_schedules) >= 2 else all_schedules
        fifa_data[cat] = []

        for sched in recent_schedules:
            sid = sched['id']
            api_url = f"{FIFA_API_BASE}?rankingScheduleId={sid}&language=en"
            print(f"  Fetching schedule {sid} ({sched['year']}-{sched['month']:02d}-{sched['day']:02d})...")
            try:
                r = requests.get(api_url, headers=FIFA_HEADERS, timeout=15)
                if r.status_code != 200:
                    print(f"    ⚠️ HTTP {r.status_code} for {sid}")
                    continue
                res = r.json()
                results = res.get('Results', [])
                print(f"    ✅ Scraped {len(results)} teams for schedule {sid} (Rank 1: {results[0].get('TeamName', [{}])[0].get('Description')})")
                fifa_data[cat].append({
                    'schedule': sched,
                    'results': results
                })
            except Exception as e:
                print(f"    ❌ Error fetching schedule {sid}: {e}")

    return fifa_data


def scrape_fiba_rankings():
    """Scrape official FIBA rankings from official site for Men & Women."""
    print("\n[2/4] 🏀 Scraping official FIBA Basketball World Rankings...")
    fiba_data = {}

    for cat in ["men", "women"]:
        url = f"https://www.fiba.basketball/en/ranking/{cat}"
        print(f"  Fetching FIBA {cat}'s rankings from {url}...")
        resp = requests.get(url, headers=FIBA_HEADERS, timeout=15)
        soup = BeautifulSoup(resp.text, 'html.parser')

        # Detect release date from option / div
        detected_date = None
        for tag in soup.find_all(True):
            if tag.name in ['option', 'div', 'span']:
                t = tag.get_text().strip()
                # e.g. "Sep 1, 2026", "Sep 14, 2026"
                m = re.search(r'([A-Za-z]{3})\s+(\d{1,2}),\s+(\d{4})', t)
                if m:
                    try:
                        month_str, day_str, year_str = m.groups()
                        dt = datetime.strptime(f"{month_str} {day_str} {year_str}", "%b %d %Y")
                        detected_date = dt
                        break
                    except Exception:
                        pass

        if not detected_date:
            detected_date = datetime(2026, 9, 14 if cat == "women" else 1)

        print(f"  Detected FIBA {cat} snapshot date: {detected_date.strftime('%Y-%m-%d')}")

        tables = soup.find_all('table')
        if not tables:
            print(f"  ❌ No ranking table found for FIBA {cat}")
            continue

        rows = tables[0].find_all('tr')[1:]
        teams = []
        for row in rows:
            cols = [c.text.strip() for c in row.find_all(['th', 'td'])]
            if len(cols) < 4:
                continue

            raw_rank = cols[0].replace('.', '').strip()
            try:
                rank = int(raw_rank)
            except ValueError:
                continue

            raw_name = cols[1].strip()
            if not raw_name:
                continue

            clean_name = clean_team_name(raw_name)

            raw_pts = cols[3].replace(',', '').strip()
            try:
                points = float(raw_pts)
            except ValueError:
                points = 0.0

            teams.append({
                'rank': rank,
                'name': clean_name,
                'raw_name': raw_name,
                'points': points
            })

        print(f"  ✅ Scraped {len(teams)} FIBA {cat} teams (Rank 1: {teams[0]['name']} with {teams[0]['points']} pts).")
        fiba_data[cat] = {
            'date': detected_date,
            'teams': teams
        }

    return fiba_data


# ==============================================================================
# 2. DATABASE PERSISTENCE (SQLite & Neon PostgreSQL)
# ==============================================================================

def persist_team_sports_data(fifa_data, fiba_data):
    print("\n[3/4] 💾 Persisting rankings to SQLite & Neon PostgreSQL databases...")
    sconn = sqlite3.connect(SQLITE_PATH)
    pconn = psycopg2.connect(REMOTE_DB_URL)

    try:
        # A. SYNC PREVIOUS MISSING HISTORICAL CHECKPOINTS TO NEON
        _sync_missing_historical_to_neon(sconn, pconn)

        # B. PERSIST FOOTBALL
        _persist_football(sconn, pconn, fifa_data)

        # C. PERSIST BASKETBALL
        _persist_basketball(sconn, pconn, fiba_data)

        # Commit both connections
        sconn.commit()
        pconn.commit()
        print("\n✅ All databases successfully updated and committed!")

    except Exception as e:
        sconn.rollback()
        pconn.rollback()
        print(f"\n❌ Error during persistence: {e}")
        import traceback
        traceback.print_exc()
        raise e
    finally:
        sconn.close()
        pconn.close()


def _sync_missing_historical_to_neon(sconn, pconn):
    """Ensure any historical teams & rankings present in SQLite are on Neon."""
    print("  Checking synchronization of historical tables between SQLite and Neon...")
    scur = sconn.cursor()
    pcur = pconn.cursor()

    # Football Historical Teams
    scur.execute("SELECT id, name, country, confederation, category, picture FROM football_teams_historical")
    fb_teams = scur.fetchall()
    execute_batch(pcur, """
        INSERT INTO football_teams_historical (id, name, country, confederation, category, picture, last_updated)
        VALUES (%s, %s, %s, %s, %s, %s, NOW())
        ON CONFLICT (id) DO UPDATE SET
            country = EXCLUDED.country,
            confederation = EXCLUDED.confederation
    """, fb_teams, page_size=500)
    pconn.commit()

    # Football Historical Rankings
    scur.execute("SELECT team_id, points, rank, ranking_date, ranking_month, ranking_year FROM football_rankings_historical")
    fb_ranks = scur.fetchall()
    execute_batch(pcur, """
        INSERT INTO football_rankings_historical (team_id, points, rank, ranking_date, ranking_month, ranking_year)
        VALUES (%s, %s, %s, %s, %s, %s)
        ON CONFLICT (team_id, ranking_year, ranking_month, ranking_date) DO UPDATE SET
            points = EXCLUDED.points,
            rank = EXCLUDED.rank
    """, fb_ranks, page_size=2000)
    pconn.commit()

    # Basketball Historical Teams
    scur.execute("SELECT id, name, country, confederation, category, picture FROM basketball_teams_historical")
    bb_teams = scur.fetchall()
    execute_batch(pcur, """
        INSERT INTO basketball_teams_historical (id, name, country, confederation, category, picture, last_updated)
        VALUES (%s, %s, %s, %s, %s, %s, NOW())
        ON CONFLICT (id) DO UPDATE SET
            country = EXCLUDED.country,
            confederation = EXCLUDED.confederation
    """, bb_teams, page_size=500)
    pconn.commit()

    # Basketball Historical Rankings
    scur.execute("SELECT team_id, points, rank, ranking_date, ranking_month, ranking_year FROM basketball_rankings_historical")
    bb_ranks = scur.fetchall()
    execute_batch(pcur, """
        INSERT INTO basketball_rankings_historical (team_id, points, rank, ranking_date, ranking_month, ranking_year)
        VALUES (%s, %s, %s, %s, %s, %s)
        ON CONFLICT (team_id, ranking_year, ranking_month, ranking_date) DO UPDATE SET
            points = EXCLUDED.points,
            rank = EXCLUDED.rank
    """, bb_ranks, page_size=2000)
    pconn.commit()
    print("  ✅ Baseline historical tables verified on Neon.")

def _norm_token_str(s: str) -> str:
    import unicodedata
    if not s: return ""
    nfkd = unicodedata.normalize('NFKD', s)
    no_accents = ''.join([c for c in nfkd if not unicodedata.combining(c)])
    cleaned = re.sub(r'[^a-zA-Z0-9\s]', ' ', no_accents).lower()
    return ' '.join(sorted([w for w in cleaned.split() if w]))

ALIAS_CANONICAL_MAP = {
    'usa': 'united states',
    'korea dpr': 'north korea',
    'korea republic': 'south korea',
    'ir iran': 'iran',
    'czechia': 'czech republic',
    'cote d ivoire': 'ivory coast',
    'cabo verde': 'cape verde',
    'china pr': 'china',
    'hong kong china': 'hong kong',
}

def _build_db_lookup(conn, tbl, cat):
    cur = conn.cursor()
    cur.execute(f"SELECT id, name FROM {tbl} WHERE category = ?", (cat,))
    lookup = {}
    for tid, name in cur.fetchall():
        k = _norm_token_str(name)
        lookup[k] = (tid, name)
        for alias, canon in ALIAS_CANONICAL_MAP.items():
            if _norm_token_str(alias) == k:
                lookup[_norm_token_str(canon)] = (tid, name)
            elif _norm_token_str(canon) == k:
                lookup[_norm_token_str(alias)] = (tid, name)
    return lookup


def _persist_football(sconn, pconn, fifa_data):
    print("  Updating Football Historical Teams, Rankings & Active Tables...")
    scur = sconn.cursor()
    pcur = pconn.cursor()

    # Pre-load historical teams
    scur.execute("SELECT id, LOWER(name), category FROM football_teams_historical")
    fb_hist_map = {(r[1], r[2]): r[0] for r in scur.fetchall()}

    # Clean redundant active duplicate rows first
    _clean_football_active_duplicates(sconn, pconn)

    for cat, sched_list in fifa_data.items():
        for sched_obj in sched_list:
            sched = sched_obj['schedule']
            results = sched_obj['results']
            y, m, d = sched['year'], sched['month'], sched['day']

            rankings_batch = []

            for entry in results:
                raw_name = entry.get('TeamName', [{}])[0].get('Description') if entry.get('TeamName') else None
                if not raw_name:
                    continue

                team_name = clean_team_name(raw_name)
                rank = entry.get('Rank')
                if rank is None:
                    continue

                points = float(entry.get('PTS') or entry.get('TotalPoints') or 0.0)
                confed = entry.get('ConfederationName')

                key = (team_name.lower(), cat)
                team_id = fb_hist_map.get(key)
                if not team_id:
                    scur.execute("""
                        INSERT INTO football_teams_historical (name, country, confederation, category, last_updated)
                        VALUES (?, ?, ?, ?, ?)
                    """, (team_name, team_name, confed, cat, datetime.now().isoformat()))
                    team_id = scur.lastrowid
                    fb_hist_map[key] = team_id

                    pcur.execute("""
                        INSERT INTO football_teams_historical (id, name, country, confederation, category, last_updated)
                        VALUES (%s, %s, %s, %s, %s, NOW())
                        ON CONFLICT (id) DO UPDATE SET confederation = EXCLUDED.confederation
                    """, (team_id, team_name, team_name, confed, cat))

                rankings_batch.append((team_id, points, rank, d, m, y))

            # Insert rankings batch into SQLite
            scur.executemany("""
                INSERT INTO football_rankings_historical (team_id, points, rank, ranking_date, ranking_month, ranking_year)
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT (team_id, ranking_year, ranking_month, ranking_date) DO UPDATE SET
                    points = excluded.points,
                    rank = excluded.rank
            """, rankings_batch)

            # Insert rankings batch into Neon
            execute_batch(pcur, """
                INSERT INTO football_rankings_historical (team_id, points, rank, ranking_date, ranking_month, ranking_year)
                VALUES (%s, %s, %s, %s, %s, %s)
                ON CONFLICT (team_id, ranking_year, ranking_month, ranking_date) DO UPDATE SET
                    points = EXCLUDED.points,
                    rank = EXCLUDED.rank
            """, rankings_batch, page_size=1000)

            print(f"    Inserted {len(rankings_batch)} football rankings for snapshot {y}-{m:02d}-{d:02d} ({cat}).")

        # Update active football_national_teams table with the latest snapshot
        if sched_list:
            latest_results = sched_list[-1]['results']
            lookup = _build_db_lookup(sconn, 'football_national_teams', cat)

            # Reset category ranks to 9999 so old ranks do not collide
            scur.execute("UPDATE football_national_teams SET ranking = 9999 WHERE category = ?", (cat,))
            pcur.execute("UPDATE football_national_teams SET ranking = 9999 WHERE category = %s", (cat,))

            assigned_ids = set()
            sqlite_updates = []
            neon_updates = []

            for entry in latest_results:
                raw_name = entry.get('TeamName', [{}])[0].get('Description') if entry.get('TeamName') else None
                if not raw_name: continue
                rank = entry.get('Rank')
                if rank is None: continue
                confed = entry.get('ConfederationName')

                k = _norm_token_str(raw_name)
                matched = lookup.get(k)
                if matched:
                    tid = matched[0]
                    if tid not in assigned_ids:
                        assigned_ids.add(tid)
                        now_str = datetime.now().isoformat()
                        sqlite_updates.append((rank, confed, now_str, tid))
                        neon_updates.append((rank, confed, tid))
                else:
                    # New team
                    clean_n = clean_team_name(raw_name)
                    scur.execute("""
                        INSERT INTO football_national_teams (name, country, confederation, ranking, category, last_updated)
                        VALUES (?, ?, ?, ?, ?, ?)
                    """, (clean_n, clean_n, confed, rank, cat, datetime.now().isoformat()))
                    new_tid = scur.lastrowid
                    pcur.execute("""
                        INSERT INTO football_national_teams (id, name, country, confederation, ranking, category, last_updated)
                        VALUES (%s, %s, %s, %s, %s, %s, NOW())
                    """, (new_tid, clean_n, clean_n, confed, rank, cat))
                    lookup[k] = (new_tid, clean_n)
                    assigned_ids.add(new_tid)

            # Bulk update matched teams
            scur.executemany("""
                UPDATE football_national_teams
                SET ranking = ?, confederation = COALESCE(?, confederation), last_updated = ?
                WHERE id = ?
            """, sqlite_updates)

            execute_batch(pcur, """
                UPDATE football_national_teams
                SET ranking = %s, confederation = COALESCE(%s, confederation), last_updated = NOW()
                WHERE id = %s
            """, neon_updates, page_size=500)

    print("    ✅ Football persistence complete.")


def _clean_football_active_duplicates(sconn, pconn):
    """Clean duplicate alias records in football_national_teams (e.g. 'USA' vs 'United States')."""
    scur = sconn.cursor()
    pcur = pconn.cursor()

    redundant_ids = [41, 233, 234, 236]
    for rid in redundant_ids:
        scur.execute("DELETE FROM football_national_teams WHERE id = ?", (rid,))
        pcur.execute("DELETE FROM football_national_teams WHERE id = %s", (rid,))

    sconn.commit()
    pconn.commit()


def _persist_basketball(sconn, pconn, fiba_data):
    print("  Updating Basketball Historical Teams, Rankings & Active Tables...")
    scur = sconn.cursor()
    pcur = pconn.cursor()

    # Pre-load historical teams
    scur.execute("SELECT id, LOWER(name), category FROM basketball_teams_historical")
    bb_hist_map = {(r[1], r[2]): r[0] for r in scur.fetchall()}

    for cat, data_obj in fiba_data.items():
        dt = data_obj['date']
        teams = data_obj['teams']
        y, m, d = dt.year, dt.month, dt.day

        rankings_batch = []
        lookup = _build_db_lookup(sconn, 'basketball_national_teams', cat)

        # Reset active ranks to 9999 for this category so old ranks don't collide
        scur.execute("UPDATE basketball_national_teams SET ranking = 9999 WHERE category = ?", (cat,))
        pcur.execute("UPDATE basketball_national_teams SET ranking = 9999 WHERE category = %s", (cat,))

        assigned_ids = set()
        sqlite_updates = []
        neon_updates = []

        for item in teams:
            team_name = item['name']
            raw_name = item['raw_name']
            rank = item['rank']
            points = item['points']

            key = (team_name.lower(), cat)
            team_id = bb_hist_map.get(key)
            if not team_id:
                scur.execute("""
                    INSERT INTO basketball_teams_historical (name, country, confederation, category, last_updated)
                    VALUES (?, ?, ?, ?, ?)
                """, (team_name, team_name, "FIBA", cat, datetime.now().isoformat()))
                team_id = scur.lastrowid
                bb_hist_map[key] = team_id

                pcur.execute("""
                    INSERT INTO basketball_teams_historical (id, name, country, confederation, category, last_updated)
                    VALUES (%s, %s, %s, %s, %s, NOW())
                    ON CONFLICT (id) DO NOTHING
                """, (team_id, team_name, team_name, "FIBA", cat))

            rankings_batch.append((team_id, points, rank, d, m, y))

            # Active table match
            k = _norm_token_str(raw_name)
            matched = lookup.get(k) or lookup.get(_norm_token_str(team_name))
            if matched:
                tid = matched[0]
                if tid not in assigned_ids:
                    assigned_ids.add(tid)
                    now_str = datetime.now().isoformat()
                    sqlite_updates.append((rank, now_str, tid))
                    neon_updates.append((rank, tid))
            else:
                # Insert new team into basketball_national_teams
                scur.execute("""
                    INSERT INTO basketball_national_teams (name, country, confederation, ranking, category, last_updated)
                    VALUES (?, ?, ?, ?, ?, ?)
                """, (team_name, team_name, "FIBA", rank, cat, datetime.now().isoformat()))
                new_tid = scur.lastrowid
                pcur.execute("""
                    INSERT INTO basketball_national_teams (id, name, country, confederation, ranking, category, last_updated)
                    VALUES (%s, %s, %s, %s, %s, %s, NOW())
                """, (new_tid, team_name, team_name, "FIBA", rank, cat))
                lookup[k] = (new_tid, team_name)
                assigned_ids.add(new_tid)

        # Insert rankings batch into SQLite
        scur.executemany("""
            INSERT INTO basketball_rankings_historical (team_id, points, rank, ranking_date, ranking_month, ranking_year)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT (team_id, ranking_year, ranking_month, ranking_date) DO UPDATE SET
                points = excluded.points,
                rank = excluded.rank
        """, rankings_batch)

        # Insert rankings batch into Neon
        execute_batch(pcur, """
            INSERT INTO basketball_rankings_historical (team_id, points, rank, ranking_date, ranking_month, ranking_year)
            VALUES (%s, %s, %s, %s, %s, %s)
            ON CONFLICT (team_id, ranking_year, ranking_month, ranking_date) DO UPDATE SET
                points = EXCLUDED.points,
                rank = EXCLUDED.rank
        """, rankings_batch, page_size=1000)

        print(f"    Inserted {len(rankings_batch)} basketball rankings for snapshot {y}-{m:02d}-{d:02d} ({cat}).")

        # Update matched active teams
        scur.executemany("""
            UPDATE basketball_national_teams
            SET ranking = ?, last_updated = ?
            WHERE id = ?
        """, sqlite_updates)

        execute_batch(pcur, """
            UPDATE basketball_national_teams
            SET ranking = %s, last_updated = NOW()
            WHERE id = %s
        """, neon_updates, page_size=500)

    print("    ✅ Basketball persistence complete.")


# ==============================================================================
# MAIN ENTRY POINT
# ==============================================================================

def main():
    print("=" * 70)
    print("🚀 OFFICIAL FOOTBALL & BASKETBALL RANKINGS SCRAPER & SYNCHRONIZER")
    print(f"Current Date: {date.today().isoformat()}")
    print("=" * 70)

    # 1. Scrape FIFA rankings
    fifa_data = scrape_fifa_schedules_and_rankings()

    # 2. Scrape FIBA rankings
    fiba_data = scrape_fiba_rankings()

    # 3. Persist to SQLite and Neon PostgreSQL
    persist_team_sports_data(fifa_data, fiba_data)

    print("\n" + "=" * 70)
    print("🎉 ALL OFFICIAL DATA PERSISTED TO LOCAL & REMOTE DATABASES!")
    print("=" * 70)

    # 4. Export fresh database rankings to local frontend/web caches
    print("\n📦 Exporting fresh database rankings to frontend & web caches...")
    sys.path.insert(0, os.path.join(BASE_DIR, 'scripts'))
    from export_all_frontend_cache import export_all
    export_all()

    # 5. Run intelligent player/team deduplication & verify sequential ranks
    print("\n🔍 Running intelligent player & team deduplication & sequential re-ranking...")
    sys.path.insert(0, BASE_DIR)
    import deduplicate_players
    deduplicate_players.main()

    print("\n" + "=" * 70)
    print("🎉 END-TO-END FOOTBALL & BASKETBALL UPDATE COMPLETE!")
    print("=" * 70)


if __name__ == "__main__":
    main()

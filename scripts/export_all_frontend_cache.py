#!/usr/bin/env python3
"""
High-Speed Vectorized Exporter: Remote Database -> Local Frontend Cache (assets/data/*.json)
Uses batch dictionary lookups in memory to export in < 10 seconds.
"""
import os
import sys
import json
import time
from datetime import date, datetime

if sys.platform == "win32":
    try:
        sys.stdout.reconfigure(encoding="utf-8")
        sys.stderr.reconfigure(encoding="utf-8")
    except Exception:
        pass

# Paths
script_dir = os.path.dirname(os.path.abspath(__file__))
project_root = os.path.abspath(os.path.join(script_dir, '..'))
sys.path.append(project_root)
sys.path.append(os.path.join(project_root, 'backend'))

from dotenv import load_dotenv
load_dotenv(os.path.join(project_root, 'backend', '.env'))

from app.db.session import SessionLocal
from app.models.player import Player, TennisHistoricalPlayer, TennisHistoricalRanking
from app.models.tt_player import TableTennisPlayer, TableTennisHistoricalPlayer, TableTennisHistoricalRanking
from app.models.football_national_team import FootballNationalTeam, FootballHistoricalTeam, FootballHistoricalRanking
from app.models.basketball_national_team import BasketballNationalTeam, BasketballHistoricalTeam, BasketballHistoricalRanking
from app.models.basketball_club import BasketballClub

OUT_DIR = os.path.join(project_root, 'frontend', 'assets', 'data')
os.makedirs(OUT_DIR, exist_ok=True)

def json_serial(obj):
    if isinstance(obj, (datetime, date)):
        return obj.isoformat()
    raise TypeError(f"Type {type(obj)} not serializable")

def export_all():
    t0 = time.time()
    db = SessionLocal()
    try:
        print("=" * 60)
        print("HIGH-SPEED BATCH EXPORT: DATABASE -> FRONTEND LOCAL CACHE")
        print("=" * 60)

        # -------------------------------------------------------------
        # 1. PRELOAD LEGACY TABLES (FOR RICH STATS: STYLE, HEIGHT, W/L)
        # -------------------------------------------------------------
        print("\n1. Preloading legacy player profiles...")
        legacy_tennis_map = {}
        legacy_tennis_by_id = {}
        for p in db.query(Player).all():
            if p.name:
                legacy_tennis_map[p.name.strip().lower()] = p
            legacy_tennis_by_id[p.id] = p

        legacy_tt_map = {}
        legacy_tt_by_id = {}
        for p in db.query(TableTennisPlayer).all():
            if p.name:
                legacy_tt_map[p.name.strip().lower()] = p
            legacy_tt_by_id[p.id] = p
        print(f"   Loaded {len(legacy_tennis_map)} legacy tennis and {len(legacy_tt_map)} legacy TT profiles.")

        # -------------------------------------------------------------
        # 2. TENNIS PLAYERS & HISTORIES
        # -------------------------------------------------------------
        print("\n2. Exporting Tennis Players & Histories...")
        # Preload all historical tennis players
        hp_list = db.query(TennisHistoricalPlayer).all()
        hp_map = {p.id: p for p in hp_list}

        # Preload all tennis rankings
        all_tr = db.query(TennisHistoricalRanking).order_by(
            TennisHistoricalRanking.ranking_year.asc(),
            TennisHistoricalRanking.ranking_month.asc(),
            TennisHistoricalRanking.ranking_date.asc()
        ).all()

        # Build histories and career high records per player (preserving full historical depth)
        tennis_hist_path = os.path.join(OUT_DIR, 'player_histories.json')
        tennis_histories = {}
        if os.path.exists(tennis_hist_path):
            try:
                with open(tennis_hist_path, 'r', encoding='utf-8') as f:
                    tennis_histories = json.load(f)
            except Exception:
                tennis_histories = {}

        career_high_map = {}
        latest_ranks_m = {}
        latest_ranks_f = {}

        # Prepopulate career high map from existing full history
        for spid, h_list in tennis_histories.items():
            try:
                ipid = int(spid)
                for h in h_list:
                    rnk = h.get("ranking")
                    if rnk and rnk > 0:
                        if ipid not in career_high_map or rnk < career_high_map[ipid]["rank"]:
                            career_high_map[ipid] = {"rank": rnk, "date": h.get("date")}
            except (ValueError, TypeError):
                pass

        # Dynamically detect latest ranking date per gender
        latest_date_m = None
        latest_date_f = None

        for r in reversed(all_tr):
            hp = hp_map.get(r.player_id)
            if hp:
                d_tuple = (r.ranking_year, r.ranking_month, r.ranking_date)
                if hp.gender == 0 and latest_date_m is None:
                    latest_date_m = d_tuple
                elif hp.gender == 1 and latest_date_f is None:
                    latest_date_f = d_tuple
                if latest_date_m and latest_date_f:
                    break

        print(f"   Tennis latest dates detected - Male: {latest_date_m}, Female: {latest_date_f}")

        for r in all_tr:
            spid = str(r.player_id)
            if spid not in tennis_histories:
                tennis_histories[spid] = []
            dt_str = f"{r.ranking_year:04d}-{r.ranking_month:02d}-{r.ranking_date:02d}"
            if not any(h.get('date') == dt_str for h in tennis_histories[spid]):
                tennis_histories[spid].append({"ranking": r.rank, "date": dt_str})

            # Career high
            if r.rank > 0:
                if r.player_id not in career_high_map or r.rank < career_high_map[r.player_id]["rank"]:
                    career_high_map[r.player_id] = {
                        "rank": r.rank,
                        "date": dt_str
                    }

            # Active rank from latest snapshot
            hp = hp_map.get(r.player_id)
            if hp:
                d_tuple = (r.ranking_year, r.ranking_month, r.ranking_date)
                target_d = latest_date_m if hp.gender == 0 else latest_date_f
                if d_tuple == target_d:
                    if hp.gender == 0:
                        latest_ranks_m[hp.id] = (hp, r.rank, r.points or 0)
                    else:
                        latest_ranks_f[hp.id] = (hp, r.rank, r.points or 0)
                elif hp.id not in (latest_ranks_m if hp.gender == 0 else latest_ranks_f):
                    # Player not in latest snapshot date: assign unranked (9999)
                    if hp.gender == 0:
                        latest_ranks_m[hp.id] = (hp, 9999, 0)
                    else:
                        latest_ranks_f[hp.id] = (hp, 9999, 0)

        # Build tennis player export list
        tennis_players_export = []
        for gender_name, player_dict in [("M", latest_ranks_m), ("F", latest_ranks_f)]:
            sorted_tuples = sorted(player_dict.values(), key=lambda x: (x[1] if x[1] else 99999, x[0].id))
            for hp, cur_rank, cur_pts in sorted_tuples:
                full_name = f"{hp.first_name} {hp.last_name}".strip()
                old_p = legacy_tennis_by_id.get(hp.id) or legacy_tennis_map.get(full_name.lower())

                # Birth date
                b_date = None
                if hp.birth_year and hp.birth_month and hp.birth_date:
                    try:
                        b_date = f"{hp.birth_year:04d}-{hp.birth_month:02d}-{hp.birth_date:02d}"
                    except Exception:
                        pass

                ch = career_high_map.get(hp.id, {})
                ch_rank = ch.get("rank")
                old_highest = old_p.highest_ranking if (old_p and old_p.highest_ranking and old_p.highest_ranking > 0) else None

                if ch_rank and old_highest:
                    if old_highest < ch_rank:
                        career_high_rank = old_highest
                        career_high_date = old_p.highest_ranking_date.isoformat() if (old_p and old_p.highest_ranking_date) else ch.get("date")
                    else:
                        career_high_rank = ch_rank
                        career_high_date = ch.get("date")
                elif ch_rank:
                    career_high_rank = ch_rank
                    career_high_date = ch.get("date")
                elif old_highest:
                    career_high_rank = old_highest
                    career_high_date = old_p.highest_ranking_date.isoformat() if (old_p and old_p.highest_ranking_date) else None
                else:
                    career_high_rank = cur_rank
                    career_high_date = None

                item = {
                    "id": hp.id,
                    "name": full_name,
                    "country": hp.country,
                    "ranking": cur_rank,
                    "points": cur_pts,
                    "highest_ranking": career_high_rank,
                    "highest_ranking_date": career_high_date,
                    "career_high_rank": career_high_rank,
                    "career_high_date": career_high_date,
                    "birth_date": b_date,
                    "height": old_p.height if old_p else None,
                    "weight": old_p.weight if old_p else None,
                    "playing_style": old_p.playing_style if old_p else "Unknown",
                    "wins": old_p.wins if old_p else 0,
                    "losses": old_p.losses if old_p else 0,
                    "image_url": hp.picture or (old_p.image_url if old_p else None),
                    "gender": gender_name,
                    "source": "ATP Tour" if gender_name == "M" else "WTA Tour Official",
                    "last_updated": hp.last_updated.isoformat() if hp.last_updated else None,
                    "titles": getattr(old_p, 'titles', 0) if old_p else 0,
                    "turned_pro": old_p.turned_pro if old_p else None,
                    "prize_money": hp.prize_money or (old_p.prize_money if old_p else "Unknown"),
                    "external_id": None,
                    "slug": None
                }
                tennis_players_export.append(item)

        with open(os.path.join(OUT_DIR, 'players.json'), 'w', encoding='utf-8') as f:
            json.dump(tennis_players_export, f, ensure_ascii=False, indent=2)
        print(f"   Saved {os.path.join(OUT_DIR, 'players.json')} ({len(tennis_players_export)} players: {len(latest_ranks_m)} Men, {len(latest_ranks_f)} Women)")

        with open(os.path.join(OUT_DIR, 'player_histories.json'), 'w', encoding='utf-8') as f:
            json.dump(tennis_histories, f, ensure_ascii=False, indent=2)
        print(f"   Saved {os.path.join(OUT_DIR, 'player_histories.json')} ({len(tennis_histories)} players)")

        # -------------------------------------------------------------
        # 3. TABLE TENNIS PLAYERS & HISTORIES
        # -------------------------------------------------------------
        print("\n3. Exporting Table Tennis Players & Histories...")
        hp_tt_list = db.query(TableTennisHistoricalPlayer).all()
        hp_tt_map = {p.id: p for p in hp_tt_list}

        all_ttr = db.query(TableTennisHistoricalRanking).order_by(
            TableTennisHistoricalRanking.ranking_year.asc(),
            TableTennisHistoricalRanking.ranking_month.asc(),
            TableTennisHistoricalRanking.ranking_date.asc()
        ).all()

        # Build histories and career high records per player (preserving full historical depth)
        tt_hist_path = os.path.join(OUT_DIR, 'tt_player_histories.json')
        tt_histories = {}
        if os.path.exists(tt_hist_path):
            try:
                with open(tt_hist_path, 'r', encoding='utf-8') as f:
                    tt_histories = json.load(f)
            except Exception:
                tt_histories = {}

        career_high_tt_map = {}
        latest_ranks_tt_m = {}
        latest_ranks_tt_f = {}

        # Prepopulate career high map from existing full history
        for spid, h_list in tt_histories.items():
            try:
                ipid = int(spid)
                for h in h_list:
                    rnk = h.get("ranking")
                    if rnk and rnk > 0:
                        if ipid not in career_high_tt_map or rnk < career_high_tt_map[ipid]["rank"]:
                            career_high_tt_map[ipid] = {"rank": rnk, "date": h.get("date")}
            except (ValueError, TypeError):
                pass

        latest_tt_date_m = None
        latest_tt_date_f = None

        for r in reversed(all_ttr):
            hp = hp_tt_map.get(r.player_id)
            if hp:
                d_tuple = (r.ranking_year, r.ranking_month, r.ranking_date)
                if hp.gender == 0 and latest_tt_date_m is None:
                    latest_tt_date_m = d_tuple
                elif hp.gender == 1 and latest_tt_date_f is None:
                    latest_tt_date_f = d_tuple
                if latest_tt_date_m and latest_tt_date_f:
                    break

        print(f"   Table Tennis latest dates detected - Male: {latest_tt_date_m}, Female: {latest_tt_date_f}")

        for r in all_ttr:
            spid = str(r.player_id)
            if spid not in tt_histories:
                tt_histories[spid] = []
            dt_str = f"{r.ranking_year:04d}-{r.ranking_month:02d}-{r.ranking_date:02d}"
            if not any(h.get('date') == dt_str for h in tt_histories[spid]):
                tt_histories[spid].append({"ranking": r.rank, "date": dt_str})

            if r.rank > 0:
                if r.player_id not in career_high_tt_map or r.rank < career_high_tt_map[r.player_id]["rank"]:
                    career_high_tt_map[r.player_id] = {
                        "rank": r.rank,
                        "date": dt_str
                    }

            # Active rank from latest snapshot
            hp = hp_tt_map.get(r.player_id)
            if hp:
                d_tuple = (r.ranking_year, r.ranking_month, r.ranking_date)
                target_d = latest_tt_date_m if hp.gender == 0 else latest_tt_date_f
                if d_tuple == target_d:
                    if hp.gender == 0:
                        latest_ranks_tt_m[hp.id] = (hp, r.rank, r.points or 0)
                    else:
                        latest_ranks_tt_f[hp.id] = (hp, r.rank, r.points or 0)
                elif hp.id not in (latest_ranks_tt_m if hp.gender == 0 else latest_ranks_tt_f):
                    if hp.gender == 0:
                        latest_ranks_tt_m[hp.id] = (hp, 9999, 0)
                    else:
                        latest_ranks_tt_f[hp.id] = (hp, 9999, 0)

        tt_players_export = []
        for gender_name, player_dict in [("M", latest_ranks_tt_m), ("F", latest_ranks_tt_f)]:
            sorted_tuples = sorted(player_dict.values(), key=lambda x: (x[1] if x[1] else 99999, x[0].id))
            for hp, cur_rank, cur_pts in sorted_tuples:
                full_name = f"{hp.first_name} {hp.last_name}".strip()
                old_p = legacy_tt_by_id.get(hp.id) or legacy_tt_map.get(full_name.lower())

                b_date = None
                if hp.birth_year and hp.birth_month and hp.birth_date:
                    try:
                        b_date = f"{hp.birth_year:04d}-{hp.birth_month:02d}-{hp.birth_date:02d}"
                    except Exception:
                        pass

                ch = career_high_tt_map.get(hp.id, {})
                career_high_rank = ch.get("rank") or cur_rank
                career_high_date = ch.get("date")

                item = {
                    "id": hp.id,
                    "name": full_name,
                    "country": hp.country,
                    "ranking": cur_rank,
                    "points": cur_pts,
                    "highest_ranking": career_high_rank,
                    "highest_ranking_date": career_high_date,
                    "career_high_rank": career_high_rank,
                    "career_high_date": career_high_date,
                    "birth_date": b_date,
                    "weight": old_p.weight if old_p else None,
                    "playing_style": old_p.playing_style if old_p else "Unknown",
                    "win_percentage": old_p.win_percentage if old_p else None,
                    "image_url": hp.picture or (old_p.image_url if old_p else None),
                    "source": "WTT Official",
                    "gender": gender_name,
                    "last_updated": hp.last_updated.isoformat() if hp.last_updated else None
                }
                tt_players_export.append(item)

        with open(os.path.join(OUT_DIR, 'tt_players.json'), 'w', encoding='utf-8') as f:
            json.dump(tt_players_export, f, ensure_ascii=False, indent=2)
        print(f"   Saved {os.path.join(OUT_DIR, 'tt_players.json')} ({len(tt_players_export)} TT players: {len(latest_ranks_tt_m)} Men, {len(latest_ranks_tt_f)} Women)")

        with open(os.path.join(OUT_DIR, 'tt_player_histories.json'), 'w', encoding='utf-8') as f:
            json.dump(tt_histories, f, ensure_ascii=False, indent=2)
        print(f"   Saved {os.path.join(OUT_DIR, 'tt_player_histories.json')} ({len(tt_histories)} TT players)")

        # Helper for normalizing team names between active and historical tables
        import re as _re
        import unicodedata as _ud
        def _norm_team(s: str) -> str:
            if not s: return ""
            nfkd = _ud.normalize('NFKD', s)
            no_accents = ''.join([c for c in nfkd if not _ud.combining(c)])
            cleaned = _re.sub(r'[^a-zA-Z0-9\s]', ' ', no_accents).lower()
            return ' '.join(sorted([w for w in cleaned.split() if w]))

        _TEAM_ALIASES = {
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

        def _build_hist_to_active_map(active_list, hist_list):
            active_lookup = {}
            for t in active_list:
                cat = (t.category or 'men').lower()
                k = (_norm_team(t.name), cat)
                active_lookup[k] = t.id
                for a, c in _TEAM_ALIASES.items():
                    if _norm_team(a) == k[0]:
                        active_lookup[(_norm_team(c), cat)] = t.id
                    elif _norm_team(c) == k[0]:
                        active_lookup[(_norm_team(a), cat)] = t.id
            mapping = {}
            for h in hist_list:
                cat = (h.category or 'men').lower()
                aid = active_lookup.get((_norm_team(h.name), cat))
                if aid is not None:
                    mapping[h.id] = aid
            return mapping

        # -------------------------------------------------------------
        # 4. FOOTBALL NATIONAL TEAMS & HISTORIES
        # -------------------------------------------------------------
        print("\n4. Exporting Football National Teams & Histories...")
        fb_teams = db.query(FootballNationalTeam).order_by(FootballNationalTeam.category.asc(), FootballNationalTeam.ranking.asc()).all()
        fb_hist_teams = db.query(FootballHistoricalTeam).all()
        fb_hist_to_active = _build_hist_to_active_map(fb_teams, fb_hist_teams)

        fb_histories = {}
        fb_career_high_map = {}
        fb_latest_points_map = {}
        all_fb_hist = db.query(FootballHistoricalRanking).order_by(
            FootballHistoricalRanking.ranking_year.asc(),
            FootballHistoricalRanking.ranking_month.asc(),
            FootballHistoricalRanking.ranking_date.asc()
        ).all()
        for r in all_fb_hist:
            active_id = fb_hist_to_active.get(r.team_id)
            if active_id is None:
                continue
            tid = str(active_id)
            dt_str = f"{r.ranking_year:04d}-{r.ranking_month:02d}-{r.ranking_date:02d}"
            fb_histories.setdefault(tid, []).append({"rank": r.rank, "points": r.points, "date": dt_str})
            fb_latest_points_map[active_id] = r.points
            if r.rank > 0:
                if active_id not in fb_career_high_map or r.rank < fb_career_high_map[active_id]["rank"]:
                    fb_career_high_map[active_id] = {"rank": r.rank, "date": dt_str}

        fb_export = []
        for t in fb_teams:
            ch = fb_career_high_map.get(t.id, {})
            ch_rank = ch.get("rank") or t.ranking
            ch_date = ch.get("date")
            fb_export.append({
                "id": t.id,
                "name": t.name,
                "country": t.country or t.name,
                "confederation": t.confederation,
                "founded_year": t.founded_year or 1900,
                "stadium": t.stadium,
                "manager": t.manager or "TBD",
                "nickname": t.nickname,
                "image_url": t.image_url,
                "website": t.website,
                "description": t.description,
                "ranking": t.ranking,
                "points": round(fb_latest_points_map[t.id], 2) if t.id in fb_latest_points_map and fb_latest_points_map[t.id] else None,
                "highest_ranking": ch_rank,
                "highest_ranking_date": ch_date,
                "career_high_rank": ch_rank,
                "career_high_date": ch_date,
                "category": t.category,
                "total_trophies": t.total_trophies or 0,
                "world_cup_titles": t.world_cup_titles or 0,
                "captain": t.captain or "TBD",
                "main_rivals": t.main_rivals or "Neighboring Countries",
                "honors_json": t.honors_json or {},
                "last_updated": t.last_updated.isoformat() if t.last_updated else None,
                "ranking_history": None
            })
        with open(os.path.join(OUT_DIR, 'football_national_teams.json'), 'w', encoding='utf-8') as f:
            json.dump(fb_export, f, ensure_ascii=False, indent=2)
        print(f"   Saved {os.path.join(OUT_DIR, 'football_national_teams.json')} ({len(fb_export)} Football teams)")

        with open(os.path.join(OUT_DIR, 'football_team_histories.json'), 'w', encoding='utf-8') as f:
            json.dump(fb_histories, f, ensure_ascii=False, indent=2)
        print(f"   Saved {os.path.join(OUT_DIR, 'football_team_histories.json')} ({len(fb_histories)} Football team histories)")

        # -------------------------------------------------------------
        # 5. BASKETBALL NATIONAL TEAMS & HISTORIES
        # -------------------------------------------------------------
        print("\n5. Exporting Basketball National Teams & Histories...")
        bb_teams = db.query(BasketballNationalTeam).order_by(BasketballNationalTeam.category.asc(), BasketballNationalTeam.ranking.asc()).all()
        bb_hist_teams = db.query(BasketballHistoricalTeam).all()
        bb_hist_to_active = _build_hist_to_active_map(bb_teams, bb_hist_teams)

        bb_histories = {}
        bb_career_high_map = {}
        bb_latest_points_map = {}
        all_bb_hist = db.query(BasketballHistoricalRanking).order_by(
            BasketballHistoricalRanking.ranking_year.asc(),
            BasketballHistoricalRanking.ranking_month.asc(),
            BasketballHistoricalRanking.ranking_date.asc()
        ).all()
        for r in all_bb_hist:
            active_id = bb_hist_to_active.get(r.team_id)
            if active_id is None:
                continue
            tid = str(active_id)
            dt_str = f"{r.ranking_year:04d}-{r.ranking_month:02d}-{r.ranking_date:02d}"
            bb_histories.setdefault(tid, []).append({"rank": r.rank, "points": r.points, "date": dt_str})
            bb_latest_points_map[active_id] = r.points
            if r.rank > 0:
                if active_id not in bb_career_high_map or r.rank < bb_career_high_map[active_id]["rank"]:
                    bb_career_high_map[active_id] = {"rank": r.rank, "date": dt_str}

        bb_export = []
        for t in bb_teams:
            ch = bb_career_high_map.get(t.id, {})
            ch_rank = ch.get("rank") or t.ranking
            ch_date = ch.get("date")
            bb_export.append({
                "id": t.id,
                "name": t.name,
                "country": t.country or t.name,
                "confederation": t.confederation,
                "founded_year": t.founded_year or 1900,
                "stadium": t.stadium,
                "manager": t.manager or "TBD",
                "nickname": t.nickname,
                "image_url": t.image_url,
                "website": t.website,
                "description": t.description,
                "ranking": t.ranking,
                "points": round(bb_latest_points_map[t.id], 2) if t.id in bb_latest_points_map and bb_latest_points_map[t.id] else None,
                "highest_ranking": ch_rank,
                "highest_ranking_date": ch_date,
                "career_high_rank": ch_rank,
                "career_high_date": ch_date,
                "category": t.category,
                "total_trophies": t.total_trophies or 0,
                "world_cup_titles": t.world_cup_titles or 0,
                "captain": t.captain or "TBD",
                "main_rivals": t.main_rivals or "Neighboring Countries",
                "honors_json": t.honors_json or {},
                "last_updated": t.last_updated.isoformat() if t.last_updated else None,
                "ranking_history": None
            })
        with open(os.path.join(OUT_DIR, 'basketball_national_teams.json'), 'w', encoding='utf-8') as f:
            json.dump(bb_export, f, ensure_ascii=False, indent=2)
        print(f"   Saved {os.path.join(OUT_DIR, 'basketball_national_teams.json')} ({len(bb_export)} Basketball teams)")

        with open(os.path.join(OUT_DIR, 'basketball_team_histories.json'), 'w', encoding='utf-8') as f:
            json.dump(bb_histories, f, ensure_ascii=False, indent=2)
        print(f"   Saved {os.path.join(OUT_DIR, 'basketball_team_histories.json')} ({len(bb_histories)} Basketball team histories)")

        # -------------------------------------------------------------
        # 6. BASKETBALL CLUBS
        # -------------------------------------------------------------
        print("\n6. Exporting Basketball Clubs...")
        bb_clubs = db.query(BasketballClub).all()
        bc_export = []
        for c in bb_clubs:
            ch_rank = getattr(c, 'highest_ranking', None) or getattr(c, 'career_high_rank', None) or c.ranking
            ch_date = getattr(c, 'highest_ranking_date', None) or getattr(c, 'career_high_date', None)
            if hasattr(ch_date, 'isoformat'):
                ch_date = ch_date.isoformat()
            bc_export.append({
                "id": c.id,
                "name": c.name,
                "city": c.city,
                "country": c.country,
                "league": c.league,
                "conference": c.conference,
                "founded_year": c.founded_year,
                "arena": c.arena,
                "capacity": c.capacity,
                "head_coach": c.head_coach,
                "nickname": c.nickname,
                "image_url": c.image_url,
                "website": c.website,
                "description": c.description,
                "ranking": c.ranking,
                "highest_ranking": ch_rank,
                "highest_ranking_date": ch_date,
                "career_high_rank": ch_rank,
                "career_high_date": ch_date,
                "category": c.category,
                "titles": c.titles or 0,
                "playoff_appearances": c.playoff_appearances or 0,
                "market_value": c.market_value,
                "current_season_record": c.current_season_record,
                "star_player": c.star_player,
                "owner": c.owner,
                "general_manager": c.general_manager,
                "honors_json": c.honors_json or {},
                "last_updated": c.last_updated.isoformat() if c.last_updated else None
            })
        with open(os.path.join(OUT_DIR, 'basketball_clubs.json'), 'w', encoding='utf-8') as f:
            json.dump(bc_export, f, ensure_ascii=False, indent=2)
        print(f"   Saved {os.path.join(OUT_DIR, 'basketball_clubs.json')} ({len(bc_export)} Basketball clubs)")

        # -------------------------------------------------------------
        # 7. SYNC ALL JSON ASSETS TO NEXT.JS WEB APP
        # -------------------------------------------------------------
        if os.path.exists(os.path.join(project_root, 'web')):
            import shutil
            web_target_dirs = [
                os.path.join(project_root, 'web', 'src', 'data', 'json'),
                os.path.join(project_root, 'web', 'public', 'data', 'json'),
                os.path.join(project_root, 'web', 'out', 'data', 'json'),
            ]
            print("\n7. Syncing asset caches to Next.js Web App (web/src, web/public, web/out)...")
            json_files = [f for f in os.listdir(OUT_DIR) if f.endswith('.json')]
            for target_dir in web_target_dirs:
                if os.path.exists(os.path.dirname(target_dir)):
                    os.makedirs(target_dir, exist_ok=True)
                    for jf in json_files:
                        src_path = os.path.join(OUT_DIR, jf)
                        dst_path = os.path.join(target_dir, jf)
                        shutil.copy2(src_path, dst_path)
                        print(f"   Synced -> {dst_path}")

        print("\n" + "=" * 60)
        print(f"ALL LOCAL ASSETS EXPORTED AND SYNCED IN {time.time()-t0:.2f} SECONDS!")
        print("=" * 60)

    finally:
        db.close()

if __name__ == '__main__':
    export_all()

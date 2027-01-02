"""Fetches everything the app shows from NBA.com with nba_api and writes data/rockets.json.
Run: data/.venv/bin/python data/fetch.py   (add --check to run the self-check only)"""
import json, os, re, sys, unicodedata
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

HOU, HOUSTON = 1610612745, ZoneInfo("America/Chicago")
DATA = Path(os.environ.get("TIPOFF_DATA") or Path(__file__).parent)  # an installed app cannot write beside its scripts
OUT = DATA / "rockets.json"
NOT_COUNTED = ("001", "003")  # game ids starting like this are preseason and All-Star games


ASSETS = Path(__file__).parent.parent / "assets"


def slug(name):
    """Alperen Şengün -> alperen-sengun: links a player in the data to the picture file."""
    return re.sub(r"[^a-z0-9]+", "-", unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode().lower()).strip("-")


def cutouts():
    """Turns each picture in assets/players into assets/cutouts/<slug>.png, trimmed to the player and without faint haze."""
    if not (ASSETS / "players").is_dir():
        return  # an installed app comes with its cutouts ready
    from PIL import Image
    (ASSETS / "cutouts").mkdir(exist_ok=True)
    for src in (ASSETS / "players").glob("[!.]*.*"):
        out = ASSETS / "cutouts" / f"{slug(src.stem)}.png"
        if out.exists() and out.stat().st_mtime >= src.stat().st_mtime:
            continue
        try:
            im = Image.open(src).convert("RGBA")
        except OSError:
            print("not a picture, skipped:", src.name); continue
        alpha = im.getchannel("A").point(lambda v: 0 if v < 24 else v)
        im.putalpha(alpha)
        im.crop(alpha.point(lambda v: 255 if v > 128 else 0).getbbox()).save(out)


def game_score(g):
    """Hollinger's Game Score: one number for how good a box score line was."""
    return (g["PTS"] + .4 * g["FGM"] - .7 * g["FGA"] - .4 * (g["FTA"] - g["FTM"]) + .7 * g["OREB"] + .3 * g["DREB"]
            + g["STL"] + .7 * g["AST"] + .7 * g["BLK"] - .4 * g["PF"] - g["TOV"])


def mean(rows, key):
    return round(sum(r[key] for r in rows) / len(rows), 1)


def line(rows):
    return {"id": rows[0]["PLAYER_ID"], "name": rows[0]["PLAYER_NAME"], "slug": slug(rows[0]["PLAYER_NAME"]), "games": len(rows),
            "pts": mean(rows, "PTS"), "reb": mean(rows, "REB"), "ast": mean(rows, "AST")}


def picks(logs, have=()):
    """Player of the week: best average Game Score in the 7 days up to the last game, playing at least half of them.
    Player to watch: best average Game Score over his last 5 among those other than the player
    of the week who have a cutout, or anyone if none has, and who played in either of the last two games (NBA.com's feed here has no injury list)."""
    logs = [{**g, "GS": game_score(g), "day": datetime.fromisoformat(g["GAME_DATE"]).date()} for g in logs]
    last = max(g["day"] for g in logs)
    week = [g for g in logs if g["day"] > last - timedelta(days=7)]
    by = lambda rows: {i: sorted((g for g in rows if g["PLAYER_ID"] == i), key=lambda g: g["day"], reverse=True)
                       for i in {g["PLAYER_ID"] for g in rows}}
    need = len({g["day"] for g in week}) / 2
    best = max((r for r in by(week).values() if len(r) >= need), key=lambda r: mean(r, "GS"))
    recent = sorted({g["day"] for g in logs})[-2:]
    fit = [r for r in by(logs).values() if r[0]["day"] in recent and len(r) >= 5 and r[0]["PLAYER_ID"] != best[0]["PLAYER_ID"]]
    fit = [r for r in fit if slug(r[0]["PLAYER_NAME"]) in have] or fit
    watch = max(fit, key=lambda r: mean(r[:5], "GS"), default=None)
    return ({**line(best), "from": str(last - timedelta(days=6)), "to": str(last)},
            watch and {**line(watch[:5]), "season": line(watch)})


def ten(rows):
    """The ten stats of the roster pages: points, rebounds, assists, steals, blocks, minutes, field goal %, three-point %, true shooting %, plus/minus."""
    total = lambda k: sum(r[k] for r in rows)
    share = lambda made, tried: round(100 * made / tried, 1) if tried else None
    return [*(mean(rows, k) for k in ("PTS", "REB", "AST", "STL", "BLK", "MIN")), share(total("FGM"), total("FGA")), share(total("FG3M"), total("FG3A")),
            share(total("PTS"), 2 * (total("FGA") + 0.44 * total("FTA"))), mean(rows, "PLUS_MINUS")]


def roster(squad, logs):
    """Every player with the season, the last 3, 5 and 10 games (None when they played fewer) and the last ten one by one, newest first."""
    names = {"C": "Center", "F": "Forward", "G": "Guard"}
    out = []
    for p in squad:
        own = sorted((g for g in logs if g["PLAYER_ID"] == p["PLAYER_ID"]), key=lambda g: g["GAME_DATE"], reverse=True)
        out.append({"id": p["PLAYER_ID"], "num": p["NUM"] or "", "name": p["PLAYER"], "slug": slug(p["PLAYER"]), "games": len(own), "age": int(p["AGE"]),
                    "pos": " and ".join(names.get(x, x) for x in p["POSITION"].split("-")).capitalize(), "height": p["HEIGHT"].replace("-", " ft "),
                    "seasons": 0 if p["EXP"] == "R" else int(p["EXP"]), "season": ten(own) if own else None,
                    "spans": [ten(own[:n]) if len(own) >= n else None for n in (3, 5, 10)],
                    "log": [{"day": g["GAME_DATE"][:10], "opp": g["MATCHUP"][-3:], "home": "vs." in g["MATCHUP"], "v": ten([g])} for g in own[:10]]})
    return sorted(out, key=lambda p: -(p["season"] or [-1])[0])


def check():
    g = lambda pid, day, pts: dict(PLAYER_ID=pid, PLAYER_NAME=str(pid), GAME_DATE=f"2027-01-{day:02}T00:00:00", MIN=30, PTS=pts,
                                   **dict.fromkeys("REB AST FGM FGA FTA FTM OREB DREB STL BLK PF TOV".split(), 0))
    assert slug("Alperen Şengün") == "alperen-sengun" and slug("Jabari Smith Jr.") == "jabari-smith-jr"
    logs = [g(1, d, 20) for d in range(1, 21)] + [g(2, d, 30 if d > 15 else 5) for d in range(1, 21)] + [g(3, 20, 60)]
    assert picks(logs + [g(4, d, 9) for d in range(1, 21)], {"4"})[1]["id"] == 4  # a player with a cutout comes first
    shot = lambda day, **k: {**g(7, day, 10), "PLUS_MINUS": -3, "FG3A": 0, "FG3M": 0, "MATCHUP": "HOU @ DAL", "FGM": 4, "FGA": 8, **k}
    squad = [dict(PLAYER_ID=i, PLAYER=n, NUM="7", POSITION="G-F", HEIGHT="6-7", EXP="R", AGE=23.0) for i, n in ((8, "New Man"), (7, "Old Man"))]
    old, new = roster(squad, [shot(1), shot(2, PTS=20, FG3A=4, FG3M=1, FGA=12), shot(3)])
    assert old["season"][0] == 13.3 and old["season"][6] == 42.9 and old["season"][7] == 25.0 and old["log"][0]["v"][7] is None  # no threes tried in the last game
    assert old["spans"][0] == old["season"] and old["spans"][1] is None and old["log"][1]["day"] == "2027-01-02" and old["pos"] == "Guard and forward"
    assert new["season"] is None and new["log"] == []
    week, watch = picks(logs)
    assert week["id"] == 2 and week["games"] == 7, week  # one 60-point night alone does not win the week
    assert watch["id"] == 1 and (week["from"], week["to"]) == ("2027-01-14", "2027-01-20"), watch


def fetch():
    from nba_api.stats.static import teams
    from nba_api.stats.endpoints import commonteamroster, leaguedashplayerstats, leaguestandingsv3, playergamelogs, scheduleleaguev2
    now = datetime.now(HOUSTON)
    y = now.year if now.month >= 8 else now.year - 1
    s = f"{y}-{(y + 1) % 100:02}"
    def frame(endpoint, **kw):
        table = endpoint(timeout=30, **kw).data_sets[0].get_dict()
        return [dict(zip(table["headers"], row)) for row in table["data"]]
    with ThreadPoolExecutor(5) as pool:
        jobs = [pool.submit(frame, scheduleleaguev2.ScheduleLeagueV2, season=s),
                pool.submit(frame, leaguestandingsv3.LeagueStandingsV3, season=s),
                pool.submit(frame, playergamelogs.PlayerGameLogs, season_nullable=s, team_id_nullable=HOU),
                pool.submit(frame, leaguedashplayerstats.LeagueDashPlayerStats, season=s, per_mode_detailed="PerGame"),
                pool.submit(frame, commonteamroster.CommonTeamRoster, season=s, team_id=HOU)]
        schedule, standings, logs, players, squad = (j.result() for j in jobs)
    logs = [g for g in logs if g["GAME_ID"][:3] not in NOT_COUNTED]

    games = []
    for g in schedule:
        if HOU not in (g["homeTeam_teamId"], g["awayTeam_teamId"]) or g["gameId"][:3] in NOT_COUNTED:
            continue
        home = g["homeTeam_teamId"] == HOU
        us, them = ("homeTeam", "awayTeam") if home else ("awayTeam", "homeTeam")
        start = datetime.fromisoformat(g["gameDateTimeUTC"].replace("Z", "+00:00"))
        games.append({"id": g["gameId"], "utc": start.strftime("%Y-%m-%dT%H:%M:%SZ"), "day": str(start.astimezone(HOUSTON).date()),
                      "home": home, "opp": g[f"{them}_teamTricode"], "city": g[f"{them}_teamCity"], "status": g["gameStatus"],
                      "us": g[f"{us}_score"], "them": g[f"{them}_score"], "arena": g["arenaName"], "arenaCity": g["arenaCity"],
                      "tv": g.get("nationalBroadcasters_0_broadcasterDisplay")})
    games.sort(key=lambda g: g["utc"])
    tri = {t["id"]: t["abbreviation"] for t in teams.get_teams()}
    table = [{"tri": tri[t["TeamID"]], "city": t["TeamCity"], "name": t["TeamName"], "conf": t["Conference"], "rank": t["PlayoffRank"], "w": t["WINS"], "l": t["LOSSES"],
              "gb": t["ConferenceGamesBack"], "streak": t["strCurrentStreak"].replace(" ", ""), "l10": t["L10"].strip()} for t in standings]
    table.sort(key=lambda t: (t["conf"], t["rank"]))

    upcoming = next((g for g in games if g["status"] != 3), None)
    top = lambda tri: max((p for p in players if p["TEAM_ABBREVIATION"] == tri), key=lambda p: p["PTS"], default=None)
    star = lambda p: p and {"id": p["PLAYER_ID"], "name": p["PLAYER_NAME"], "slug": slug(p["PLAYER_NAME"]), "games": p["GP"], "pts": p["PTS"], "reb": p["REB"], "ast": p["AST"],
                            "stl": p["STL"], "blk": p["BLK"], "fg": round(p["FG_PCT"] * 100, 1), "fg3": round(p["FG3_PCT"] * 100, 1)}
    have = {f.stem for f in (ASSETS / "cutouts").glob("*.png")}
    week, watch = picks(logs, have) if logs else (None, None)
    return {"updated": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "games": games, "standings": table,
            "week": week, "watch": watch, "matchup": {"us": star(top("HOU")), "them": star(top(upcoming["opp"]))} if upcoming else None,
            "roster": roster(squad, logs)}


if __name__ == "__main__":
    check()
    if "--check" not in sys.argv:
        cutouts()
        data = fetch()
        # write beside, then swap, so a failed run never damages the last good file
        tmp = OUT.with_suffix(".tmp"); tmp.write_text(json.dumps(data, ensure_ascii=False, indent=1)); os.replace(tmp, OUT)
        print("saved", len(data["games"]), "games", data["updated"])

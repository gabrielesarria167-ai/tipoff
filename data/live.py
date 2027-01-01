"""Fetches today's NBA games, and everything about a few of them, into data/live.json.
Run: data/.venv/bin/python data/live.py [game id...] [--odds]   (or --check for the self-check only)
The Rockets' game is always included. Scores and plays come from NBA.com; odds are DraftKings', from ESPN's public feed."""
import json, math, os, re, sys
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone

from fetch import DATA, HOUSTON, game_score, slug

OUT = DATA / "live.json"
ESPN = "https://site.api.espn.com/apis/site/v2/sports/basketball/nba"
CORE = "https://sports.core.api.espn.com/v2/sports/basketball/leagues/nba/events/{0}/competitions/{0}/odds"
PROPS = {"Total Points": "pts", "Total Rebounds": "reb", "Total Assists": "ast", "Total 3-Point Field Goals": "thr"}
OR_MORE = {"Points Milestones": "pts", "Rebounds Milestones": "reb", "Assists Milestones": "ast", "3-Point Field Goals Milestones": "thr"}
SHOTS = {"2pt": None, "3pt": "three-pointer", "freethrow": "free throw", "block": "block", "steal": "steal", "turnover": "turnover"}


def seconds(clock):
    """PT04M12.00S -> 252. Rounds up, so 0.9 seconds left is not shown as the end of the quarter."""
    m = re.match(r"PT(\d+)M([\d.]+)S", clock or "")
    return int(m[1]) * 60 + math.ceil(float(m[2])) if m else 0


def ordered(home, away):
    """The Rockets always come first; otherwise the away team does, as the NBA lists it."""
    return ("homeTeam", "awayTeam") if home == "HOU" else ("awayTeam", "homeTeam")


def header(g):
    a, b = ordered(g["homeTeam"]["teamTricode"], g["awayTeam"]["teamTricode"])
    side = lambda t: {"tri": t["teamTricode"], "city": t["teamCity"], "name": t["teamName"], "score": int(t["score"] or 0)}
    return {"id": g["gameId"], "utc": g["gameTimeUTC"], "status": g["gameStatus"], "postponed": g["gameStatusText"].upper().startswith(("PPD", "POSTP")),
            "period": g["period"], "clock": seconds(g["gameClock"]), "a": side(g[a]), "b": side(g[b])}


def player(p, tri):
    s = p["statistics"]
    gs = game_score({"PTS": s["points"], "FGM": s["fieldGoalsMade"], "FGA": s["fieldGoalsAttempted"], "FTM": s["freeThrowsMade"], "FTA": s["freeThrowsAttempted"],
                     "OREB": s["reboundsOffensive"], "DREB": s["reboundsDefensive"], "STL": s["steals"], "AST": s["assists"], "BLK": s["blocks"], "PF": s["foulsPersonal"], "TOV": s["turnovers"]})
    return {"id": p["personId"], "tri": tri, "first": p["firstName"], "last": p["familyName"], "slug": slug(p["name"]), "key": key(p["name"]), "on": p["oncourt"] == "1", "min": seconds(s["minutes"]) // 60,
            "pts": s["points"], "reb": s["reboundsTotal"], "ast": s["assists"], "stl": s["steals"], "blk": s["blocks"],
            "fg": f'{s["fieldGoalsMade"]}–{s["fieldGoalsAttempted"]}', "thr": s["threePointersMade"], "tpa": s["threePointersAttempted"], "gs": round(gs, 1)}


def plays(actions, home_first, n=12):
    """The latest baskets, blocks, steals and turnovers, newest first. Misses and substitutions are left out."""
    out = []
    for q in reversed(actions):
        kind, sub = q["actionType"], (q.get("subType") or "").lower()
        if kind not in SHOTS or not q.get("playerName") or q.get("shotResult") == "Missed":
            continue
        h, a = int(q["scoreHome"]), int(q["scoreAway"])
        out.append({"id": q["actionNumber"], "period": q["period"], "clock": seconds(q["clock"]), "tri": q["teamTricode"], "text": f'{q["playerName"]} {SHOTS[kind] or sub or "basket"}',
                    "score": (f"{h}–{a}" if home_first else f"{a}–{h}") if kind in ("2pt", "3pt", "freethrow") else None})
        if len(out) == n:
            break
    return out


def key(name):
    """Matches a player between NBA.com and ESPN, which do not agree on Jr. and III."""
    return re.sub(r"-(jr|sr|ii|iii|iv)$", "", slug(name))


def game_odds(o, home_first):
    """Who wins, by how much and how many points, as [name, line, decimal odds] for the team or side shown first and second."""
    now = lambda side, k: (o[side].get("current") or {}).get(k) or {}
    sides = ("homeTeamOdds", "awayTeamOdds") if home_first else ("awayTeamOdds", "homeTeamOdds")
    spread = o.get("spread")  # the home team's
    line = lambda side: None if spread is None else spread if side == "homeTeamOdds" else -spread
    both = lambda f: [f(s) for s in sides]
    total = o.get("current") or {}
    return {"win": both(lambda s: now(s, "moneyLine").get("decimal")), "spread": both(line), "spreadOdds": both(lambda s: now(s, "spread").get("decimal")),
            "total": o.get("overUnder"), "totalOdds": [(total.get(k) or {}).get("decimal") for k in ("over", "under")], "book": o["provider"]["name"].split(" - ")[0], "live": "Live" in o["provider"]["name"]}


def props(items, names):
    """One entry per player with his line and the over and under odds for each stat. ESPN lists the over first, then the
    under, without naming them; "21 or more" is the same bet as over 20.5, so it catches a pair that comes the wrong way round."""
    out, more = {}, {}
    for i in items:
        kind, ref = i["type"]["name"], (i.get("athlete") or {}).get("$ref", "")
        stat = PROPS.get(kind)
        who = names.get((re.search(r"athletes/(\d+)", ref) or [0, 0])[1])
        line, odds = (i["odds"].get("total") or {}).get("value"), (i["odds"].get("decimal") or {}).get("value")
        if who and odds and kind in OR_MORE and (n := ((i.get("current") or {}).get("target") or {}).get("value")):
            more[key(who["name"]), OR_MORE[kind], float(n)] = float(odds)
        if not (stat and who and line and odds):
            continue
        p = out.setdefault(key(who["name"]), {**who, "lines": {}})
        have = p["lines"].setdefault(stat, {"line": float(line), "odds": []})
        if have["line"] == float(line) and len(have["odds"]) < 2:
            have["odds"].append(float(odds))
    for name, p in out.items():
        p["lines"] = {k: v for k, v in p["lines"].items() if len(v["odds"]) == 2}
        for stat, l in p["lines"].items():
            same = more.get((name, stat, l["line"] + .5))
            if same and abs(l["odds"][0] - same) - abs(l["odds"][1] - same) > .05:  # closer than that, the two are as good as equal
                l["odds"].reverse()
    return [{"key": k, **p} for k, p in out.items() if p["lines"]]


def source(items):
    """ESPN adds a second, live set of odds a few minutes into a game. Before that there is only the pre-game one."""
    return next((i for i in items if "Live" in i["provider"]["name"]), next(iter(items), None))


def age(cache_control):
    """ESPN hands out the same odds for 15 minutes and says how many seconds of those are left. That gives how old they are."""
    left = re.search(r"max-age=(\d+)", cache_control or "")
    return max(0, 900 - int(left[1])) if left else 0


def web(url, aged=False):
    import requests
    r = requests.get(url, timeout=15); r.raise_for_status()
    return (r.json(), age(r.headers.get("Cache-Control"))) if aged else r.json()


def odds(g, pool):
    """Odds for one game, or None when ESPN has none. Games are matched by the two team names."""
    day = datetime.fromisoformat(g["gameTimeUTC"].replace("Z", "+00:00")).astimezone(HOUSTON).strftime("%Y%m%d")
    want = {g["homeTeam"]["teamName"], g["awayTeam"]["teamName"]}
    event = next((e for e in web(f"{ESPN}/scoreboard?dates={day}")["events"] if {c["team"]["name"] for c in e["competitions"][0]["competitors"]} == want), None)
    if not event:
        return None
    url = CORE.format(event["id"])
    sets, old = web(url, aged=True)
    item = source(sets["items"])
    if not item:
        return None
    teams = {c["team"]["id"]: g[c["homeAway"] + "Team"]["teamTricode"] for c in event["competitions"][0]["competitors"]}
    rosters = {t: pool.submit(web, f"{ESPN}/teams/{t}/roster") for t in teams}
    page = lambda n: web(f'{url}/{item["provider"]["id"]}/propBets?limit=1000' + (f"&page={n}" if n > 1 else ""), aged=True)
    first, props_old = page(1)
    items = first["items"] + [i for p, _ in pool.map(page, range(2, first["pageCount"] + 1)) for i in p["items"]]
    names = {a["id"]: {"name": a["displayName"], "tri": teams[t]} for t, r in rosters.items() for a in r.result()["athletes"]}
    return {**game_odds(item, g["homeTeam"]["teamTricode"] == "HOU"), "props": props(items, names),
            "at": (datetime.now(timezone.utc) - timedelta(seconds=max(old, props_old))).strftime("%Y-%m-%dT%H:%M:%SZ")}


def detail(game_id, g=None):
    """The box score and latest plays. None before the teams are announced."""
    from nba_api.live.nba.endpoints import boxscore, playbyplay
    try:
        box = boxscore.BoxScore(game_id, timeout=15).get_dict()["game"]
    except json.JSONDecodeError:  # NBA.com answers with a page that is not JSON until the game has data
        return None
    try:
        actions = playbyplay.PlayByPlay(game_id, timeout=15).get_dict()["game"]["actions"]
    except json.JSONDecodeError:
        actions = []
    a, b = ordered(box["homeTeam"]["teamTricode"], box["awayTeam"]["teamTricode"])
    rows = {k: [player(p, box[k]["teamTricode"]) for p in box[k]["players"] if p["played"] == "1" or p["oncourt"] == "1"] for k in (a, b)}
    best = max(rows[a] + rows[b], key=lambda p: p["gs"], default=None)
    return {**header({**box, "gameTimeUTC": box["gameTimeUTC"]}), "playersA": rows[a], "playersB": rows[b], "shining": best["id"] if best and best["gs"] > 0 else None,
            "plays": plays(actions, a == "homeTeam")}


def ours(games, season, today):
    """Today's Rockets game, or their last one on a day without."""
    now = next((g["gameId"] for g in games if "HOU" in (g["homeTeam"]["teamTricode"], g["awayTeam"]["teamTricode"])), None)
    due = next((g["id"] for g in season if g["day"] == today), None)
    return now if now and (now == due or not due) else due or next((g["id"] for g in reversed(season) if g["status"] == 3), None)


def keep(out, old):
    """Carries over what was fetched before for today's other games, so the app has something to show while it loads."""
    for g in out["games"]:
        if g["id"] not in out["details"] and (d := old.get("details", {}).get(g["id"])):
            out["details"][g["id"]] = {**d, **g}  # the players as they were, the score as it is
        if g["id"] not in out["odds"] and (o := old.get("odds", {}).get(g["id"])):
            out["odds"][g["id"]] = o
    return out


def fetch(ids, with_odds):
    from nba_api.live.nba.endpoints import scoreboard
    board = scoreboard.ScoreBoard(timeout=15).get_dict()["scoreboard"]["games"]
    season = DATA / "rockets.json"  # not there yet the first time the app runs
    season = json.loads(season.read_text())["games"] if season.exists() else []
    mine = ours(board, season, str(datetime.now(HOUSTON).date()))
    by_id = {g["gameId"]: g for g in board}
    with ThreadPoolExecutor(4) as pool, ThreadPoolExecutor(6) as inner:
        want = {i for i in ids if i in by_id and by_id[i]["gameStatus"] > 1} | ({mine} if mine else set())
        details = {i: pool.submit(detail, i) for i in want}
        lines = {i: pool.submit(odds, by_id[i], inner) for i in ids if i in by_id} if with_odds else {}
        out = {"updated": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "ours": mine, "games": [header(g) for g in board],
               "details": {i: d for i, j in details.items() if (d := j.result())}, "odds": {}}
        for i, j in lines.items():
            try:
                if o := j.result():
                    out["odds"][i] = o
            except Exception as e:  # the scores matter more than the odds: keep them when ESPN fails
                print("no odds for", i, type(e).__name__)
    return out


def check():
    assert seconds("PT04M12.00S") == 252 and seconds("PT00M00.90S") == 1 and seconds("") == 0
    act = lambda n, kind, sub="", **k: {"actionNumber": n, "actionType": kind, "subType": sub, "playerName": "Sengun", "period": 4, "clock": "PT00M32.40S", "teamTricode": "HOU", "scoreHome": "106", "scoreAway": "105", **k}
    got = plays([act(1, "2pt", "DUNK", shotResult="Made"), act(2, "2pt", "Layup", shotResult="Missed"), act(3, "rebound"), act(4, "steal")], False)
    assert [(p["text"], p["score"]) for p in got] == [("Sengun steal", None), ("Sengun dunk", "105–106")], got
    assert key("Jabari Smith Jr.") == key("Jabari Smith") and key("Alperen Şengün") == "alperen-sengun"
    bet = lambda stat, line, odd: {"type": {"name": stat}, "athlete": {"$ref": "x/athletes/7?lang=en"}, "odds": {"total": {"value": line}, "decimal": {"value": odd}}}
    got = props([bet("Total Points", "20.5", "1.90"), bet("Total Points", "20.5", "1.86"), bet("Total Rebounds", "4.5", "1.9"), {"type": {"name": "Team Total"}, "odds": {}}], {"7": {"name": "Kevin Durant", "tri": "HOU"}})
    assert got == [{"key": "kevin-durant", "name": "Kevin Durant", "tri": "HOU", "lines": {"pts": {"line": 20.5, "odds": [1.9, 1.86]}}}], got
    swapped = props([bet("Total Points", "20.5", "1.6"), bet("Total Points", "20.5", "2.3"), {**bet("Points Milestones", None, "2.25"), "current": {"target": {"value": 21}}}], {"7": {"name": "Kevin Durant", "tri": "HOU"}})
    assert swapped[0]["lines"]["pts"]["odds"] == [2.3, 1.6], swapped
    t = lambda d: {"current": {"moneyLine": {"decimal": d}, "spread": {"decimal": 1.9}}}
    got = game_odds({"homeTeamOdds": t(1.14), "awayTeamOdds": t(6.1), "spread": -13.5, "overUnder": 219.5, "provider": {"name": "DraftKings"}}, True)
    assert got["win"] == [1.14, 6.1] and got["spread"] == [-13.5, 13.5], got
    kept = keep({"games": [{"id": "1", "score": 9}, {"id": "2", "score": 3}], "details": {"2": {"new": 1}}, "odds": {}}, {"details": {"1": {"score": 5, "plays": []}, "2": {"new": 0}, "3": {}}, "odds": {"1": "o", "3": "o"}})
    assert kept["details"] == {"1": {"id": "1", "score": 9, "plays": []}, "2": {"new": 1}} and kept["odds"] == {"1": "o"}, kept
    assert age("max-age=533, stale-while-revalidate=7200") == 367 and age("max-age=900") == 0 and age(None) == 0
    sets = [{"provider": {"name": "DraftKings"}}, {"provider": {"name": "DraftKings - Live Odds"}}]
    assert source(sets) == sets[1] and source(sets[:1]) == sets[0] and source([]) is None
    season = [{"id": "1", "day": "2027-01-01", "status": 3}, {"id": "2", "day": "2027-01-03", "status": 1}]
    assert ours([], season, "2027-01-02") == "1" and ours([], season, "2027-01-03") == "2"


if __name__ == "__main__":
    check()
    if "--check" not in sys.argv:
        data = fetch([a for a in sys.argv[1:] if a.isdigit()], "--odds" in sys.argv)
        try:
            data = keep(data, json.loads(OUT.read_text()))
        except (OSError, ValueError):  # nothing saved yet, or not readable
            pass
        tmp = OUT.with_suffix(f".{os.getpid()}.tmp"); tmp.write_text(json.dumps(data, ensure_ascii=False)); os.replace(tmp, OUT)
        print("saved", len(data["games"]), "games,", len(data["details"]), "in full,", len(data["odds"]), "with odds")

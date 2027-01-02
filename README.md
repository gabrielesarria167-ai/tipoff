# Tipoff

A Mac app for Houston Rockets fans: today's game with a countdown, live scores, stats and plays, the matchup, player of the week, player to watch, the roster with every player's stats, the schedule and the standings. The countdown and the live score also sit in the menu bar.

Needs an M-series Mac with macOS 15 or later.

[See it and download it](https://gabrielesarria167-ai.github.io/tipoff/)

## Build it

You need Xcode and Python 3.13.

```bash
python3 -m venv data/.venv && data/.venv/bin/pip install -r data/requirements.txt
```

```bash
xcodebuild -project Tipoff.xcodeproj -target Tipoff -configuration Debug -arch arm64 SYMROOT="$PWD/build" build
```

```bash
open build/Debug/Tipoff.app
```

The app reads its scripts and pictures from this folder, so build it again if you move the folder.

## Make the installer

```bash
./make-installer.sh
```

This writes `build/Tipoff.dmg`, for M-series Macs. The app in it carries its own Python and pictures, and keeps its data in `~/Library/Application Support/Tipoff`. The script expects Python from python.org. The app is not registered with Apple, so a downloaded copy has to be allowed once in System Settings, under Privacy & Security.

To release a new version, raise both `MARKETING_VERSION` lines in `Tipoff.xcodeproj/project.pbxproj`, run the script, and add `build/Tipoff.dmg` to a GitHub release tagged with the same number, such as `v0.4`. Installed copies look for it every hour and show an "Update to 0.4" button, which replaces the app and opens it again.

The web page that presents the app is `docs/index.html`.

## Pictures

The player photos and team logos in `assets/` belong to their owners (the NBA, its teams and the photographers) and are here only for this fan project. They are not free to reuse. To add or change one:

- `assets/players/<Player Name>.png` (or `.webp`): a full-body photo with a transparent background. `data/fetch.py` trims it into `assets/cutouts/`, which the app shows
- `assets/heads/<player-name>.png`: a 1040 by 760 headshot with a transparent background, in small letters with dashes, such as `kevin-durant`
- `assets/logos/<TEAM>.png` (or `.svg`): a team logo, named by its three letters, such as `HOU`

## Checks

```bash
data/.venv/bin/python data/fetch.py --check && data/.venv/bin/python data/live.py --check && build/Debug/Tipoff.app/Contents/MacOS/Tipoff --check
```

## Where the data comes from

Schedule, standings, scores, stats and plays: NBA.com, through [nba_api](https://github.com/swar/nba_api). Odds: DraftKings, from ESPN's public feed, for information only. Both feeds are free but unofficial, so they can change or stop.

Tipoff is a fan project. It is not connected to the NBA, the Houston Rockets, ESPN or DraftKings.

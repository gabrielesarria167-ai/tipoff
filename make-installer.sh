#!/bin/bash
# Builds build/Tipoff.dmg: the app with its own Python, scripts and pictures, for M-series Macs.
set -euo pipefail
cd "$(dirname "$0")"
VENV=data/.venv/bin/python
HOME_PY=$($VENV -c 'import sys; print(sys.base_prefix)')   # python.org's Python framework
V=$($VENV -c 'import sys; print("python%d.%d" % sys.version_info[:2])')
SITE=data/.venv/lib/$V/site-packages
WORK=build/installer; APP=$WORK/Tipoff.app; PY=$APP/Contents/Resources/python
rm -rf "$WORK"; mkdir -p "$WORK"

xcodebuild -project Tipoff.xcodeproj -target Tipoff -configuration Release -arch arm64 SYMROOT="$PWD/build" -quiet build
ditto build/Release/Tipoff.app "$APP"
plutil -remove ProjectFolder "$APP/Contents/Info.plist"
strip -Sx "$APP/Contents/MacOS/Tipoff" 2>/dev/null   # debug info names the folders of this Mac

mkdir -p "$APP/Contents/Resources/"{data,assets} "$PY/bin" "$PY/lib"
cp data/fetch.py data/live.py "$APP/Contents/Resources/data/"
cp -R assets/cutouts assets/heads assets/logos "$APP/Contents/Resources/assets/"

cp "$HOME_PY/Resources/Python.app/Contents/MacOS/Python" "$PY/bin/python3"
cp "$HOME_PY/Python" "$PY/lib/Python"
cp "$HOME_PY"/lib/lib{ssl,crypto}.3.dylib "$PY/lib/"
rsync -a --exclude={site-packages,test,tests,idlelib,tkinter,turtledemo,ensurepip,pydoc_data,__pycache__,'config-*','_test*','xx*','_xx*','_tkinter*','_curses*','readline*','_ctypes_test*','_sqlite3*','_dbm*','_gdbm*'} "$HOME_PY/lib/$V" "$PY/lib/"
mkdir "$PY/lib/$V/site-packages"
for p in nba_api requests urllib3 idna certifi charset_normalizer; do rsync -a --exclude=__pycache__ "$SITE/$p" "$SITE/$p"-*.dist-info "$PY/lib/$V/site-packages/"; done
find "$SITE" -maxdepth 1 -name '*mypyc*.so' -exec cp {} "$PY/lib/$V/site-packages/" \;

# Keep the M-series half of each binary, and point it at the copies inside the app
find "$PY" -type f \( -name '*.so' -o -name '*.dylib' -o -name Python -o -name python3 \) -print0 | while IFS= read -r -d '' f; do
  chmod u+w "$f"
  [ "$(lipo -archs "$f")" = arm64 ] || lipo "$f" -thin arm64 -output "$f"
  otool -L "$f" | awk -v home="$HOME_PY/" 'NR > 1 && index($1, home) == 1 { print $1 }' | while read -r old; do
    install_name_tool -change "$old" "@executable_path/../lib/$(basename "$old")" "$f" 2>/dev/null
  done
  case $f in *.dylib|*/lib/Python) install_name_tool -id "@executable_path/../lib/$(basename "$f")" "$f" 2>/dev/null;; esac
  codesign -f -s - "$f" 2>/dev/null
done

# Compiled ahead, as the app must not write into itself; without the paths of this Mac
find "$PY/lib/$V" "$APP/Contents/Resources/data" -name __pycache__ -prune -exec rm -rf {} +
$VENV -m compileall -q -j 0 --invalidation-mode unchecked-hash -s "$APP/Contents/Resources" "$PY/lib/$V" "$APP/Contents/Resources/data"
codesign -f -s - "$APP" 2>/dev/null
codesign --verify --deep --strict "$APP"

ln -s /Applications "$WORK/Applications"
rm -f build/Tipoff.dmg
hdiutil create -quiet -volname Tipoff -srcfolder "$WORK" -format ULFO build/Tipoff.dmg
du -sh "$APP" build/Tipoff.dmg

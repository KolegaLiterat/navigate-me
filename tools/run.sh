#!/bin/sh
# macOS debug bundle and run the game for N seconds with a console log.
# Usage: tools/run.sh [seconds=8]. Output: "$ROOT/tools/out/run.log", exit 1 on ERROR in the log.
set -e
JAVA=/Applications/Defold.app/Contents/Resources/packages/jdk-25.0.4.1+1/bin/java
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SECS="${1:-8}"
mkdir -p "$ROOT/tools/out"; cd "$ROOT/NavigateMeDefold"
"$JAVA" -jar "$ROOT/tools/bob.jar" --variant debug --archive --platform arm64-macos --architectures arm64-macos \
  --bundle-output "$ROOT/tools/out/bundle" resolve build bundle > "$ROOT/tools/out/bundle.log" 2>&1 || { tail -20 "$ROOT/tools/out/bundle.log"; exit 1; }
# Najnowsza paczka (unika starego *.app zostawionego po zmianie title).
APP=$(ls -td "$ROOT/tools/out/bundle"/*.app 2>/dev/null | head -1)
[ -n "$APP" ] || { echo "No .app in tools/out/bundle"; exit 1; }
BIN=$(find "$APP/Contents/MacOS" -type f -perm +111 | head -1)
"$BIN" > "$ROOT/tools/out/run.log" 2>&1 &
PID=$!
sleep "$SECS"
kill $PID 2>/dev/null || true
wait $PID 2>/dev/null || true
cat "$ROOT/tools/out/run.log"
if grep -q "ERROR" "$ROOT/tools/out/run.log"; then exit 1; fi

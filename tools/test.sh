#!/bin/sh
# Pure-logic tests (game/logic, game/data) on LuaJIT, the same dialect as the engine.
# Tests: NavigateMeDefold/tests/*_test.lua. Each file is a script of assert();
# an error fails the test. Modules load as in Defold: require("game.logic.ship").
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/NavigateMeDefold"
FAIL=0; N=0
for f in tests/*_test.lua; do
  [ -e "$f" ] || { echo "No tests in NavigateMeDefold/tests/"; exit 0; }
  N=$((N + 1))
  if luajit -e 'package.path="./?.lua;"..package.path' "$f"; then echo "OK   $f"; else echo "FAIL $f"; FAIL=$((FAIL + 1)); fi
done
echo "$((N - FAIL))/$N files OK"
[ "$FAIL" -eq 0 ]

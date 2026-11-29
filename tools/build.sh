#!/bin/sh
# Headless build projektu Defold (bob.jar 1.14.0 + JDK z Defold.app).
# Usage: tools/build.sh [dodatkowe argumenty bob, np. "resolve build"]
set -e
JAVA=/Applications/Defold.app/Contents/Resources/packages/jdk-25.0.4.1+1/bin/java
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/NavigateMeDefold"
if [ $# -eq 0 ]; then set -- build; fi
exec "$JAVA" -jar "$ROOT/tools/bob.jar" --variant debug "$@"

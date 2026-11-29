#!/bin/sh
# Build release: macOS arm64 .app + HTML5 (zip) + Windows x64 (zip).
# Output: tools/out/release/navigate-me.app, tools/out/release/html5/, tools/out/release/win64/
set -e
JAVA=/Applications/Defold.app/Contents/Resources/packages/jdk-25.0.4.1+1/bin/java
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/tools/out/release"
mkdir -p "$OUT"
cd "$ROOT/NavigateMeDefold"

echo "==> Release macOS arm64"
"$JAVA" -jar "$ROOT/tools/bob.jar" --variant release --archive \
  --platform arm64-macos --architectures arm64-macos \
  --bundle-output "$OUT" resolve build bundle \
  > "$ROOT/tools/out/bundle-release-macos.log" 2>&1 \
  || { tail -30 "$ROOT/tools/out/bundle-release-macos.log"; exit 1; }
APP=$(ls -td "$OUT"/*.app 2>/dev/null | head -1)
[ -n "$APP" ] || { echo "No .app in $OUT"; exit 1; }
echo "  OK: $APP"

echo "==> Release HTML5"
HTML_OUT="$OUT/html5"
rm -rf "$HTML_OUT"
mkdir -p "$HTML_OUT"
"$JAVA" -jar "$ROOT/tools/bob.jar" --variant release --archive \
  --platform wasm-web --architectures wasm-web \
  --bundle-output "$HTML_OUT" resolve build bundle \
  > "$ROOT/tools/out/bundle-release-html5.log" 2>&1 \
  || { tail -30 "$ROOT/tools/out/bundle-release-html5.log"; exit 1; }

# Pack the HTML5 directory into a zip (itch.io).
ZIP="$OUT/navigate-me-html5.zip"
rm -f "$ZIP"
# Bob zwykle tworzy podkatalog z title projektu.
HTML_DIR=$(find "$HTML_OUT" -mindepth 1 -maxdepth 1 -type d | head -1)
if [ -n "$HTML_DIR" ]; then
  (cd "$HTML_DIR" && zip -qr "$ZIP" .)
else
  (cd "$HTML_OUT" && zip -qr "$ZIP" .)
fi
echo "  OK: $HTML_OUT"
echo "  ZIP: $ZIP"
echo "==> Release Windows x64"
WIN_OUT="$OUT/win64"
rm -rf "$WIN_OUT"
mkdir -p "$WIN_OUT"
"$JAVA" -jar "$ROOT/tools/bob.jar" --variant release --archive \
  --platform x86_64-win32 --architectures x86_64-win32 \
  --bundle-output "$WIN_OUT" resolve build bundle \
  > "$ROOT/tools/out/bundle-release-win64.log" 2>&1 \
  || { tail -30 "$ROOT/tools/out/bundle-release-win64.log"; exit 1; }
WZIP="$OUT/navigate-me-win64.zip"
rm -f "$WZIP"
(cd "$WIN_OUT" && zip -qr "$WZIP" .)
echo "  OK: $WIN_OUT"
echo "  ZIP: $WZIP"
echo "Done."

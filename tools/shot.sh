#!/bin/sh
# Uruchamia the game (tools/run.sh) i robi zrzut jej okna after N sekundach.
# Usage: tools/shot.sh [seconds=4] [file=tools/out/shot.png]
# Note: screencapture -l often fails on Metal windows — we use Quartz + Pillow.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SECS="${1:-4}"; OUT="${2:-$ROOT/tools/out/shot.png}"
mkdir -p "$ROOT/tools/out"
"$ROOT/tools/run.sh" $((SECS + 4)) > "$ROOT/tools/out/shot-run.log" 2>&1 &
RPID=$!
sleep 2; sleep "$SECS"
uv run -q --with pyobjc-framework-Quartz --with pillow python - "$OUT" <<'PY'
import sys, Quartz
from PIL import Image

out = sys.argv[1]
wid = None
# Prefer the Defold app process (owner "navigate-me"); avoid IDE windows
# whose title merely contains that string (e.g. Cursor).
for w in Quartz.CGWindowListCopyWindowInfo(Quartz.kCGWindowListOptionOnScreenOnly, 0):
    owner = str(w.get("kCGWindowOwnerName", ""))
    if owner == "navigate-me":
        wid = int(w["kCGWindowNumber"])
        break
if not wid:
    sys.stderr.write("Game window not found\n")
    sys.exit(1)

img = Quartz.CGWindowListCreateImage(
    Quartz.CGRectNull,
    Quartz.kCGWindowListOptionIncludingWindow,
    wid,
    Quartz.kCGWindowImageBoundsIgnoreFraming,
)
if img is None:
    sys.stderr.write("CGWindowListCreateImage failed\n")
    sys.exit(1)

w = Quartz.CGImageGetWidth(img)
h = Quartz.CGImageGetHeight(img)
bpr = Quartz.CGImageGetBytesPerRow(img)
data = Quartz.CGDataProviderCopyData(Quartz.CGImageGetDataProvider(img))
pil = Image.frombuffer("RGBA", (w, h), bytes(data), "raw", "BGRA", bpr, 1).convert("RGB")
if pil.width > 1600:
    ratio = 1600.0 / pil.width
    pil = pil.resize((1600, int(pil.height * ratio)), Image.LANCZOS)
pil.save(out)
print("Zrzut:", out)
PY
STATUS=$?
kill $RPID 2>/dev/null || true
wait $RPID 2>/dev/null || true
if [ "$STATUS" -ne 0 ]; then
  tail -20 "$ROOT/tools/out/shot-run.log"
  exit 1
fi
exit 0

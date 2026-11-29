#!/usr/bin/env python3
"""Drive the navigate-me window on macOS.

Launches the bundle (tools/run.sh), runs actions in design space 1920x1080
(mapped onto the window, fixed-fit plus the title bar), closes the game
and prints tools/out/run.log.

Example:
  uv run --with pyobjc-framework-Quartz --with pillow tools/play.py \\
    --shot tools/out/stage2-a.png --hold right,1.5 --shot tools/out/stage2-b.png

Actions (in argument order):
  --click X,Y           click a design point (1920x1080), Y from the bottom as in Defold
  --drag X1,Y1,X2,Y2    drag
  --hold KEY,SECONDS    hold a key (left, right, enter, ...)
  --wait SEC            pause
  --shot PATH           save the game window to PNG
"""

from __future__ import annotations

import signal
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DESIGN_W, DESIGN_H = 1920, 1080
RUN_LOG = ROOT / "tools/out/run.log"

# macOS virtual key codes
KEYCODES = {
    "shift": 56,  # left shift
    "left": 123,
    "right": 124,
    "up": 126,
    "down": 125,
    "a": 0,
    "d": 2,
    "n": 45,
    "p": 35,
    "r": 15,
    "m": 46,
    "tab": 48,
    "esc": 53,
    "space": 49,
    "s": 1,
    "enter": 36,
    "return": 36,
}


def find_window():
    import Quartz

    # Kilka okien (splash / main): bierz largest after polu.
    best = None
    best_area = 0
    for w in Quartz.CGWindowListCopyWindowInfo(Quartz.kCGWindowListOptionOnScreenOnly, 0):
        owner = str(w.get("kCGWindowOwnerName", ""))
        if owner != "navigate-me":
            continue
        bounds = dict(w["kCGWindowBounds"])
        area = float(bounds.get("Width", 0)) * float(bounds.get("Height", 0))
        if area > best_area:
            best_area = area
            best = (int(w["kCGWindowNumber"]), bounds)
    if best:
        return best
    return None, None


def design_to_global(wx: float, wy: float, bounds: dict) -> tuple[float, float]:
    """Design (0…1920, 0…1080 from the bottom) → globalne piksele (letterbox 16:9)."""
    bx, by = float(bounds["X"]), float(bounds["Y"])
    bw, bh = float(bounds["Width"]), float(bounds["Height"])
    # Title bar: when window height ≈ contents + chrome; under letterbox
    # content is wycentrowanym 16:9 w the whole bounds (IgnoreFraming = without chrome).
    cw, ch = bw, bh
    zoom = min(cw / DESIGN_W, ch / DESIGN_H)
    vw, vh = DESIGN_W * zoom, DESIGN_H * zoom
    ox = bx + (cw - vw) * 0.5
    oy = by + (ch - vh) * 0.5
    gx = ox + (wx / DESIGN_W) * vw
    gy = oy + (1.0 - wy / DESIGN_H) * vh
    return gx, gy


def click_global(x: float, y: float) -> None:
    import Quartz

    for t in (
        Quartz.kCGEventMouseMoved,
        Quartz.kCGEventLeftMouseDown,
        Quartz.kCGEventLeftMouseUp,
    ):
        ev = Quartz.CGEventCreateMouseEvent(None, t, (x, y), Quartz.kCGMouseButtonLeft)
        Quartz.CGEventPost(Quartz.kCGHIDEventTap, ev)
        time.sleep(0.02)


def drag_global(
    x1: float, y1: float, x2: float, y2: float, steps: int = 8, step_delay: float = 0.03
) -> None:
    import Quartz

    def post(t, x, y):
        ev = Quartz.CGEventCreateMouseEvent(None, t, (x, y), Quartz.kCGMouseButtonLeft)
        Quartz.CGEventPost(Quartz.kCGHIDEventTap, ev)

    post(Quartz.kCGEventMouseMoved, x1, y1)
    time.sleep(0.02)
    post(Quartz.kCGEventLeftMouseDown, x1, y1)
    time.sleep(0.04)
    for i in range(1, steps + 1):
        t = i / steps
        x = x1 + (x2 - x1) * t
        y = y1 + (y2 - y1) * t
        post(Quartz.kCGEventLeftMouseDragged, x, y)
        time.sleep(step_delay)
    post(Quartz.kCGEventLeftMouseUp, x2, y2)
    time.sleep(0.02)


def _post_key(code: int, key_down: bool, src) -> None:
    import Quartz

    ev = Quartz.CGEventCreateKeyboardEvent(src, code, key_down)
    Quartz.CGEventSetFlags(ev, 0)
    # Session tap + HID: wiarygodniej trafia w okno gry than sam HID.
    Quartz.CGEventPost(Quartz.kCGSessionEventTap, ev)
    Quartz.CGEventPost(Quartz.kCGHIDEventTap, ev)


def hold_key(name: str, seconds: float) -> None:
    """Hold a key. Shift = kCGEventFlagsChanged; others = keyDown/keyUp."""
    import Quartz

    key = name.lower().strip()
    if key not in KEYCODES:
        raise RuntimeError(f"Unsupported key: {name} (shift, left, right, n, p, r, space)")
    code = KEYCODES[key]
    src = Quartz.CGEventSourceCreate(Quartz.kCGEventSourceStateHIDSystemState)
    # Defold often needs ≥1–2 frames; do not go below 0.12 s.
    seconds = max(float(seconds), 0.12)

    if key == "shift":
        # Modyfikator: FlagsChanged, not ordinary keyDown.
        down = Quartz.CGEventCreateKeyboardEvent(src, code, True)
        Quartz.CGEventSetType(down, Quartz.kCGEventFlagsChanged)
        Quartz.CGEventSetFlags(down, Quartz.kCGEventFlagMaskShift)
        Quartz.CGEventPost(Quartz.kCGSessionEventTap, down)
        Quartz.CGEventPost(Quartz.kCGHIDEventTap, down)
        time.sleep(seconds)
        up = Quartz.CGEventCreateKeyboardEvent(src, code, False)
        Quartz.CGEventSetType(up, Quartz.kCGEventFlagsChanged)
        Quartz.CGEventSetFlags(up, 0)
        Quartz.CGEventPost(Quartz.kCGSessionEventTap, up)
        Quartz.CGEventPost(Quartz.kCGHIDEventTap, up)
    elif key == "space":
        # Spacja: HID + key code do procesu gry (sam HID bywa ignorowany).
        _post_key(code, True, src)
        subprocess.run(
            [
                "osascript",
                "-e",
                'tell application "System Events" to tell (first process whose name contains "navigate-me") '
                "to key code 49",
            ],
            check=False,
            capture_output=True,
        )
        time.sleep(max(0.15, seconds))
        _post_key(code, False, src)
    else:
        _post_key(code, True, src)
        time.sleep(seconds)
        _post_key(code, False, src)
    time.sleep(0.08)


def capture_window(wid: int, out: Path) -> None:
    import Quartz
    from PIL import Image

    img = Quartz.CGWindowListCreateImage(
        Quartz.CGRectNull,
        Quartz.kCGWindowListOptionIncludingWindow,
        wid,
        Quartz.kCGWindowImageBoundsIgnoreFraming,
    )
    if img is None:
        raise RuntimeError("CGWindowListCreateImage failed")
    w = Quartz.CGImageGetWidth(img)
    h = Quartz.CGImageGetHeight(img)
    bpr = Quartz.CGImageGetBytesPerRow(img)
    data = Quartz.CGDataProviderCopyData(Quartz.CGImageGetDataProvider(img))
    pil = Image.frombuffer("RGBA", (w, h), bytes(data), "raw", "BGRA", bpr, 1).convert("RGB")
    if pil.width > 1600:
        ratio = 1600.0 / pil.width
        pil = pil.resize((1600, int(pil.height * ratio)), Image.NEAREST)
    out.parent.mkdir(parents=True, exist_ok=True)
    pil.save(out)
    print(f"Zrzut: {out}")


def activate_game() -> None:
    subprocess.run(
        [
            "osascript",
            "-e",
            'tell application "System Events" to set frontmost of '
            'first process whose name contains "navigate-me" to true',
        ],
        check=False,
        capture_output=True,
    )


def parse_args(argv: list[str]):
    actions: list[tuple] = []
    i = 0
    boot_wait = 5.0
    max_secs = 60.0
    while i < len(argv):
        a = argv[i]
        if a == "--click" and i + 1 < len(argv):
            x_s, y_s = argv[i + 1].split(",")
            actions.append(("click", float(x_s), float(y_s)))
            i += 2
        elif a == "--drag" and i + 1 < len(argv):
            parts = argv[i + 1].split(",")
            if len(parts) != 4:
                sys.stderr.write("--drag needs X1,Y1,X2,Y2\n")
                sys.exit(2)
            actions.append(
                ("drag", float(parts[0]), float(parts[1]), float(parts[2]), float(parts[3]))
            )
            i += 2
        elif a == "--hold" and i + 1 < len(argv):
            parts = argv[i + 1].split(",")
            if len(parts) != 2:
                sys.stderr.write("--hold needs KEY,SECONDS (for example right,1.5)\n")
                sys.exit(2)
            actions.append(("hold", parts[0], float(parts[1])))
            i += 2
        elif a == "--wait" and i + 1 < len(argv):
            actions.append(("wait", float(argv[i + 1])))
            i += 2
        elif a == "--shot" and i + 1 < len(argv):
            actions.append(("shot", argv[i + 1]))
            i += 2
        elif a == "--boot-wait" and i + 1 < len(argv):
            boot_wait = float(argv[i + 1])
            i += 2
        elif a == "--max-secs" and i + 1 < len(argv):
            max_secs = float(argv[i + 1])
            i += 2
        elif a in ("-h", "--help"):
            print(__doc__)
            sys.exit(0)
        else:
            sys.stderr.write(f"Unknown argument: {a}\n")
            sys.exit(2)
    return actions, boot_wait, max_secs


def main() -> int:
    actions, boot_wait, max_secs = parse_args(sys.argv[1:])
    if not actions:
        print(__doc__)
        return 2

    # Only the exact game binary name — no -f / broad pattern (do not kill other processes).
    subprocess.run(["pkill", "-x", "navigateme"], capture_output=True)
    time.sleep(1)

    run_sh = ROOT / "tools/run.sh"
    proc = subprocess.Popen(
        [str(run_sh), str(int(max_secs))],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        cwd=str(ROOT),
    )

    deadline = time.time() + boot_wait + 90
    wid, bounds = None, None
    while time.time() < deadline:
        wid, bounds = find_window()
        # Czekaj on full okno gry (not splash ~160px).
        if wid and bounds and float(bounds.get("Width", 0)) >= 800 and float(bounds.get("Height", 0)) >= 500:
            break
        wid, bounds = None, None
        time.sleep(0.4)
    if not wid:
        proc.send_signal(signal.SIGTERM)
        sys.stderr.write("Game window not found\n")
        if RUN_LOG.exists():
            print(RUN_LOG.read_text())
        return 1

    time.sleep(max(0.5, boot_wait - 2))
    activate_game()
    time.sleep(0.3)
    wid, bounds = find_window()
    if not bounds:
        sys.stderr.write("Game window disappeared before the actions\n")
        return 1

    try:
        for act in actions:
            wid, bounds = find_window()
            if not wid:
                raise RuntimeError("Game window disappeared during the actions")
            if act[0] == "wait":
                time.sleep(act[1])
            elif act[0] == "click":
                _, x, y = act
                gx, gy = design_to_global(x, y, bounds)
                print(f"click design=({x:.0f},{y:.0f}) -> global=({gx:.0f},{gy:.0f})")
                activate_game()
                click_global(gx, gy)
                time.sleep(0.2)
            elif act[0] == "drag":
                _, x1, y1, x2, y2 = act
                g1 = design_to_global(x1, y1, bounds)
                g2 = design_to_global(x2, y2, bounds)
                print(
                    f"drag design=({x1:.0f},{y1:.0f})->({x2:.0f},{y2:.0f}) "
                    f"global=({g1[0]:.0f},{g1[1]:.0f})->({g2[0]:.0f},{g2[1]:.0f})"
                )
                activate_game()
                drag_global(g1[0], g1[1], g2[0], g2[1])
                time.sleep(0.25)
            elif act[0] == "hold":
                _, key, secs = act
                print(f"hold {key} for {max(secs, 0.12)}s")
                activate_game()
                time.sleep(0.15)
                # Klik w center okna gry — pewniejszy fokus before Space / N.
                wid, bounds = find_window()
                if bounds:
                    gx, gy = design_to_global(960, 540, bounds)
                    click_global(gx, gy)
                    time.sleep(0.12)
                    activate_game()
                    time.sleep(0.08)
                hold_key(key, secs)
            elif act[0] == "shot":
                out = Path(act[1])
                if not out.is_absolute():
                    out = ROOT / out
                activate_game()
                time.sleep(0.2)
                wid, bounds = find_window()
                if not wid:
                    raise RuntimeError("Game window disappeared before the screenshot")
                capture_window(wid, out)
    finally:
        subprocess.run(["pkill", "-x", "navigateme"], capture_output=True)
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()

    print("--- run.log ---")
    if RUN_LOG.exists():
        print(RUN_LOG.read_text())
        if "ERROR" in RUN_LOG.read_text():
            return 1
    else:
        print("(no run.log)")
    return 0


if __name__ == "__main__":
    try:
        import Quartz  # noqa: F401
        from PIL import Image  # noqa: F401
    except ImportError:
        sys.stderr.write(
            "Missing dependency. Run:\n"
            "  uv run --with pyobjc-framework-Quartz --with pillow tools/play.py ...\n"
        )
        sys.exit(1)
    raise SystemExit(main())

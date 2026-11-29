#!/usr/bin/env python3
"""Render arkusz generatora (16 segments 4×4) prawdziwymi kaflami.

GEN_VERSION=2 → tools/out/stage18-sheet-*.png
GEN_VERSION=3 → tools/out/stage18b-sheet-*.png (motywy, reach, pogrubiona trasa)
"""

from __future__ import annotations

import argparse
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TILES = ROOT / "NavigateMeDefold/assets/tiles.png"
SCALE = 2  # 30*16*2 = 960; 4 columns + captions → ≥2000 px
PAD = 10
LABEL_H = 48
CELL_GAP = 12
COLS_SHEET = 4
ROWS_SHEET = 4

LEGEND_LAND = set("#HBT=Pg")
T = lambda c, r: r * 18 + c
GRASS, GRASS2, GRASS3 = T(0, 0), T(1, 0), T(2, 0)
WATER = T(1, 2)
SH_N, SH_S, SH_E, SH_W = T(1, 1), T(1, 3), T(2, 2), T(0, 2)
SH_NW, SH_NE, SH_SW, SH_SE = T(0, 1), T(2, 1), T(0, 3), T(2, 3)
REV_NW, REV_NE, REV_SE, REV_SW = T(0, 5), T(1, 5), T(2, 5), T(3, 5)
TREE1, TREE2 = T(4, 5), T(4, 6)
ROAD_SOLO = T(0, 6)
ROAD_H_L, ROAD_H_MID, ROAD_H_R = T(1, 6), T(2, 6), T(3, 6)
ROAD_V_TOP, ROAD_V_MID, ROAD_V_BOT = T(0, 7), T(0, 8), T(0, 9)
ROAD_PLAZA = {
    "nw": T(1, 7),
    "n": T(2, 7),
    "ne": T(3, 7),
    "w": T(1, 8),
    "c": T(2, 8),
    "e": T(3, 8),
    "sw": T(1, 9),
    "s": T(2, 9),
    "se": T(3, 9),
}
HOUSE, HALL = T(8, 0), T(9, 0)


def road_tile(n: bool, e: bool, s: bool, w: bool) -> int:
    if not (n or e or s or w):
        return ROAD_SOLO
    if not n and not s:
        if e and w:
            return ROAD_H_MID
        return ROAD_H_L if e else ROAD_H_R
    if not e and not w:
        if n and s:
            return ROAD_V_MID
        return ROAD_V_TOP if s else ROAD_V_BOT
    if n and e and s and w:
        return ROAD_PLAZA["c"]
    if e and w and s and not n:
        return ROAD_PLAZA["n"]
    if e and w and n and not s:
        return ROAD_PLAZA["s"]
    if n and s and e and not w:
        return ROAD_PLAZA["w"]
    if n and s and w and not e:
        return ROAD_PLAZA["e"]
    if e and s and not n and not w:
        return ROAD_PLAZA["nw"]
    if w and s and not n and not e:
        return ROAD_PLAZA["ne"]
    if e and n and not s and not w:
        return ROAD_PLAZA["sw"]
    if w and n and not s and not e:
        return ROAD_PLAZA["se"]
    return ROAD_SOLO


def grass_variant(x: int, y: int) -> int:
    if (x + y) % 7 == 0:
        return GRASS2
    if (x * 3 + y * 5) % 11 == 0:
        return GRASS3
    return GRASS


def shore_tile(land: list[list[bool]], x: int, y: int, cols: int, rows: int) -> int:
    def L(xx, yy):
        if not (0 <= xx < cols and 0 <= yy < rows):
            return True
        return land[yy][xx]

    n, s, e, w = L(x, y + 1), L(x, y - 1), L(x + 1, y), L(x - 1, y)
    if (n and s) or (e and w):
        return WATER
    if n and w:
        return SH_NW
    if n and e:
        return SH_NE
    if s and w:
        return SH_SW
    if s and e:
        return SH_SE
    if n:
        return SH_N
    if s:
        return SH_S
    if w:
        return SH_W
    if e:
        return SH_E
    nw, ne, sw, se = L(x - 1, y + 1), L(x + 1, y + 1), L(x - 1, y - 1), L(x + 1, y - 1)
    hits = [(nw, REV_NW), (ne, REV_NE), (se, REV_SE), (sw, REV_SW)]
    found = [t for hit, t in hits if hit]
    return found[0] if len(found) == 1 else WATER


def dump_segments(seed: int, tag: str, gen_version: int = 2) -> Path:
    out = ROOT / f"tools/out/_gen_sheet_{tag}.txt"
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["luajit", "tools/gen_sheet.lua", str(seed), tag, str(out), str(gen_version)],
        cwd=ROOT,
        check=True,
    )
    return out


def parse_dump(path: Path) -> list[dict]:
    lines = path.read_text().splitlines()
    segs: list[dict] = []
    i = 0
    cols = rows = 30
    while i < len(lines):
        parts = lines[i].split()
        if not parts:
            i += 1
            continue
        if parts[0] == "GRID":
            cols, rows = int(parts[1]), int(parts[2])
            i += 1
            continue
        if parts[0] == "GEN" or parts[0] == "SEED":
            i += 1
            continue
        if parts[0] != "SEG":
            i += 1
            continue
        meta = {
            "n": int(parts[1]),
            "narrow": 0.0,
            "hops": 0,
            "breath": False,
            "dead": None,
            "route": [],
            "deco": {},
            "motifs": [],
            "bounds": [],
            "reach": None,
            "red": 0,
            "cost": 0,
            "budget": 0.0,
            "rocks": [],
            "whirls": [],
            "currents": [],
            "pickup": None,
        }
        for p in parts[2:]:
            if p.startswith("narrow="):
                meta["narrow"] = float(p.split("=", 1)[1])
            elif p.startswith("hops="):
                meta["hops"] = int(p.split("=", 1)[1])
            elif p.startswith("breath="):
                meta["breath"] = p.split("=", 1)[1] == "1"
            elif p.startswith("red="):
                meta["red"] = int(p.split("=", 1)[1])
            elif p.startswith("cost="):
                meta["cost"] = int(float(p.split("=", 1)[1]))
            elif p.startswith("budget="):
                meta["budget"] = float(p.split("=", 1)[1])
        i += 1
        if i < len(lines) and lines[i].startswith("MOTIFS"):
            for tok in lines[i].split()[1:]:
                name, _, flip = tok.partition(":")
                meta["motifs"].append((name, flip == "1"))
            i += 1
        if i < len(lines) and lines[i].startswith("BOUNDS"):
            meta["bounds"] = [int(x) for x in lines[i].split()[1:]]
            i += 1
        if i < len(lines) and lines[i].startswith("DEAD"):
            _, x, y = lines[i].split()
            meta["dead"] = (float(x), float(y))
            i += 1
        def _num_line(s: str) -> bool:
            return bool(s) and (s[0].isdigit() or s[0] == "-")

        if i < len(lines) and lines[i] == "ROCKS":
            i += 1
            while i < len(lines) and _num_line(lines[i]):
                x, y, r = lines[i].split()
                meta["rocks"].append((float(x), float(y), float(r)))
                i += 1
        if i < len(lines) and lines[i] == "WHIRLS":
            i += 1
            while i < len(lines) and _num_line(lines[i]):
                x, y, r = lines[i].split()
                meta["whirls"].append((float(x), float(y), float(r)))
                i += 1
        if i < len(lines) and lines[i] == "CURRENTS":
            i += 1
            while i < len(lines) and _num_line(lines[i]):
                x1, x2, vy = lines[i].split()
                meta["currents"].append((float(x1), float(x2), float(vy)))
                i += 1
        if i < len(lines) and lines[i].startswith("PICKUP"):
            _, x, y = lines[i].split()
            meta["pickup"] = (float(x), float(y))
            i += 1
        assert lines[i] == "LAND"
        i += 1
        land = []
        for _ in range(rows):
            row = [ch == "1" for ch in lines[i].strip()]
            land.append(row)
            i += 1
        meta["land"] = land
        assert lines[i] == "DECO"
        i += 1
        while i < len(lines) and lines[i] not in ("ROUTE", "REACH"):
            tx, ty, ch = lines[i].split()
            meta["deco"][(int(tx), int(ty))] = ch
            i += 1
        if i < len(lines) and lines[i] == "REACH":
            i += 1
            reach = []
            for _ in range(rows):
                reach.append([int(ch) for ch in lines[i].strip()])
                i += 1
            meta["reach"] = reach
        assert lines[i] == "ROUTE"
        i += 1
        while i < len(lines) and lines[i] != "ENDSEG":
            x, y = lines[i].split()
            meta["route"].append((float(x), float(y)))
            i += 1
        assert lines[i] == "ENDSEG"
        i += 1
        meta["cols"] = cols
        meta["rows"] = rows
        segs.append(meta)
    return segs


def render_seg(sheet, seg: dict):
    from PIL import Image, ImageDraw, ImageFont

    cols, rows = seg["cols"], seg["rows"]
    land = seg["land"]
    chars = seg["deco"]
    deco: dict[tuple[int, int], int] = {}
    for (x, y), ch in chars.items():
        if ch == "H":
            deco[(x, y)] = HOUSE
        elif ch == "B":
            deco[(x, y)] = HALL
        elif ch == "T":
            deco[(x, y)] = TREE1 if (x + y) % 2 == 0 else TREE2

    def is_road(x: int, y: int) -> bool:
        return chars.get((x, y)) == "="

    for (x, y), ch in chars.items():
        if ch == "=":
            deco[(x, y)] = road_tile(
                is_road(x, y + 1),
                is_road(x + 1, y),
                is_road(x, y - 1),
                is_road(x - 1, y),
            )

    tw = cols * 16 * SCALE
    th = rows * 16 * SCALE
    img = Image.new("RGBA", (tw, th + LABEL_H), (8, 10, 18, 255))

    def blit(idx: int, gx: int, gy: int):
        col, row = idx % 18, idx // 18
        tile = sheet.crop((col * 17, row * 17, col * 17 + 16, row * 17 + 16))
        tile = tile.resize((16 * SCALE, 16 * SCALE), Image.NEAREST)
        py = (rows - 1 - gy) * 16 * SCALE
        img.alpha_composite(tile.convert("RGBA"), (gx * 16 * SCALE, py))

    for y in range(rows):
        for x in range(cols):
            if land[y][x]:
                blit(grass_variant(x, y), x, y)
            else:
                blit(shore_tile(land, x, y, cols, rows), x, y)
    for (x, y), t in deco.items():
        if 0 <= x < cols and 0 <= y < rows and land[y][x]:
            blit(t, x, y)

    draw = ImageDraw.Draw(img)
    # Overlay reach (gen3): 1=grey, 2=red.
    if seg.get("reach"):
        ov = Image.new("RGBA", (tw, th), (0, 0, 0, 0))
        od = ImageDraw.Draw(ov)
        tpx = 16 * SCALE
        for ty in range(rows):
            for tx in range(cols):
                code = seg["reach"][ty][tx]
                if code == 0:
                    continue
                # land dump: ty=0 bottom; on obrazie y grows w bottom from the top
                y0 = (rows - 1 - ty) * tpx
                box = (tx * tpx, y0, (tx + 1) * tpx - 1, y0 + tpx - 1)
                if code == 1:
                    od.rectangle(box, fill=(20, 20, 30, 150))
                else:
                    od.rectangle(box, fill=(255, 40, 40, 110))
        img.alpha_composite(ov)
        draw = ImageDraw.Draw(img)

    # Styki motifs
    for b in seg.get("bounds") or []:
        if b >= cols:
            continue
        x = b * 16 * SCALE
        for y in range(0, th, 24):
            draw.line((x, y, x, y + 12), fill=(255, 255, 255, 200), width=2)

    # Yellow polyline route (gen3: ≥3 px).
    pts = []
    for x, y in seg["route"]:
        px = x * SCALE
        py = (rows * 16 - y) * SCALE
        pts.append((px, py))
    route_w = 3 if seg.get("motifs") else max(2, SCALE)
    if len(pts) >= 2:
        draw.line(pts, fill=(255, 220, 40, 220), width=route_w)
    if seg["dead"]:
        dx, dy = seg["dead"]
        cx = dx * SCALE
        cy = (rows * 16 - dy) * SCALE
        r = 5 * SCALE
        draw.ellipse((cx - r, cy - r, cx + r, cy + r), outline=(255, 80, 80, 255), width=2)
        draw.line((cx - r, cy - r, cx + r, cy + r), fill=(255, 80, 80, 255), width=2)
        draw.line((cx - r, cy + r, cx + r, cy - r), fill=(255, 80, 80, 255), width=2)

    # Przeszkody: rocks (circles), whirls (rings), currents (arrows), pickups (yellow romby).
    for x, y, rr in seg.get("rocks") or []:
        cx, cy = x * SCALE, (rows * 16 - y) * SCALE
        rad = max(3, rr * SCALE * 0.55)
        draw.ellipse((cx - rad, cy - rad, cx + rad, cy + rad), fill=(90, 95, 105, 230), outline=(40, 42, 48, 255))
    for x, y, R in seg.get("whirls") or []:
        cx, cy = x * SCALE, (rows * 16 - y) * SCALE
        rad = max(6, R * SCALE * 0.45)
        draw.ellipse((cx - rad, cy - rad, cx + rad, cy + rad), outline=(120, 200, 255, 230), width=2)
        draw.ellipse((cx - rad * 0.35, cy - rad * 0.35, cx + rad * 0.35, cy + rad * 0.35), outline=(180, 230, 255, 200), width=1)
    for x1, x2, vy in seg.get("currents") or []:
        mid_x = (x1 + x2) * 0.5 * SCALE
        y0 = 8 * SCALE
        y1 = th - 8 * SCALE
        draw.line((x1 * SCALE, y0, x1 * SCALE, y1), fill=(80, 160, 220, 120), width=1)
        draw.line((x2 * SCALE, y0, x2 * SCALE, y1), fill=(80, 160, 220, 120), width=1)
        ay = th * 0.5
        ah = 14 * SCALE if vy >= 0 else -14 * SCALE
        draw.line((mid_x, ay - ah, mid_x, ay + ah), fill=(100, 200, 255, 220), width=2)
        draw.polygon(
            [(mid_x - 5 * SCALE, ay + ah * 0.55), (mid_x + 5 * SCALE, ay + ah * 0.55), (mid_x, ay + ah)],
            fill=(100, 200, 255, 220),
        )
    if seg.get("pickup"):
        px, py = seg["pickup"]
        cx, cy = px * SCALE, (rows * 16 - py) * SCALE
        s = 6 * SCALE
        draw.polygon([(cx, cy - s), (cx + s, cy), (cx, cy + s), (cx - s, cy)], fill=(255, 210, 40, 240), outline=(255, 255, 180, 255))

    if seg.get("motifs"):
        names = " + ".join(n + ("↕" if fl else "") for n, fl in seg["motifs"])
        label = f"n={seg['n']}"
        if seg["breath"]:
            label += "  BREATH"
        nr = len(seg.get("rocks") or [])
        nw = len(seg.get("whirls") or [])
        nc = len(seg.get("currents") or [])
        npk = 1 if seg.get("pickup") else 0
        label += f"  koszt {seg['cost']}/B {seg['budget']:.1f}  unreachable cells {seg['red']}"
        label += f"  R{nr}W{nw}C{nc}P{npk}  {names}"
    else:
        label = f"n={seg['n']}  narrow={seg['narrow']:.1f}k  hops={seg['hops']}"
        if seg["breath"]:
            label += "  breath"
        if seg["dead"]:
            label += "  bay"
    draw.text((4, th + 4), label, fill=(255, 235, 140, 255))
    return img


def main() -> None:
    from PIL import Image

    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, required=True)
    ap.add_argument("--tag", default="a")
    ap.add_argument("--out", default=None)
    ap.add_argument("--gen", type=int, default=2, help="GEN_VERSION (2 or 3)")
    args = ap.parse_args()
    default_out = (
        f"tools/out/stage19-sheet-{args.tag}.png"
        if args.gen == 3
        else f"tools/out/stage18-sheet-{args.tag}.png"
    )
    out_path = ROOT / (args.out or default_out)

    dump = dump_segments(args.seed, args.tag, args.gen)
    segs = parse_dump(dump)
    if len(segs) != 16:
        raise SystemExit(f"expected 16 segments, got {len(segs)}")

    sheet = Image.open(TILES).convert("RGBA")
    cells = [render_seg(sheet, s) for s in segs]
    cell_w = max(c.size[0] for c in cells) + CELL_GAP
    cell_h = max(c.size[1] for c in cells) + CELL_GAP
    out_w = COLS_SHEET * cell_w + PAD
    out_h = ROWS_SHEET * cell_h + PAD
    out = Image.new("RGBA", (out_w, out_h), (6, 8, 14, 255))
    for i, cell in enumerate(cells):
        r, c = divmod(i, COLS_SHEET)
        out.alpha_composite(cell, (PAD + c * cell_w, PAD + r * cell_h))
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out.save(out_path)
    print(f"Wrote {out_path} ({out.size[0]}x{out.size[1]})")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Render arkusz templates → tools/out/stage16-templates.png / stage16d-templates.png."""

from __future__ import annotations

import argparse
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TILES = ROOT / "NavigateMeDefold/assets/tiles.png"
EMISSIVE = ROOT / "NavigateMeDefold/assets/tiles_emissive.png"
SCALE = 3
PAD = 8
LABEL_H = 14
COLS_SHEET = 5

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


def load_templates() -> list[dict]:
    tmp = ROOT / "tools/out/_dump_templates.lua"
    tmp.parent.mkdir(parents=True, exist_ok=True)
    tmp.write_text(
        'package.path = "NavigateMeDefold/?.lua;" .. package.path\n'
        'local t = require("game.logic.templates")\n'
        "for _, e in ipairs(t.raw_list()) do\n"
        '  print("ID", e.id, e.kind, e.w, e.h)\n'
        "  for _, line in ipairs(e.grid) do\n"
        '    print("G", line)\n'
        "  end\n"
        '  print("END")\n'
        "end\n"
    )
    r = subprocess.run(
        ["luajit", str(tmp)],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
    )
    items: list[dict] = []
    cur = None
    for line in r.stdout.splitlines():
        parts = line.split()
        if not parts:
            continue
        if parts[0] == "ID" and len(parts) >= 5:
            cur = {"id": parts[1], "kind": parts[2], "w": int(parts[3]), "h": int(parts[4]), "grid": []}
            items.append(cur)
        elif parts[0] == "G" and cur is not None:
            cur["grid"].append(line.split(None, 1)[1])
        elif parts[0] == "END":
            cur = None
    if not items:
        raise RuntimeError(f"no templates parsed; stderr={r.stderr!r} out={r.stdout[:200]!r}")
    return items


def shore_tile(land: list[list[bool]], x: int, y: int, cols: int, rows: int) -> int:
    def L(xx, yy):
        if not (0 <= xx < cols and 0 <= yy < rows):
            return False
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


def render_one(sheet, emissive, tmpl: dict, with_emissive: bool):
    from PIL import Image, ImageDraw

    gw, gh = tmpl["w"], tmpl["h"]
    cols, rows = gw + 2, gh + 2
    land = [[False] * cols for _ in range(rows)]
    chars: dict[tuple[int, int], str] = {}
    deco: dict[tuple[int, int], int] = {}
    lights: dict[tuple[int, int], int] = {}
    rocks: list[tuple[int, int]] = []
    for r, line in enumerate(tmpl["grid"]):
        for c, ch in enumerate(line):
            tx, ty = c + 1, (gh - 1 - r) + 1
            if ch in LEGEND_LAND:
                land[ty][tx] = True
                chars[(tx, ty)] = ch
                if ch == "H":
                    deco[(tx, ty)] = HOUSE
                    lights[(tx, ty)] = HOUSE
                elif ch == "B":
                    deco[(tx, ty)] = HALL
                    lights[(tx, ty)] = HALL
                elif ch == "T":
                    deco[(tx, ty)] = TREE1 if (tx + ty) % 2 == 0 else TREE2
            elif ch == "R":
                rocks.append((tx, ty))

    def is_road(x: int, y: int) -> bool:
        return chars.get((x, y)) == "="

    for (x, y), ch in chars.items():
        if ch == "=":
            n, e, s, w = (
                is_road(x, y + 1),
                is_road(x + 1, y),
                is_road(x, y - 1),
                is_road(x - 1, y),
            )
            deco[(x, y)] = road_tile(n, e, s, w)

    tw = cols * 16 * SCALE
    th = rows * 16 * SCALE + LABEL_H
    img = Image.new("RGBA", (tw, th), (12, 14, 22, 255))

    def blit(base, idx: int, gx: int, gy: int):
        col, row = idx % 18, idx // 18
        tile = base.crop((col * 17, row * 17, col * 17 + 16, row * 17 + 16))
        tile = tile.resize((16 * SCALE, 16 * SCALE), Image.NEAREST)
        py = (rows - 1 - gy) * 16 * SCALE
        img.alpha_composite(tile.convert("RGBA"), (gx * 16 * SCALE, py))

    for y in range(rows):
        for x in range(cols):
            if land[y][x]:
                blit(sheet, grass_variant(x, y), x, y)
            else:
                blit(sheet, shore_tile(land, x, y, cols, rows), x, y)
    for (x, y), t in deco.items():
        blit(sheet, t, x, y)
    if with_emissive and emissive is not None:
        for (x, y), t in lights.items():
            blit(emissive, t, x, y)

    draw = ImageDraw.Draw(img)
    for x, y in rocks:
        cx = x * 16 * SCALE + 8 * SCALE
        cy = (rows - 1 - y) * 16 * SCALE + 8 * SCALE
        rr = 5 * SCALE
        draw.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=(70, 75, 85, 255))

    label = f"{tmpl['id']} [{tmpl['kind']}] {gw}x{gh}"
    draw.text((2, th - LABEL_H + 1), label, fill=(255, 235, 140, 255))
    return img


def main() -> None:
    from PIL import Image

    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="tools/out/stage16-templates.png")
    ap.add_argument("--emissive", action="store_true", help="Apply layer emisji")
    args = ap.parse_args()
    out_path = ROOT / args.out

    items = load_templates()
    sheet = Image.open(TILES).convert("RGBA")
    emissive = Image.open(EMISSIVE).convert("RGBA") if args.emissive else None
    cells = [render_one(sheet, emissive, t, args.emissive) for t in items]
    cell_w = max(c.size[0] for c in cells) + PAD
    cell_h = max(c.size[1] for c in cells) + PAD
    rows = (len(cells) + COLS_SHEET - 1) // COLS_SHEET
    out = Image.new("RGBA", (COLS_SHEET * cell_w + PAD, rows * cell_h + PAD), (8, 10, 18, 255))
    for i, cell in enumerate(cells):
        r, c = divmod(i, COLS_SHEET)
        out.alpha_composite(cell, (PAD + c * cell_w, PAD + r * cell_h))
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out.save(out_path)
    print(f"Wrote {out_path} ({out.size[0]}x{out.size[1]}, {len(items)} templates)")


if __name__ == "__main__":
    main()

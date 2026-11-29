#!/usr/bin/env python3
"""Z tiles.png → tiles_emissive.png (only okna buildings) + preview stage16d-emissive-atlas.png."""

from __future__ import annotations

import math
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TILES = ROOT / "NavigateMeDefold/assets/tiles.png"
OUT_EMISSIVE = ROOT / "NavigateMeDefold/assets/tiles_emissive.png"
OUT_PREVIEW = ROOT / "tools/out/stage16d-emissive-atlas.png"

TILE = 16
SPACING = 1
STRIDE = TILE + SPACING
COLS = 18
# Grey buildings row 0, columns 8–15 (HOUSE=8, HALL=9 in autotile.lua).
BUILDING_COLS = range(8, 16)
BUILDING_ROW = 0

# BLD_LIGHT_COLOR (0.78, 0.42, 0.08) — bursztyn ciemniejszy than tory.
AMBER = (255, 170, 50)
WINDOW_A = 1.0
GLOW_R = 3
GLOW_A_MAX = 0.14  # streaks around okien (half relative to 17d)


def tile_origin(col: int, row: int) -> tuple[int, int]:
    return col * STRIDE, row * STRIDE


def is_window_pixel(p: tuple[int, ...]) -> bool:
    """Window = nearly white pixels inside the solid (not outline / roof)."""
    if len(p) > 3 and p[3] < 200:
        return False
    r, g, b = p[0], p[1], p[2]
    return min(r, g, b) >= 240 and (r + g + b) >= 720


def main() -> None:
    from PIL import Image, ImageDraw, ImageFont

    src = Image.open(TILES).convert("RGBA")
    w, h = src.size
    rows = (h + SPACING) // STRIDE
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))

    for col in BUILDING_COLS:
        ox, oy = tile_origin(col, BUILDING_ROW)
        windows: list[tuple[int, int]] = []
        for ly in range(TILE):
            for lx in range(TILE):
                p = src.getpixel((ox + lx, oy + ly))
                if is_window_pixel(p):
                    # Skip the tile edge (outline).
                    if lx <= 0 or ly <= 0 or lx >= TILE - 1 or ly >= TILE - 1:
                        continue
                    windows.append((lx, ly))

        # Glow 2–3 px wpieczona w tile (alfa ≤ 0.25), potem core okna.
        glow = [[0.0] * TILE for _ in range(TILE)]
        for wx, wy in windows:
            for dy in range(-GLOW_R, GLOW_R + 1):
                for dx in range(-GLOW_R, GLOW_R + 1):
                    x, y = wx + dx, wy + dy
                    if x < 0 or y < 0 or x >= TILE or y >= TILE:
                        continue
                    dist = math.hypot(dx, dy)
                    if dist > GLOW_R:
                        continue
                    fall = (1.0 - dist / GLOW_R) ** 2
                    glow[y][x] = max(glow[y][x], fall * GLOW_A_MAX)

        for y in range(TILE):
            for x in range(TILE):
                a = glow[y][x]
                if a > 0.001:
                    out.putpixel(
                        (ox + x, oy + y),
                        (AMBER[0], AMBER[1], AMBER[2], max(1, int(round(a * 255)))),
                    )
        for wx, wy in windows:
            out.putpixel(
                (ox + wx, oy + wy),
                (AMBER[0], AMBER[1], AMBER[2], max(1, int(round(WINDOW_A * 255)))),
            )

    OUT_EMISSIVE.parent.mkdir(parents=True, exist_ok=True)
    out.save(OUT_EMISSIVE)
    print(f"Wrote {OUT_EMISSIVE} ({w}x{h})")

    # Preview: tiles | emissive ×4 on ciemnym tle, z numerami tiles.
    scale = 4
    pad = 8
    label_h = 12
    cell = TILE * scale
    gap = 6
    sheet_w = COLS * cell + (COLS - 1) * gap
    sheet_h = rows * (cell + label_h) + (rows - 1) * gap
    preview = Image.new("RGBA", (pad * 3 + sheet_w * 2, pad * 2 + sheet_h), (10, 12, 18, 255))

    def blit_sheet(base: Image.Image, left: int) -> None:
        draw = ImageDraw.Draw(preview)
        try:
            font = ImageFont.load_default()
        except Exception:
            font = None
        for row in range(rows):
            for col in range(COLS):
                ox, oy = tile_origin(col, row)
                tile = base.crop((ox, oy, ox + TILE, oy + TILE))
                tile = tile.resize((cell, cell), Image.NEAREST)
                px = left + col * (cell + gap)
                py = pad + row * (cell + label_h + gap)
                # background tile
                draw.rectangle((px, py, px + cell - 1, py + cell - 1), fill=(6, 8, 14, 255))
                preview.alpha_composite(tile.convert("RGBA"), (px, py))
                idx = row * COLS + col
                draw.text((px + 1, py + cell + 1), str(idx), fill=(200, 210, 230, 255), font=font)

    blit_sheet(src, pad)
    blit_sheet(out, pad * 2 + sheet_w)
    OUT_PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    preview.save(OUT_PREVIEW)
    print(f"Wrote {OUT_PREVIEW} ({preview.size[0]}x{preview.size[1]})")


if __name__ == "__main__":
    main()

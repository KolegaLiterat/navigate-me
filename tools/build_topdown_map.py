#!/usr/bin/env python3
"""Generate water.tilemap + land.tilemap and an optional map-preview.png.

Version 2: open sea, shore band at the top and bottom (1–2 tiles),
port on the right edge in the middle (short channel with a pier), left = sea.
Autotiling: tiles shore to tiles WODY z a shore rim.
Uruchomienie:
  uv run --with pillow tools/build_topdown_map.py --preview
"""

from __future__ import annotations

import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_WATER = ROOT / "NavigateMeDefold/assets/water.tilemap"
OUT_LAND = ROOT / "NavigateMeDefold/assets/land.tilemap"
OUT_MAP_LUA = ROOT / "NavigateMeDefold/game/data/map.lua"
OUT_PREVIEW = ROOT / "tools/out/map-preview.png"
TILESET_DST = ROOT / "NavigateMeDefold/assets/tiles.png"
TILESET_SRC = ROOT / "assets/tilemaps/game_tilemap.png"

COLS, ROWS = 30, 17
TILE_PX = 16
STEP = 17

# Port: channel 2 tiles high (y=7,8), short from the right (x=25..29)
CHANNEL_YS = (7, 8)
CHANNEL_X0 = 25  # entry from morza
CHANNEL_X1 = 29  # prawa edge inclusive

# Masts on land above/under the channel, spacing ≈100 px
# world = tx*16+8, ty*16+8 → (28,5)=(456,88), (28,11)=(456,184) → Δy=96
MAST_TILES = ((28, 5), (28, 11))  # south, north


def T(c: int, r: int) -> int:
    return r * 18 + c


GRASS, GRASS2, GRASS3 = T(0, 0), T(1, 0), T(2, 0)
WATER = T(1, 2)
SH_NW, SH_N, SH_NE = T(0, 1), T(1, 1), T(2, 1)
SH_W, SH_E = T(0, 2), T(2, 2)
SH_SW, SH_S, SH_SE = T(0, 3), T(1, 3), T(2, 3)
REV_NW, REV_NE = T(0, 5), T(1, 5)
REV_SE, REV_SW = T(2, 5), T(3, 5)
PIER = T(4, 7)
TREE1, TREE2 = T(4, 5), T(4, 6)
ROAD_H = T(2, 6)
HOUSE, HALL = T(8, 0), T(9, 0)


def in_bounds(x: int, y: int) -> bool:
    return 0 <= x < COLS and 0 <= y < ROWS


def build_land_mask() -> list[list[bool]]:
    """Shore top/bottom 2 tiles; right-hand band with channel; left = sea."""
    land = [[False] * COLS for _ in range(ROWS)]
    ch_ys = set(CHANNEL_YS)

    # Dolny i top band shore
    for y in (0, 1, ROWS - 2, ROWS - 1):
        for x in range(COLS):
            land[y][x] = True

    # Right-hand land band (port), with the channel cut out
    for y in range(2, ROWS - 2):
        for x in range(27, COLS):
            if y in ch_ys and x >= CHANNEL_X0:
                land[y][x] = False
            else:
                land[y][x] = True

    # Light "arms" at the channel mouth (capes ~1 tile left)
    for y in (5, 6, 9, 10):
        land[y][26] = True

    return land


def is_land(land: list[list[bool]], x: int, y: int) -> bool:
    if not in_bounds(x, y):
        return False
    return land[y][x]


def shore_tile_for_water(land: list[list[bool]], x: int, y: int) -> int:
    """Water tile: edge or interior (1,2)."""
    n = is_land(land, x, y + 1)
    s = is_land(land, x, y - 1)
    e = is_land(land, x + 1, y)
    w = is_land(land, x - 1, y)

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

    nw = is_land(land, x - 1, y + 1)
    ne = is_land(land, x + 1, y + 1)
    sw = is_land(land, x - 1, y - 1)
    se = is_land(land, x + 1, y - 1)
    diags = [(nw, REV_NW), (ne, REV_NE), (se, REV_SE), (sw, REV_SW)]
    hits = [tile for hit, tile in diags if hit]
    if len(hits) == 1:
        return hits[0]
    return WATER


def grass_variant(x: int, y: int) -> int:
    flowers = {(2, 0), (27, 1), (28, 16)}
    if (x, y) in flowers:
        return GRASS3
    if (x + y) % 7 == 0:
        return GRASS2
    return GRASS


def build_layers(
    land: list[list[bool]],
) -> tuple[dict[tuple[int, int], int], dict[tuple[int, int], int], dict[tuple[int, int], int]]:
    # Full 30×17 grid on each layer — tilemap bounds must cover
    # the whole screen (tilemap.set_tile does not expand bounds at runtime).
    water_cells: dict[tuple[int, int], int] = {}
    land_cells: dict[tuple[int, int], int] = {}
    deco_cells: dict[tuple[int, int], int] = {}

    for y in range(ROWS):
        for x in range(COLS):
            if land[y][x]:
                land_cells[(x, y)] = grass_variant(x, y)
                water_cells[(x, y)] = WATER  # placeholder (nadpisywany w wachcie)
            else:
                water_cells[(x, y)] = shore_tile_for_water(land, x, y)
                land_cells[(x, y)] = GRASS  # placeholder pod bounds
            deco_cells[(x, y)] = GRASS  # placeholder; prawdziwe deco below

    for x, y in MAST_TILES:
        if land[y][x]:
            land_cells[(x, y)] = GRASS

    # Pier along the lower channel shore (y=6), 3 tiles
    for x in (26, 27, 28):
        if land[6][x]:
            deco_cells[(x, 6)] = PIER
            land_cells[(x, 6)] = GRASS

    # Short road from the pier inland (avoids mast tiles)
    if land[4][27]:
        land_cells[(27, 4)] = ROAD_H
    if land[3][27]:
        land_cells[(27, 3)] = ROAD_H

    deco_placements = [
        (29, 2, TREE2),
        (27, 2, HOUSE),
        (29, 12, TREE1),
        (28, 13, HALL),
        (27, 14, TREE2),
        (1, 0, TREE1),
        (4, 1, TREE2),
        (25, 16, TREE1),
        (28, 15, TREE2),
    ]
    for x, y, tile in deco_placements:
        if land[y][x]:
            deco_cells[(x, y)] = tile
            land_cells[(x, y)] = GRASS

    return water_cells, land_cells, deco_cells


def write_tilemap(
    path: Path,
    layers: list[tuple[str, float, dict[tuple[int, int], int]]],
) -> None:
    lines = ['tile_set: "/assets/tiles.tilesource"']
    for layer_id, z, cells in layers:
        lines.append("layers {")
        lines.append(f'  id: "{layer_id}"')
        lines.append(f"  z: {z}")
        for (x, y), tile in sorted(cells.items(), key=lambda kv: (kv[0][1], kv[0][0])):
            lines.append("  cell {")
            lines.append(f"    x: {x}")
            lines.append(f"    y: {y}")
            lines.append(f"    tile: {tile}")
            lines.append("    h_flip: 0")
            lines.append("    v_flip: 0")
            lines.append("  }")
        lines.append("}")
    path.write_text("\n".join(lines) + "\n")
    total = sum(len(c) for _, _, c in layers)
    print(f"Wrote {path} ({total} cells, layers={[i for i, _, _ in layers]})")


def ensure_tileset() -> None:
    """Kopia tilesetu; klucz under deco (ciemne background) przezroczysty."""
    from PIL import Image

    src = Image.open(TILESET_SRC).convert("RGBA")
    out = src.copy()
    px_out = out.load()
    for row in range(11):
        for col in range(18):
            if col < 4:
                continue
            x0, y0 = col * STEP, row * STEP
            for y in range(TILE_PX):
                for x in range(TILE_PX):
                    r, g, b, a = src.getpixel((x0 + x, y0 + y))
                    if a >= 8 and r < 55 and g < 45 and b < 60 and max(r, g, b) < 70:
                        px_out[x0 + x, y0 + y] = (0, 0, 0, 0)
    TILESET_DST.parent.mkdir(parents=True, exist_ok=True)
    out.save(TILESET_DST)
    print(f"Wrote {TILESET_DST} (copy + deco key clear, water intact)")


def crop_tile(sheet: "Image.Image", col: int, row: int) -> "Image.Image":
    x0, y0 = col * STEP, row * STEP
    return sheet.crop((x0, y0, x0 + TILE_PX, y0 + TILE_PX)).convert("RGBA")


def write_preview(
    water_cells: dict[tuple[int, int], int],
    land_cells: dict[tuple[int, int], int],
    deco_cells: dict[tuple[int, int], int],
) -> None:
    from PIL import Image

    sheet = Image.open(TILESET_DST).convert("RGBA")
    preview = Image.new("RGBA", (COLS * TILE_PX, ROWS * TILE_PX), (20, 40, 70, 255))

    def blit_index(tile_index: int, gx: int, gy: int) -> None:
        col = tile_index % 18
        row = tile_index // 18
        tile = crop_tile(sheet, col, row)
        py = (ROWS - 1 - gy) * TILE_PX
        px = gx * TILE_PX
        preview.alpha_composite(tile, (px, py))

    for (x, y), tile in water_cells.items():
        blit_index(tile, x, y)
    for (x, y), tile in land_cells.items():
        blit_index(tile, x, y)
    for (x, y), tile in deco_cells.items():
        blit_index(tile, x, y)

    OUT_PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    preview.save(OUT_PREVIEW)
    print(f"Wrote {OUT_PREVIEW}")


def print_ascii(land: list[list[bool]]) -> None:
    for y in range(ROWS - 1, -1, -1):
        row = "".join("#" if land[y][x] else "." for x in range(COLS))
        print(f"{y:2} {row}")


def channel_rect() -> tuple[int, int, int, int]:
    """Rectangle channel w jednostkach world [x0,x1) × [y0,y1)."""
    x0 = CHANNEL_X0 * TILE_PX
    x1 = COLS * TILE_PX
    y0 = CHANNEL_YS[0] * TILE_PX
    y1 = (CHANNEL_YS[-1] + 1) * TILE_PX
    return x0, y0, x1, y1


def write_map_lua(land: list[list[bool]]) -> None:
    """Land/water grid + rectangle channel for collision logic (without Defold)."""
    x0, y0, x1, y1 = channel_rect()
    lines = [
        "-- Generated by tools/build_topdown_map.py. Do not edit by hand.",
        "local M = {}",
        f"M.COLS = {COLS}",
        f"M.ROWS = {ROWS}",
        f"M.TILE = {TILE_PX}",
        f"M.CHANNEL = {{ x0 = {x0}, y0 = {y0}, x1 = {x1}, y1 = {y1} }}",
        "M.LAND = {",
    ]
    for y in range(ROWS):
        bits = ",".join("1" if land[y][x] else "0" for x in range(COLS))
        lines.append(f"  {{{bits}}}, -- y={y}")
    lines.append("}")
    lines.append("")
    lines.append("-- is_land z maskami pikseli: utrzymuj w sync z the hand version after Prompt 16e")
    lines.append("-- (tools/collision_masks.py + game/logic/autotile). Do not overwrite blindly.")
    lines.append("local masks = require(\"game.data.collision_masks\")")
    lines.append("local autotile = require(\"game.logic.autotile\")")
    lines.append("")
    lines.append("function M.is_land(wx, wy, land_grid)")
    lines.append("  local tile_px = M.TILE")
    lines.append("  local tx = math.floor(wx / tile_px)")
    lines.append("  local ty = math.floor(wy / tile_px)")
    lines.append("  if tx < 0 or ty < 0 or tx >= M.COLS or ty >= M.ROWS then")
    lines.append("    return true")
    lines.append("  end")
    lines.append("  local grid = land_grid or M.LAND")
    lines.append("  local lx = math.floor(wx) % tile_px")
    lines.append("  if lx < 0 then lx = lx + tile_px end")
    lines.append("  local ly_world = math.floor(wy) % tile_px")
    lines.append("  if ly_world < 0 then ly_world = ly_world + tile_px end")
    lines.append("  local ly_img = tile_px - 1 - ly_world")
    lines.append("  local tile")
    lines.append("  if grid[ty + 1][tx + 1] == 1 then")
    lines.append("    tile = autotile.grass_variant(tx, ty)")
    lines.append("  else")
    lines.append("    tile = autotile.shore_tile(grid, tx, ty)")
    lines.append("  end")
    lines.append("  return masks.is_land_pixel(tile, lx, ly_img)")
    lines.append("end")
    lines.append("")
    lines.append("function M.in_channel(wx, wy)")
    lines.append("  local c = M.CHANNEL")
    lines.append("  return wx >= c.x0 and wx < c.x1 and wy >= c.y0 and wy < c.y1")
    lines.append("end")
    lines.append("")
    lines.append("return M")
    lines.append("")
    # Do not overwrite map.lua if it already has masks — only when is_land from masks is missing.
    existing = OUT_MAP_LUA.read_text(encoding="utf-8") if OUT_MAP_LUA.exists() else ""
    if "collision_masks" in existing:
        print(f"Skip rewrite {OUT_MAP_LUA} (collision masks already present); LAND grid unchanged in generator output.")
        # Zaktualizuj only constants LAND when regenerujemy tilemapy — zapisz full plik i tak,
        # bo LAND is part generatora; is_land zostaje z masks.
        OUT_MAP_LUA.parent.mkdir(parents=True, exist_ok=True)
        OUT_MAP_LUA.write_text("\n".join(lines), encoding="utf-8")
        print(f"Wrote {OUT_MAP_LUA} channel=({x0},{y0})-({x1},{y1}) [with pixel masks]")
    else:
        OUT_MAP_LUA.parent.mkdir(parents=True, exist_ok=True)
        OUT_MAP_LUA.write_text("\n".join(lines), encoding="utf-8")
        print(f"Wrote {OUT_MAP_LUA} channel=({x0},{y0})-({x1},{y1})")


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview", action="store_true")
    args = parser.parse_args(argv)

    ensure_tileset()
    land = build_land_mask()
    print_ascii(land)
    water_cells, land_cells, deco_cells = build_layers(land)
    write_tilemap(OUT_WATER, [("water", 0.0, water_cells)])
    write_tilemap(OUT_LAND, [("land", 0.0, land_cells), ("deco", 0.1, deco_cells)])
    write_map_lua(land)
    if args.preview:
        write_preview(water_cells, land_cells, deco_cells)

    for name, (tx, ty) in zip(("MAST_SOUTH", "MAST_NORTH"), MAST_TILES):
        print(f"{name} tile=({tx},{ty}) world=({tx * 16 + 8},{ty * 16 + 8})")
    cy0 = CHANNEL_YS[0] * 16
    cy1 = (CHANNEL_YS[-1] + 1) * 16
    print(f"PORT mouth≈({CHANNEL_X0 * 16},{(cy0 + cy1) // 2}) channel y=[{cy0},{cy1})")


if __name__ == "__main__":
    main()

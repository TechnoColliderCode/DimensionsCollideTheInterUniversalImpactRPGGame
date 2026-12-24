"""Replace the World Map (map 3) with World 1 of the Mario Forever SMBX pack.

Reads "Mario Forever Remake.wld" (SMBX64 world file), keeps the World 1
objects (x < 1400 px), renders them at 48 px per tile (1.5x the 32 px SMBX
grid) into assets/port/map_3/map.png, and writes map.json + world_map.json.

SMBX64 world rules used here (WohlSoft WLD spec / Moondust docs):
- Tiles: tile-<id>.png, top-left at (x, y), 32x32 grid.
- Paths: path-<id>.png, top-left at (x, y), 32x32 grid.
- Scenery: scene-<id>.png, bottom-left at (x, y), 16x16 grid.
- Levels: level-<id>.png, bottom-center at cell bottom-center (x+16, y+32).
- Animated sheets are vertical strips: only the first frame is drawn.

Usage: python tools/sm2k_port/port_mf_world.py
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "assets" / "port" / "map_3"
SRC_DIR = Path("C:/Users/jaydi/Downloads/Mario Forever/Mario Forever")
WLD_FILE = SRC_DIR / "Mario Forever Remake.wld"
# SMRPGSS World Map chipset: source of the Mushroom Kingdom Castle sprite.
SMRPGSS_CHIPSET = Path(
    "C:/Users/jaydi/Downloads/opencode-windows-x64-baseline/smrpgss/repo/"
    "SMRPGSS Extended Edition v1.2.4 (v1.7.0)/ChipSet/DX-Map Set.PNG"
)

TILE = 48          # game tile size in px
SMBX_TILE = 32     # SMBX grid in px
SCALE = TILE / SMBX_TILE
WORLD1_MAX_X = 1400  # World 2 starts at x = 1824

# Bounds of the World 1 objects in SMBX pixels (tile aligned).
MIN_X, MAX_X = -384, 1376
MIN_Y, MAX_Y = -96, 704

# Animated object frame counts (SMBX64 object lists).
TILE_FRAMES = {14: 4}
SCENE_FRAMES = {1: 4, 6: 4, 12: 4, 27: 12, 28: 12, 29: 12, 30: 12, 33: 14, 54: 4}
LEVEL_FRAMES = {2: 6, 8: 4, 9: 6, 12: 2, 13: 6, 14: 6, 15: 6, 25: 4, 26: 4, 31: 6, 32: 6}

# World 1-4 SMBX castle icon (level-22) is replaced by the SMRPGSS castle.
CASTLE_LEVEL = (22, 1056, 320)
CASTLE_SCALE = 4  # 16x24 SMRPGSS castle -> 64x96 px, same height as the old icon

# World 1 level markers: cell -> ported SMRPGSS map + spawn.
MARKERS = [
    {"x": 21, "y": 14, "prompt": "Enter World 1-1?", "level": "World 1-1",
     "target_map": 8, "tx": 2, "ty": 2},
    {"x": 27, "y": 13, "prompt": "Enter World 1-2?", "level": "World 1-2",
     "target_map": 9, "tx": 9, "ty": 1},
    {"x": 35, "y": 13, "prompt": "Enter World 1-3?", "level": "World 1-3",
     "target_map": 83, "tx": 6, "ty": 1},
    {"x": 45, "y": 13, "prompt": "Enter World 1-4?", "level": "World 1-4",
     "target_map": 65, "tx": 12, "ty": 1},
    {"x": 16, "y": 14, "prompt": "Enter Save Game Room?", "level": "Save Game Room",
     "target_map": 19, "tx": 9, "ty": 13},
]
SPAWN = {"x": 20, "y": 14}  # path cell just left of World 1-1


def parse_wld(path: Path):
    tiles, scenes, paths, levels = [], [], [], []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        p = line.split("|")
        if len(p) < 4:
            continue
        try:
            oid, x, y = int(p[1]), int(p[2]), int(p[3])
        except ValueError:
            continue
        if x >= WORLD1_MAX_X:
            continue
        if p[0] == "T":
            tiles.append((oid, x, y))
        elif p[0] == "S":
            scenes.append((oid, x, y))
        elif p[0] == "P":
            paths.append((oid, x, y))
        elif p[0] == "L":
            levels.append((oid, x, y))
    return tiles, scenes, paths, levels


def load_frame(src_dir: Path, prefix: str, oid: int, frames: dict) -> Image.Image | None:
    f = src_dir / f"{prefix}-{oid}.png"
    if not f.exists():
        print(f"  missing {f.name}, skipped")
        return None
    im = Image.open(f).convert("RGBA")
    n = frames.get(oid, 1)
    if n > 1:
        im = im.crop((0, 0, im.width, im.height // n))
    return im


def smrpgss_castle() -> Image.Image:
    """Mushroom Kingdom Castle from the SMRPGSS World Map (DX-Map Set chipset).

    Two 16x16 chipset tiles stack into the 16x24 castle: the tower top
    (column 19, row 9) above the main body (column 22, row 15).
    """
    im = Image.open(SMRPGSS_CHIPSET)
    rgba = im.convert("RGBA")
    if im.mode == "P":
        mask = Image.frombytes("L", im.size, im.tobytes()).point(lambda v: 0 if v == 0 else 255)
        rgba.putalpha(mask)
    spr = Image.new("RGBA", (16, 32), (0, 0, 0, 0))
    spr.alpha_composite(rgba.crop((19 * 16, 9 * 16, 20 * 16, 10 * 16)), (0, 0))
    spr.alpha_composite(rgba.crop((22 * 16, 15 * 16, 23 * 16, 16 * 16)), (0, 16))
    return spr.crop(spr.getbbox())  # 16x24


def render(tiles, scenes, paths, levels) -> Image.Image:
    w = (MAX_X - MIN_X) // SMBX_TILE
    h = (MAX_Y - MIN_Y) // SMBX_TILE
    canvas = Image.new("RGBA", (w * SMBX_TILE, h * SMBX_TILE), (0, 0, 0, 0))

    def ox(x: int) -> int:
        return x - MIN_X

    def oy(y: int) -> int:
        return y - MIN_Y

    for oid, x, y in tiles:
        im = load_frame(SRC_DIR, "tile", oid, TILE_FRAMES)
        if im is not None:
            canvas.alpha_composite(im, (ox(x), oy(y)))
    for oid, x, y in paths:
        im = load_frame(SRC_DIR, "path", oid, {})
        if im is not None:
            canvas.alpha_composite(im, (ox(x), oy(y)))
    for oid, x, y in scenes:
        im = load_frame(SRC_DIR, "scene", oid, SCENE_FRAMES)
        if im is not None:
            canvas.alpha_composite(im, (ox(x), oy(y) - im.height))
    for oid, x, y in levels:
        if (oid, x, y) == CASTLE_LEVEL:
            continue  # replaced by the SMRPGSS castle below
        im = load_frame(SRC_DIR, "level", oid, LEVEL_FRAMES)
        if im is not None:
            # Bottom-center of the icon at the bottom-center of the cell.
            canvas.alpha_composite(im, (ox(x) + SMBX_TILE // 2 - im.width // 2,
                                        oy(y) + SMBX_TILE - im.height))
    out = canvas.resize((w * TILE, h * TILE), Image.NEAREST)
    # SMRPGSS castle at the World 1-4 cell, bottom-center on the cell bottom.
    castle = smrpgss_castle()
    castle = castle.resize((castle.width * CASTLE_SCALE, castle.height * CASTLE_SCALE), Image.NEAREST)
    cx = int((CASTLE_LEVEL[1] - MIN_X + SMBX_TILE // 2) * SCALE)
    cy = int((CASTLE_LEVEL[2] - MIN_Y + SMBX_TILE) * SCALE)
    out.alpha_composite(castle, (cx - castle.width // 2, cy - castle.height))
    return out


def build_grids(paths, levels):
    w = (MAX_X - MIN_X) // SMBX_TILE
    h = (MAX_Y - MIN_Y) // SMBX_TILE
    walk = set()
    for _, x, y in paths:
        walk.add(((x - MIN_X) // SMBX_TILE, (y - MIN_Y) // SMBX_TILE))
    for _, x, y in levels:
        walk.add(((x - MIN_X) // SMBX_TILE, (y - MIN_Y) // SMBX_TILE))
    # 1 down, 2 left, 4 right, 8 up.
    dirs = [((0, 1), 1, 8), ((-1, 0), 2, 4), ((1, 0), 4, 2), ((0, -1), 8, 1)]
    blocked, passage = [], []
    for y in range(h):
        brow, prow = [], []
        for x in range(w):
            if (x, y) not in walk:
                brow.append("1")
                prow.append("0")
                continue
            brow.append("0")
            bits = 0
            for (dx, dy), bit, _ in dirs:
                if (x + dx, y + dy) in walk:
                    bits |= bit
            prow.append(format(bits, "X"))
        blocked.append("".join(brow))
        passage.append("".join(prow))
    return w, h, blocked, passage, walk


def main() -> int:
    if not WLD_FILE.exists():
        print(f"WLD not found: {WLD_FILE}")
        return 1
    tiles, scenes, paths, levels = parse_wld(WLD_FILE)
    print(f"World 1: {len(tiles)} tiles, {len(paths)} paths, {len(scenes)} scenery, {len(levels)} levels")

    img = render(tiles, scenes, paths, levels)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    img.save(OUT_DIR / "map.png")
    print(f"wrote map.png {img.size}")

    # No RM2k Above layer and no RM2k event icons on the new map.
    Image.new("RGBA", img.size, (0, 0, 0, 0)).save(OUT_DIR / "map_over.png")
    for name in ("world_map_icons.png", "world_map_icons_over.png"):
        for p in (OUT_DIR / name, OUT_DIR / (name + ".import")):
            if p.exists():
                p.unlink()
                print(f"removed {p.name}")

    w, h, blocked, passage, walk = build_grids(paths, levels)
    for m in MARKERS:
        if (m["x"], m["y"]) not in walk:
            print(f"marker not on a walkable cell: {m}")
            return 1
    if (SPAWN["x"], SPAWN["y"]) not in walk:
        print(f"spawn not walkable: {SPAWN}")
        return 1

    map_json = {
        "map_id": 3,
        "name": "World 1",
        "tile_size": TILE,
        "width": w,
        "height": h,
        "image": "map.png",
        "over_image": "map_over.png",
        "spawn": SPAWN,
        "blocked": blocked,
        "passage": passage,
        "star": ["0" * w for _ in range(h)],
        "exits": [],
    }
    (OUT_DIR / "map.json").write_text(json.dumps(map_json, indent=1), encoding="utf-8")
    (OUT_DIR / "world_map.json").write_text(json.dumps({"markers": MARKERS}, indent=1), encoding="utf-8")
    print(f"wrote map.json ({w}x{h}, {len(walk)} walkable cells) and world_map.json ({len(MARKERS)} markers)")
    return 0


if __name__ == "__main__":
    sys.exit(main())

"""Export RPG Maker MV maps to the Dimensions Collide port schema.

Renders each map to map.png (lower tiles) + map_over.png (star/upper tiles)
and writes map.json with blocked grid, exits (event 201 transfers) and spawn.

Faithfully ports the draw/passage logic of the game's own rpg_core.js /
rpg_objects.js (MV Tilemap + Game_Map.checkPassage) plus the active
YEP_RegionRestrictions region rules from the game's plugins.js.

Usage:
  python mv_port.py --map 25
  python mv_port.py --map 25,90,105 --game <path-to-www-www> --out <assets/port>

MV ids are written to map_<id+offset>/ (default --offset 2000) because the SMRPGSS
port owns ids 3,10,11,19,65,83 in the same assets/port root.
"""

import argparse
import json
import math
import sys
from pathlib import Path

from PIL import Image

TILE = 48
TILE_ID_A5 = 1536
TILE_ID_A1 = 2048
TILE_ID_A2 = 2816
TILE_ID_A3 = 4352
TILE_ID_A4 = 5888
TILE_ID_MAX = 8192

# Active YEP_RegionRestrictions parameters from the game's plugins.js.
RESTRICT_PLAYER = {123, 99, 101, 109}
ALLOW_PLAYER = {5, 181, 1, 22, 37, 34, 60}

FLOOR_TABLE = [
    [[2, 4], [1, 4], [2, 3], [1, 3]], [[2, 0], [1, 4], [2, 3], [1, 3]],
    [[2, 4], [3, 0], [2, 3], [1, 3]], [[2, 0], [3, 0], [2, 3], [1, 3]],
    [[2, 4], [1, 4], [2, 3], [3, 1]], [[2, 0], [1, 4], [2, 3], [3, 1]],
    [[2, 4], [3, 0], [2, 3], [3, 1]], [[2, 0], [3, 0], [2, 3], [3, 1]],
    [[2, 4], [1, 4], [2, 1], [1, 3]], [[2, 0], [1, 4], [2, 1], [1, 3]],
    [[2, 4], [3, 0], [2, 1], [1, 3]], [[2, 0], [3, 0], [2, 1], [1, 3]],
    [[2, 4], [1, 4], [2, 1], [3, 1]], [[2, 0], [1, 4], [2, 1], [3, 1]],
    [[2, 4], [3, 0], [2, 1], [3, 1]], [[2, 0], [3, 0], [2, 1], [3, 1]],
    [[0, 4], [1, 4], [0, 3], [1, 3]], [[0, 4], [3, 0], [0, 3], [1, 3]],
    [[0, 4], [1, 4], [0, 3], [3, 1]], [[0, 4], [3, 0], [0, 3], [3, 1]],
    [[2, 2], [1, 2], [2, 3], [1, 3]], [[2, 2], [1, 2], [2, 3], [3, 1]],
    [[2, 2], [1, 2], [2, 1], [1, 3]], [[2, 2], [1, 2], [2, 1], [3, 1]],
    [[2, 4], [3, 4], [2, 3], [3, 3]], [[2, 4], [3, 4], [2, 1], [3, 3]],
    [[2, 0], [3, 4], [2, 3], [3, 3]], [[2, 0], [3, 4], [2, 1], [3, 3]],
    [[2, 4], [1, 4], [2, 5], [1, 5]], [[2, 0], [1, 4], [2, 5], [1, 5]],
    [[2, 4], [3, 0], [2, 5], [1, 5]], [[2, 0], [3, 0], [2, 5], [1, 5]],
    [[0, 4], [3, 4], [0, 3], [3, 3]], [[2, 2], [1, 2], [2, 5], [1, 5]],
    [[0, 2], [1, 2], [0, 3], [1, 3]], [[0, 2], [1, 2], [0, 3], [3, 1]],
    [[2, 2], [3, 2], [2, 3], [3, 3]], [[2, 2], [3, 2], [2, 1], [3, 3]],
    [[2, 4], [3, 4], [2, 5], [3, 5]], [[2, 0], [3, 4], [2, 5], [3, 5]],
    [[0, 4], [1, 4], [0, 5], [1, 5]], [[0, 4], [3, 0], [0, 5], [1, 5]],
    [[0, 2], [3, 2], [0, 3], [3, 3]], [[0, 2], [3, 2], [0, 5], [1, 5]],
    [[0, 4], [3, 4], [0, 5], [3, 5]], [[2, 2], [3, 2], [2, 5], [3, 5]],
    [[0, 2], [3, 2], [0, 5], [3, 5]], [[0, 0], [1, 0], [0, 1], [1, 1]],
]

WALL_TABLE = [
    [[2, 2], [1, 2], [2, 1], [1, 1]], [[0, 2], [1, 2], [0, 1], [1, 1]],
    [[2, 0], [1, 0], [2, 1], [1, 1]], [[0, 0], [1, 0], [0, 1], [1, 1]],
    [[2, 2], [3, 2], [2, 1], [3, 1]], [[0, 2], [3, 2], [0, 1], [3, 1]],
    [[2, 0], [3, 0], [2, 1], [3, 1]], [[0, 0], [3, 0], [0, 1], [3, 1]],
    [[2, 2], [1, 2], [2, 3], [1, 3]], [[0, 2], [1, 2], [0, 3], [1, 3]],
    [[2, 0], [1, 0], [2, 3], [1, 3]], [[0, 0], [1, 0], [0, 3], [1, 3]],
    [[2, 2], [3, 2], [2, 3], [3, 3]], [[0, 2], [3, 2], [0, 3], [3, 3]],
    [[2, 0], [3, 0], [2, 3], [3, 3]], [[0, 0], [3, 0], [0, 3], [3, 3]],
]

WATERFALL_TABLE = [
    [[2, 0], [1, 0], [2, 1], [1, 1]], [[0, 0], [1, 0], [0, 1], [1, 1]],
    [[2, 0], [3, 0], [2, 1], [3, 1]], [[0, 0], [3, 0], [0, 1], [3, 1]],
]


def is_tile_a1(t):
    return TILE_ID_A1 <= t < TILE_ID_A2


def is_tile_a2(t):
    return TILE_ID_A2 <= t < TILE_ID_A3


def is_tile_a3(t):
    return TILE_ID_A3 <= t < TILE_ID_A4


def is_tile_a4(t):
    return TILE_ID_A4 <= t < TILE_ID_MAX


def is_tile_a5(t):
    return TILE_ID_A5 <= t < TILE_ID_A1


def is_autotile(t):
    return t >= TILE_ID_A1


def is_visible(t):
    return 0 < t < TILE_ID_MAX


def flag_of(flags, t):
    # JS: flags[t] may be undefined; undefined & bit === 0 for every bit op.
    if 0 <= t < len(flags):
        return flags[t]
    return 0


class SheetCache:
    def __init__(self, tileset_dir):
        self.tileset_dir = Path(tileset_dir)
        self.cache = {}
        self.missing = set()
        self.oob_draws = 0

    def get(self, name):
        if not name:
            return None
        if name in self.cache:
            return self.cache[name]
        if name in self.missing:
            return None
        path = self.tileset_dir / (name + ".png")
        if not path.exists():
            self.missing.add(name)
            print("[mv_port] missing tileset image: %s" % path.name)
            return None
        img = Image.open(path).convert("RGBA")
        self.cache[name] = img
        return img


def blit(dst, src, sx, sy, sw, sh, dx, dy, dw=None, dh=None):
    if src is None:
        return
    if dw is None:
        dw = sw
    if dh is None:
        dh = sh
    if sx < 0 or sy < 0 or sx + sw > src.width or sy + sh > src.height:
        return
    region = src.crop((sx, sy, sx + sw, sy + sh))
    if (sw, sh) != (dw, dh):
        region = region.resize((dw, dh), Image.NEAREST)
    dst.alpha_composite(region, (dx, dy))


def draw_normal(dst, sheets, tile_id, dx, dy):
    if is_tile_a5(tile_id):
        set_number = 4
    else:
        set_number = 5 + tile_id // 256
    sx = ((tile_id // 128) % 2 * 8 + tile_id % 8) * TILE
    sy = ((tile_id % 256) // 8 % 16) * TILE
    if set_number >= len(sheets):
        return
    blit(dst, sheets[set_number], sx, sy, TILE, TILE, dx, dy)


def draw_autotile(dst, sheets, tile_id, dx, dy, flags):
    table = FLOOR_TABLE
    kind = (tile_id - TILE_ID_A1) // 48
    shape = (tile_id - TILE_ID_A1) % 48
    tx, ty = kind % 8, kind // 8
    bx, by = 0, 0
    set_number = 0
    is_table = False

    if is_tile_a1(tile_id):
        set_number = 0
        if kind == 0:
            bx, by = 0, 0
        elif kind == 1:
            bx, by = 0, 3
        elif kind == 2:
            bx, by = 6, 0
        elif kind == 3:
            bx, by = 6, 3
        else:
            bx = (tx // 4) * 8
            by = ty * 6 + (tx // 2) % 2 * 3
            if kind % 2 == 0:
                bx += 0  # animation frame 0: waterSurfaceIndex * 2
            else:
                bx += 6
                table = WATERFALL_TABLE
                by += 0  # animation frame 0
    elif is_tile_a2(tile_id):
        set_number = 1
        bx = tx * 2
        by = (ty - 2) * 3
        is_table = (flag_of(flags, tile_id) & 0x80) != 0
    elif is_tile_a3(tile_id):
        set_number = 2
        bx = tx * 2
        by = (ty - 6) * 2
        table = WALL_TABLE
    elif is_tile_a4(tile_id):
        set_number = 3
        bx = tx * 2
        by = int(math.floor((ty - 10) * 2.5 + (0.5 if ty % 2 == 1 else 0)))
        if ty % 2 == 1:
            table = WALL_TABLE
    else:
        return

    if shape >= len(table):
        return
    tbl = table[shape]
    if set_number >= len(sheets):
        return
    src = sheets[set_number]
    if src is None:
        return

    w1 = h1 = TILE // 2
    for i in range(4):
        qsx, qsy = tbl[i]
        sx1 = (bx * 2 + qsx) * w1
        sy1 = (by * 2 + qsy) * h1
        dx1 = dx + (i % 2) * w1
        dy1 = dy + (i // 2) * h1
        if is_table and qsy in (1, 5):
            qsx2, qsy2 = qsx, 3
            if qsy == 1:
                qsx2 = [0, 3, 2, 1][qsx]
            sx2 = (bx * 2 + qsx2) * w1
            sy2 = (by * 2 + qsy2) * h1
            blit(dst, src, sx2, sy2, w1, h1, dx1, dy1)
            blit(dst, src, sx1, sy1, w1, h1 // 2, dx1, dy1 + h1 // 2, w1, h1 // 2)
        else:
            blit(dst, src, sx1, sy1, w1, h1, dx1, dy1)


def draw_table_edge(dst, sheets, tile_id, dx, dy):
    if not is_tile_a2(tile_id):
        return
    kind = (tile_id - TILE_ID_A1) // 48
    shape = (tile_id - TILE_ID_A1) % 48
    tx, ty = kind % 8, kind // 8
    set_number = 1
    bx = tx * 2
    by = (ty - 2) * 3
    if shape >= len(FLOOR_TABLE):
        return
    tbl = FLOOR_TABLE[shape]
    if set_number >= len(sheets):
        return
    src = sheets[set_number]
    if src is None:
        return
    w1 = h1 = TILE // 2
    for i in range(2):
        qsx, qsy = tbl[2 + i]
        sx1 = (bx * 2 + qsx) * w1
        sy1 = (by * 2 + qsy) * h1 + h1 // 2
        dx1 = dx + (i % 2) * w1
        dy1 = dy
        blit(dst, src, sx1, sy1, w1, h1 // 2, dx1, dy1, w1, h1 // 2)


def draw_shadow(dst, shadow_bits, dx, dy):
    if shadow_bits & 0x0F:
        overlay = Image.new("RGBA", (TILE, TILE), (0, 0, 0, 0))
        from PIL import ImageDraw
        draw = ImageDraw.Draw(overlay)
        w1 = h1 = TILE // 2
        for i in range(4):
            if shadow_bits & (1 << i):
                x0 = (i % 2) * w1
                y0 = (i // 2) * h1
                draw.rectangle([x0, y0, x0 + w1 - 1, y0 + h1 - 1], fill=(0, 0, 0, 128))
        dst.alpha_composite(overlay, (dx, dy))


def is_higher(flags, t):
    return (flag_of(flags, t) & 0x10) != 0


def is_table_tile(flags, t):
    return is_tile_a2(t) and (flag_of(flags, t) & 0x80) != 0


def is_shadowing(t):
    return is_tile_a3(t) or is_tile_a4(t)


def render_map(m, sheets, flags):
    w, h = m["width"], m["height"]
    wh = w * h
    data = m["data"]
    lower = Image.new("RGBA", (w * TILE, h * TILE), (0, 0, 0, 0))
    upper = Image.new("RGBA", (w * TILE, h * TILE), (0, 0, 0, 0))

    def layer(z, x, y):
        if 0 <= x < w and 0 <= y < h:
            return data[z * wh + y * w + x]
        return 0

    for y in range(h):
        for x in range(w):
            t0 = layer(0, x, y)
            t1 = layer(1, x, y)
            t2 = layer(2, x, y)
            t3 = layer(3, x, y)
            shadow = layer(4, x, y)
            up1 = layer(1, x, y - 1)
            px, py = x * TILE, y * TILE

            lower_items = []
            upper_items = []
            for t in (t0, t1):
                (upper_items if is_higher(flags, t) else lower_items).append(t)
            lower_items.append(-shadow)
            if is_table_tile(flags, up1) and not is_table_tile(flags, t1) and not is_shadowing(t0):
                lower_items.append(10000 + up1)
            for t in (t2, t3):
                (upper_items if is_higher(flags, t) else lower_items).append(t)

            for item in lower_items:
                if item < 0:
                    draw_shadow(lower, -item, px, py)
                elif item >= 10000:
                    draw_table_edge(lower, sheets, item - 10000, px, py)
                elif is_visible(item):
                    if is_autotile(item):
                        draw_autotile(lower, sheets, item, px, py, flags)
                    else:
                        draw_normal(lower, sheets, item, px, py)
            for item in upper_items:
                if is_visible(item):
                    if is_autotile(item):
                        draw_autotile(upper, sheets, item, px, py, flags)
                    else:
                        draw_normal(upper, sheets, item, px, py)
    return lower, upper


def passable_cell(flags, tiles_top_down, bit):
    for t in tiles_top_down:
        f = flag_of(flags, t)
        if f & 0x10:
            continue
        if (f & bit) == 0:
            return True
        if (f & bit) == bit:
            return False
    return False


DIR_BIT = {2: 0x01, 4: 0x02, 6: 0x04, 8: 0x08}
REVERSE = {2: 8, 8: 2, 4: 6, 6: 4}


def step_ok(m, flags, regions, x, y, d):
    w, h = m["width"], m["height"]
    wh = w * h
    data = m["data"]
    dx = {2: 0, 4: -1, 6: 1, 8: 0}[d]
    dy = {2: 1, 4: 0, 6: 0, 8: -1}[d]
    x2, y2 = x + dx, y + dy
    if not (0 <= x2 < w and 0 <= y2 < h):
        return False
    r = regions[y2 * w + x2]
    if r in RESTRICT_PLAYER:
        return False
    if r in ALLOW_PLAYER:
        return True
    tiles_from = [data[z * wh + y * w + x] for z in (3, 2, 1, 0)]
    tiles_to = [data[z * wh + y2 * w + x2] for z in (3, 2, 1, 0)]
    if not passable_cell(flags, tiles_from, DIR_BIT[d]):
        return False
    return passable_cell(flags, tiles_to, DIR_BIT[REVERSE[d]])


def build_masks(m, flags, blocked_rows):
    """Per-cell masks for the runtime's draw logic.

    star: cell has a visible star (Above) tile -> goes to map_over.png.
      star+blocked = structure (walls), star+walkable = furniture (beds/rugs).
    tall: blocked cell with structure art (any non-A1 tile). mv3d raises those
      as walls; A1-only cells are ground (water/lava/void) and must never
      occlude the hero.
    """
    w, h = m["width"], m["height"]
    wh = w * h
    data = m["data"]
    star_rows, tall_rows = [], []
    for y in range(h):
        srow, trow = [], []
        for x in range(w):
            i = y * w + x
            star = False
            structure = False
            for z in range(4):
                t = data[z * wh + i]
                if not t or t >= 8192:
                    continue
                if is_higher(flags, t):
                    star = True
                elif not (2048 <= t < 2816):
                    structure = True
            srow.append("1" if star else "0")
            trow.append("1" if (blocked_rows[y][x] == "1" and not star and structure) else "0")
        star_rows.append("".join(srow))
        tall_rows.append("".join(trow))
    return star_rows, tall_rows


def build_blocked(m, flags, regions):
    w, h = m["width"], m["height"]
    rows = []
    walkable = 0
    for y in range(h):
        row = []
        for x in range(w):
            open_dirs = any(step_ok(m, flags, regions, x, y, d) for d in (2, 4, 6, 8))
            row.append("0" if open_dirs else "1")
            if open_dirs:
                walkable += 1
        rows.append("".join(row))
    return rows, walkable


def collect_exits(m):
    exits = []
    seen = set()
    for ev in m.get("events", []):
        if not ev:
            continue
        for page in ev.get("pages", []):
            trigger = page.get("trigger", 0)
            if trigger not in (0, 1, 2):
                continue
            trig = "touch" if trigger in (1, 2) else "action"
            for cmd in page.get("list", []) or []:
                if cmd.get("code") == 201:
                    params = cmd.get("parameters", [])
                    if params and params[0] == 0:
                        _, target, tx, ty = params[0], params[1], params[2], params[3]
                        key = (ev["x"], ev["y"], trig, target, tx, ty)
                        if key in seen:
                            continue
                        seen.add(key)
                        exits.append({
                            "x": ev["x"], "y": ev["y"], "trigger": trig,
                            "target_map": target, "tx": tx, "ty": ty,
                        })
    return exits


def find_incoming_spawn(data_dir, map_id, blocked_rows):
    """Spawn = target of the transfer INTO this map from the lowest map id."""
    candidates = []
    for path in sorted(data_dir.glob("Map*.json")):
        if not path.stem[3:].isdigit():
            continue
        src_id = int(path.stem[3:])
        if src_id == map_id:
            continue
        try:
            mm = json.loads(path.read_text(encoding="utf-8-sig"))
        except Exception:
            continue
        for ev in mm.get("events", []):
            if not ev:
                continue
            for page in ev.get("pages", []):
                for cmd in page.get("list", []) or []:
                    if cmd.get("code") == 201:
                        p = cmd.get("parameters", [])
                        if p and p[0] == 0 and p[1] == map_id:
                            candidates.append((src_id, p[2], p[3]))
    candidates.sort()
    for _, x, y in candidates:
        if 0 <= y < len(blocked_rows) and 0 <= x < len(blocked_rows[y]) and blocked_rows[y][x] == "0":
            return {"x": x, "y": y}, "incoming from map %d" % candidates[0][0]
    w = len(blocked_rows[0])
    for y in range(len(blocked_rows)):
        for x in range(w):
            if blocked_rows[y][x] == "0":
                return {"x": x, "y": y}, "first walkable"
    return {"x": 1, "y": 1}, "fallback"


def main():
    ap = argparse.ArgumentParser(description="Export MV maps to port schema")
    ap.add_argument("--map", required=True, help="map ids, comma separated (e.g. 25,90)")
    ap.add_argument("--game", default=r"C:\Users\jaydi\AppData\Local\Temp\opencode\slce\Sonic RPG fixed\www\www",
                    help="path to the game's www folder (contains data/ and img/)")
    ap.add_argument("--out", default=r"C:\Users\jaydi\Downloads\Dimensions Collide Game (Updated)\dimensions-collide--the-rpg-game\assets\port",
                    help="port output root (contains map_<id>/ dirs)")
    ap.add_argument("--offset", type=int, default=2000,
                    help="added to MV map ids for output dir/map_id/exits targets "
                         "(default 200: MV ids 1-113 -> 201-313, avoiding the "
                         "SMRPGSS ids 3,10,11,19,65,83 in the same port root)")
    args = ap.parse_args()

    game = Path(args.game)
    data_dir = game / "data"
    tileset_dir = game / "img" / "tilesets"
    out_root = Path(args.out)
    if not data_dir.exists():
        sys.exit("[mv_port] data dir not found: %s" % data_dir)

    infos = {i["id"]: i for i in json.loads((data_dir / "MapInfos.json").read_text(encoding="utf-8-sig")) if i}
    tilesets = {t["id"]: t for t in json.loads((data_dir / "Tilesets.json").read_text(encoding="utf-8-sig")) if t}
    sheets_cache = SheetCache(tileset_dir)

    for map_id in [int(s) for s in args.map.split(",")]:
        path = data_dir / ("Map%03d.json" % map_id)
        if not path.exists():
            print("[mv_port] skip: %s not found" % path.name)
            continue
        m = json.loads(path.read_text(encoding="utf-8-sig"))
        w, h = m["width"], m["height"]
        wh = w * h
        if len(m["data"]) != 6 * wh:
            sys.exit("[mv_port] map %d: unexpected data length %d != %d" % (map_id, len(m["data"]), 6 * wh))

        ts = tilesets.get(m["tilesetId"])
        if ts is None:
            sys.exit("[mv_port] map %d: tileset %d missing" % (map_id, m["tilesetId"]))
        flags = ts["flags"]
        names = ts.get("tilesetNames", [])
        sheets = [sheets_cache.get(n) for n in names] + [None] * max(0, 9 - len(names))
        sheets = sheets[:9]

        regions = m["data"][5 * wh: 6 * wh]
        vacuum = sum(1 for z in range(4) for v in m["data"][z * wh:(z + 1) * wh] if v >= len(flags))

        lower, upper = render_map(m, sheets, flags)
        blocked_rows, walkable = build_blocked(m, flags, regions)
        star_rows, tall_rows = build_masks(m, flags, blocked_rows)
        exits = collect_exits(m)
        spawn, spawn_src = find_incoming_spawn(data_dir, map_id, blocked_rows)

        out_dir = out_root / ("map_%d" % (map_id + args.offset))
        existing = out_dir / "map.json"
        if existing.exists():
            prev = json.loads(existing.read_text(encoding="utf-8"))
            if int(prev.get("map_id", -1)) != map_id + args.offset:
                sys.exit("[mv_port] REFUSING to overwrite %s: holds map_id=%s from a "
                         "different source (use --offset/--out to target another range)"
                         % (out_dir.name, prev.get("map_id")))
        out_dir.mkdir(parents=True, exist_ok=True)
        lower.save(out_dir / "map.png")
        upper.save(out_dir / "map_over.png")

        star_lo = sum(1 for z in range(4) for v in m["data"][z * wh:(z + 1) * wh]
                      if v and not is_higher(flags, v))
        star_up = sum(1 for z in range(4) for v in m["data"][z * wh:(z + 1) * wh]
                      if v and is_higher(flags, v))
        name = infos.get(map_id, {}).get("name", "")
        port_exits = [dict(ex, target_map=int(ex.get("target_map", -1)) + args.offset)
                      for ex in exits]
        map_json = {
            "map_id": map_id + args.offset,
            "name": name,
            "tile_size": TILE,
            "width": w,
            "height": h,
            "image": "map.png",
            "over_image": "map_over.png",
            "blocked": blocked_rows,
            "star": star_rows,
            "tall": tall_rows,
            "exits": port_exits,
            "spawn": spawn,
        }
        (out_dir / "map.json").write_text(json.dumps(map_json, indent=1), encoding="utf-8")
        print("[mv_port] map %d -> %d '%s' %dx%d ts=%d | walkable %d/%d | star lo/up %d/%d | vacuum %d | exits %d | spawn %s (%s)"
              % (map_id, map_id + args.offset, name, w, h, m["tilesetId"], walkable, wh, star_lo, star_up, vacuum,
                 len(port_exits), spawn, spawn_src))
        if sheets_cache.missing:
            print("[mv_port]   missing sheets: %s" % ", ".join(sorted(sheets_cache.missing)))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Port SMRPGSS story maps into Godot-ready assets (assets/port/map_<id>/).

Pipeline per map:
  1. lcf2xml dumps (.emu/.emt/.edb) cached in tools/sm2k_port/dump/
  2. lmu2png render (16px tiles) -> nearest-neighbour x3 -> map.png (48px tiles)
  3. collision grid from RPG_RT chipset passability (EasyRPG game_map semantics)
  4. exits from Teleport (10810) event commands -> map.json

Usage:
  python port_maps.py --selftest
  python port_maps.py [--maps 3,10,11,19,65,83] [--force]
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image

import parse_lcf

HERE = Path(__file__).resolve().parent
PROJECT_ROOT = HERE.parent.parent
DEFAULT_SM_ROOT = Path(
    r"C:\Users\jaydi\Downloads\opencode-windows-x64-baseline\smrpgss\repo"
    r"\SMRPGSS Extended Edition v1.2.4 (v1.7.0)"
)
DEFAULT_BIN = HERE / "bin"
DUMP_DIR = HERE / "dump"
DEFAULT_OUT = PROJECT_ROOT / "assets" / "port"
DEFAULT_MAPS = [3, 10, 11, 19, 65, 83]

TILE_RAW = 16
TILE_OUT = 48
UPSCALE = TILE_OUT // TILE_RAW

# --- passage formula (EasyRPG src/game_map.cpp + map_data.h) ---
BLOCK_C = 3000
BLOCK_D = 4000
BLOCK_E = 5000
BLOCK_E_END = 5144
BLOCK_F = 10000
BLOCK_F_END = 10144
DIRS = 0x0F
ABOVE = 0x10
WALL = 0x20
D_EDGE_IDS = set(range(20, 24)) | set(range(33, 38)) | {42, 43, 45, 46}

TELEPORT_CODE = 10810
MESSAGE_CODE = 10110  # ShowMessage
EXIT_TRIGGERS = {0: "action", 1: "touch"}  # 2 event-touch / 3 autorun / 4 parallel: skip


DIR_BITS = (1, 2, 4, 8)  # EasyRPG Passable bits: Down, Left, Right, Up


def lower_passage_bit(bit: int, raw: int, pd: list[int]) -> bool:
    """EasyRPG Game_Map::IsPassableLowerTile for one direction bit.

    Mirrors the original: wall autotile edges (D_EDGE_IDS) are walkable.
    """
    if raw < 0 or raw >= BLOCK_E_END:
        raw = BLOCK_E
    if raw >= BLOCK_E:
        idx = raw - BLOCK_E + 18
    elif raw >= BLOCK_D:
        idx = (raw - BLOCK_D) // 50 + 6
        aid = (raw - BLOCK_D) % 50
        if (pd[idx] & WALL) and aid in D_EDGE_IDS:
            return True
    elif raw >= BLOCK_C:
        idx = (raw - BLOCK_C) // 50 + 3
    else:
        idx = raw // 1000
    return (pd[idx] & bit) != 0


def lower_passage(raw: int, pd: list[int]) -> int:
    m = 0
    for bit in DIR_BITS:
        if lower_passage_bit(bit, raw, pd):
            m |= bit
    return m


def cell_passage(lo_raw: int, up_raw: int, pd: list[int], pu: list[int]) -> int:
    """Allowed move directions of a cell (EasyRPG Game_Map::IsPassableTile).

    Bit 1 = Down, 2 = Left, 4 = Right, 8 = Up (same numbering as RM2k).
    Upper layer is checked first; when its tile has the Above (star) flag the
    lower layer must allow the direction too. A non-Above upper tile decides
    alone. 0 means the hero cannot be on or enter this tile at all.
    """
    if up_raw < BLOCK_F or up_raw >= BLOCK_F_END:
        up_raw = BLOCK_F
    up = pu[up_raw - BLOCK_F]
    if not (up & ABOVE):
        return up & DIRS
    return (up & DIRS) & lower_passage(lo_raw, pd)


def cell_blocked(lo_raw: int, up_raw: int, pd: list[int], pu: list[int]) -> bool:
    return cell_passage(lo_raw, up_raw, pd, pu) == 0


def lower_star(raw: int, pd: list[int]) -> bool:
    """Star (Above) flag of a lower-layer tile: EasyRPG TilemapLayer::CreateTileCacheAt."""
    if raw < 0 or raw >= BLOCK_E_END:
        raw = BLOCK_E
    if raw >= BLOCK_E:
        idx = raw - BLOCK_E + 18
    elif raw >= BLOCK_D:
        idx = (raw - BLOCK_D) // 50 + 6
    elif raw >= BLOCK_C:
        idx = (raw - BLOCK_C) // 50 + 3
    else:
        idx = raw // 1000
    return bool(pd[idx] & ABOVE)


def upper_star(raw: int, pu: list[int]) -> bool:
    """Star (Above) flag of an upper-layer tile: drawn above the hero."""
    if raw < BLOCK_F or raw >= BLOCK_F_END:
        raw = BLOCK_F
    return bool(pu[raw - BLOCK_F] & ABOVE)


def build_masks(w, h, lower, upper, chipset):
    """Star (RM2k Above) row mask: cells drawn in map_over.png above the hero.

    EasyRPG z-order: lower star tiles and real upper star tiles are drawn above
    the hero; every other tile (lower and upper, star or not) stays below him.
    Tile 10000 is the empty upper-layer tile and never counts as a real upper
    tile (its chipset entry has the Above bit set only because it is blank).
    """
    pd, pu = chipset["pass_lower"], chipset["pass_upper"]
    star_rows = []
    for y in range(h):
        srow = []
        for x in range(w):
            i = y * w + x
            lo, up = lower[i], upper[i]
            sl = lower_star(lo, pd)
            su = (BLOCK_F < up < BLOCK_F_END) and upper_star(up, pu)
            srow.append("1" if (sl or su) else "0")
        star_rows.append("".join(srow))
    return star_rows


def compose_layers(
    full_png: Path,
    lower_png: Path,
    upper_png: Path,
    w: int,
    h: int,
    data: dict,
    chipset: dict,
) -> tuple[Image.Image, Image.Image, dict]:
    """Split a map into below-hero and above-hero (star) images at raw tile size.

    Mirrors EasyRPG z-order: non-star tiles below the hero, star (Above) tiles
    above it, upper layer after lower layer within each group.
    """
    full = Image.open(full_png).convert("RGBA")
    lo = Image.open(lower_png).convert("RGBA")
    up = Image.open(upper_png).convert("RGBA")
    below = Image.new("RGBA", full.size, (0, 0, 0, 0))
    over = Image.new("RGBA", full.size, (0, 0, 0, 0))
    pd, pu = chipset["pass_lower"], chipset["pass_upper"]
    t = TILE_RAW
    n_lo = n_up = 0
    for y in range(h):
        for x in range(w):
            i = y * w + x
            sl = lower_star(data["lower"][i], pd)
            up_raw = data["upper"][i]
            su = (BLOCK_F < up_raw < BLOCK_F_END) and upper_star(up_raw, pu)
            n_lo += int(sl)
            n_up += int(su)
            pos = (x * t, y * t)
            lblock = lo.crop((pos[0], pos[1], pos[0] + t, pos[1] + t))
            ublock = up.crop((pos[0], pos[1], pos[0] + t, pos[1] + t))
            if not sl:
                below.paste(lblock, pos, lblock)
            if not su:
                below.paste(ublock, pos, ublock)
            if sl:
                over.paste(lblock, pos, lblock)
            if su:
                over.paste(ublock, pos, ublock)
    # below + over (drawn above) must reproduce the naive full render, except
    # in cells where a star lower tile and a non-star upper tile overlap
    # (EasyRPG draws those upper-under/lower-over too; lmu2png's full render
    # does not) -- count those differing pixels for the report.
    comp = below.copy()
    comp.alpha_composite(over)
    cf, cc = full.getdata(), comp.getdata()
    diff = sum(1 for a, b in zip(cf, cc) if a != b)
    stats = {"star_lower": n_lo, "star_upper": n_up, "diff_vs_full": diff}
    return below, over, stats


def build_passage(w: int, h: int, lower: list[int], upper: list[int], chipset: dict) -> list[str]:
    """Per-cell passability rows: one hex digit per cell (1 down, 2 left, 4 right, 8 up)."""
    pd, pu = chipset["pass_lower"], chipset["pass_upper"]
    rows = []
    for y in range(h):
        row = []
        for x in range(w):
            i = y * w + x
            row.append(format(cell_passage(lower[i], upper[i], pd, pu), "x"))
        rows.append("".join(row))
    return rows


def build_blocked(w: int, h: int, lower: list[int], upper: list[int], chipset: dict) -> list[str]:
    passage = build_passage(w, h, lower, upper, chipset)
    return ["".join("0" if c != "0" else "1" for c in row) for row in passage]


def collect_teleports(events: list[dict], triggers: set[int] | None = None) -> list[dict]:
    """Teleport (10810) commands across event pages; triggers=None keeps every trigger."""
    out: list[dict] = []
    seen: set[tuple] = set()
    for ev in events:
        for page in ev["pages"]:
            if triggers is not None and page["trigger"] not in triggers:
                continue
            for code, params in page["commands"]:
                if code != TELEPORT_CODE or len(params) < 4:
                    continue
                try:
                    tmap, tx, ty = int(params[0]), int(params[1]), int(params[2])
                except ValueError:
                    continue
                key = (ev["x"], ev["y"], tmap, tx, ty)
                if key in seen:
                    continue
                seen.add(key)
                out.append({
                    "x": ev["x"], "y": ev["y"], "trigger": page["trigger"],
                    "target_map": tmap, "tx": tx, "ty": ty,
                })
    return out


def collect_exits(events: list[dict]) -> list[dict]:
    exits = []
    for t in collect_teleports(events, triggers=set(EXIT_TRIGGERS)):
        exits.append({
            "x": t["x"], "y": t["y"],
            "trigger": EXIT_TRIGGERS[t["trigger"]],
            "target_map": t["target_map"], "tx": t["tx"], "ty": t["ty"],
        })
    return exits



def marker_level_name(prompt: str, target_map: int, lmt: dict) -> str:
    """Level name for the World Map message, taken from "Enter <level>?"."""
    p = prompt.strip()
    if p.lower().startswith("enter "):
        level = p[6:].strip()
        if level.lower().startswith("the "):
            level = level[4:].strip()
        level = level.rstrip("?.! ").strip()
        if level:
            return level
    if not p:
        return lmt["maps"].get(target_map, {}).get("name", "") or "This level"
    return ""


def collect_world_map_markers(emu: Path, lmt: dict) -> list[dict]:
    """World Map (map 3) level markers: "Enter <level>?" prompt + teleport.

    Uses the action-trigger pages (RM2k trigger 0) only. The first Teleport
    command of the event is the default branch; the extra choices some
    events add later ("Enter Beginning./Enter End.") are not ported.
    """
    root = ET.parse(emu).getroot()
    m = root.find("Map")
    markers: list[dict] = []
    seen: set[tuple[int, int]] = set()
    for ev in m.iter("Event"):
        x = int(ev.findtext("x") or 0)
        y = int(ev.findtext("y") or 0)
        if (x, y) in seen:
            continue
        prompt = ""
        tele: list[str] = []
        for pg in ev.iter("EventPage"):
            if int(pg.findtext("trigger") or 0) != 0:
                continue
            for c in pg.iter("EventCommand"):
                code = int(c.findtext("code") or 0)
                if code == MESSAGE_CODE and not prompt:
                    prompt = (c.findtext("string") or "").strip()
                elif code == TELEPORT_CODE and not tele:
                    par = (c.findtext("parameters") or "").split()
                    if len(par) >= 3:
                        tele = par
        if not tele:
            continue
        try:
            target, tx, ty = int(tele[0]), int(tele[1]), int(tele[2])
        except ValueError:
            continue
        seen.add((x, y))
        markers.append({
            "x": x, "y": y, "prompt": prompt,
            "level": marker_level_name(prompt, target, lmt),
            "target_map": target, "tx": tx, "ty": ty,
        })
    return markers


def _find_ci(folder: Path, name: str) -> Path | None:
    """Case-insensitive file lookup for ChipSet / CharSet names."""
    if not folder.is_dir() or not name:
        return None
    low = name.lower()
    for p in folder.iterdir():
        if p.name.lower() == low or p.stem.lower() == low:
            return p
    return None


def _load_indexed_rgba(path: Path) -> Image.Image:
    """Load an RM2k paletted image; palette index 0 is transparent (EasyRPG)."""
    im = Image.open(path)
    if im.mode != "P":
        return im.convert("RGBA")
    rgba = im.convert("RGBA")
    mask = Image.frombytes("L", im.size, im.tobytes()).point(lambda v: 0 if v == 0 else 255)
    rgba.putalpha(mask)
    return rgba


def _tile_event_crop(chip: Image.Image, tile_id: int) -> Image.Image | None:
    """Chipset tile of an RM2k tile event (EasyRPG Cache::Tile). 0 = empty."""
    if tile_id <= 0 or tile_id >= 144:
        return None
    if tile_id < 48:
        x, y = 288 + (tile_id % 6) * 16, 128 + (tile_id // 6) * 16
    elif tile_id < 96:
        sub = tile_id - 48
        x, y = 384 + (sub % 6) * 16, (sub // 6) * 16
    else:
        sub = tile_id - 96
        x, y = 384 + (sub % 6) * 16, 128 + (sub // 6) * 16
    return chip.crop((x, y, x + 16, y + 16))


def _charset_event_crop(charset: Image.Image, block: int) -> Image.Image:
    """Standing frame (facing down, middle column) of one 72x128 charset block."""
    bx, by = (block % 4) * 72, (block // 4) * 128
    return charset.crop((bx + 24, by + 64, bx + 48, by + 96))


def _paste_icon(dst: Image.Image, icon: Image.Image, pos: tuple[int, int]) -> None:
    x, y = pos
    if x < 0:
        icon = icon.crop((-x, 0, icon.width, icon.height))
        x = 0
    if y < 0:
        icon = icon.crop((0, -y, icon.width, icon.height))
        y = 0
    if x >= dst.width or y >= dst.height or icon.width <= 0 or icon.height <= 0:
        return
    dst.alpha_composite(icon, (x, y))


def build_world_map_icons(emu: Path, sm_root: Path, chipsets: dict) -> tuple[Image.Image, Image.Image]:
    """Draw the World Map (map 3) event icons at raw 16px map size.

    RM2k events with an empty character name show a chipset tile
    (character_index, same mapping as EasyRPG Cache::Tile); other events show
    a charset frame. Layer 0 events stay below the hero, layer 1/2 go above.
    """
    root = ET.parse(emu).getroot()
    m = root.find("Map")
    w = int(m.findtext("width") or 0)
    h = int(m.findtext("height") or 0)
    cs_id = int(m.findtext("chipset_id") or 0)
    chip_name = chipsets.get(cs_id, {}).get("chipset_name", "")
    chip_path = _find_ci(sm_root / "ChipSet", chip_name)
    chip = _load_indexed_rgba(chip_path) if chip_path else None
    below = Image.new("RGBA", (w * TILE_RAW, h * TILE_RAW), (0, 0, 0, 0))
    above = Image.new("RGBA", (w * TILE_RAW, h * TILE_RAW), (0, 0, 0, 0))
    charsets: dict[str, Image.Image | None] = {}
    for ev in m.iter("Event"):
        pg = ev.find("pages/EventPage")
        if pg is None:
            continue
        x = int(ev.findtext("x") or 0)
        y = int(ev.findtext("y") or 0)
        cname = (pg.findtext("character_name") or "").strip()
        cidx = int(pg.findtext("character_index") or 0)
        layer = int(pg.findtext("layer") or 0)
        translucent = (pg.findtext("translucent") or "") == "T"
        icon = None
        if cname == "":
            if chip is not None:
                icon = _tile_event_crop(chip, cidx)
            pos = (x * TILE_RAW, y * TILE_RAW)
        else:
            key = cname.lower()
            if key not in charsets:
                cp = _find_ci(sm_root / "CharSet", cname)
                charsets[key] = _load_indexed_rgba(cp) if cp else None
            cs_img = charsets[key]
            if cs_img is not None:
                icon = _charset_event_crop(cs_img, cidx)
            pos = (x * TILE_RAW - 4, y * TILE_RAW - 16)
        if icon is None:
            continue
        if translucent:
            r, g, b, a = icon.split()
            icon = Image.merge("RGBA", (r, g, b, a.point(lambda v: v // 2)))
        _paste_icon(above if layer >= 1 else below, icon, pos)
    return below, above


def write_world_map(
    out_root: Path,
    emu: Path,
    lmt: dict,
    sm_root: Path | None = None,
    chipsets: dict | None = None,
    arrival_fixes: dict | None = None,
) -> Path:
    """Write assets/port/map_3/world_map.json (+ the event icon overlays)."""
    markers = collect_world_map_markers(emu, lmt)
    if arrival_fixes:
        for mk in markers:
            key = (3, mk["x"], mk["y"], mk["target_map"], mk["tx"], mk["ty"])
            if key in arrival_fixes:
                mk["tx"], mk["ty"] = arrival_fixes[key]
    dst = out_root / "map_3" / "world_map.json"
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(
        json.dumps({"markers": markers}, indent=1, ensure_ascii=False),
        encoding="utf-8",
    )
    if sm_root is not None and chipsets is not None:
        below, above = build_world_map_icons(emu, sm_root, chipsets)
        size = (below.width * UPSCALE, below.height * UPSCALE)
        below.resize(size, Image.NEAREST).save(dst.parent / "world_map_icons.png")
        above.resize(size, Image.NEAREST).save(dst.parent / "world_map_icons_over.png")
    return dst


def render_map(sm_root: Path, bin_dir: Path, map_stem: str, raw_png: Path, force: bool = False, flags: list[str] | None = None) -> Path:
    if raw_png.exists() and not force:
        return raw_png
    raw_png.parent.mkdir(parents=True, exist_ok=True)
    cmd = [
        str(bin_dir / "lmu2png.exe"), f"{map_stem}.lmu",
        "-d", "RPG_RT.ldb", "-o", str(raw_png), "-E",
    ]
    cmd.extend(flags or [])
    res = subprocess.run(cmd, cwd=str(sm_root), capture_output=True, text=True)
    if res.returncode != 0 or not raw_png.exists():
        raise RuntimeError(f"lmu2png failed for {map_stem}: {res.stdout}\n{res.stderr}")
    return raw_png


def upscale_png(src: Path, dst: Path, factor: int) -> Path:
    img = Image.open(src)
    big = img.resize((img.width * factor, img.height * factor), Image.NEAREST)
    dst.parent.mkdir(parents=True, exist_ok=True)
    big.save(dst)
    return dst


def upscale_image(img: Image.Image, factor: int) -> Image.Image:
    return img.resize((img.width * factor, img.height * factor), Image.NEAREST)


def find_panorama(sm_root: Path, name: str) -> Path | None:
    """Case-insensitive lookup of Panorama/<name>.png|.bmp."""
    if not name:
        return None
    folder = sm_root / "Panorama"
    if not folder.is_dir():
        return None
    want = name.lower()
    for f in folder.iterdir():
        if f.is_file() and f.stem.lower() == want and f.suffix.lower() in (".png", ".bmp"):
            return f
    return None


def export_panorama(sm_root: Path, out_dir: Path, data: dict) -> dict:
    """Copy the map's RM2k panorama (x3, opaque) and return its map.json fields."""
    if not data.get("parallax_flag"):
        return {}
    src = find_panorama(sm_root, data.get("parallax_name", ""))
    if src is None:
        print(f"  warn: panorama {data.get('parallax_name')!r} not found")
        return {}
    img = Image.open(src).convert("RGBA")
    out_dir.mkdir(parents=True, exist_ok=True)
    upscale_image(img, UPSCALE).save(out_dir / "panorama.png")
    return {
        "panorama_image": "panorama.png",
        "panorama_size": [img.width, img.height],
        "panorama_loop_x": bool(data["parallax_loop_x"]),
        "panorama_loop_y": bool(data["parallax_loop_y"]),
        "panorama_auto_loop_x": bool(data["parallax_auto_loop_x"]),
        "panorama_auto_loop_y": bool(data["parallax_auto_loop_y"]),
        "panorama_sx": int(data["parallax_sx"]),
        "panorama_sy": int(data["parallax_sy"]),
    }


def port_map(
    map_id: int,
    lmt: dict,
    chipsets: dict,
    sm_root: Path,
    bin_dir: Path,
    dump_dir: Path,
    out_root: Path,
    force: bool = False,
) -> dict:
    stem = f"Map{map_id:04d}"
    emu = parse_lcf.ensure_dump(bin_dir, sm_root, dump_dir, f"{stem}.lmu", force)
    data = parse_lcf.load_map(emu)
    w, h = data["width"], data["height"]
    if len(data["lower"]) != w * h or len(data["upper"]) != w * h:
        raise ValueError(f"{stem}: layer size mismatch ({len(data['lower'])}/{len(data['upper'])} vs {w*h})")
    chipset = chipsets.get(data["chipset_id"])
    if chipset is None:
        raise ValueError(f"{stem}: chipset {data['chipset_id']} missing from LDB")

    blocked = build_blocked(w, h, data["lower"], data["upper"], chipset)
    passage = build_passage(w, h, data["lower"], data["upper"], chipset)
    star_rows = build_masks(w, h, data["lower"], data["upper"], chipset)
    exits = collect_exits(data["events"])

    out_dir = out_root / f"map_{map_id}"
    raw_png = dump_dir / f"{stem}_raw.png"
    final_png = out_dir / "map.png"
    over_png = out_dir / "map_over.png"
    render_map(sm_root, bin_dir, stem, raw_png, force)
    img = Image.open(raw_png)
    if img.size != (w * TILE_RAW, h * TILE_RAW):
        raise ValueError(f"{stem}: render {img.size} != expected {(w * TILE_RAW, h * TILE_RAW)}")
    layer_stats = {}
    if force or not final_png.exists() or not over_png.exists():
        # -B: no background fill, so empty upper-layer pixels stay transparent
        raw_lo = render_map(sm_root, bin_dir, stem, dump_dir / f"{stem}_lower.png", force, flags=["-B", "-U"])
        raw_up = render_map(sm_root, bin_dir, stem, dump_dir / f"{stem}_upper.png", force, flags=["-B", "-L"])
        below, over, layer_stats = compose_layers(raw_png, raw_lo, raw_up, w, h, data, chipset)
        out_dir.mkdir(parents=True, exist_ok=True)
        upscale_image(below, UPSCALE).save(final_png)
        upscale_image(over, UPSCALE).save(over_png)

    entry = {
        "map_id": map_id,
        "name": lmt["maps"].get(map_id, {}).get("name", stem),
        "tile_size": TILE_OUT,
        "width": w,
        "height": h,
        "image": "map.png",
        "over_image": "map_over.png",
        "blocked": blocked,
        "passage": passage,
        "star": star_rows,
        "exits": exits,
    }
    entry.update(export_panorama(sm_root, out_dir, data))
    return {"entry": entry, "out_dir": out_dir, "data": data, "chipset": chipset, "layer_stats": layer_stats}


def nearest_open(blocked: list[str], w: int, h: int, x: int, y: int, max_r: int = 12) -> tuple[int, int] | None:
    if 0 <= x < w and 0 <= y < h and blocked[y][x] == "0":
        return x, y
    for r in range(1, max_r + 1):
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                if max(abs(dx), abs(dy)) != r:
                    continue
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and blocked[ny][nx] == "0":
                    return nx, ny
    return None


def resolve_spawn(lmt: dict, start_events: list[dict], ported: set[int]) -> tuple[int, int, int]:
    st = lmt.get("start") or {}
    if st.get("map") in ported:
        return st["map"], st["x"], st["y"]
    for t in collect_teleports(start_events):
        if t["target_map"] in ported:
            return t["target_map"], t["tx"], t["ty"]
    return min(ported), 1, 1


def port_all(
    map_ids: list[int],
    sm_root: Path,
    bin_dir: Path,
    out_root: Path,
    force: bool = False,
) -> dict:
    dump_dir = DUMP_DIR
    lmt = parse_lcf.load_lmt(parse_lcf.ensure_dump(bin_dir, sm_root, dump_dir, "RPG_RT.lmt", force))
    chipsets = parse_lcf.load_chipsets(parse_lcf.ensure_dump(bin_dir, sm_root, dump_dir, "RPG_RT.ldb", force))
    ported = set(map_ids)

    start_map_id = (lmt.get("start") or {}).get("map", 0)
    need = list(dict.fromkeys(map_ids + ([start_map_id] if start_map_id else [])))
    start_events: list[dict] = []
    results = {}
    for mid in need:
        if mid == start_map_id and mid not in ported:
            emu = parse_lcf.ensure_dump(bin_dir, sm_root, dump_dir, f"Map{mid:04d}.lmu", force)
            start_events = parse_lcf.load_map(emu)["events"]
        elif mid in ported:
            results[mid] = port_map(mid, lmt, chipsets, sm_root, bin_dir, dump_dir, out_root, force)

    # arrivals between ported maps must land on walkable tiles (RM ignores
    # passability on teleport; a blocked arrival would soft-lock the player)
    arrival_fixes: dict[tuple, tuple[int, int]] = {}
    for mid, res in results.items():
        for ex in res["entry"]["exits"]:
            t = ex["target_map"]
            if t not in results:
                continue
            te = results[t]["entry"]
            spot = nearest_open(te["blocked"], te["width"], te["height"], ex["tx"], ex["ty"])
            if spot is None:
                print(f"  warn: map{mid} exit -> map{t} arrival ({ex['tx']},{ex['ty']}) has no open tile in radius")
            elif spot != (ex["tx"], ex["ty"]):
                print(f"  fixup: map{mid} exit -> map{t} arrival ({ex['tx']},{ex['ty']}) blocked; moved to {spot}")
                arrival_fixes[(mid, ex["x"], ex["y"], t, ex["tx"], ex["ty"])] = tuple(spot)
                ex["tx"], ex["ty"] = spot

    spawn_map, spawn_x, spawn_y = resolve_spawn(lmt, start_events, ported)
    if spawn_map in results:
        se = results[spawn_map]["entry"]
        spot = nearest_open(se["blocked"], se["width"], se["height"], spawn_x, spawn_y)
        if spot is None:
            print(f"  warn: spawn ({spawn_x},{spawn_y}) on map{spawn_map} has no open tile in radius")
        elif spot != (spawn_x, spawn_y):
            print(f"  fixup: spawn ({spawn_x},{spawn_y}) on map{spawn_map} blocked; moved to {spot}")
            spawn_x, spawn_y = spot
        se["spawn"] = {"x": spawn_x, "y": spawn_y}

    out_root.mkdir(parents=True, exist_ok=True)
    for mid, res in results.items():
        path = res["out_dir"] / "map.json"
        path.write_text(json.dumps(res["entry"], indent=1, ensure_ascii=False), encoding="utf-8")

    if 3 in results:
        write_world_map(out_root, dump_dir / "Map0003.emu", lmt, sm_root, chipsets, arrival_fixes)

    config = {
        "level_1_map": spawn_map,
        "spawn": {"x": spawn_x, "y": spawn_y},
        "maps": sorted(ported),
        "tile_size": TILE_OUT,
    }
    (out_root / "port_config.json").write_text(json.dumps(config, indent=1), encoding="utf-8")
    return {"results": results, "spawn": (spawn_map, spawn_x, spawn_y), "lmt": lmt, "chipsets": chipsets}


def selftest(sm_root: Path, bin_dir: Path) -> None:
    dump_dir = DUMP_DIR
    lmt = parse_lcf.load_lmt(parse_lcf.ensure_dump(bin_dir, sm_root, dump_dir, "RPG_RT.lmt"))
    assert len(lmt["maps"]) >= 600, f"LMT maps: {len(lmt['maps'])}"
    assert lmt["start"] == {"map": 18, "x": 1, "y": 1}, lmt["start"]
    assert lmt["maps"][83]["name"] == "Mushroom Way", lmt["maps"][83]
    print(f"[ok] LMT: {len(lmt['maps'])} maps, start={lmt['start']}")

    chipsets = parse_lcf.load_chipsets(parse_lcf.ensure_dump(bin_dir, sm_root, dump_dir, "RPG_RT.ldb"))
    cs1 = chipsets[1]
    assert len(cs1["pass_lower"]) == 162, len(cs1["pass_lower"])
    assert len(cs1["pass_upper"]) == 144, len(cs1["pass_upper"])
    print(f"[ok] chipset 1 F0 upper={cs1['pass_upper'][0]} (expect 31 = all dirs + star)")

    m10emu = parse_lcf.ensure_dump(bin_dir, sm_root, dump_dir, "Map0010.lmu")
    m10 = parse_lcf.load_map(m10emu)
    assert (m10["width"], m10["height"]) == (40, 20), (m10["width"], m10["height"])
    assert len(m10["lower"]) == 800 and len(m10["upper"]) == 800
    print(f"[ok] Map0010: {m10['width']}x{m10['height']}, chipset {m10['chipset_id']}, {len(m10['events'])} events")

    cs10 = chipsets[m10["chipset_id"]]
    assert cs10["pass_upper"][0] & ABOVE, f"chipset {m10['chipset_id']} F0 lacks star bit: {cs10['pass_upper'][0]}"
    blocked = build_blocked(40, 20, m10["lower"], m10["upper"], cs10)
    n_blocked = sum(row.count("1") for row in blocked)
    assert 0 < n_blocked < 800, f"blocked count {n_blocked}"
    print(f"[ok] Map0010 collision: {n_blocked}/800 blocked ({100*n_blocked//800}%)")

    exits10 = collect_exits(m10["events"])
    assert any(e["target_map"] == 11 for e in exits10), exits10
    print(f"[ok] Map0010 exits: {exits10}")

    m3 = parse_lcf.load_map(parse_lcf.ensure_dump(bin_dir, sm_root, dump_dir, "Map0003.lmu"))
    exits3 = collect_exits(m3["events"])
    targets3 = {e["target_map"] for e in exits3}
    for want in (11, 19, 65, 83):
        assert want in targets3, f"World Map missing exit to {want}; have {sorted(targets3)}"
    print(f"[ok] Map0003 (hub): {len(exits3)} exits, targets include 11/19/65/83")

    m18 = parse_lcf.load_map(parse_lcf.ensure_dump(bin_dir, sm_root, dump_dir, "Map0018.lmu"))
    spawn = resolve_spawn(lmt, m18["events"], {3, 10, 11, 19, 65, 83})
    assert spawn == (10, 3, 6), spawn
    print(f"[ok] spawn resolution: {lmt['start']} -> first teleport -> {spawn}")

    for mid in DEFAULT_MAPS:
        m = parse_lcf.load_map(parse_lcf.ensure_dump(bin_dir, sm_root, dump_dir, f"Map{mid:04d}.lmu"))
        raw = dump_dir / f"Map{mid:04d}_selftest.png"
        render_map(sm_root, bin_dir, f"Map{mid:04d}", raw)
        img = Image.open(raw)
        expect = (m["width"] * TILE_RAW, m["height"] * TILE_RAW)
        assert img.size == expect, f"Map{mid:04d}: render {img.size} != {expect}"
        print(f"[ok] Map{mid:04d} render {img.size[0]}x{img.size[1]} @ {TILE_RAW}px tiles")
    print("SELFTEST PASS")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--maps", default=",".join(str(m) for m in DEFAULT_MAPS))
    ap.add_argument("--sm-root", type=Path, default=DEFAULT_SM_ROOT)
    ap.add_argument("--bin", type=Path, default=DEFAULT_BIN)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--force", action="store_true", help="re-dump XML and re-render")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()

    if not args.sm_root.is_dir():
        print(f"error: SMRPGSS root not found: {args.sm_root}", file=sys.stderr)
        return 2

    if args.selftest:
        selftest(args.sm_root, args.bin)
        return 0

    map_ids = [int(s) for s in args.maps.split(",") if s.strip()]
    out = port_all(map_ids, args.sm_root, args.bin, args.out, force=args.force)
    sm, sx, sy = out["spawn"]
    print(f"spawn: map {sm} at ({sx},{sy})  level_1_map={sm}")
    for mid in sorted(out["results"]):
        res = out["results"][mid]
        e = res["entry"]
        n_blocked = sum(r.count("1") for r in e["blocked"])
        total = e["width"] * e["height"]
        n_local = sum(1 for x in e["exits"] if x["target_map"] in out["results"])
        ls = res.get("layer_stats") or {}
        extra = ""
        if ls:
            extra = (
                f"  star lo/up {ls['star_lower']}/{ls['star_upper']}"
                f"  split-diff {ls['diff_vs_full']}px"
            )
        print(
            f"  map_{mid}: {e['name']!r} {e['width']}x{e['height']} "
            f"blocked {100*n_blocked//total}%  exits {len(e['exits'])} ({n_local} to ported maps){extra}"
        )
    print(f"wrote {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

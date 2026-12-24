#!/usr/bin/env python3
"""Compile SMRPGSS map events (people, enemies, treasures) into Godot data.

Reads tools/sm2k_port/dump/MapNNNN.emu + RPG_RT.edb (lcf2xml dumps) and writes:
  assets/port/map_<id>/events.json      pages + flat compiled scripts
  assets/port/map_<id>/charsets/*.png   charset sheets used by the map
  assets/port/battle_data.json          actors, enemies, troops, items

Usage:
  python port_events.py [--maps 8] [--force]
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image

import parse_lcf
import port_maps

HERE = Path(__file__).resolve().parent
DEFAULT_OUT = port_maps.DEFAULT_OUT
DEFAULT_SM_ROOT = port_maps.DEFAULT_SM_ROOT

# Map specific settings for the port (story state when the player arrives).
MAP_CONFIG: dict[int, dict] = {
    8: {
        # 2 Luigi 01 (cutscene decor), 5 Masta tutorial cutscene, 42/44/45/72 push
        # block puzzle, 51/73 Alacra "Dude Jped" cutscene: not ported yet.
        "skip_events": {2, 5, 42, 44, 45, 51, 70, 72, 73},
        # The port starts inside Mushroom Pass: switch 9 "Into Mushroom Pass"
        # turns off the enter cutscene (event 4) and its warp to Mario's Pad.
        "init_switches": [9],
        # Quest system not ported: set Current Quest ID (196) = 1 so the
        # Mushroom Pass quest pages (goombas, Blue Rock) are active.
        "init_vars": {"196": 1},
    },
}
# Common events that are cosmetic / not safe to inline.
SKIP_COMMON = {4, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30,
               31, 32, 33, 34, 35, 36, 37, 38, 39, 41, 42, 43, 45, 46, 47, 49,
               51, 52, 53, 55, 56, 58, 61, 62, 65, 66, 73, 74, 75, 77, 81, 82,
               83, 84, 88, 89, 133}
MAX_COMMON_DEPTH = 3


def t(e, tag: str) -> str:
    x = e.find(tag)
    return (x.text or "").strip() if x is not None and x.text else ""


def clean_text(s: str) -> str:
    s = re.sub(r"\\[cC]\[\d+\]", "", s)
    s = re.sub(r"\\v\[(\d+)\]", r"{v:\1}", s)
    s = re.sub(r"\\[.\|!\-^<>]", "", s)
    s = s.replace("\\n", "\n")
    return s.strip("\n")


SPEAKER_RE = re.compile(r"^\\c\[\d+\]([^:]+):\s*\\c\[0\]\s*$")


def split_message(lines: list[str]) -> tuple[str, str]:
    """Return (speaker, text) for one RM2k message box."""
    who = ""
    body = list(lines)
    if body:
        m = SPEAKER_RE.match(body[0].strip())
        if m:
            who = m.group(1).strip()
            body = body[1:]
    return who, clean_text("\n".join(body))


# ---------------------------------------------------------------------------
# Command tree -> flat instruction list
# ---------------------------------------------------------------------------

def parse_cond_branch(p: list[int]) -> dict:
    if not p:
        return {"k": "false"}
    kind = p[0]
    if kind == 0 and len(p) >= 3:
        return {"k": "sw", "id": p[1], "on": p[2] == 0}
    if kind == 1 and len(p) >= 5:
        return {"k": "var", "id": p[1], "vt": p[2], "val": p[3], "cmp": p[4]}
    if kind == 2 and len(p) >= 3:
        return {"k": "timer", "sec": p[1], "mode": p[2]}
    return {"k": "false"}


def decode_route(stream: list[int]) -> list[list]:
    out: list[list] = []
    i = 0
    n = len(stream)
    while i < n:
        c = stream[i]
        i += 1
        if c in (32, 33):
            if i < n:
                out.append([c, stream[i]])
                i += 1
        elif c == 34:
            if i < n:
                ln = stream[i]
                i += 1
                name = bytes(stream[i:i + ln]).decode("latin1", "ignore")
                i += ln
                idx = stream[i] if i < n else 0
                i += 1
                out.append([c, name, idx])
        elif c == 35:
            if i < n:
                ln = stream[i]
                i += 1
                name = bytes(stream[i:i + ln]).decode("latin1", "ignore")
                i += ln
                vols = stream[i:i + 3]
                i += 3
                out.append([c, name] + vols)
        else:
            out.append([c])
    return out


class Compiler:
    def __init__(self, common_events: dict[int, list[dict]]):
        self.common = common_events
        self.notes: list[str] = []

    # ---- pass 1: linear commands -> tree with nested blocks
    def build_tree(self, cmds: list[dict], depth: int = 0) -> list[dict]:
        items: list[dict] = []
        i = 0
        while i < len(cmds):
            c = cmds[i]
            if c["code"] == 10110:
                lines = [c["string"]]
                j = i + 1
                while j < len(cmds) and cmds[j]["code"] == 20110 and cmds[j]["indent"] == c["indent"]:
                    lines.append(cmds[j]["string"])
                    j += 1
                who, text = split_message(lines)
                if text or who:
                    items.append({"code": "msg", "op": "msg", "indent": c["indent"], "who": who, "text": text})
                i = j
                continue
            if c["code"] == 20110:
                i += 1
                continue
            items.append(c)
            i += 1

        root: list[dict] = []
        stack = [{"kind": "root", "indent": -1, "list": root}]
        for c in items:
            code, ind, s, p = c["code"], c["indent"], c.get("string", ""), c.get("params", [])
            while len(stack) > 1 and ind < stack[-1]["indent"]:
                stack.pop()
            top = stack[-1]
            cur = top["list"]
            if code in (10, 12110, 12210, 12310, 22210, 11340, 11350):
                continue
            if code == 12010:
                op = {"op": "if", "cond": parse_cond_branch(p), "then": [], "else": []}
                cur.append(op)
                stack.append({"kind": "if", "indent": ind, "list": op["then"], "op": op})
            elif code == 22010:
                if top["kind"] == "if" and top["indent"] == ind:
                    top["list"] = top["op"]["else"]
            elif code == 22011:
                if top["kind"] == "if" and top["indent"] == ind:
                    stack.pop()
            elif code == 10140:
                op = {"op": "choice", "cancel": p[0] if p else 0, "options": [], "branches": []}
                cur.append(op)
                stack.append({"kind": "choice", "indent": ind, "op": op, "list": None})
            elif code == 20140:
                if top["kind"] == "choice" and top["indent"] == ind:
                    oi = p[0] if p else len(top["op"]["options"])
                    while len(top["op"]["options"]) <= oi:
                        top["op"]["options"].append("")
                        top["op"]["branches"].append([])
                    top["op"]["options"][oi] = clean_text(s)
                    top["list"] = top["op"]["branches"][oi]
            elif code == 20141:
                if top["kind"] == "choice" and top["indent"] == ind:
                    stack.pop()
            elif code == 10710:
                op = {"op": "battle", "troop": p[1] if len(p) > 1 else 0, "bg": s,
                      "escape": p[3] if len(p) > 3 else 0, "defeat": p[4] if len(p) > 4 else 0,
                      "first": p[5] if len(p) > 5 else 0, "win": [], "esc": [], "def": []}
                cur.append(op)
                stack.append({"kind": "battle", "indent": ind, "op": op, "list": None})
            elif code in (20710, 20711, 20712, 20713):
                if top["kind"] == "battle" and top["indent"] == ind:
                    if code == 20710:
                        top["list"] = top["op"]["win"]
                    elif code == 20711:
                        top["list"] = top["op"]["esc"]
                    elif code == 20712:
                        top["list"] = top["op"]["def"]
                    else:
                        stack.pop()
            elif code == 12330:
                cid = p[1] if len(p) > 1 else 0
                if cid in self.common and cid not in SKIP_COMMON and depth < MAX_COMMON_DEPTH:
                    cur.extend(self.build_tree(self.common[cid], depth + 1))
            elif code == "msg":
                cur.append(c)
            else:
                op = self.simple_op(c)
                if op is not None:
                    cur.append(op)
        return root

    def simple_op(self, c: dict) -> dict | None:
        code, s, p = c["code"], c.get("string", ""), c.get("params", [])
        if code == 10210 and len(p) >= 4:
            return {"op": "sw", "a": p[1], "b": p[2], "m": p[3]}
        if code == 10220 and len(p) >= 7:
            return {"op": "var", "a": p[1], "b": p[2], "m": p[3], "t": p[4], "v": p[5], "v2": p[6]}
        if code == 72000:
            return None
        if code == 10810 and len(p) >= 3:
            return {"op": "tp", "map": p[0], "x": p[1], "y": p[2], "dir": p[3] if len(p) > 3 else 2}
        if code == 11330 and len(p) >= 5:
            return {"op": "move", "target": p[0], "freq": p[1], "repeat": 1, "skip": p[3],
                    "route": decode_route(p[4:])}
        if code == 11410 and p:
            return {"op": "wait", "t": min(p[0] / 10.0, 3.0)}
        if code == 11010:
            return {"op": "fade", "hide": True}
        if code == 11020:
            return {"op": "fade", "hide": False}
        if code == 12320:
            return {"op": "erase"}
        if code == 11550 and s:
            return {"op": "sfx", "name": s}
        if code == 10310 and len(p) >= 3:
            return {"op": "gold", "m": p[0], "t": p[1], "v": p[2]}
        if code == 10320 and len(p) >= 3:
            cnt = p[4] if len(p) > 4 and p[4] > 0 else 1
            return {"op": "item", "m": p[0], "t": p[1], "id": p[2], "n": cnt}
        if code == 12120 and s:
            return {"op": "jmp_name", "name": clean_text(s)}
        if code == 12110:
            return {"op": "nop", "label": clean_text(s)}
        return None

    # ---- pass 2: tree -> flat instructions with jump targets
    def flatten(self, block: list[dict]) -> list[dict]:
        out: list[dict] = []
        labels: dict[str, int] = {}
        fixups: list[int] = []
        self._emit(block, out, labels, fixups)
        for idx in fixups:
            name = out[idx]["name"]
            out[idx] = {"op": "jmp", "to": labels.get(name, idx + 1)}
        for i, ins in enumerate(out):
            if ins["op"] == "nop" and ins.get("label"):
                labels.setdefault(ins["label"], i)
        return out

    def _emit(self, block: list[dict], out: list[dict], labels: dict[str, int], fixups: list[int]) -> None:
        i = 0
        while i < len(block):
            node = block[i]
            op = node["op"]
            if op == "msg":
                out.append({"op": "msg", "who": node.get("who", ""), "text": node.get("text", "")})
                i += 1
            elif op == "if":
                cond = node["cond"]
                if not node["else"]:
                    jf = len(out)
                    out.append({"op": "if_false", "cond": cond, "to": 0})
                    self._emit(node["then"], out, labels, fixups)
                    out[jf]["to"] = len(out)
                else:
                    jf = len(out)
                    out.append({"op": "if_false", "cond": cond, "to": 0})
                    self._emit(node["then"], out, labels, fixups)
                    jp = len(out)
                    out.append({"op": "jmp", "to": 0})
                    out[jf]["to"] = len(out)
                    self._emit(node["else"], out, labels, fixups)
                    out[jp]["to"] = len(out)
                i += 1
            elif op == "choice":
                n = len(node["options"])
                ch = {"op": "choice", "options": node["options"], "cancel": node["cancel"], "targets": [0] * n}
                out.append(ch)
                ends: list[int] = []
                for bi in range(n):
                    ch["targets"][bi] = len(out)
                    if bi < len(node["branches"]):
                        self._emit(node["branches"][bi], out, labels, fixups)
                    if bi < n - 1 and node["branches"][bi]:
                        ends.append(len(out))
                        out.append({"op": "jmp", "to": 0})
                end_pc = len(out)
                for e in ends:
                    out[e]["to"] = end_pc
                i += 1
            elif op == "battle":
                b = {"op": "battle", "troop": node["troop"], "bg": node["bg"], "escape": node["escape"],
                     "defeat": node["defeat"], "first": node["first"], "win": 0, "esc": 0, "def": 0, "next": 0}
                out.append(b)
                ends: list[int] = []
                for key in ("win", "esc", "def"):
                    if node[key]:
                        b[key] = len(out)
                        self._emit(node[key], out, labels, fixups)
                        ends.append(len(out))
                        out.append({"op": "jmp", "to": 0})
                b["next"] = len(out)
                for key in ("win", "esc", "def"):
                    if not node[key]:
                        b[key] = b["next"]
                for e in ends:
                    out[e]["to"] = b["next"]
                i += 1
            elif op == "jmp_name":
                fixups.append(len(out))
                out.append(node)
                i += 1
            elif op == "nop":
                if node.get("label"):
                    labels.setdefault(node["label"], len(out))
                i += 1
            else:
                out.append(node)
                i += 1


# ---------------------------------------------------------------------------
# Data extraction
# ---------------------------------------------------------------------------

def load_common_events(edb: Path) -> dict[int, list[dict]]:
    root = ET.parse(edb).getroot()
    out: dict[int, list[dict]] = {}
    for ce in root.iter("CommonEvent"):
        cmds = []
        for c in ce.iter("EventCommand"):
            cmds.append({
                "code": int(t(c, "code") or 0), "indent": int(t(c, "indent") or 0),
                "string": c.findtext("string") or "",
                "params": [int(v) for v in (c.findtext("parameters") or "").split() if re.fullmatch(r"-?\d+", v)],
            })
        out[int(ce.get("id") or 0)] = cmds
    return out


def read_page(pg, compiler: Compiler) -> dict:
    cond = pg.find("condition/EventPageCondition")
    cond_out = {"sw": [], "var": []}
    if cond is not None:
        flags = cond.find("flags/EventPageCondition_Flags")
        active = {f.tag for f in flags if (f.text or "") == "T"} if flags is not None else set()
        if "switch_a" in active:
            cond_out["sw"].append([int(t(cond, "switch_a_id") or 0), True])
        if "switch_b" in active:
            cond_out["sw"].append([int(t(cond, "switch_b_id") or 0), True])
        if "variable" in active:
            cond_out["var"].append([int(t(cond, "variable_id") or 0),
                                    int(t(cond, "compare_operator") or 0),
                                    int(t(cond, "variable_value") or 0)])
        for other in ("item", "actor", "timer"):
            if other in active:
                cond_out["unsupported"] = True
    cmds = []
    for c in pg.iter("EventCommand"):
        cmds.append({
            "code": int(t(c, "code") or 0), "indent": int(t(c, "indent") or 0),
            "string": c.findtext("string") or "",
            "params": [int(v) for v in (c.findtext("parameters") or "").split() if re.fullmatch(r"-?\d+", v)],
        })
    route = pg.find("move_route/MoveRoute")
    rcmds = []
    if route is not None:
        for mc in route.iter("MoveCommand"):
            rcmds.append({
                "c": int(t(mc, "command_id") or 0),
                "a": int(t(mc, "parameter_a") or 0) if t(mc, "parameter_a") else None,
                "s": mc.findtext("parameter_string") or "",
            })
    tree = compiler.build_tree(cmds)
    script = compiler.flatten(tree)
    cname = t(pg, "character_name")
    return {
        "trigger": int(t(pg, "trigger") or 0),
        "sprite": cname,
        "index": int(t(pg, "character_index") or 0),
        "dir": int(t(pg, "character_direction") or 2),
        "layer": int(t(pg, "layer") or 1),
        "translucent": (t(pg, "translucent") == "T"),
        "move_type": int(t(pg, "move_type") or 0),
        "move_freq": int(t(pg, "move_frequency") or 3),
        "move_speed": int(t(pg, "move_speed") or 3),
        "anim_type": int(t(pg, "animation_type") or 0),
        "cond": cond_out,
        "route_rep": (t(route, "repeat") == "T") if route is not None else True,
        "route": rcmds,
        "script": script,
    }


def copy_charsets(names: set[str], sm_root: Path, out_dir: Path) -> dict[str, str]:
    out_dir.mkdir(parents=True, exist_ok=True)
    sheets: dict[str, str] = {}
    for name in sorted(names):
        p = port_maps._find_ci(sm_root / "CharSet", name)
        if p is None:
            print(f"  warn: charset {name!r} not found")
            continue
        img = port_maps._load_indexed_rgba(p)
        safe = re.sub(r"[^a-z0-9_]+", "_", name.lower())
        img.save(out_dir / f"{safe}.png")
        sheets[name.lower()] = f"charsets/{safe}.png"
    return sheets


def compile_map(map_id: int, sm_root: Path, dump_dir: Path, out_root: Path, force: bool = False) -> dict:
    cfg = MAP_CONFIG.get(map_id, {})
    lmt = parse_lcf.load_lmt(dump_dir / "RPG_RT.emt")
    edb = dump_dir / "RPG_RT.edb"
    emu = parse_lcf.ensure_dump(port_maps.DEFAULT_BIN, sm_root, dump_dir, f"Map{map_id:04d}.lmu", force)
    common = load_common_events(edb)
    compiler = Compiler(common)
    skip = set(cfg.get("skip_events", set()))
    root = ET.parse(emu).getroot()
    m = root.find("Map")
    out_dir = out_root / f"map_{map_id}"
    out_dir.mkdir(parents=True, exist_ok=True)
    # Tile events: RM2k pages with an empty character name and character_index > 0
    # draw a chipset tile (bridges, stairs, floor). The tile also decides the
    # passability of its cell (EasyRPG: layer-below tile event overrides map chip).
    chipset = parse_lcf.load_chipsets(edb).get(int(m.findtext("chipset_id") or 0), {})
    chip_path = port_maps._find_ci(sm_root / "ChipSet", chipset.get("chipset_name", ""))
    chip_img = port_maps._load_indexed_rgba(chip_path) if chip_path else None
    pass_upper = chipset.get("pass_upper", [])
    tiles_out: dict[str, dict] = {}
    events = []
    charset_names: set[str] = set()
    for ev in m.iter("Event"):
        eid = int(ev.get("id") or 0)
        if eid in skip:
            continue
        pages = []
        for pg in ev.iter("EventPage"):
            p = read_page(pg, compiler)
            # keep pages the port understands: action/touch/collision triggers
            if p["trigger"] not in (0, 1, 2):
                continue
            pages.append(p)
            if p["sprite"].strip():
                charset_names.add(p["sprite"].strip())
            else:
                tid = int(p.get("index", 0))
                if 0 < tid < 144 and tid not in [int(k) for k in tiles_out]:
                    tile_dir = out_dir / "tiles"
                    tile_dir.mkdir(parents=True, exist_ok=True)
                    crop = port_maps._tile_event_crop(chip_img, tid) if chip_img is not None else None
                    if crop is not None:
                        crop.save(tile_dir / f"tile_{tid}.png")
                        bits = pass_upper[tid] if tid < len(pass_upper) else 0
                        tiles_out[str(tid)] = {"pass": bits & 0x0F, "above": bool(bits & 0x10),
                                               "img": f"tiles/tile_{tid}.png"}
        if not pages:
            continue
        ev_out = {
            "id": eid, "name": t(ev, "name"),
            "x": int(t(ev, "x") or 0), "y": int(t(ev, "y") or 0),
            "pages": pages,
        }
        events.append(ev_out)
    sheets = copy_charsets(charset_names, sm_root, out_dir / "charsets")
    data = {
        "map_id": map_id,
        "map_name": lmt["maps"].get(map_id, {}).get("name", ""),
        "init": {"switches": cfg.get("init_switches", []), "vars": cfg.get("init_vars", {})},
        "charsets": sheets,
        "tiles": tiles_out,
        "events": events,
    }
    (out_dir / "events.json").write_text(json.dumps(data, indent=1, ensure_ascii=False), encoding="utf-8")
    n_ops = sum(len(p["script"]) for e in events for p in e["pages"])
    print(f"map {map_id}: {len(events)} events, {n_ops} compiled ops, charsets {sorted(sheets)}")
    return data


def write_battle_data(sm_root: Path, dump_dir: Path, out_root: Path) -> None:
    edb = dump_dir / "RPG_RT.edb"
    root = ET.parse(edb).getroot()
    db = root.find("Database")
    actors = {}
    for a in db.iter("Actor"):
        aid = int(a.get("id") or 0)
        p = a.find("parameters/Parameters")
        if p is None:
            continue

        def lvl1(tag: str) -> int:
            vals = (p.findtext(tag) or "").split()
            return int(vals[0]) if vals else 0
        actors[str(aid)] = {
            "name": t(a, "name"), "hp": lvl1("maxhp"), "sp": lvl1("maxsp"),
            "atk": lvl1("attack"), "def": lvl1("defense"), "agi": lvl1("agility"),
        }
    enemies = {}
    for e in db.iter("Enemy"):
        eid = int(e.get("id") or 0)
        if not t(e, "name"):
            continue
        enemies[str(eid)] = {
            "name": t(e, "name"), "hp": int(t(e, "max_hp") or 0), "sp": int(t(e, "max_sp") or 0),
            "atk": int(t(e, "attack") or 0), "def": int(t(e, "defense") or 0),
            "agi": int(t(e, "agility") or 0), "exp": int(t(e, "exp") or 0),
            "gold": int(t(e, "gold") or 0),
        }
    troops = {}
    for tr in db.iter("Troop"):
        tid = int(tr.get("id") or 0)
        if not t(tr, "name"):
            continue
        members = []
        for mem in tr.iter("TroopMember"):
            members.append({"enemy": int(t(mem, "enemy_id") or 0)})
        if members:
            troops[str(tid)] = {"name": t(tr, "name"), "members": members}
    items = {}
    for it in db.iter("Item"):
        iid = int(it.get("id") or 0)
        if not t(it, "name"):
            continue
        items[str(iid)] = {
            "name": t(it, "name"), "hp": int(t(it, "recover_hp") or 0),
            "sp": int(t(it, "recover_sp") or 0), "price": int(t(it, "price") or 0),
        }
    out = {"actors": actors, "enemies": enemies, "troops": troops, "items": items}
    (out_root / "battle_data.json").write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8")
    print(f"battle_data.json: {len(actors)} actors, {len(enemies)} enemies, {len(troops)} troops, {len(items)} items")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--maps", default="8")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    args = ap.parse_args()
    out_root = Path(args.out)
    for mid in [int(x) for x in args.maps.split(",") if x.strip()]:
        compile_map(mid, DEFAULT_SM_ROOT, port_maps.DUMP_DIR, out_root, args.force)
    write_battle_data(DEFAULT_SM_ROOT, port_maps.DUMP_DIR, out_root)
    return 0


if __name__ == "__main__":
    sys.exit(main())

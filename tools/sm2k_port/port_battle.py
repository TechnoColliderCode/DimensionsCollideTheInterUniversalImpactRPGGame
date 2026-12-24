"""Compile the SMRPGSS (RPG Maker 2003) battle database and assets for the
Godot battle scene.

Reads tools/sm2k_port/dump/RPG_RT.edb (lcf2xml dump of RPG_RT.ldb) and copies
the battle graphics from the original game folder into assets/port/battle/.

Output:
  assets/port/battle_data.json
  assets/port/battle/backdrop/<name>.png   (Backdrop folder)
  assets/port/battle/monster/<name>.png    (Monster folder)
  assets/port/battle/faces/mlfaces.png     (FaceSet/MLFaces.bmp)
"""
from __future__ import annotations

import json
import re
import shutil
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import port_maps  # noqa: E402

DEFAULT_SM_ROOT = port_maps.DEFAULT_SM_ROOT
DUMP_DIR = port_maps.DUMP_DIR
PROJECT_ROOT = HERE.parent.parent
OUT_ROOT = PROJECT_ROOT / "assets" / "port"
BATTLE_ROOT = OUT_ROOT / "battle"


def clean_msg(text: str) -> str:
    """Turn RM2k message text into plain text with {v:N} variable markers."""
    if not text:
        return ""
    out = text
    out = re.sub(r"\\c\[\d+\]", "", out)
    out = re.sub(r"\\v\[(\d+)\]", r"{v:\1}", out)
    out = out.replace("\\n", "\n")
    out = out.replace("\\.", "").replace("\\|", "").replace("\\^", "")
    out = out.replace("\\!", "").replace("\\$", "").replace("\\>", "").replace("\\<", "")
    return out.strip()


def _bool(v: str | None) -> bool:
    return (v or "").strip().upper() == "T"


def _int(v: str | None, default: int = 0) -> int:
    try:
        return int((v or "").strip())
    except ValueError:
        return default


def _nums(v: str | None) -> list[int]:
    return [int(x) for x in (v or "").split() if x.lstrip("-").isdigit()]


# ---------------------------------------------------------------------------
# Troop page compiler
# ---------------------------------------------------------------------------

def _battle_cmds(page: ET.Element) -> list[dict]:
    cmds = []
    for c in page.iter("EventCommand"):
        params = _nums(c.findtext("parameters"))
        cmds.append({
            "code": _int(c.findtext("code")),
            "indent": _int(c.findtext("indent")),
            "string": c.findtext("string") or "",
            "params": params,
        })
    return cmds


def compile_battle_ops(cmds: list[dict]) -> list[dict]:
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
            text = clean_msg("\n".join(lines))
            if text:
                items.append({"code": "msg", "indent": c["indent"], "op": "msg", "text": text})
            i = j
            continue
        if c["code"] == 20110:
            i += 1
            continue
        items.append(c)
        i += 1

    root: list[dict] = []
    stack: list[dict] = [{"kind": "root", "indent": -1, "list": root, "op": None}]
    for c in items:
        code, ind, s, p = c["code"], c["indent"], c.get("string", ""), c.get("params", [])
        while len(stack) > 1 and ind < stack[-1]["indent"]:
            stack.pop()
        top = stack[-1]
        cur = top["list"]
        if code == "msg":
            cur.append({"op": "msg", "text": c["text"]})
        elif code in (10, 12110, 12210):
            continue
        elif code in (12010, 12310):
            op = {"op": "if", "c": p[:6], "then": [], "else": []}
            cur.append(op)
            stack.append({"kind": "if", "indent": ind, "list": op["then"], "op": op})
        elif code in (22010, 23310):
            if top["kind"] == "if" and top["indent"] == ind:
                stack[-1]["list"] = top["op"]["else"]
        elif code in (22011, 23311):
            if top["kind"] == "if" and top["indent"] == ind:
                stack.pop()
        elif code == 10210 and len(p) >= 4:
            cur.append({"op": "sw", "a": p[1], "b": p[2], "m": p[3]})
        elif code == 10220 and len(p) >= 7:
            cur.append({"op": "var", "a": p[1], "b": p[2], "m": p[3], "t": p[4], "v": p[5], "v2": p[6]})
        elif code == 10310 and len(p) >= 3:
            cur.append({"op": "gold", "m": p[0], "t": p[1], "v": p[2]})
        elif code == 10320 and len(p) >= 3:
            cnt = p[4] if len(p) > 4 and p[4] > 0 else 1
            cur.append({"op": "item", "m": p[0], "t": p[1], "id": p[2], "n": cnt})
        elif code == 11410 and p:
            cur.append({"op": "wait", "t": min(p[0] / 10.0, 2.0)})
        elif code == 13260:
            cur.append({
                "op": "anim",
                "id": p[0] if p else 0,
                "target": p[1] if len(p) > 1 else 0,
                "allies": p[3] if len(p) > 3 else 0,
            })
        else:
            # 13310 (enemy action override), 10460/10470/10480 (enemy hp/sp/state)
            # and other unsupported battle commands are skipped.
            continue
    return root


def compile_troop_pages(troop: ET.Element) -> list[dict]:
    pages = []
    for pg in troop.find("pages") or []:
        cond = pg.find("condition/TroopPageCondition")
        if cond is None:
            continue
        fl = cond.find("flags/TroopPageCondition_Flags")
        flags = [x.tag for x in fl if _bool(x.text)] if fl is not None else []
        page = {
            "cond": {
                "flags": flags,
                "sw_a": _int(cond.findtext("switch_a_id"), 1),
                "sw_b": _int(cond.findtext("switch_b_id"), 1),
                "var": _int(cond.findtext("variable_id"), 1),
                "var_val": _int(cond.findtext("variable_value")),
                "turn_a": _int(cond.findtext("turn_a")),
                "turn_b": _int(cond.findtext("turn_b")),
                "turn_actor_id": _int(cond.findtext("turn_actor_id"), 1),
                "turn_actor_a": _int(cond.findtext("turn_actor_a")),
                "turn_actor_b": _int(cond.findtext("turn_actor_b")),
                "turn_enemy_id": _int(cond.findtext("turn_enemy_id"), 1),
                "turn_enemy_a": _int(cond.findtext("turn_enemy_a")),
                "turn_enemy_b": _int(cond.findtext("turn_enemy_b")),
                "actor_id": _int(cond.findtext("actor_id"), 1),
                "actor_hp_min": _int(cond.findtext("actor_hp_min")),
                "actor_hp_max": _int(cond.findtext("actor_hp_max"), 100),
                "enemy_id": _int(cond.findtext("enemy_id"), 1),
                "enemy_hp_min": _int(cond.findtext("enemy_hp_min")),
                "enemy_hp_max": _int(cond.findtext("enemy_hp_max"), 100),
                "cmd_actor": _int(cond.findtext("command_actor_id"), 1),
                "cmd_id": _int(cond.findtext("command_id")),
            },
            "ops": compile_battle_ops(_battle_cmds(pg)),
        }
        pages.append(page)
    return pages


# ---------------------------------------------------------------------------
# Database extraction
# ---------------------------------------------------------------------------

def _battler_poses(node: ET.Element) -> list[int]:
    out = []
    bad = node.find("battler_animation_data")
    if bad is not None:
        for bd in bad.iter("BattlerAnimationItemSkill"):
            out.append(_int(bd.findtext("pose")))
    return out


def _state_flags(node: ET.Element | None) -> list[int]:
    if node is None:
        return []
    out = []
    for i, ch in enumerate(node):
        if _bool(ch.text):
            out.append(i + 1)
    return out


def read_database(edb: Path) -> dict:
    root = ET.parse(edb).getroot()
    db = root.find("Database")

    terms: dict[str, str] = {}
    t_node = db.find("terms/Terms")
    if t_node is not None:
        for ch in t_node:
            if ch.text and isinstance(ch.text, str):
                terms[ch.tag] = clean_msg(ch.text)

    commands = {}
    bc = db.find("battlecommands/BattleCommands")
    if bc is not None:
        for c in bc.find("commands") or []:
            cid = int(c.get("id") or 0)
            commands[str(cid)] = {"name": (c.findtext("name") or "").strip(),
                                  "type": _int(c.findtext("type"))}

    actors = {}
    for a in db.iter("Actor"):
        aid = int(a.get("id") or 0)
        name = (a.findtext("name") or "").strip()
        p = a.find("parameters/Parameters")
        if not name or p is None:
            continue
        params = {}
        for tag in ("maxhp", "maxsp", "attack", "defense", "spirit", "agility"):
            params[tag] = _nums(p.findtext(tag))
        actors[str(aid)] = {
            "name": name,
            "class_id": _int(a.findtext("class_id")),
            "level": max(1, _int(a.findtext("initial_level"), 1)),
            "critical_hit": _bool(a.findtext("critical_hit")),
            "critical_hit_chance": _int(a.findtext("critical_hit_chance")),
            "face_name": (a.findtext("face_name") or "").strip(),
            "face_index": _int(a.findtext("face_index")),
            "battle_x": _int(a.findtext("battle_x")),
            "battle_y": _int(a.findtext("battle_y")),
            "battler_animation": _int(a.findtext("battler_animation")),
            "unarmed_animation": _int(a.findtext("unarmed_animation"), 1),
            "params": params,
        }

    classes = {}
    for c in db.iter("Class"):
        cid = int(c.get("id") or 0)
        name = (c.findtext("name") or "").strip()
        if not name:
            continue
        learn = []
        for l in c.iter("Learning"):
            lv = _int(l.findtext("level"))
            sid = _int(l.findtext("skill_id"))
            if lv > 0 and sid > 0:
                learn.append([lv, sid])
        classes[str(cid)] = {
            "name": name,
            "commands": [x for x in _nums(c.findtext("battle_commands")) if x > 0],
            "learnings": learn,
            "exp_base": _int(c.findtext("exp_base"), 30),
            "exp_inflation": _int(c.findtext("exp_inflation"), 30),
            "exp_correction": _int(c.findtext("exp_correction"), 0),
        }

    skills = {}
    for s in db.iter("Skill"):
        sid = int(s.get("id") or 0)
        name = (s.findtext("name") or "").strip()
        if not name:
            continue
        skills[str(sid)] = {
            "name": name,
            "description": clean_msg(s.findtext("description") or ""),
            "type": _int(s.findtext("type")),
            "sp_cost": _int(s.findtext("sp_cost")),
            "sp_type": _int(s.findtext("sp_type")),
            "sp_percent": _int(s.findtext("sp_percent")),
            "scope": _int(s.findtext("scope")),
            "animation_id": _int(s.findtext("animation_id")),
            # BattlerAnimationItemSkill.pose per actor id (index = actor id - 1).
            # EasyRPG Skill::GetSourcePose uses this pose for the actor sprite.
            "poses": _battler_poses(s),
            "power": _int(s.findtext("power")),
            "physical_rate": _int(s.findtext("physical_rate")),
            "magical_rate": _int(s.findtext("magical_rate")),
            "variance": _int(s.findtext("variance")),
            "hit": _int(s.findtext("hit"), 100),
            "affect_hp": _bool(s.findtext("affect_hp")),
            "affect_sp": _bool(s.findtext("affect_sp")),
            "affect_attack": _bool(s.findtext("affect_attack")),
            "affect_defense": _bool(s.findtext("affect_defense")),
            "affect_spirit": _bool(s.findtext("affect_spirit")),
            "affect_agility": _bool(s.findtext("affect_agility")),
            "ignore_defense": _bool(s.findtext("ignore_defense")),
            "state_effects": _state_flags(s.find("state_effects")),
            "occasion_battle": _bool(s.findtext("occasion_battle")),
        }

    items = {}
    for it in db.iter("Item"):
        iid = int(it.get("id") or 0)
        name = (it.findtext("name") or "").strip()
        if not name:
            continue
        items[str(iid)] = {
            "name": name,
            "description": clean_msg(it.findtext("description") or ""),
            "type": _int(it.findtext("type")),
            "price": _int(it.findtext("price")),
            "recover_hp": _int(it.findtext("recover_hp")),
            "recover_sp": _int(it.findtext("recover_sp")),
            "recover_hp_rate": _int(it.findtext("recover_hp_rate")),
            "recover_sp_rate": _int(it.findtext("recover_sp_rate")),
            "state_set": _state_flags(it.find("state_set")),
            "skill_id": _int(it.findtext("skill_id")),
            "use_skill": _bool(it.findtext("use_skill")),
            "occasion_battle": _bool(it.findtext("occasion_battle")),
        }

    enemies = {}
    for e in db.iter("Enemy"):
        eid = int(e.get("id") or 0)
        name = (e.findtext("name") or "").strip()
        if not name:
            continue
        actions = []
        for a in e.iter("EnemyAction"):
            actions.append({
                "kind": _int(a.findtext("kind")),
                "basic": _int(a.findtext("basic")),
                "skill_id": _int(a.findtext("skill_id")),
                "enemy_id": _int(a.findtext("enemy_id")),
                "condition_type": _int(a.findtext("condition_type")),
                "condition_param1": _int(a.findtext("condition_param1")),
                "condition_param2": _int(a.findtext("condition_param2")),
                "switch_id": _int(a.findtext("switch_id"), 1),
                "switch_on": _bool(a.findtext("switch_on")),
                "switch_off": _bool(a.findtext("switch_off")),
                "rating": _int(a.findtext("rating"), 50),
            })
        enemies[str(eid)] = {
            "name": name,
            "hp": max(1, _int(e.findtext("max_hp"), 1)),
            "sp": _int(e.findtext("max_sp")),
            "attack": _int(e.findtext("attack")),
            "defense": _int(e.findtext("defense")),
            "spirit": _int(e.findtext("spirit")),
            "agility": _int(e.findtext("agility")),
            "exp": _int(e.findtext("exp")),
            "gold": _int(e.findtext("gold")),
            "drop_id": _int(e.findtext("drop_id")),
            "drop_prob": _int(e.findtext("drop_prob")),
            "critical_hit": _bool(e.findtext("critical_hit")),
            "critical_hit_chance": _int(e.findtext("critical_hit_chance")),
            "miss": _bool(e.findtext("miss")),
            "battler_name": (e.findtext("battler_name") or "").strip(),
            "battler_hue": _int(e.findtext("battler_hue")),
            "unarmed_animation": _int(e.findtext("maniac_unarmed_animation"), 1),
            "actions": actions,
        }

    troops = {}
    for tr in db.iter("Troop"):
        tid = int(tr.get("id") or 0)
        name = (tr.findtext("name") or "").strip()
        if not name:
            continue
        members = []
        for mem in tr.iter("TroopMember"):
            members.append({
                "enemy": _int(mem.findtext("enemy_id")),
                "x": _int(mem.findtext("x")),
                "y": _int(mem.findtext("y")),
                "invisible": _bool(mem.findtext("invisible")),
            })
        if not members:
            continue
        troops[str(tid)] = {"name": name, "members": members, "pages": compile_troop_pages(tr)}

    battler_animations = {}
    for ba in db.iter("BattlerAnimation"):
        bid = int(ba.get("id") or 0)
        poses = []
        for po in ba.iter("BattlerAnimationPose"):
            poses.append({
                "name": (po.findtext("name") or "").strip(),
                "battler_name": (po.findtext("battler_name") or "").strip(),
                "battler_index": _int(po.findtext("battler_index")),
                # animation_type 1 = play battle_animation_id on the actor
                # (Mario-Stand, Mario-RightHand, ...); 0 = BattleCharSet row.
                "animation_type": _int(po.findtext("animation_type")),
                "battle_animation_id": _int(po.findtext("battle_animation_id")),
            })
        if poses:
            battler_animations[str(bid)] = {
                "name": (ba.findtext("name") or "").strip(),
                "speed": _int(ba.findtext("speed"), 18),
                "poses": poses,
            }

    # --- Battle animations (RPG Maker 2000/2003 "Animation") ---------------
    # Only the animations the game uses: actor/enemy attack (unarmed), every
    # skill, and Show Battle Animation commands in troop pages.
    wanted: set[int] = set()

    def _wanted_anim_ops(ops: list) -> None:
        for op in ops or []:
            if isinstance(op, dict):
                if op.get("op") == "anim":
                    wanted.add(int(op.get("id", 0)))
                _wanted_anim_ops(op.get("then"))
                _wanted_anim_ops(op.get("else"))

    for a in actors.values():
        wanted.add(int(a.get("unarmed_animation", 0)))
    for e in enemies.values():
        wanted.add(int(e.get("unarmed_animation", 0)))
    for sk in skills.values():
        wanted.add(int(sk.get("animation_id", 0)))
    for tr in troops.values():
        for pg in tr.get("pages", []):
            _wanted_anim_ops(pg.get("ops", []))
    for ba in battler_animations.values():
        for po in ba.get("poses", []):
            if int(po.get("animation_type", 0)) == 1:
                wanted.add(int(po.get("battle_animation_id", 0)))
    wanted.discard(0)

    animations = {}
    for an in db.iter("Animation"):
        aid = int(an.get("id") or 0)
        if aid not in wanted:
            continue
        frames = []
        for fr in an.iter("AnimationFrame"):
            cells = []
            for cd in fr.iter("AnimationCellData"):
                if _int(cd.findtext("valid")) == 0:
                    continue
                # [cell_id, x, y, zoom, transparency, tone_r, tone_g, tone_b]
                cells.append([
                    _int(cd.findtext("cell_id")),
                    _int(cd.findtext("x")),
                    _int(cd.findtext("y")),
                    _int(cd.findtext("zoom"), 100),
                    _int(cd.findtext("transparency")),
                    _int(cd.findtext("tone_red"), 100),
                    _int(cd.findtext("tone_green"), 100),
                    _int(cd.findtext("tone_blue"), 100),
                ])
            frames.append(cells)
        timings = []
        for tm in an.iter("AnimationTiming"):
            se = tm.find("se/Sound")
            se_name = (se.findtext("name") or "").strip() if se is not None else ""
            if se_name == "(OFF)":
                se_name = ""
            # [frame, se, volume, tempo, flash_scope, r, g, b, power, shake]
            timings.append([
                _int(tm.findtext("frame")),
                se_name,
                _int(se.findtext("volume"), 100) if se is not None else 100,
                _int(se.findtext("tempo"), 100) if se is not None else 100,
                _int(tm.findtext("flash_scope")),
                _int(tm.findtext("flash_red")),
                _int(tm.findtext("flash_green")),
                _int(tm.findtext("flash_blue")),
                _int(tm.findtext("flash_power")),
                _int(tm.findtext("screen_shake")),
            ])
        timings.sort(key=lambda t: t[0])
        animations[str(aid)] = {
            "name": (an.findtext("name") or "").strip(),
            "image": (an.findtext("animation_name") or "").strip(),
            "large": _bool(an.findtext("large")),
            "scope": _int(an.findtext("scope")),
            "position": _int(an.findtext("position"), 1),
            "frames": frames,
            "timings": timings,
        }

    return {
        "battle_type": _int(bc.findtext("battle_type") if bc is not None else 2, 2),
        "commands": commands,
        "terms": terms,
        "actors": actors,
        "battler_animations": battler_animations,
        "classes": classes,
        "skills": skills,
        "items": items,
        "enemies": enemies,
        "troops": troops,
        "animations": animations,
    }


def _convert(src: Path, dst: Path, cut_index0: bool = False) -> bool:
    """Convert to RGBA PNG. With cut_index0 the palette entry 0 becomes
    transparent (RPG Maker 2000/2003 BMP sprite transparency)."""
    if not src.exists():
        return False
    dst.parent.mkdir(parents=True, exist_ok=True)
    im = Image.open(src)
    if cut_index0 and im.mode == "P":
        indices = im.copy()
        rgba = im.convert("RGBA")
        w, h = rgba.size
        ipx = indices.load()
        apx = rgba.load()
        for y in range(h):
            for x in range(w):
                if ipx[x, y] == 0:
                    apx[x, y] = (0, 0, 0, 0)
        rgba.save(dst)
    else:
        im.convert("RGBA").save(dst)
    return True


def _solid_rows(png: Path) -> list:
    """Rows (0..7) of a 3x8 BattleCharSet grid that hold visible pixels."""
    im = Image.open(png).convert("RGBA")
    rows = []
    for r in range(8):
        band = im.crop((0, r * 48, 144, (r + 1) * 48))
        if band.getbbox() is not None:
            rows.append(r)
    return rows


def copy_assets(sm_root: Path, animations: dict | None = None) -> dict:
    # Keep the Godot .import files so a re-run does not force a full reimport.
    saved_imports: dict[Path, bytes] = {}
    for sub in ("backdrop", "monster", "battler", "anim", "se"):
        d = BATTLE_ROOT / sub
        if d.exists():
            for imp in d.glob("*.import"):
                saved_imports[imp] = imp.read_bytes()
            shutil.rmtree(d)
    n_bg = n_mon = n_bat = n_anim = n_se = 0
    battler_rows = {}
    for p in (sm_root / "Backdrop").iterdir():
        if p.suffix.lower() in (".bmp", ".png", ".jpg") and p.is_file():
            if _convert(p, BATTLE_ROOT / "backdrop" / (p.stem.lower() + ".png")):
                n_bg += 1
    for p in (sm_root / "Monster").iterdir():
        if p.suffix.lower() in (".bmp", ".png", ".jpg") and p.is_file():
            if _convert(p, BATTLE_ROOT / "monster" / (p.stem.lower() + ".png"), cut_index0=True):
                n_mon += 1
    for p in (sm_root / "BattleCharSet").iterdir():
        if p.suffix.lower() in (".bmp", ".png", ".jpg") and p.is_file():
            dst = BATTLE_ROOT / "battler" / (p.stem.lower() + ".png")
            if _convert(p, dst, cut_index0=True):
                battler_rows[p.stem.lower()] = _solid_rows(dst)
                n_bat += 1
    _convert(sm_root / "FaceSet" / "MLFaces.bmp", BATTLE_ROOT / "faces" / "mlfaces.png", cut_index0=True)
    if animations:
        sheets: set[tuple[str, bool]] = set()
        ses: set[str] = set()
        for an in animations.values():
            img = str(an.get("image", "")).lower()
            if img:
                sheets.add((img, bool(an.get("large", False))))
            for tm in an.get("timings", []):
                if len(tm) > 1 and str(tm[1]):
                    ses.add(str(tm[1]).lower())
        for folder, wanted_large in (("Battle", False), ("Battle2", True)):
            fdir = sm_root / folder
            files = {p.stem.lower(): p for p in fdir.iterdir() if p.is_file()} if fdir.is_dir() else {}
            for name, large in sorted(sheets):
                if large != wanted_large:
                    continue
                src = files.get(name)
                if src is not None and _convert(src, BATTLE_ROOT / "anim" / (name + ".png"), cut_index0=True):
                    n_anim += 1
        sdir = sm_root / "Sound"
        snd = {}
        if sdir.is_dir():
            for p in sdir.iterdir():
                if p.is_file() and p.suffix.lower() in (".wav", ".ogg", ".mp3"):
                    snd[p.stem.lower()] = p
        for name in sorted(ses):
            src = snd.get(name)
            if src is not None:
                dst = BATTLE_ROOT / "se" / (name + src.suffix.lower())
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(src, dst)
                n_se += 1
    for imp, imp_data in saved_imports.items():
        if imp.parent.is_dir() and (imp.parent / imp.name[:-7]).is_file():
            imp.write_bytes(imp_data)
    print(
        f"battle assets: {n_bg} backdrops, {n_mon} monsters, {n_bat} battler charsets, "
        f"{n_anim} anim sheets, {n_se} anim sounds, faces ok"
    )
    return battler_rows


def main() -> int:
    sm_root = DEFAULT_SM_ROOT
    data = read_database(DUMP_DIR / "RPG_RT.edb")
    OUT_ROOT.mkdir(parents=True, exist_ok=True)
    data["battler_rows"] = copy_assets(sm_root, data.get("animations", {}))
    (OUT_ROOT / "battle_data.json").write_text(json.dumps(data, indent=1, ensure_ascii=False), encoding="utf-8")
    print(
        f"battle_data.json: {len(data['actors'])} actors, {len(data['classes'])} classes, "
        f"{len(data['skills'])} skills, {len(data['items'])} items, "
        f"{len(data['enemies'])} enemies, {len(data['troops'])} troops, "
        f"{len(data['animations'])} animations"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())

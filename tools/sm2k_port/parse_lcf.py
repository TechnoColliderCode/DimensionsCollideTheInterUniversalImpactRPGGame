"""Loaders for lcf2xml XML dumps of the SMRPGSS RPG Maker 2000 data.

Dumps (.emu = LMU maps, .emt = LMT tree, .edb = LDB database) are produced
on demand by tools/sm2k_port/bin/lcf2xml.exe and cached in dump/.
This module runs lcf2xml and parses the XML into plain Python dicts.
"""
from __future__ import annotations

import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

LMU_EXTS = {".lmt": ".emt", ".ldb": ".edb", ".lmu": ".emu"}


def ensure_dump(bin_dir: Path, sm_root: Path, dump_dir: Path, stem: str, force: bool = False) -> Path:
    """Convert sm_root/<stem> (RPG_RT.lmt / RPG_RT.ldb / MapNNNN.lmu) to XML in dump_dir."""
    src = sm_root / stem
    if not src.is_file():
        raise FileNotFoundError(src)
    out = dump_dir / (src.stem + LMU_EXTS[src.suffix.lower()])
    if force or not out.exists():
        dump_dir.mkdir(parents=True, exist_ok=True)
        cmd = [str(bin_dir / "lcf2xml.exe"), "--2k", str(src)]
        res = subprocess.run(cmd, cwd=str(dump_dir), capture_output=True, text=True)
        if res.returncode != 0 or not out.exists():
            raise RuntimeError(
                f"lcf2xml failed for {stem} (rc={res.returncode})\n{res.stdout}\n{res.stderr}"
            )
    return out


def load_lmt(path: Path) -> dict:
    """Return {maps: {id: {name, parent}}, start: {map, x, y}}."""
    root = ET.parse(path).getroot()
    maps: dict[int, dict] = {}
    for mi in root.iter("MapInfo"):
        maps[int(mi.get("id"))] = {
            "name": (mi.findtext("name") or "").strip(),
            "parent": int(mi.findtext("parent_map") or 0),
        }
    st = root.find(".//Start")
    start = None
    if st is not None:
        start = {
            "map": int(st.findtext("party_map_id") or 0),
            "x": int(st.findtext("party_x") or 0),
            "y": int(st.findtext("party_y") or 0),
        }
    return {"maps": maps, "start": start}


def _extract_fragment(path: Path, open_tag: str, close_tag: str) -> str:
    parts: list[str] = []
    started = False
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            if not started:
                if open_tag in line:
                    started = True
                    parts.append(line[line.index(open_tag):])
            else:
                parts.append(line)
                if close_tag in line:
                    break
    if not started:
        raise ValueError(f"{open_tag} not found in {path}")
    return "".join(parts)


def load_chipsets(path: Path) -> dict:
    """Return {id: {name, chipset_name, pass_lower[162], pass_upper[144]}} from the LDB dump.

    Short passage arrays are padded to full length with 0x0F, matching
    EasyRPG's passages_down.resize(162, 0x0F) / passages_up.resize(144, 0x0F).
    """
    fragment = _extract_fragment(path, "<chipsets>", "</chipsets>")
    root = ET.fromstring(fragment)
    out: dict[int, dict] = {}
    for cs in root.iter("Chipset"):
        def nums(tag: str, size: int) -> list[int]:
            v = [int(x) for x in (cs.findtext(tag) or "").split()]
            return v[:size] + [0x0F] * max(0, size - len(v))

        out[int(cs.get("id"))] = {
            "name": (cs.findtext("name") or "").strip(),
            "chipset_name": (cs.findtext("chipset_name") or "").strip(),
            "pass_lower": nums("passable_data_lower", 162),
            "pass_upper": nums("passable_data_upper", 144),
        }
    return out


def load_map(path: Path) -> dict:
    """Return {chipset_id, width, height, lower, upper, events:[...]} from an LMU dump."""
    root = ET.parse(path).getroot()
    m = root.find("Map")
    if m is None:
        raise ValueError(f"<Map> not found in {path}")
    lower = [int(v) for v in (m.findtext("lower_layer") or "").split()]
    upper = [int(v) for v in (m.findtext("upper_layer") or "").split()]
    events = []
    for ev in m.iter("Event"):
        pages = []
        for pg in ev.iter("EventPage"):
            cmds = []
            for c in pg.iter("EventCommand"):
                code = int(c.findtext("code") or 0)
                params = (c.findtext("parameters") or "").split()
                cmds.append((code, params))
            pages.append({"trigger": int(pg.findtext("trigger") or 0), "commands": cmds})
        ex = ev.find("x")
        ey = ev.find("y")
        events.append({
            "id": int(ev.get("id") or 0),
            "name": (ev.findtext("name") or "").strip(),
            "x": int(ex.text) if ex is not None and ex.text else 0,
            "y": int(ey.text) if ey is not None and ey.text else 0,
            "pages": pages,
        })
    def flag(tag: str) -> bool:
        return (m.findtext(tag) or "F").strip() in ("T", "true", "1")

    return {
        "chipset_id": int(m.findtext("chipset_id") or 0),
        "width": int(m.findtext("width") or 0),
        "height": int(m.findtext("height") or 0),
        "lower": lower,
        "upper": upper,
        "events": events,
        "parallax_flag": flag("parallax_flag"),
        "parallax_name": (m.findtext("parallax_name") or "").strip(),
        "parallax_loop_x": flag("parallax_loop_x"),
        "parallax_loop_y": flag("parallax_loop_y"),
        "parallax_auto_loop_x": flag("parallax_auto_loop_x"),
        "parallax_auto_loop_y": flag("parallax_auto_loop_y"),
        "parallax_sx": int(m.findtext("parallax_sx") or 0),
        "parallax_sy": int(m.findtext("parallax_sy") or 0),
    }

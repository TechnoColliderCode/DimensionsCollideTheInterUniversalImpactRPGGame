#!/usr/bin/env python3
"""Extract the Mario's Pad (map 10) opening-cutscene assets from SMRPGSS.

Source: the SMRPGSS Extended Edition RPG Maker 2000 game folder.
Output: assets/port/map_10/opening/ (charsets, emoticon icons, expression
cells and sound effects used by scripts/levels/pad_opening.gd).

Usage:
  python port_pad_opening.py [--src <SMRPGSS game dir>] [--out <opening dir>]
"""
from __future__ import annotations

import argparse
import shutil
import sys
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
PROJECT_ROOT = HERE.parent.parent
DEFAULT_SRC = Path(
    r"C:\Users\jaydi\Downloads\opencode-windows-x64-baseline\smrpgss\repo"
    r"\SMRPGSS Extended Edition v1.2.4 (v1.7.0)"
)
DEFAULT_OUT = PROJECT_ROOT / "assets" / "port" / "map_10" / "opening"

# RM2k charset frames are 24x32; one 72x128 block = 3 frames x 4 directions.
CHARSETS = {
    "charset_mlss_mario.png": "MLSS_Mario.bmp",
    "charset_bloshi.png": "Bloshi.bmp",
    "charset_mario3b.png": "Mario3b.PNG",
    "charset_mariosts.png": "MarioSTS.png",
    "charset_luigi.png": "Luigi.png",
    "charset_luigi_expressions.png": "LuigiExpressions.png",
}

# Emoticon sheet (Battle/emoticons.png, 8 x 6 cells of 60x64).
EMOTE_CELLS = {
    "emote_bubble.png": 0,   # white speech bubble
    "emote_dot.png": 2,      # tiny dot (popup start)
    "emote_question.png": 3, # orange "?"
    "emote_exclaim.png": 5,  # orange "!"
    "emote_angry.png": 7,    # anger mark
    "emote_z_big.png": 16,   # green Z
    "emote_z.png": 18,       # green z (small)
    "emote_z2.png": 19,      # green z (small)
    "emote_drop.png": 21,    # blue sweat drop
}
EMOTE_CELL_W, EMOTE_CELL_H = 60, 64

# Expressions-Mario1 sheet (Battle/Expressions-Mario1.bmp, 5 x 5 cells of 96x96).
# Cells 9..14 are used by animations 23 (Argue) and 24 (Suspect).
EXPR_CELLS = [9, 10, 11, 12, 13, 14]
EXPR_CELL = 96

# Sound effects used by the map 10 events and the common events they call.
SOUNDS = {
    "sleep.wav": "Mario - FuraSleep.wav",
    "luigi_8.wav": "Luigi (8).wav",
    "luigi_7.wav": "Luigi (7).wav",
    "luigi_9.wav": "Luigi (9).wav",
    "luigi_19.wav": "Luigi (19).wav",
    "jump.wav": "smb3_jump.wav",
    "dx_jump2.wav": "DX-jump2.wav",
    "mario_eep.wav": "mario_eep.wav",
    "luigi_mamamia.wav": "LUIGI-mamamia.wav",
    "mario_mamamia2.wav": "mario-mamamia2.WAV",
    "mario_gibberish.wav": "mario_gibberish.wav",
    "mario_uhhuh.wav": "mario_uhhuh.wav",
    "mario_alrighty.wav": "MARIO-alrighty.wav",
    "mk64_luigi05.wav": "mk64_luigi05.wav",
    "mlss_yah.wav": "m&lss_yah.wav",
    "switch1.wav": "Switch1.wav",
    "confused.wav": "Confused.wav",
    "exclaim.wav": "!.WAV",
}


def load_alpha_image(path: Path) -> Image.Image:
    """Load an RM2k image and make the colour-key transparent (palette index 0)."""
    im = Image.open(path)
    if im.mode == "P":
        rgba = im.convert("RGBA")
        idx = im.tobytes()
        rgba.putalpha(Image.frombytes("L", im.size, bytes(0 if i == 0 else 255 for i in idx)))
        return rgba
    if im.mode in ("RGBA", "LA"):
        return im.convert("RGBA")
    rgb = im.convert("RGB")
    key = rgb.getpixel((0, 0))
    rgba = rgb.convert("RGBA")
    px = rgba.load()
    for y in range(rgba.height):
        for x in range(rgba.width):
            if px[x, y][:3] == key:
                px[x, y] = (0, 0, 0, 0)
    return rgba


def port(src: Path, out: Path) -> None:
    if not src.is_dir():
        raise SystemExit(f"SMRPGSS game folder not found: {src}")
    cs_dir = out / "charsets"
    em_dir = out / "emoticons"
    ex_dir = out / "expressions"
    sfx_dir = out / "sfx"
    for d in (cs_dir, em_dir, ex_dir, sfx_dir):
        d.mkdir(parents=True, exist_ok=True)

    for dst_name, src_name in CHARSETS.items():
        p = src / "CharSet" / src_name
        if not p.is_file():
            print(f"  warn: missing charset {src_name}")
            continue
        load_alpha_image(p).save(cs_dir / dst_name)
        print(f"  charset {src_name} -> charsets/{dst_name}")

    emo = load_alpha_image(src / "Battle" / "emoticons.png")
    for dst_name, cell in EMOTE_CELLS.items():
        cx, cy = (cell % 8) * EMOTE_CELL_W, (cell // 8) * EMOTE_CELL_H
        emo.crop((cx, cy, cx + EMOTE_CELL_W, cy + EMOTE_CELL_H)).save(em_dir / dst_name)
    print(f"  emoticons: {len(EMOTE_CELLS)} icons")

    expr = load_alpha_image(src / "Battle" / "Expressions-Mario1.bmp")
    for cell in EXPR_CELLS:
        cx, cy = (cell % 5) * EXPR_CELL, (cell // 5) * EXPR_CELL
        expr.crop((cx, cy, cx + EXPR_CELL, cy + EXPR_CELL)).save(ex_dir / f"expr_{cell}.png")
    print(f"  expressions: cells {EXPR_CELLS}")

    for dst_name, src_name in SOUNDS.items():
        p = src / "Sound" / src_name
        if not p.is_file():
            print(f"  warn: missing sound {src_name}")
            continue
        shutil.copyfile(p, sfx_dir / dst_name)
    print(f"  sounds: {len(SOUNDS)}")
    print(f"wrote {out}")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--src", type=Path, default=DEFAULT_SRC)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    args = ap.parse_args()
    port(args.src, args.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())

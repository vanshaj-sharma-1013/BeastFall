"""Makes the pictures of the gray and gold user interface in ui/art/.

    python tools/art/ui_art.py        (needs Pillow and NumPy)

The gold frame is cut out of tools/art/ui/login_with_frame.png, so the game can draw it around a screen
of any shape. ui/art/login.png is the same picture without it. Buttons, panels and icons are drawn here
as SVG, which Godot keeps sharp on every phone (import type "DPITexture").
"""
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "ui" / "art"

GOLD_LIGHT, GOLD, GOLD_DARK = "#fad992", "#d6a456", "#7e5424"
STONE_LIGHT, STONE_DARK = "#444449", "#17181b"
INK = "#1d1408"  # Dark details on gold.


# --- SVG ----------------------------------------------------------------------

def save_svg(path, width, height, body, defs="", shown=1.0):
    """`shown` is the size in the game compared with the size in the drawing."""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f'<svg xmlns="http://www.w3.org/2000/svg" width="{width * shown:g}" height="{height * shown:g}" viewBox="0 0 {width} {height}">'
                    f"<defs>{defs}</defs>{body}</svg>\n", encoding="utf-8", newline="\n")
    settings = Path(str(path) + ".import")
    if not settings.exists():  # Godot fills in the rest.
        settings.write_text('[remap]\n\nimporter="svg"\ntype="DPITexture"\n', encoding="utf-8", newline="\n")


def fall(name, top, bottom, height, start=0):
    """A colour that changes from top to bottom."""
    return (f'<linearGradient id="{name}" gradientUnits="userSpaceOnUse" x1="0" y1="{start}" x2="0" y2="{height}">'
            f'<stop offset="0" stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/></linearGradient>')


def box(width, height, inset, cut):
    """A box with its corners cut off."""
    a, b, c = inset, inset + cut, height - inset
    r = width - inset
    return f"M{b} {a}H{r - cut}L{r} {b}V{c - cut}L{r - cut} {c}H{b}L{a} {c - cut}V{b}Z"


def plate(name, width, height, fill, edge, cut=9, line=2.0, margin=2.0, alpha=1.0, inner=0.0, glow=0.0, jewels=False):
    """A stretchable plate. `fill` and `edge` are (top, bottom) colours, `inner` the strength of a fine second line."""
    defs = fall("f", *fill, height - margin, margin) + fall("e", *edge, height - margin, margin)
    body = ""
    for k in range(7 if glow else 0):  # Soft light around it.
        body += f'<path d="{box(width, height, margin, cut)}" fill="none" stroke="#ffb046" stroke-opacity="{glow}" stroke-width="{2 + k * 2.6:.1f}" stroke-linejoin="round"/>'
    body += f'<path d="{box(width, height, margin, cut)}" fill="url(#f)" fill-opacity="{alpha}" stroke="#08080a" stroke-opacity="0.55" stroke-width="{line + 2}"/>'
    if inner:
        body += f'<path d="{box(width, height, margin + line + 2.5, cut * 0.75)}" fill="none" stroke="{GOLD_LIGHT}" stroke-opacity="{inner}" stroke-width="1"/>'
    body += f'<path d="{box(width, height, margin, cut)}" fill="none" stroke="url(#e)" stroke-width="{line}"/>'
    if jewels:
        near = margin + cut / 2
        for x in (near, width - near):
            for y in (near, height - near):
                body += f'<path d="M{x} {y - 5.5}L{x + 5.5} {y}L{x} {y + 5.5}L{x - 5.5} {y}Z" fill="{STONE_DARK}" stroke="url(#e)" stroke-width="1.6"/>'
                body += f'<path d="M{x} {y - 2.2}L{x + 2.2} {y}L{x} {y + 2.2}L{x - 2.2} {y}Z" fill="{GOLD_LIGHT}"/>'
    save_svg(OUT / f"{name}.svg", width, height, body, defs)


def disc(name, size, middle, rim, edge, line=3.0, alpha=1.0):
    """A round button with light falling from above."""
    r = size / 2 - line
    defs = (f'<radialGradient id="f" gradientUnits="userSpaceOnUse" cx="{size / 2}" cy="{size * 0.32}" r="{size * 0.62}">'
            f'<stop offset="0" stop-color="{middle}"/><stop offset="1" stop-color="{rim}"/></radialGradient>' + fall("e", *edge, size))
    body = (f'<circle cx="{size / 2}" cy="{size / 2}" r="{r}" fill="url(#f)" fill-opacity="{alpha}" stroke="#08080a" stroke-opacity="0.5" stroke-width="{line + 2.5}"/>'
            f'<circle cx="{size / 2}" cy="{size / 2}" r="{r - line - 1}" fill="none" stroke="{GOLD_LIGHT}" stroke-opacity="0.25" stroke-width="1"/>'
            f'<circle cx="{size / 2}" cy="{size / 2}" r="{r}" fill="none" stroke="url(#e)" stroke-width="{line}"/>')
    save_svg(OUT / f"{name}.svg", size, size, body, defs)


def icon(name, body):
    """48 x 48, in gold. "G" in the drawing is the gold colour, "K" the dark one."""
    save_svg(OUT / "icons" / f"{name}.svg", 48, 48, body.replace('"G"', '"url(#g)"').replace('"K"', f'"{INK}"'), fall("g", "#ffe9b8", "#c68a41", 44, 4), 2 / 3)


def path(d, extra=""):
    return f'<path d="{d}" fill="G" {extra}/>'


def stroke(d, width, colour="G"):
    return f'<path d="{d}" fill="none" stroke="{colour}" stroke-width="{width}" stroke-linecap="round" stroke-linejoin="round"/>'


def round_(x, y, r, colour="G"):
    return f'<circle cx="{x}" cy="{y}" r="{r}" fill="{colour}"/>'


def gear():
    points = []
    for tooth in range(8):
        for turn, reach in ((-0.30, 15.5), (-0.19, 21.5), (0.19, 21.5), (0.30, 15.5)):
            angle = (tooth + turn) * math.tau / 8
            points.append(f"{24 + math.sin(angle) * reach:.2f} {24 - math.cos(angle) * reach:.2f}")
    return path("M" + "L".join(points) + "Z") + round_(24, 24, 7.5, "K")


def person(x, y, size):
    """A head and shoulders around the middle `x`, with the head at `y`."""
    s = size
    return round_(x, y, 7 * s) + path(f"M{x - 13 * s} {y + 27 * s}C{x - 13 * s} {y + 15 * s} {x - 7 * s} {y + 10 * s} {x} {y + 10 * s}"
                                      f"C{x + 7 * s} {y + 10 * s} {x + 13 * s} {y + 15 * s} {x + 13 * s} {y + 27 * s}Z")


STAR = "M24 2C26 16 32 22 46 24C32 26 26 32 24 46C22 32 16 26 2 24C16 22 22 16 24 2Z"
SLASH = "M31 2C30 19 24 34 12 46C18 32 25 18 31 2Z"


def icons():
    # The fight buttons, by the names in ui/hud.gd.
    icon("slot1", path(SLASH, 'transform="translate(-10 0)"') + path(SLASH, 'transform="translate(1 0)"') + path(SLASH, 'transform="translate(12 0)"'))
    icon("stomp", path("M24 18C31 18 36 24 36 29C36 34 31 34 24 32.500C17 34 12 34 12 29C12 24 17 18 24 18Z")
         + "".join(f'<ellipse cx="{x}" cy="{y}" rx="4" ry="5.6" transform="rotate({turn} {x} {y})" fill="G"/>' for x, y, turn in ((9, 18, -25), (18, 8.5, -8), (30, 8.5, 8), (39, 18, 25)))
         + stroke("M3 38L12 41.500M45 38L36 41.500M18 43H30", 3))
    icon("skill", path(STAR) + path("M24 15L27 24L24 33L21 24Z").replace('"G"', '"K"'))
    icon("jump", path("M24 3L40 20H30.500V33H17.500V20H8Z") + stroke("M13 41H35", 4))
    icon("dodge", stroke("M38.500 27A15 15 0 1 1 32 12.500", 5.5) + path("M27 2L44 13.500L26 21.500Z"))
    icon("sprint", path("M15 8H24L38 24L24 40H15L28 24Z") + path("M29 8H34L47 24L34 40H29L41 24Z") + stroke("M3 16H12M6 24H17M3 32H12", 3.2))
    icon("eat", '<ellipse cx="29" cy="18" rx="16" ry="12.500" transform="rotate(-42 29 18)" fill="G"/>' + stroke("M19 28.500L10.500 37", 5.5) + round_(6.8, 36.5, 4.4) + round_(11.5, 41.2, 4.4)
         + stroke("M29 9C34 9 37.500 12 38 16.500", 2.4, "K"))
    # The menus, by the names in ui/hud.gd and ui/lobby.gd.
    icon("map", path("M4 10L17 5L31 10L44 5V38L31 43L17 38L4 43Z") + stroke("M17 6V37M31 11V42", 2, "K") + stroke("M8 30C13 24 19 32 24 25S33 20 40 14", 2.4, "K"))
    icon("squad", person(9.5, 18, 0.72) + person(38.5, 18, 0.72) + f'<g stroke="{INK}" stroke-width="2.5">' + person(24, 14.5, 1.05) + "</g>")
    icon("camp", path("M24 10L45 43H30L24 31L18 43H3Z") + stroke("M24 11V3", 2.6) + path("M24 2L35 5.500L24 9Z"))
    icon("graphics", gear())
    icon("lobby", path("M5 44V11H11V16H16.500V11H22V16H26V11H31.500V16H37V11H43V44H31V34A7 7 0 0 0 17 34V44Z"))
    icon("friends", person(17, 15, 1.0) + path("M36 9H41V16H48V21H41V28H36V21H29V16H36Z"))
    icon("account", stroke("M24 3.500A20.500 20.500 0 1 0 24 44.500A20.500 20.500 0 1 0 24 3.500Z", 3.2) + round_(24, 18, 6.8) + path("M10.500 38.500C11.500 31 17 27.500 24 27.500S36.500 31 37.500 38.500C34 42 29.500 43.500 24 43.500S14 42 10.500 38.500Z"))
    icon("close", path("M9 14L14 9L24 19L34 9L39 14L29 24L39 34L34 39L24 29L14 39L9 34L19 24Z"))
    icon("coin", round_(24, 24, 20.5) + f'<circle cx="24" cy="24" r="15.500" fill="none" stroke="{INK}" stroke-opacity="0.65" stroke-width="2"/>' + path("M24 13L31 24L24 35L17 24Z").replace('"G"', '"K"'))
    icon("potion", path("M18 3H30V8H28V17L40 36.500C42.500 41 40.500 45 35.500 45H12.500C7.500 45 5.500 41 8 36.500L20 17V8H18Z") + path("M15.500 32H32.500L36 38.500C37 40.500 36 41.500 34.500 41.500H13.500C12 41.500 11 40.500 12 38.500Z").replace('"G"', '"K"'))
    icon("shard", path("M24 2L38 17L24 46L10 17Z") + stroke("M11 17H37M24 4L18 17L24 43L30 17Z", 1.8, "K"))
    icon("lock", '<rect x="8" y="21" width="32" height="23" rx="4" fill="G"/>' + stroke("M15 21V15A9 9 0 0 1 33 15V21", 5) + round_(24, 30.5, 3.6, "K") + stroke("M24 31V37", 3.4, "K"))


def plates():
    gold = (GOLD_LIGHT, GOLD_DARK)
    plate("button", 72, 56, (STONE_LIGHT, STONE_DARK), gold, inner=0.22)
    plate("button_hover", 72, 56, ("#5a554d", "#26231f"), (GOLD_LIGHT, GOLD), inner=0.3)
    plate("button_pressed", 72, 56, ("#17150f", "#4a3b22"), (GOLD, GOLD_LIGHT), inner=0.45)
    plate("button_lit", 72, 56, ("#a8793a", "#5a3c17"), ("#ffeec0", GOLD), inner=0.5)
    plate("button_disabled", 72, 56, ("#2f2f33", "#1f2023"), ("#66615a", "#45423d"), alpha=0.85)
    bright = ("#ffeec0", "#70481c")
    for name, fill, glow in (("", ("#f6cd7c", "#99652a"), 0.05), ("_hover", ("#ffdb94", "#b1783a"), 0.075), ("_pressed", ("#a06c2e", "#d8a558"), 0.04), ("_disabled", ("#6a6050", "#443e34"), 0.0)):
        plate("gold_button" + name, 104, 84, fill, bright if name != "_disabled" else ("#857c6a", "#544e42"), cut=14, line=2.4, margin=10, inner=0.0 if name == "_disabled" else 0.75, glow=glow)
    plate("panel", 112, 112, ("#2b2c30", "#141518"), gold, cut=16, margin=6, alpha=0.93, inner=0.3, jewels=True)
    plate("row", 56, 56, ("#3c3d42", "#26272b"), ("#7f6a47", "#4a3e2c"), cut=7, line=1.3, alpha=0.8)
    plate("row_lit", 56, 56, ("#5c4c30", "#2f281c"), gold, cut=7, line=2.0, alpha=0.9)
    plate("field", 56, 56, ("#0b0b0d", "#1b1c1f"), (GOLD_DARK, GOLD), cut=7, line=1.6, alpha=0.93)
    plate("bar", 32, 16, ("#0a0a0c", "#1d1d20"), (GOLD, GOLD_DARK), cut=4, line=1.3, margin=1.5, alpha=0.85)
    plate("portrait", 56, 56, ("#45454b", "#17181b"), gold, cut=8, line=2.4, alpha=0.9)
    disc("pad", 100, "#4d4e54", "#131417", gold, line=3.0, alpha=0.72)
    disc("pad_pressed", 100, "#dba757", "#5c3b16", ("#fff2cf", GOLD), line=3.6, alpha=0.92)
    disc("stick", 168, "#2c2d31", "#0f1012", gold, line=3.0, alpha=0.42)
    disc("knob", 72, "#f8d28a", "#80561f", ("#fff2cf", GOLD_DARK), line=2.4, alpha=0.95)


# --- Pictures -----------------------------------------------------------------

def soft(name, size, power):
    """White that fades out from the middle. The game colours it: firelight, sparks and shadows."""
    y, x = np.mgrid[0:size, 0:size].astype(float)
    r = np.clip(1 - np.hypot(x - (size - 1) / 2, y - (size - 1) / 2) / (size / 2), 0, 1) ** power
    Image.fromarray(np.dstack([np.full((size, size, 3), 255.0), r * 255]).round().astype(np.uint8), "RGBA").save(OUT / f"{name}.png")


def cut_gold(picture, area, name):
    """Lifts the ornament off its dark, colourless background."""
    rgb = np.asarray(picture.crop(area)).astype(float)
    a = np.clip((rgb[..., 0] - rgb[..., 2] - 14) / 40, 0, 1)
    ground = np.median(rgb[a == 0], axis=0)
    solid = np.clip((rgb - ground * (1 - a[..., None])) / np.maximum(a[..., None], 0.05), 0, 255)
    Image.fromarray(np.dstack([solid, a * 255]).round().astype(np.uint8), "RGBA").save(OUT / f"{name}.png")


def without_frame(picture):
    """Fills in the painted frame from the picture around it."""
    rgb = np.asarray(picture).astype(float)
    h, w = rgb.shape[:2]
    y, x = np.mgrid[0:h, 0:w]
    side, end = np.minimum(x, w - 1 - x), np.minimum(y, h - 1 - y)
    hide = (abs(y - 21) <= 5) | (abs(y - 912) <= 5)
    hide |= (abs(x - w / 2) < 145) & ((y < 72) | (y > 864)) & (rgb[..., 0] - rgb[..., 2] > 9)
    hide |= (side < 112) & (end > 4) & (end < 112 - side * 0.72)
    grown = np.asarray(Image.fromarray((hide * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(7))) > 0
    fill = rgb.copy()
    fill[grown] = np.median(rgb[~grown], axis=0)
    # Coarse to fine: what is known, blurred, gives a smooth start. Then neighbours settle it.
    for reach in (48, 24, 12, 6):
        blur = ImageFilter.GaussianBlur(reach)
        weight = np.asarray(Image.fromarray((~grown * 255).astype(np.uint8)).filter(blur)).astype(float) / 255
        good = grown & (weight > 0.12)
        for c in range(3):
            blurred = np.asarray(Image.fromarray(np.where(grown, 0, rgb[..., c]).astype(np.uint8)).filter(blur)).astype(float)
            fill[..., c][good] = (blurred / np.maximum(weight, 0.01))[good]
    for _ in range(60):
        near = (np.roll(fill, 1, 0) + np.roll(fill, -1, 0) + np.roll(fill, 1, 1) + np.roll(fill, -1, 1)) / 4
        fill[grown] = near[grown]
    noise = np.random.default_rng(1).normal(0, 1.6, (h, w, 1))
    return Image.fromarray(np.clip(np.where(grown[..., None], fill + noise, fill), 0, 255).round().astype(np.uint8))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    framed = Image.open(Path(__file__).parent / "ui" / "login_with_frame.png").convert("RGB")
    without_frame(framed).save(OUT / "login.png")
    cut_gold(framed, (1552, 2, 1672, 114), "frame_corner")  # The top right one. The game mirrors it.
    cut_gold(framed, (702, 0, 970, 74), "frame_middle")
    soft("glow", 64, 2.0)
    plates()
    icons()
    print("Made the pictures in", OUT)


if __name__ == "__main__":
    main()

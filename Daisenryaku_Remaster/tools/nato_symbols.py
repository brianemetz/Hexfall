"""High-definition unit symbols in the style of NATO APP-6 land unit icons.

Writes Assets/Units/<icon>_<suffix>.png for every role icon and every
nation icon suffix (see Data/nations.json). Each symbol is drawn at 4x
size and scaled down, so edges stay smooth.

Frames follow APP-6: a 1.5 x 1 rectangle for friendly forces and a
diamond for hostile ones. Other nations get the rectangle in their own
colour, so they can be told apart. Inside the frame:
  infantry      crossed diagonals (X)
  armor / tank  an oval (tracks)
  ifv           X plus oval (mechanised infantry)
  artillery     a filled dot
  air_defense   a dome on the bottom edge
  rotary        a bow tie (rotary-wing aviation)
  fixed_wing    the fixed-wing aviation symbol (two lobes)
  bomber        fixed-wing symbol over a heavy bar
  naval         a surface combatant hull

Run from the tools folder:  python nato_symbols.py
"""
import math
import os
from PIL import Image, ImageDraw

OUT_W, OUT_H = 160, 110          # final size (the old icons were 32 x 22)
HOSTILE_SIZE = 160               # hostile diamonds are square (old: 34 x 34)
SS = 4                           # supersampling factor
W, H = OUT_W * SS, OUT_H * SS
LINE = (29, 34, 41, 255)

# Frame fill per nation icon suffix. Friendly and hostile use the APP-6
# standard colours; the rest keep the colours of the old icons.
COLORS = {
    "friendly": (128, 224, 255),
    "hostile": (255, 128, 128),
    "germany": (254, 229, 141),
    "uk": (213, 175, 255),
    "china": (255, 188, 146),
    "japan": (148, 236, 227),
    "france": (255, 158, 192),
    "poland": (246, 246, 246),
    "ukraine": (176, 238, 255),
    "israel": (158, 169, 227),
    "iran": (160, 215, 162),
    "belarus": (216, 201, 195),
    "northkorea": (214, 214, 142),
}
ICONS = ["infantry", "armor", "tank", "ifv", "artillery", "air_defense",
         "rotary", "fixed_wing", "bomber", "naval"]

FRAME_W = int(OUT_H * SS * 0.085)   # frame outline width
GLYPH_W = int(OUT_H * SS * 0.065)   # glyph line width


def frame(draw, suffix):
    """Draws the frame; returns the inner box glyphs are placed in."""
    fill = COLORS[suffix] + (255,)
    m = FRAME_W // 2 + SS
    if suffix == "hostile":
        cx, cy = W / 2, H / 2
        a, b = W / 2 - m, H / 2 - m
        pts = [(cx, cy - b), (cx + a, cy), (cx, cy + b), (cx - a, cy)]
        draw.polygon(pts, fill=fill)
        draw.line(pts + [pts[0], pts[1]], fill=LINE, width=FRAME_W, joint="curve")
        return (cx - a * 0.64, cy - b * 0.42, cx + a * 0.64, cy + b * 0.42)
    box = (m, m, W - m, H - m)
    draw.rectangle(box, fill=fill, outline=LINE, width=FRAME_W)
    i = FRAME_W / 2
    return (box[0] + i, box[1] + i, box[2] - i, box[3] - i)


def x_cross(draw, b):
    if b[0] > W * 0.15:   # inside a diamond: keep the X within the frame
        cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
        k = 0.78
        b = (cx - (cx - b[0]) * k, cy - (cy - b[1]) * k, cx + (b[2] - cx) * k, cy + (b[3] - cy) * k)
    draw.line([(b[0], b[1]), (b[2], b[3])], fill=LINE, width=GLYPH_W)
    draw.line([(b[0], b[3]), (b[2], b[1])], fill=LINE, width=GLYPH_W)


def oval(draw, b):
    w, h = b[2] - b[0], b[3] - b[1]
    cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
    ow, oh = w * 0.64, h * 0.46
    draw.rounded_rectangle((cx - ow / 2, cy - oh / 2, cx + ow / 2, cy + oh / 2),
                           radius=oh / 2, outline=LINE, width=GLYPH_W)


def dot(draw, b):
    cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
    r = (b[3] - b[1]) * 0.15
    draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=LINE)


def dome(draw, b):
    w, h = b[2] - b[0], b[3] - b[1]
    cx = (b[0] + b[2]) / 2
    dw, dh = w * 0.62, h * 0.52
    draw.arc((cx - dw / 2, b[3] - dh, cx + dw / 2, b[3] + dh), 180, 360, fill=LINE, width=GLYPH_W)


def bowtie(draw, b):
    w, h = b[2] - b[0], b[3] - b[1]
    cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
    bw, bh = w * 0.62 / 2, h * 0.56 / 2
    draw.polygon([(cx - bw, cy - bh), (cx, cy), (cx - bw, cy + bh)], fill=LINE)
    draw.polygon([(cx + bw, cy - bh), (cx, cy), (cx + bw, cy + bh)], fill=LINE)


def wings(draw, b, scale=1.0, cy_shift=0.0):
    """APP-6 fixed wing: two lobes meeting in the middle."""
    w, h = b[2] - b[0], b[3] - b[1]
    cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2 + h * cy_shift
    a = w * 0.36 * scale
    pts = []
    for i in range(0, 361, 3):
        t = math.radians(i)
        # A lemniscate, squashed vertically.
        d = 1 + math.sin(t) ** 2
        x = a * math.cos(t) / d
        y = a * math.sin(t) * math.cos(t) / d * 1.25
        pts.append((cx + x, cy + y))
    draw.line(pts, fill=LINE, width=GLYPH_W, joint="curve")


def hull(draw, b):
    w, h = b[2] - b[0], b[3] - b[1]
    cx = (b[0] + b[2]) / 2
    base = b[1] + h * 0.74
    hw = w * 0.36
    draw.polygon([(cx - hw, base - h * 0.16), (cx + hw * 1.08, base - h * 0.16),
                  (cx + hw * 0.86, base), (cx - hw * 0.9, base)], fill=LINE)
    draw.rectangle((cx - hw * 0.42, base - h * 0.34, cx + hw * 0.3, base - h * 0.15), fill=LINE)
    draw.rectangle((cx - hw * 0.12, base - h * 0.52, cx - hw * 0.02, base - h * 0.33), fill=LINE)
    draw.line([(cx - hw * 0.3, base - h * 0.45), (cx + hw * 0.18, base - h * 0.45)], fill=LINE, width=GLYPH_W // 2)


def glyph(draw, icon, b):
    if icon == "infantry":
        x_cross(draw, b)
    elif icon in ("armor", "tank"):
        oval(draw, b)
    elif icon == "ifv":
        x_cross(draw, b)
        oval(draw, b)
    elif icon == "artillery":
        dot(draw, b)
    elif icon == "air_defense":
        dome(draw, b)
    elif icon == "rotary":
        bowtie(draw, b)
    elif icon == "fixed_wing":
        wings(draw, b)
    elif icon == "bomber":
        wings(draw, b, 0.9, -0.1)
        w, h = b[2] - b[0], b[3] - b[1]
        cx = (b[0] + b[2]) / 2
        draw.rectangle((cx - w * 0.3, b[1] + h * 0.72, cx + w * 0.3, b[1] + h * 0.8), fill=LINE)
    elif icon == "naval":
        hull(draw, b)


def make(icon, suffix):
    global W, H
    out_w, out_h = (HOSTILE_SIZE, HOSTILE_SIZE) if suffix == "hostile" else (OUT_W, OUT_H)
    W, H = out_w * SS, out_h * SS
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    inner = frame(draw, suffix)
    glyph(draw, icon, inner)
    small = img.resize((out_w, out_h), Image.LANCZOS)
    W, H = OUT_W * SS, OUT_H * SS
    return small


def main():
    out = os.path.join(os.path.dirname(__file__), "..", "Assets", "Units")
    count = 0
    for suffix in COLORS:
        for icon in ICONS:
            if icon == "tank" and suffix not in ("friendly", "hostile"):
                continue   # old name, kept only for the two scene defaults
            make(icon, suffix).save(os.path.join(out, f"{icon}_{suffix}.png"))
            count += 1
    print("wrote", count, "symbols at", OUT_W, "x", OUT_H)


if __name__ == "__main__":
    main()

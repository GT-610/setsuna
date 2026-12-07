"""Generate assets/logo/app.svg (the Setsuna arc-light mark).

The mark is a circular band whose width swells from thin tips to a bold belly.
Colour travels along the band as a chain of chord gradients, because SVG has no
conic gradient; every segment boundary is generated from the same profile
function, so the joints stay seamless without filters or masks.

Usage:
    python3 tool/logo/generate_app_icon.py

Then refresh the raster assets (needs a Chromium/Inkscape-class renderer):
    sips -s format png assets/logo/app.svg --out /tmp/app.png
    # resize to 1024 and rebuild the Windows .ico with Pillow:
    python3 - <<'EOF'
    from PIL import Image
    im = Image.open('/tmp/app.png').convert('RGBA').resize((1024, 1024), Image.LANCZOS)
    im.save('assets/logo/app.png')
    im.save('assets/logo/app.ico', sizes=[(16,16),(24,24),(32,32),(48,48),(64,64),(128,128),(256,256)])
    EOF
"""

import math
import os

CX = 256.0
CY = 279.0  # optical centre: the crescent's bounding box, not the circle, sits at 256

# deep indigo -> royal -> azure -> pale cyan
RAMP = [
    (0.00, "#0F2A72"),
    (0.09, "#16399A"),
    (0.22, "#1F55CE"),
    (0.38, "#2A6EE8"),
    (0.54, "#3586F4"),
    (0.70, "#47A2FA"),
    (0.83, "#63BCFF"),
    (0.93, "#84D3FF"),
    (1.00, "#A5E6FF"),
]

# width profile along the sweep (0 = one tip, 1 = the other tip)
PROFILE = [
    (0.00, 0.15),
    (0.03, 0.29),
    (0.08, 0.49),
    (0.18, 0.73),
    (0.30, 0.89),
    (0.42, 0.96),
    (0.54, 0.95),
    (0.66, 0.87),
    (0.76, 0.73),
    (0.84, 0.57),
    (0.90, 0.42),
    (0.95, 0.28),
    (0.98, 0.19),
    (1.00, 0.14),
]

ANCHOR_DEG = 146.0
SWEEP_DEG = 276.0
RADIUS = 152.0
WIDTH = 68.0
SEGMENTS = 12
STEPS = 16
OVERLAP_DEG = 0.16


def fmt(v):
    return f"{v:.2f}"


def smoothstep(x):
    x = min(1.0, max(0.0, x))
    return x * x * (3 - 2 * x)


def keyed(keys, t):
    if t <= keys[0][0]:
        return keys[0][1]
    if t >= keys[-1][0]:
        return keys[-1][1]
    for (t0, v0), (t1, v1) in zip(keys, keys[1:]):
        if t0 <= t <= t1:
            return v0 + (v1 - v0) * smoothstep((t - t0) / (t1 - t0))
    return keys[-1][1]


def hex_to_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def mix(c1, c2, t):
    a, b = hex_to_rgb(c1), hex_to_rgb(c2)
    return "#%02X%02X%02X" % tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def colour_at(t):
    stops = RAMP
    if t <= stops[0][0]:
        return stops[0][1]
    if t >= stops[-1][0]:
        return stops[-1][1]
    for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
        if p0 <= t <= p1:
            return mix(c0, c1, (t - p0) / (p1 - p0))
    return stops[-1][1]


def half_width(t):
    return keyed(PROFILE, t) * WIDTH / 2


def cr_open(points):
    path = [f"M {fmt(points[0][0])} {fmt(points[0][1])}"]
    ext = [(2 * points[0][0] - points[1][0], 2 * points[0][1] - points[1][1])]
    ext += list(points)
    ext.append((2 * points[-1][0] - points[-2][0], 2 * points[-1][1] - points[-2][1]))
    for i in range(1, len(ext) - 2):
        p0, p1, p2, p3 = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
        c1 = (p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6)
        c2 = (p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6)
        path.append(f"C {fmt(c1[0])} {fmt(c1[1])} {fmt(c2[0])} {fmt(c2[1])} "
                    f"{fmt(p2[0])} {fmt(p2[1])}")
    return " ".join(path)


def tail_of(path):
    i = path.find("C")
    return path[i:]


def half_circle(deg, h, sign, steps=14):
    u = (math.cos(math.radians(deg)), math.sin(math.radians(deg)))
    tau = (-math.sin(math.radians(deg)), math.cos(math.radians(deg)))
    pts = []
    for i in range(steps + 1):
        phi = math.pi * i / steps
        pts.append((
            CX + RADIUS * u[0] + h * (u[0] * math.cos(phi) + sign * tau[0] * math.sin(phi)),
            CY + RADIUS * u[1] + h * (u[1] * math.cos(phi) + sign * tau[1] * math.sin(phi)),
        ))
    return pts


def band_segment(a0, a1, t0, t1, cap_start, cap_end, steps=STEPS):
    """Sample the band between sweep params t0..t1 (width from the global profile)."""

    def pt_at(r, a):
        return (CX + r * math.cos(math.radians(a)), CY + r * math.sin(math.radians(a)))

    outer, inner = [], []
    for i in range(steps + 1):
        t = t0 + (t1 - t0) * i / steps
        a = a0 + (a1 - a0) * i / steps
        h = half_width(t)
        outer.append(pt_at(RADIUS + h, a))
        inner.append(pt_at(RADIUS - h, a))

    path = cr_open(outer)
    if cap_end:
        cap = half_circle(a1, half_width(t1), +1)
        path += " " + tail_of(cr_open([outer[-1]] + cap[1:]))
    path += f" L {fmt(inner[-1][0])} {fmt(inner[-1][1])}"
    path += " " + tail_of(cr_open(list(reversed(inner))))
    if cap_start:
        cap = list(reversed(half_circle(a0, half_width(t0), -1)))[1:]
        path += " " + tail_of(cr_open([inner[0]] + cap))
    return path + " Z"


def build_svg(size=512):
    defs, body = [], []
    for i in range(SEGMENTS):
        t0, t1 = i / SEGMENTS, (i + 1) / SEGMENTS
        a0 = ANCHOR_DEG + SWEEP_DEG * t0
        a1 = ANCHOR_DEG + SWEEP_DEG * t1
        ea0 = a0 - (OVERLAP_DEG if i else 0.0)
        ea1 = a1 + (OVERLAP_DEG if i < SEGMENTS - 1 else 0.0)
        et0 = max(0.0, t0 - (OVERLAP_DEG / SWEEP_DEG if i else 0.0))
        et1 = min(1.0, t1 + (OVERLAP_DEG / SWEEP_DEG if i < SEGMENTS - 1 else 0.0))
        d = band_segment(ea0, ea1, et0, et1,
                         cap_start=(i == 0), cap_end=(i == SEGMENTS - 1))
        p0 = (CX + RADIUS * math.cos(math.radians(a0)),
              CY + RADIUS * math.sin(math.radians(a0)))
        p1 = (CX + RADIUS * math.cos(math.radians(a1)),
              CY + RADIUS * math.sin(math.radians(a1)))
        gid = f"arcLight{i}"
        defs.append(
            f'<linearGradient id="{gid}" gradientUnits="userSpaceOnUse" '
            f'x1="{fmt(p0[0])}" y1="{fmt(p0[1])}" x2="{fmt(p1[0])}" '
            f'y2="{fmt(p1[1])}">'
            f'<stop offset="0" stop-color="{colour_at(t0)}"/>'
            f'<stop offset="1" stop-color="{colour_at(t1)}"/>'
            f"</linearGradient>")
        body.append(f'<path d="{d}" fill="url(#{gid})"/>')

    return (
        f'<svg width="{size}" height="{size}" viewBox="0 0 512 512" '
        f'role="img" xmlns="http://www.w3.org/2000/svg">'
        f"<title>Setsuna</title>"
        f"<defs>{''.join(defs)}</defs>{''.join(body)}</svg>\n"
    )


def main():
    repo = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    out = os.path.join(repo, "assets", "logo", "app.svg")
    with open(out, "w", encoding="utf-8") as fh:
        fh.write(build_svg())
    print("wrote", out, os.path.getsize(out), "bytes")


if __name__ == "__main__":
    main()

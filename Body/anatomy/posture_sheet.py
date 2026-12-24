"""One sheet and one table of measures for the postures of an exercise (posture_check.sh).

    python3 posture_sheet.py dump.json frames_dir "app,side:-90:4,..." out_dir

The sheet has one row per posture, with its phase and note, and one column per view. The
measures are taken on the posed body (bone heads, metres; z up, the body faces -y):

- elbow, knee: flexion in degrees (0 straight).
- hip: flexion in degrees (0 standing straight, 90 thigh at right angles to the trunk).
- trunk: lean of the pelvis-to-neck line from vertical, degrees.
- arm: elevation of the upper arm from the trunk line, degrees (0 at the side, 90 level
  with the shoulder when upright, 180 overhead), and its swing out to the side seen from
  the front of the trunk ("out", degrees).
- hand, elbow, foot: position from the same side's shoulder or hip (x out to that side,
  y forward, z up, cm), and height above the floor (cm).
- low: the lowest bone head above the floor (cm); below 0 is in the floor.
"""
import json
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFont

dump, frames, views, out = sys.argv[1:5]
views = [v.split(":")[0] for v in views.split(",")]
entry = json.load(open(dump))[0]


def sub(a, b):
    return [a[i] - b[i] for i in range(3)]


def dot(a, b):
    return sum(a[i] * b[i] for i in range(3))


def norm(a):
    return math.sqrt(dot(a, a)) or 1e-9


def angle(a, b):
    return math.degrees(math.acos(max(-1, min(1, dot(a, b) / norm(a) / norm(b)))))


def cross(a, b):
    return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]


lines = [f"{entry['id']} {entry['name']} ({entry['family']})", ""]
for k, f in enumerate(entry["frames"]):
    h = f["heads"]
    floor = 0.0
    trunk = sub(h["neck"], h["pelvis"])
    lines.append(f"Posture {k + 1}: {f.get('phase') or '-'}  t={f['t']:.3f}")
    if f.get("note"):
        lines.append(f"  note: {f['note']}")
    lines.append(f"  trunk lean {angle(trunk, [0, 0, 1]):.0f} deg; pelvis z {h['pelvis'][2] * 100:.0f} cm; neck z {h['neck'][2] * 100:.0f} cm")
    # The trunk's own axes: up along the trunk, side from the hips, forward from the two.
    side_axis = sub(h["femur.l"], h["femur.r"])
    fwd = cross(trunk, side_axis)
    fwd = [x / norm(fwd) for x in fwd]
    if fwd[1] > 0 and abs(trunk[2]) > 0.5:  # facing -y when upright
        fwd = [-x for x in fwd]
    for s, sign in (("r", -1), ("l", 1)):
        sh, el, wr = h[f"humerus.{s}"], h[f"ulna.{s}"], h[f"hand.{s}"]
        hip, kn, an = h[f"femur.{s}"], h[f"shin.{s}"], h[f"foot.{s}"]
        upper, fore = sub(el, sh), sub(wr, el)
        elev = angle(upper, [-x for x in trunk])
        # Out to the side: the upper arm's angle from the trunk's front-and-up plane.
        lat = [x / norm(side_axis) for x in side_axis]
        out_deg = math.degrees(math.asin(max(-1, min(1, dot(upper, lat) / norm(upper))))) * sign
        thigh, shin = sub(kn, hip), sub(an, kn)
        hipflex = 180 - angle(trunk, thigh)

        def rel(p, o):
            d = sub(p, o)
            return f"({d[0] * sign * 100:+.0f} out, {-d[1] * 100:+.0f} fwd, {d[2] * 100:+.0f} up)"

        lines.append(
            f"  {s}: elbow {angle(upper, fore):.0f}, knee {angle(thigh, shin):.0f}, hip {hipflex:.0f}, "
            f"arm elev {elev:.0f} out {out_deg:.0f}"
        )
        lines.append(
            f"     hand {rel(wr, sh)} at {wr[2] * 100:.0f} cm; elbow {rel(el, sh)}; foot {rel(an, hip)} at {an[2] * 100:.0f} cm"
        )
    low = min(p[2] for p in h.values())
    lines.append(f"  low {(low - floor) * 100:.1f} cm; hands apart {norm(sub(h['hand.r'], h['hand.l'])) * 100:.0f} cm; "
                 f"feet apart {norm(sub(h['foot.r'], h['foot.l'])) * 100:.0f} cm")
    lines.append("")
open(os.path.join(out, "measures.txt"), "w").write("\n".join(lines))

# The sheet.
first = Image.open(os.path.join(frames, os.listdir(frames)[0]))
W = first.width
label = 230
n = len(entry["frames"])
sheet = Image.new("RGB", (label + W * len(views), W * n), (242, 243, 245))
d = ImageDraw.Draw(sheet)
try:
    big = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 18)
    small = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 13)
except OSError:
    big = small = ImageFont.load_default()
for k, f in enumerate(entry["frames"]):
    y = k * W
    d.text((10, y + 10), f"{k + 1}. {f.get('phase') or '-'}", fill=(20, 22, 26), font=big)
    words, row, yy = (f.get("note") or "").split(), "", y + 40
    for w in words:
        if d.textlength(row + " " + w, font=small) > label - 20:
            d.text((10, yy), row, fill=(70, 74, 80), font=small)
            yy += 17
            row = w
        else:
            row = (row + " " + w).strip()
    if row:
        d.text((10, yy), row, fill=(70, 74, 80), font=small)
    for j, v in enumerate(views):
        p = os.path.join(frames, f"{entry['family']}__{entry['id']}__{v}__{k}.png")
        if os.path.exists(p):
            sheet.paste(Image.open(p), (label + j * W, y))
    d.line([(0, y), (sheet.width, y)], fill=(200, 202, 206), width=1)
sheet.save(os.path.join(out, "postures.png"))

"""Measure every held posture of the 3D demos from one frame dump: the app's own skinned
body and equipment, checked against fixed limits. See README.md next to this file.

    python scan_poses.py Body.usdz dump.json [--json out.json] [--jobs 3] [--ids 0043,1540]
                         [--map exercise-map.json] [--pending demo-pending.json] [--quiet]
"""
import argparse
import json
import math
import os
import re
import subprocess
import sys
import tempfile
import time

# ---- Limits. cm and degrees; (warn, fail). Change them here, nowhere else. ----
LIMITS = {
    "load_pct": ((20, 80), (0, 100)),       # barbell over the base of support, 0 heel - 100 toe
    "balance_pct": ((25, 75), (10, 90)),    # body and load together, same scale
    "slide": (1.0, 2.5),                    # a planted foot that moves between two postures
    "step": 8.0,                            # moved further than this: a step, only a note
    "planted": 1.5,                         # sole this close to the floor or a prop is planted
    "float": (1.5, 3.0),                    # nothing of the body touches floor or equipment
    "heel": (1.5, 3.0),                     # heel up while the toes are down
    "off_plate": (1.5, 3.0, 12.0),          # foot in the air over a tilted plate; further than the last value: not over it
    "over_edge": (2.0, 5.0),                # sole over the edge of a tilted plate
    "cave": (4.0, 8.0),                     # knee inside the line of its foot
    "knee_out": (10.0, 20.0),               # knee outside the line of its foot
    "ankle": (45, 50),                      # shin forward over a planted sole (dorsiflexion)
    "elbow": (15, 25),                      # elbow bend where the note says arms straight
    "into_body": (1.5, 3.0),                # prop inside the body
    "into_hand": (3.0, 5.0),                # prop inside hand or fingers (a grip closes on it)
    "into_foot": (1.0, 2.5),                # box, bench or plate inside a foot
    "into_seat": (5.0, 9.0),                # pad, ball or box under trunk or thighs (soft)
    "prop_prop": (1.0, 2.5),                # a moving prop inside a fixed one
    "gap": (1.5, 3.0),                      # a ball to lean on that the body does not reach
    "floor": (1.0, 3.0),                    # body below the floor
    "prop_floor": (0.6, 2.0),               # equipment below the floor
    "length": (0.6, 1.5),                   # a rigid part that changes length
    # Middle line of a limb inside the skin of another part. A limb that lies on the skin has its middle
    # line 2 to 4 cm outside. An upper arm at the side sinks in the armpit, a palm presses on a thigh.
    "limb": (0.0, 0.5),                     # forearm, shin, foot
    "limb_fist": (1.0, 2.5),
    "limb_upper": (2.0, 3.5),
    # Depth from the side that the part rests on. Passed families: head 0.4, trunk 1.9, hips 7.0 at most.
    "pad_head": (1.0, 2.0),                 # head or neck inside a pad, bench, box or wall
    "pad_trunk": (2.2, 3.5),
    "pad_hips": (7.2, 9.0),                 # the buttocks are soft
    "let_go": (1.0, 2.0),                   # a hand off the handle that it holds in the postures
    "line": (0.5, 1.5),                     # middle line of a cable, band or strap inside the skin
    "turn": (40, 70),                       # forearm and palm turn between two postures on the same handle
    "spin": (35, 60),                       # the same, extra turn during the quick move
    # Fingers 2 to 5 against the hand, and each finger bone against the one before it, from the open hand at rest.
    "finger_back": (30, 45),                # a joint bent back
    "finger_palm": (100, 115),              # a joint bent to the palm
    "finger_side": (30, 45),                # a finger bent to the side at its knuckle
    "finger_turn": (40, 60),                # a finger turned about its length at its knuckle
    "finger_hinge": (20, 35),               # a middle or end joint bent to the side or turned: it is a hinge
    # Wrist, (WARN, FAIL) in degrees: bend back, bend to the palm, side bend to the thumb, to the little finger.
    "wrist_free": ((70, 80), (75, 85), (35, 45), (35, 45)),
    "wrist_load": ((35, 45), (15, 30), (35, 45), (35, 45)),
    "wrist_flat": ((90, 100), (15, 30), (35, 45), (35, 45)),      # the flat hand carries the body
    "wrist_rack": ((80, 90), (30, 45), (35, 45), (35, 45)),       # a bar on the front of the shoulders
    "wrist_cup": ((70, 80), (65, 80), (35, 45), (35, 45)),        # both hands round one weight, palms facing, or a bag in the arms
    "palm": (1.0, 2.0),                     # flat hand that floats over the surface it leans on
    "hand": (2.0, 5.0),                     # a hand off the handle it holds in other postures
}
STRETCHY = {"cable", "accent"}              # cables, straps, bands: may change length
SOFT = {"pad", "accent", "wood", "rubber"}  # what a body may press into
SEAT = re.compile(r"^(pelvis|lumbar|thorax|lat|scapula|blade\d|hip1|femur|neck|head|knee1|shin)(\.|$)")
HAND = re.compile(r"^(hand|f\d[abc])\.")
FOOT = re.compile(r"^(foot|toes?)\.")
TRUNK = re.compile(r"^(pelvis|lumbar|thorax|neck|head|clavicle|scapula)(\.|$)")
PARTS = {"head": re.compile(r"^(neck|head)$"), "trunk": re.compile(r"^(lumbar|thorax|scapula|clavicle|clav\d|blade\d)(\.|$)"),
         "hips": re.compile(r"^(pelvis|hip1)(\.|$)")}
LINE = 0.045                                # a cable, band or strap is at most this thick (m)
LEG = re.compile(r"^(hip1|femur|knee1|shin|foot|toes)\.")
ARM = re.compile(r"^(humerus|elbow1|ulna|radius|fore\d|hand|f\d[abc])\.")
# Middle lines: name -> (from joint, to joint, first part of it to look at)
LIMBS = {"upper arm": ("humerus", "ulna", 1 / 3), "forearm": ("ulna", "hand", 0.12), "fist": ("hand", "f3b", 0.2),
         "shin": ("shin", "foot", 0.12), "foot": ("foot", "toes", 0.0)}
# A tilted foot plate of a machine: thinnest side at most, other sides at least (m), tilt at least (degrees)
FOOT_PLATE = {"thick": 0.06, "side": 0.12, "tilt": 10}
MACHINE = {"machine", "smith", "cable", "band", "suspension", "landmine", "sled", "lever"}
HELD = {"barbell", "ezBar", "trapBar", "dumbbell", "kettlebell", "plate", "medicineBall", "sandbag"}
HEEL_UP = re.compile(r"tip ?toe|heels? (\w+ ){0,2}(up|lifted|raised|high|off)|balls? of|on (the|your) toes|toes (\w+ ){0,4}(still )?on", re.I)
STRAIGHT = re.compile(r"(?<!not )(arms?|elbows?) (\w+ ){0,2}(straight|long|locked)|(straight|long) arms?\b|lock(ed)? ?out", re.I)
PLURAL = re.compile(r"\b(arms|elbows)\b", re.I)
BENT = re.compile(r"slight|soft|nearly|almost|without lock|bend|bent|until", re.I)
# Words that say that the hand turns between two postures. A kettlebell always may: the palm turns out on the way up.
TURNS = re.compile(r"arnold|zottman|corkscrew|supinat|pronat|rotat|twist|(palm|hand|thumb|grip|handle|forearm|wrist)s? (\w+ ){0,3}turn|"
                   r"turn(s|ed|ing)? (\w+ ){0,3}(palm|hand|thumb|handle|forearm|wrist)", re.I)
ROPE = re.compile(r"rope|towel|strap|suspen", re.I)     # the hands divide a rope into pieces: a piece may change length
BIG_BALL = 30                               # cm: an accent sphere to lean on. Smaller ones are joints of a band.
PALM_NEAR = 0.05                            # m: a palm this near to a surface that it faces rests on it, or floats
HUG = 0.18                                  # m: arms go round a bag or ball this thick
STAGGER = 25                                  # cm from foot to foot: the heel of the back foot may be up
RACK, CUP = 24, 22                          # cm: wrist to its shoulder joint, wrist to wrist
BARBELL_KG, OTHER_KG, BODY_KG = 60, 20, 75

ap = argparse.ArgumentParser()
ap.add_argument("usdz")
ap.add_argument("dump")
ap.add_argument("--json")
ap.add_argument("--jobs", type=int, default=3)
ap.add_argument("--ids")
ap.add_argument("--map")
ap.add_argument("--pending")
ap.add_argument("--quiet", action="store_true", help="only exercises with a WARN or FAIL")
ap.add_argument("--shard", help=argparse.SUPPRESS)
A = ap.parse_args()


# ------------------------------------------------------------------ measuring (one shard)
def measure():
    import bpy
    import numpy as np
    from mathutils import Quaternion, Vector
    from mathutils.bvhtree import BVHTree

    k, n = map(int, A.shard.split("/"))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.usd_import(filepath=os.path.abspath(A.usdz))
    objs = bpy.context.scene.objects
    arm = next(o for o in objs if o.type == "ARMATURE")
    rest = {b.name: b.matrix_local.copy() for b in arm.data.bones}
    bones = list(rest)
    slot = {b: i for i, b in enumerate(bones)}
    verts, faces, idx, wgt, off = [], [], [], [], 0
    for o in objs:                                            # the closed skin, all parts as one mesh
        if o.type != "MESH":
            continue
        mat = o.data.materials[0].name if o.data.materials else ""
        if not (mat.startswith("skin_") or o.name.startswith("skin_")):
            continue
        c = np.empty(len(o.data.vertices) * 3)
        o.data.vertices.foreach_get("co", c)
        m = np.array(arm.matrix_world.inverted() @ o.matrix_world)
        verts.append(c.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3])
        names = [slot.get(g.name, slot.get(g.name.replace(".", "_"), 0)) for g in o.vertex_groups]
        ii = np.zeros((len(o.data.vertices), 4), int)
        ww = np.zeros((len(o.data.vertices), 4))
        for v in o.data.vertices:
            for j, g in enumerate(sorted(v.groups, key=lambda g: -g.weight)[:4]):
                ii[v.index, j], ww[v.index, j] = names[g.group], g.weight
        idx.append(ii)
        wgt.append(ww / np.maximum(ww.sum(1, keepdims=True), 1e-9))
        faces += [[off + i for i in p.vertices] for p in o.data.polygons]
        off += len(o.data.vertices)
    if not verts:
        sys.exit("no skin_ mesh in " + A.usdz)
    V, I, W = np.concatenate(verts), np.concatenate(idx), np.concatenate(wgt)
    V1 = np.c_[V, np.ones(len(V))]
    label = np.array([b.replace("_", ".") for b in bones])[I[:, 0]]
    tris = np.array([(f[0], f[m], f[m + 1]) for f in faces for m in range(1, len(f) - 1)])
    fv0 = np.array([f[0] for f in faces])

    feet_ = np.array([bool(FOOT.match(b)) for b in label])
    side = {s: np.array([bool(HAND.match(b)) and b.endswith("." + s) for b in label]) for s in "rl"}
    upper = np.array([bool(re.match(r"hand|f\d[abc]|fore|elbow|ulna|radius|humerus|arm\d|delt|shoulder|clav|scap|neck|pec", b)) for b in label])

    def skin(f):
        for pb in arm.pose.bones:
            pb.rotation_mode = "QUATERNION"
            q = f["local"].get(pb.name.replace("_", "."))
            pb.rotation_quaternion = Quaternion(q) if q else Quaternion()
            pb.location = (0, 0, 0)
        r = rest["pelvis"].to_3x3()
        arm.pose.bones["pelvis"].location = r.transposed() @ (Vector(f["root"]) - rest["pelvis"].translation)
        bpy.context.view_layer.update()
        T = np.stack([np.array(arm.pose.bones[b].matrix @ rest[b].inverted())[:3] for b in bones])
        out = np.zeros((len(V), 3))
        for j in range(4):
            out += W[:, j, None] * np.einsum("vab,vb->va", T[I[:, j]], V1)
        return out

    def ang(a, b):
        d = float(np.dot(a, b) / max(np.linalg.norm(a) * np.linalg.norm(b), 1e-9))
        return math.degrees(math.acos(max(-1.0, min(1.0, d))))

    def frame_of(p):
        return np.array(p["center"]), np.array(Quaternion(p["q"]).to_matrix()), np.array(p["size"]) / 2

    def depth(p, X):
        """How deep each point is inside the prop, m (negative: distance outside, a lower bound)."""
        c, R, h = frame_of(p)
        L = (X - c) @ R
        if p["shape"] == "box":
            q = np.abs(L) - h
            return -(np.linalg.norm(np.maximum(q, 0), axis=1) + np.minimum(q.max(1), 0))
        if p["shape"] == "cylinder":
            q = np.stack([np.hypot(L[:, 0], L[:, 1]) - min(h[0], h[1]), np.abs(L[:, 2]) - h[2]], 1)
            return -(np.linalg.norm(np.maximum(q, 0), axis=1) + np.minimum(q.max(1), 0))
        if h.max() - h.min() > 0.005:                         # a squashed ball: the dome of a balance trainer
            k = np.linalg.norm(L / h, axis=1)
            return -k * (k - 1) / np.maximum(np.linalg.norm(L / h ** 2, axis=1), 1e-6)
        return h.min() - np.linalg.norm(L, axis=1)

    def foot_plate(props, D, X_, foot, ankle):
        """The tilted plate of a machine under this foot: (its number, turn, a point of its face, how far the foot is
        off the face, how far the sole goes over the edge). The turn makes the plate level, with the ankle above it,
        so that a foot on it is measured as a foot on the floor is. Without contact, the plate that the foot hangs over."""
        best, over = (0, None), (LIMITS["off_plate"][2] / 100, None)
        for i, p in enumerate(props):
            size = sorted(p["size"])
            if p["shape"] != "box" or p["finish"] in SOFT | STRETCHY or size[0] > FOOT_PLATE["thick"] or size[1] < FOOT_PLATE["side"]:
                continue
            n = int((D[i][foot] > -LIMITS["planted"] / 100).sum())
            if n > best[0]:
                best = (n, i)
            c, R, h = frame_of(p)
            L = (X_[foot] - c) @ R
            thin = int(h.argmin())
            wide = [a for a in range(3) if a != thin]
            off = float((L[:, thin] * np.sign((ankle - c) @ R[:, thin])).min() - h[thin])
            if 0 < off < over[0] and X_[foot][:, 2].min() > 0.03 and (np.abs(L[:, wide]) < h[wide]).all(1).mean() > 0.6:
                over = (off, i)
        best = best if best[1] is not None else over
        if best[1] is None:
            return None
        c, R, h = frame_of(props[best[1]])
        thin = int(h.argmin())
        up = R[:, thin] * (1 if (ankle - c) @ R[:, thin] > 0 else -1)
        if up[2] > math.cos(math.radians(FOOT_PLATE["tilt"])):
            return None
        a = math.atan2(up[1], up[2])                          # first about the left-right axis, then the small rest
        T = np.array([[1, 0, 0], [0, math.cos(a), -math.sin(a)], [0, math.sin(a), math.cos(a)]])
        T = np.array(Vector(T @ up).rotation_difference(Vector((0, 0, 1))).to_matrix()) @ T
        L = (X_[foot] - c) @ R
        off = L[:, thin] * (1 if (ankle - c) @ R[:, thin] > 0 else -1) - h[thin]
        sole = L[off < off.min() + 0.02]
        edge = max(float((np.abs(sole[:, a]) - h[a]).max()) for a in range(3) if a != thin)
        return best[1], T, c + up * h[thin], max(0.0, float(off.min())), max(0.0, edge)

    def lattice(p):
        """Points through the prop, at most 2.5 cm apart along it (coarser across big ones)."""
        c, R, h = frame_of(p)
        ax = [np.linspace(-a, a, min(81 if a == h.max() else 9, max(3, int(2 * a / 0.025) + 1))) for a in h]
        G = np.stack(np.meshgrid(*ax, indexing="ij"), -1).reshape(-1, 3)
        if p["shape"] == "cylinder":
            G = G[np.hypot(G[:, 0], G[:, 1]) <= min(h[0], h[1]) + 1e-6]
        elif p["shape"] == "sphere":
            G = G[np.linalg.norm(G, axis=1) <= h.min() + 1e-6]
        return c + G @ R.T

    def extent_z(p):
        c, R, h = frame_of(p)
        if p["shape"] == "sphere":
            return float(h.min())
        if p["shape"] == "box":
            return float((np.abs(R[2]) * h).sum())
        return float(abs(R[2, 2]) * h[2] + math.sqrt(max(0, 1 - R[2, 2] ** 2)) * min(h[0], h[1]))

    r1 = lambda x: round(float(x) * 100, 1)
    parts = {k: np.array([bool(rx.match(b)) for b in label]) for k, rx in PARTS.items()}

    def pads(props, X):
        """How deep the head, the trunk and the hips are inside each box or roller, from the side they rest on:
        [part, prop, cm]. A vertex halfway through a thin pad is as deep as half the pad, and no deeper than that
        for the nearest face, so the nearest face alone does not find a head that lies in a pad."""
        out = []
        for i, p in enumerate(props):
            if p["shape"] == "sphere" or p["finish"] in STRETCHY and p["shape"] == "cylinder" or max(p["size"]) < 0.08:
                continue
            c, R, h = frame_of(p)
            for part, mask in parts.items():
                P = X[mask]
                near = np.linalg.norm(P - c, axis=1) < np.linalg.norm(h)
                if not near.any():
                    continue
                L = (P[near] - c) @ R
                if p["shape"] == "cylinder":
                    d = np.minimum(min(h[0], h[1]) - np.hypot(L[:, 0], L[:, 1]), h[2] - np.abs(L[:, 2]))
                else:
                    into = np.minimum.reduce(h - np.abs(L), axis=1) > 0
                    if not into.any():
                        continue
                    L, m = L[into], (P.mean(0) - c) @ R       # the faces that the middle of the part is outside of
                    sides = [a for a in range(3) if abs(m[a]) > h[a]] or [int((np.abs(m) - h).argmax())]
                    d = np.minimum.reduce([h[a] - L[:, a] * np.sign(m[a]) for a in sides])
                if d.max() > 0.002:
                    out.append([part, i, r1(d.max())])
        return out

    def arm_turn(s):
        """Pronation of the forearm in the pose that skin() set: 0 palm up, 90 thumb up, 180 palm down."""
        now = lambda b: arm.pose.bones[b].matrix.to_3x3() @ rest[b].to_3x3().inverted()
        q = (now("ulna_" + s).inverted() @ now("hand_" + s)).to_quaternion()
        ax = (rest["hand_" + s].translation - rest["radius_" + s].translation).normalized()
        a = math.degrees(2 * math.atan2(Vector((q.x, q.y, q.z)).dot(ax), q.w)) * (-1 if s == "r" else 1)
        return round((a + 90) % 360 - 90)

    def wrist(h, s):
        """[bend back (+) or toward the palm (-), bend to the thumb (+) or to the little finger (-)], degrees, between
        the forearm and the third metacarpal. And the direction that the palm faces."""
        g = lambda b: h[b + "." + s]
        long = g("f3a") - g("hand")
        long = long / np.linalg.norm(long)
        thumb = g("f2a") - g("f5a")
        thumb = thumb - long * (thumb @ long)
        thumb = thumb / np.linalg.norm(thumb)
        palm = np.cross(thumb, long) * (1 if s == "r" else -1)
        fore = g("hand") - g("ulna")
        fore = fore / np.linalg.norm(fore)
        return [round(math.degrees(math.atan2(fore @ palm, fore @ long))), round(-math.degrees(math.asin(max(-1, min(1, fore @ thumb)))))], palm

    # The long, thumb and palm axes of each hand at rest. The long axis of finger 3 stands for all four.
    at = lambda b: np.array(rest[b].translation)
    axes = {}
    for s in "rl":
        L = at("f3b_" + s) - at("f3a_" + s)
        L = L / np.linalg.norm(L)
        T = at("f2a_" + s) - at("f5a_" + s)
        T = T - L * (T @ L)
        T = T / np.linalg.norm(T)
        axes[s] = L, T, np.cross(T, L) * (1 if s == "r" else -1)

    def fingers(s):
        """How far the four fingers are turned at each joint, from the open hand at rest. The worst finger, in degrees:
        [knuckle bent back, bent to the palm, to the side, turned about its length, middle or end joint bent back,
        bent to the palm, bent to the side or turned]."""
        now = lambda b: np.array(arm.pose.bones[b].matrix.to_3x3() @ rest[b].to_3x3().inverted())
        L, T, P = axes[s]
        worst = [0.0] * 7
        for n in "2345":
            up = now("hand_" + s)
            for j in "abc":
                own = now(f"f{n}{j}_{s}")
                R = up.T @ own                                # the turn at this joint, in the axes of the hand at rest
                up = own
                d, t = R @ L, R @ T
                flex = math.degrees(math.atan2(d @ P, d @ L))
                side = abs(math.degrees(math.asin(max(-1, min(1, d @ T)))))
                # The thumb side of the finger, seen along the finger, against the thumb side of the hand.
                flat = T - d * (T @ d)
                turn = ang(flat, t) if np.linalg.norm(flat) > 0.2 else 90.0
                new = [-flex, flex, side, turn] if j == "a" else [-flex, flex, max(side, turn)]
                k = 0 if j == "a" else 4
                for i, v in enumerate(new):
                    worst[k + i] = max(worst[k + i], v)
        return [round(v) for v in worst]

    def hands(props, X, h):
        """Turn and bend of each hand, and what it does: holds these props, or lies flat on a surface."""
        out = {}
        for s in "rl":
            bend, palm = wrist(h, s)
            V_, holds, off, gap = X[side[s]], [], 9.0, 9.0              # off: distance of the palm to the surface under it
            if palm[2] < -0.6:
                off = max(0.0, float(V_[:, 2].min()))
            for i, p in enumerate(props):
                d = -float(depth(p, V_).max())
                gap = min(gap, max(0.0, d))
                if d > PALM_NEAR:
                    continue
                size = sorted(p["size"])
                if p["shape"] == "cylinder" and p["finish"] in SOFT and p["finish"] not in STRETCHY | {"wood", "rubber"} and size[0] > 0.06:
                    continue                                  # a roller pad: the hand is beside it
                weight = p["finish"] == "plate" or p["finish"] == "dark" and p["shape"] != "box"
                if not weight and size[0 if p["shape"] == "cylinder" else 1] > 0.12:   # a bench, box or ball to lean on
                    c, R, half = frame_of(p)
                    L = (h["hand." + s] - c) @ R
                    if p["shape"] == "box":
                        a = int((np.abs(L) - half).argmax())
                        n = R[:, a] * np.sign(L[a])
                    else:
                        n = R @ (L / half ** 2) if p["shape"] == "sphere" else h["hand." + s] - c
                        n = n / np.linalg.norm(n)
                    if -n @ palm > 0.6:
                        off = min(off, max(0.0, d))
                elif d < 0.01:
                    holds.append(i)
            flat = off < (0.01 if holds else PALM_NEAR)
            out[s] = {"turn": arm_turn(s), "bend": bend, "fingers": fingers(s), "palm": [round(float(x), 2) for x in palm], "holds": holds, "flat": flat, "off": r1(off), "gap": r1(gap),
                      "round": any(sorted(props[i]["size"])[1] > HUG and props[i]["finish"] != "plate" for i in holds),
                      "at": [r1(float(x)) for x in h["hand." + s]],
                      "to_shoulder": r1(np.linalg.norm(h["hand." + s] - h["humerus." + s]))}
        out["apart"] = r1(np.linalg.norm(h["hand.r"] - h["hand.l"]))
        return out

    def close(Q, h):
        """The points that can be inside the trunk, the head, an arm or a leg (a quick test against thick rods)."""
        rods = [(h["pelvis"], h["neck"], 0.25), (h["neck"], h["head"] + (h["head"] - h["neck"]) * 2, 0.15)]
        for s in "rl":
            rods += [(h[a + "." + s], h[b + "." + s], r) for a, b, r in (("humerus", "ulna", 0.12), ("ulna", "hand", 0.08), ("femur", "shin", 0.17), ("shin", "foot", 0.1))]
        ok = np.zeros(len(Q), bool)
        for a, b, r in rods:
            u = np.clip((Q - a) @ (b - a) / max((b - a) @ (b - a), 1e-9), 0, 1)
            ok |= np.linalg.norm(Q - a - u[:, None] * (b - a), axis=1) < r
        return Q[ok]

    def lines(props, X, h):
        """Where the middle line of a cable, band or strap is inside the skin: [prop, part of the body, deepest cm,
        length inside cm, distance of the inside part from the nearest loose end cm]."""
        out, tree, skin_now = [], None, None
        thin = [i for i, p in enumerate(props) if p["shape"] == "cylinder" and p["finish"] in STRETCHY and max(p["size"][:2]) <= LINE]
        ends = {i: [np.array(props[i]["center"]) + frame_of(props[i])[1][:, 2] * u * props[i]["size"][2] / 2 for u in (-1, 1)] for i in thin}
        lo, hi = X.min(0), X.max(0)
        for i in thin:
            a, b = ends[i]
            n = max(3, int(props[i]["size"][2] / 0.01) + 1)
            Q = a + (b - a) * np.linspace(0, 1, n)[:, None]
            Q = close(Q[((Q > lo) & (Q < hi)).all(1)], h)
            loose = [e for e in (a, b) if not any(j != i and min(np.linalg.norm(e - o) for o in ends[j]) < 0.03 for j in thin)]
            found = {}
            for q in Q:
                if tree is None:
                    tree, skin_now = BVHTree.FromPolygons(X.tolist(), faces, epsilon=0), shell(X[tris])
                c, nrm, fi, dist = tree.find_nearest(Vector(q), 0.25)
                if c is not None and dist > 0.001 and (Vector(q) - c).dot(nrm) < 0 and inside(skin_now, q):
                    found.setdefault(str(label[fv0[fi]]), []).append((dist, min((np.linalg.norm(q - e) for e in loose), default=9)))
            for part, v in found.items():
                out.append([i, part, r1(max(v)[0]), len(v), r1(max(x for _, x in v))])
        return out

    def into(props, X, D):
        """For each prop: how deep it is inside each part of the body, cm, and whether it is a band that is tied round it."""
        tree, skin_now, lo, hi, out = None, shell(X[tris]), X.min(0), X.max(0), []
        for i, p in enumerate(props):
            deep, tied = {}, False
            ins = D[i] > 0.002
            for b in set(label[ins]):
                deep[b] = max(deep.get(b, 0), r1(D[i][ins & (label == b)].max()))
            if min(p["size"]) < 0.06 and (D[i] > -0.05).any():       # thin: ask the body how deep it is
                Q = lattice(p)
                if p["finish"] in STRETCHY:               # a band or strap that ends in the body is tied round it there
                    c, R, h = frame_of(p)
                    for end in (c + R[:, 2] * h[2], c - R[:, 2] * h[2]):
                        tied |= bool(np.linalg.norm(X - end, axis=1).min() < 0.09 and inside(skin_now, end))
                Q = Q[((Q > lo) & (Q < hi)).all(1)]
                if len(Q):
                    tree = tree or BVHTree.FromPolygons(X.tolist(), faces, epsilon=0)
                    maybe = {}
                    for q in Q:
                        c, nrm, fi, dist = tree.find_nearest(Vector(q), 0.25)
                        if c is not None and dist > 0.01 and (Vector(q) - c).dot(nrm) < 0:
                            maybe.setdefault(str(label[fv0[fi]]), []).append((dist, tuple(q)))
                    for b, found in maybe.items():
                        for dist, q in sorted(found, reverse=True):
                            if r1(dist) <= deep.get(b, 0):
                                break
                            if inside(skin_now, q):
                                deep[b] = r1(dist)
                                break
            out.append((deep, tied))
        return out

    def what_is(i, p):
        return {"i": i, "what": p["shape"] + ":" + p["finish"], "center": [r1(x) for x in p["center"]], "size": [r1(x) for x in p["size"]],
                "line": p["shape"] == "cylinder" and p["finish"] in STRETCHY and max(p["size"][:2]) <= LINE}

    of = lambda rx, s="": np.array([bool(rx.match(b)) and b.endswith(s) for b in label])
    region = {"trunk": of(TRUNK), "r leg": of(LEG, ".r"), "l leg": of(LEG, ".l"), "r arm": of(ARM, ".r"), "l arm": of(ARM, ".l")}
    region = {k: np.unique(tris[m[tris].all(1)], return_inverse=True) for k, m in region.items()}
    region = {k: (used, at.reshape(-1, 3), at.reshape(-1, 3).tolist()) for k, (used, at) in region.items()}

    seen = {}                                                 # the way back repeats the poses of the way there

    def limbs(X, h):
        key = tuple(round(float(x), 3) for b in sorted(h) for x in h[b])
        if key not in seen:
            seen[key] = limbs_(X, h)
        return seen[key]

    def limbs_(X, h):
        """How deep the middle line of each limb is inside the skin of the trunk, a leg or the other arm:
        {"r forearm in trunk": cm}. Negative: distance outside. More than 6 cm outside is left out."""
        out, trees = {}, {}
        for s, o in (("r", "l"), ("l", "r")):
            for limb, (a, b, first) in LIMBS.items():
                a, b = h[a + "." + s], h[b + "." + s]
                Q = [a + (b - a) * u for u in np.linspace(first, 1, max(3, int(np.linalg.norm(b - a) * (1 - first) / 0.012)))]
                armlike = limb not in ("shin", "foot")
                for where in ["trunk", o + " leg"] + ([s + " leg", o + " arm"] if armlike else []):
                    if where not in trees:
                        used, T, faces_ = region[where]
                        P = X[used]
                        trees[where] = [None, P, shell(P[T]), faces_, P.min(0) - 0.06, P.max(0) + 0.06]
                    tree, P, skin_now, faces_, lo, hi = trees[where]
                    worst = None
                    for q in Q:
                        if (q < lo).any() or (q > hi).any():
                            continue
                        if tree is None:
                            tree = trees[where][0] = BVHTree.FromPolygons(P.tolist(), faces_)
                        c, _, _, dist = tree.find_nearest(Vector(q), 0.25)
                        if c is not None and worst is not None and dist <= worst:
                            continue                          # no deeper, in or out
                        if c is not None and inside(skin_now, q):
                            worst = max(dist, -9 if worst is None else worst)
                        elif c is not None and dist < 0.06:
                            worst = max(-dist, -9 if worst is None else worst)
                    if worst is not None:
                        out[f"{s} {limb} in {where}"] = r1(worst)
        return out

    res = []
    for e in json.load(open(A.dump))[k::n]:
        if A.ids and e["id"] not in A.ids.split(","):
            continue
        E = {"id": e["id"], "name": e["name"], "family": e["family"], "kinds": e["kinds"], "frames": [], "more": []}
        seen.clear()
        F = [f for f in e["frames"] if f.get("kind", "posture") == "posture"]
        for f in e["frames"]:                                 # mistakes and moves: the floor, limbs, hands, lines and pads
            if f.get("kind", "posture") != "posture":
                X, h = skin(f), {b: np.array(v) for b, v in f["heads"].items()}
                deep = into(f["props"], X, [depth(p, X) for p in f["props"]]) if f["kind"] == "mistake" else []
                E["more"].append({"kind": f["kind"], "phase": f["phase"], "t": round(f["t"], 3), "limbs": limbs(X, h),
                                  "hands": hands(f["props"], X, h), "lines": lines(f["props"], X, h), "pads": pads(f["props"], X),
                                  "into": [{**what_is(i, p), "tied": tied, "into_body": {str(b): v for b, v in d.items()}}
                                           for i, (p, (d, tied)) in enumerate(zip(f["props"], deep))],
                                  "lowest": r1(X[:, 2].min()), "lowest_part": str(label[X[:, 2].argmin()])})
        same = len({tuple((p["shape"], p["finish"]) for p in f["props"]) for f in F}) == 1
        E["same_props"] = same
        fixed = []                                            # which props stand still in every posture
        for i in range(len(F[0]["props"]) if same else 0):
            a = F[0]["props"][i]
            fixed.append(all(np.abs(np.array(f["props"][i]["center"]) - a["center"]).max() < 0.003 for f in F))
        for f in F:
            X = skin(f)
            h = {b: np.array(v) for b, v in f["heads"].items()}
            props, z = f["props"], np.array([0, 0, 1.0])
            r = {"phase": f["phase"], "note": f["note"], "t": round(f["t"], 3)}
            r["limbs"] = limbs(X, h)
            r["hands"], r["lines"], r["pads"] = hands(props, X, h), lines(props, X, h), pads(props, X)
            trunk = h["neck"] - h["pelvis"]
            r["trunk"] = round(ang(trunk, z))
            D = [depth(p, X) for p in props]
            # What carries the body: contact of anything but the feet with floor or a still prop
            still = [i for i, p in enumerate(props) if (p["finish"] in ("pad", "wood") or p["shape"] == "sphere" and p["finish"] == "accent"
                                                        or same and fixed[i] and p["finish"] not in STRETCHY)]
            near = X[:, 2] < 0.015
            for i in still:
                near |= D[i] > (-0.03 if props[i]["shape"] == "sphere" else -0.015)
            r["rests_on"] = sorted({b.split(".")[0] for b in label[near & ~feet_]})
            r["touches"] = bool(near.any())
            r["lowest"], r["lowest_part"] = r1(X[:, 2].min()), str(label[X[:, 2].argmin()])
            soles = []
            for s, sg in (("r", -1), ("l", 1)):
                thigh, shin = h["shin." + s] - h["femur." + s], h["foot." + s] - h["shin." + s]
                r["knee." + s] = round(ang(thigh, shin))
                r["thigh." + s] = round(math.degrees(math.asin(max(-1, min(1, -thigh[2] / np.linalg.norm(thigh))))))
                r["shin." + s] = round(ang(-shin, z))
                r["elbow." + s] = round(ang(h["ulna." + s] - h["humerus." + s], h["hand." + s] - h["ulna." + s]))
                at, toe, knee = h["foot." + s], h["toes." + s], h["shin." + s]
                foot = np.isin(label, ["foot." + s, "toes." + s, "toe." + s])
                on = foot_plate(props, D, X, foot, at) if "machine" in e["kinds"] else None
                r["off_plate." + s], r["over_edge." + s] = (r1(on[3]), r1(on[4])) if on else (0.0, 0.0)
                r["on." + s] = on[0] if on else None          # the plate this foot is measured against, else the floor
                world = fv = X[foot]
                if on:
                    _, turn, face, _, _ = on
                    at, toe, knee, thigh, fv = turn @ (at - face), turn @ (toe - face), turn @ (knee - face), turn @ thigh, (fv - face) @ turn.T
                ax = np.array([toe[0] - at[0], toe[1] - at[1], 0])
                flat = np.linalg.norm(ax) > 0.04
                ax = ax / max(np.linalg.norm(ax), 1e-9)
                along = (fv - at) @ ax
                at_heel, at_ball = along < along.min() + 0.05, along > along.max() - 0.06
                heel, ball = fv[at_heel], fv[at_ball]
                length = float(along.max() - along.min())
                gap = {}                                      # sole to the floor or to whatever is under it
                for nm, part in (("heel", at_heel), ("ball", at_ball)):
                    g, part = fv[part][:, 2].min(), world[part]
                    for p in props:
                        if p["finish"] not in STRETCHY:
                            g = min(g, max(0.0, float(-depth(p, part).max())))
                    gap[nm] = g
                r["heel_gap." + s], r["ball_gap." + s] = r1(gap["heel"]), r1(gap["ball"])
                # Kneeling, the foot lies on its instep: the toes point away from the knee, as the shin does. It
                # does not stand, so the checks of a planted foot do not apply. The floor check still does.
                # A foot on a machine plate stands, also when the shin is level.
                lies = not on and r["shin." + s] > 60 and float((toe - at)[:2] @ shin[:2]) > 0
                planted = not lies and flat and r1(gap["heel"]) < 10 and r1(gap["ball"]) <= LIMITS["planted"] and abs(toe[2] - at[2]) < 0.12 and at[2] - fv[:, 2].min() > 0.04
                r["planted." + s] = bool(planted)
                mid = at + ax * (along.max() + along.min()) / 2
                r["foot." + s] = [r1(mid[0]), r1(mid[1]), r1(fv[:, 2].min())]
                r["toe_out." + s] = round(math.degrees(math.atan2(ax[0] * sg, -ax[1])))
                lat = np.array([-ax[1], ax[0], 0])
                if lat[0] * sg < 0:
                    lat = -lat
                kn = knee - at
                r["knee_side." + s] = r1(kn @ lat)            # + outside, - inside the foot line
                r["knee_dir." + s] = (round(math.degrees(math.atan2(thigh[0] * sg, -thigh[1])))
                                      if np.linalg.norm(thigh[:2]) > 0.15 else None)
                pitch = math.degrees(math.asin(max(-1, min(1, (heel[:, 2].min() - ball[:, 2].min()) / max(length, 0.1)))))
                r["ankle." + s] = round(math.degrees(math.atan2(kn @ ax, kn[2])) - pitch) if planted else None
                if planted and not on:
                    soles.append((ax, fv))
            # Balance: body and load along the feet, 0 at the heels and 100 at the toes
            r["body_pct"] = r["load_pct"] = r["balance_pct"] = None
            pulls = any(p["finish"] in ("cable", "accent") and p["shape"] == "cylinder" and max(D[i][s].max() for s in side.values()) > -0.01
                        for i, p in enumerate(props))         # hands on a band, strap or towel: it carries weight too
            carried = set(r["rests_on"]) - {"hand"}
            if soles and not carried and not pulls and h["pelvis"][2] - min(h["foot.r"][2], h["foot.l"][2]) > 0.1:
                ax = sum(a for a, _ in soles)
                ax = ax / max(np.linalg.norm(ax), 1e-9)
                base = np.concatenate([v for _, v in soles]) @ ax
                pct = lambda p: round(float((p @ ax - base.min()) / (base.max() - base.min()) * 100))
                mix = lambda a, b, t: h[a] + (h[b] - h[a]) * t
                seg = [(0.081, h["head"]), (0.497, mix("pelvis", "neck", 0.5))]
                for s in "rl":
                    seg += [(0.028, mix("humerus." + s, "ulna." + s, 0.44)), (0.022, mix("ulna." + s, "hand." + s, 0.6)),
                            (0.100, mix("femur." + s, "shin." + s, 0.43)), (0.0465, mix("shin." + s, "foot." + s, 0.43)),
                            (0.0145, mix("foot." + s, "toes." + s, 0.5))]
                body = sum(m * p for m, p in seg) / sum(m for m, _ in seg)
                r["body_pct"] = r["balance_pct"] = pct(body)
                heavy = [p for i, p in enumerate(props) if p["finish"] == "plate" and not (same and fixed[i])]
                kg = BARBELL_KG if len(heavy) > 1 else OTHER_KG
                heavy = heavy or [p for p in props if p["finish"] == "dark" and min(p["size"][0], p["size"][1]) >= 0.11]
                if heavy and not MACHINE & set(e["kinds"]):
                    w = [float(np.prod(p["size"])) for p in heavy]
                    load = sum(a * np.array(p["center"]) for a, p in zip(w, heavy)) / sum(w)
                    r["load_pct"] = pct(load)
                    r["balance_pct"] = pct((body * BODY_KG + load * kg) / (BODY_KG + kg))
            # Props: into the body, distance to the hands, into each other, below the floor
            P = []
            for i, (p, (deep, tied)) in enumerate(zip(props, into(props, X, D))):
                P.append({**what_is(i, p), "fixed": fixed[i] if same else None, "tied": tied, "below_floor": max(0.0, r1(extent_z(p) - p["center"][2])), "body": max(0.0, r1(-D[i].max())), "into_body": {str(b): v for b, v in deep.items()},
                          "arm": max(0.0, r1(-D[i][upper].max())),
                          "hand": {s: max(0.0, r1(-D[i][side[s]].max())) for s in "rl"}})
            r["props"] = P
            r["prop_prop"] = []
            pts = {}
            for i in range(len(props) if same else 0):
                for j in range(i + 1, len(props)):
                    if fixed[i] and fixed[j] and len(F) > 1:
                        continue
                    a, b = props[i], props[j]
                    if {a["finish"], b["finish"]} & STRETCHY:
                        continue
                    if np.linalg.norm(np.array(a["center"]) - b["center"]) > (np.linalg.norm(a["size"]) + np.linalg.norm(b["size"])) / 2:
                        continue
                    for q in (i, j):
                        if q not in pts:
                            pts[q] = lattice(props[q])
                    d = max(float(depth(b, pts[i]).max()), float(depth(a, pts[j]).max()))
                    if d > 0.002:
                        r["prop_prop"].append([i, j, r1(d)])
            E["frames"].append(r)
        res.append(E)
    json.dump(res, open(A.json, "w"))


def shell(tri):
    """Triangles as nine rows (a, b and c, each x y z) for `inside`: one row in one piece of memory is fast."""
    return tri.reshape(-1, 9).T.astype("float32", order="C")


def inside(tri, p):
    """Winding number of the skin (from `shell`) round a point: 1 inside, 0 outside, also where shells overlap."""
    import numpy as np
    ax, ay, az, bx, by, bz, cx, cy, cz = tri - np.tile(np.asarray(p, tri.dtype), 3)[:, None]
    la, lb, lc = np.sqrt(ax * ax + ay * ay + az * az), np.sqrt(bx * bx + by * by + bz * bz), np.sqrt(cx * cx + cy * cy + cz * cz)
    num = ax * (by * cz - bz * cy) + ay * (bz * cx - bx * cz) + az * (bx * cy - by * cx)
    den = la * lb * lc + (ax * bx + ay * by + az * bz) * lc + (bx * cx + by * cy + bz * cz) * la + (cx * ax + cy * ay + cz * az) * lb
    return abs(np.arctan2(num, den).sum() / (2 * math.pi)) > 0.5


# ------------------------------------------------------------------ judging
def turned(a, b):
    return min(abs(a - b) % 360, 360 - abs(a - b) % 360)


def between(a, b):
    d = sum(x * y for x, y in zip(a, b)) / max(math.hypot(*a) * math.hypot(*b), 1e-9)
    return round(math.degrees(math.acos(max(-1.0, min(1.0, d)))))


def hand_job(f, s, held):
    """What this hand does. It chooses the limits of the wrist."""
    H = f["hands"][s]
    if H["flat"]:
        return "flat"
    if not H["holds"]:
        return "free"
    if held and H["to_shoulder"] < RACK and H["bend"][0] > 0:
        return "rack"
    other = f["hands"]["l" if s == "r" else "r"]
    if set(H["holds"]) & set(other["holds"]) and (H["round"] or f["hands"]["apart"] < CUP and between(H["palm"], other["palm"]) > 110):
        return "cup"
    return "load"


def says_turn(maps, folder, e):
    """True when the keyframes of the exercise turn the forearm (the `forearm` value changes)."""
    try:
        family = json.load(open(os.path.join(folder, e["family"] + ".json")))
    except OSError:
        return False
    sub = maps.get(e["id"], {}).get("subtype")
    sub = next((x for x in family.get("subtypes", []) if x["id"] == sub), {})
    keys = sub.get("keyframes") or family["motion"]["keyframes"]
    for k in ("forearm", "forearmL"):
        v = [f[k] for f in keys if k in f]
        if v and max(v) - min(v) > LIMITS["turn"][0]:
            return True
    return bool(TURNS.search(sub.get("name", "") + " " + sub.get("change", "")))


def judge(e):
    out, F = [], e["frames"]

    def flag(check, value, f, text, both=None):
        warn, fail = both or LIMITS[check]
        if value > warn:
            out.append(["FAIL" if value > fail else "WARN", check, f["phase"] or "-", text, value])

    def sinks(p, f):
        """A prop inside the body, in a posture or in a mistake picture."""
        kind = p["what"].split(":")[1]
        worst = {}
        for b, v in p["into_body"].items():
            c = "into_hand" if HAND.match(b) else "into_foot" if FOOT.match(b) and kind not in STRETCHY else "into_seat" if kind in SOFT and kind != "accent" and SEAT.match(b) else "into_body"
            if p["what"] == "sphere:accent" and max(p["size"]) >= BIG_BALL and SEAT.match(b):
                c = "into_seat"
            if p["what"].startswith("box:") and any(rx.match(b) for rx in PARTS.values()):
                continue                                  # the check "pad" measures these
            if p["line"]:
                continue                                  # the check "line" measures these
            if v > worst.get(c, (0,))[0]:
                worst[c] = (v, b)
        for c, (v, b) in worst.items():
            if kind in STRETCHY and FOOT.match(b):        # stood on: runs under the sole
                continue
            if p["tied"]:
                if v > LIMITS[c][0]:
                    out.append(["note", c, f["phase"] or "-", f"{p['what']}#{p['i']} ends {v} cm inside {b} (tied round it?)", v])
                continue
            flag(c, v, f, f"{p['what']}#{p['i']} {v} cm into {b}")

    held = HELD & set(e["kinds"])
    grip = {}
    for s in "rl":                                            # the prop each hand holds most often
        count = {}
        for f in F:
            for p in f["props"]:
                if p["hand"][s] <= 1.0:
                    count[p["i"]] = count.get(p["i"], 0) + 1
        grip[s] = max(count, key=count.get) if count else None
    joined = {}                                               # overlapping by the same depth throughout: one assembly
    for f in F:
        for i, j, d in f["prop_prop"]:
            joined.setdefault((i, j), []).append(d)
    for n, f in enumerate(F):
        lo, hi = LIMITS["load_pct"]
        plates = [p["center"][2] for p in f["props"] if p["what"] == "cylinder:plate"]
        hinged = "landmine" in e["kinds"] or re.search(r"land ?mine|t[- ]bar", e["name"], re.I) or len(plates) == 1   # one end stays on the floor
        behind_head = plates and min(plates) > 140 and f["balance_pct"] is not None and 10 <= f["balance_pct"] <= 90
        if f["load_pct"] is not None and {"barbell", "ezBar"} & held and not hinged and not behind_head:
            v = f["load_pct"]
            if not lo[0] <= v <= lo[1]:
                out.append(["WARN" if hi[0] <= v <= hi[1] else "FAIL", "load_pct", f["phase"] or "-", f"bar at {v}% of the feet (0 heel, 100 toe)", abs(v - 50)])
        lo, hi = LIMITS["balance_pct"]
        v = f["balance_pct"]
        if v is not None and not -50 <= v <= 150:             # hands on the floor or on a strap carry the body
            v = None
        if v is not None and not lo[0] <= v <= lo[1] and not MACHINE & set(e["kinds"]):
            out.append(["WARN" if hi[0] <= v <= hi[1] else "FAIL", "balance_pct", f["phase"] or "-", f"body and load at {v}% of the feet", abs(v - 50)])
        if not f["touches"] and not any(min(p["hand"].values()) < 1 for p in f["props"]):
            flag("float", f["lowest"], f, f"nothing touches floor or equipment, lowest point {f['lowest']} cm up")
        flag("floor", -f["lowest"], f, f"{f['lowest_part']} {-f['lowest']} cm below the floor")
        for s in "rl":
            if f["planted." + s]:
                back = f["foot." + s][1] - f["foot." + ("l" if s == "r" else "r")][1] > STAGGER
                if not back and not any(HEEL_UP.search(g["note"]) for g in F):
                    flag("heel", f["heel_gap." + s], f, f"{s} heel {f['heel_gap.' + s]} cm up, toes down")
                if f["knee." + s] > 40:
                    k = f["knee_side." + s]
                    more = f"knees point {f['knee_dir.' + s]}, toes {f['toe_out.' + s]} deg out"
                    flag("cave", -k, f, f"{s} knee {-k} cm inside its foot ({more})")
                    flag("knee_out", k, f, f"{s} knee {k} cm outside its foot ({more})")
                    if f["ankle." + s] is not None and f["ankle." + s] < 75:
                        flag("ankle", f["ankle." + s], f, f"{s} shin {f['ankle.' + s]} deg forward over the sole")
            if f["on." + s] is not None:
                if any(x["on." + s] == f["on." + s] and x["off_plate." + s] == 0 for x in F):   # not a free leg that waits
                    flag("off_plate", f["off_plate." + s], f, f"{s} foot {f['off_plate.' + s]} cm off its plate", LIMITS["off_plate"][:2])
                if f["off_plate." + s] <= LIMITS["planted"]:
                    flag("over_edge", f["over_edge." + s], f, f"{s} sole {f['over_edge.' + s]} cm over the edge of its plate")
            g = F[n - 1] if n else None
            if g and f["planted." + s] and g["planted." + s] and f["on." + s] != g["on." + s]:
                out.append(["note", "slide", f["phase"] or "-", f"{s} foot goes from one surface to another (a step)", 0])
            elif g and f["planted." + s] and g["planted." + s]:
                a, b = f["foot." + s], g["foot." + s]
                d = round(math.dist(a[:2], b[:2]), 1)
                if d >= LIMITS["step"]:
                    out.append(["note", "slide", f["phase"] or "-", f"{s} foot {d} cm from the posture before (a step?)", d])
                else:
                    flag("slide", d, f, f"{s} foot slides {d} cm from the posture before")
            said = STRAIGHT.search(f["note"])
            holds = {t: any(p["hand"][t] <= 1.0 for p in f["props"]) for t in "rl"}
            if said and (holds[s] or not any(holds.values())) and not BENT.search(f["note"]):
                # "arms straight" means both arms. "The left arm stays long" means one of them: the straighter one.
                arms = [f["elbow." + t] for t in "rl"]
                if PLURAL.search(said.group(0)) or min(arms) == f["elbow." + s]:
                    flag("elbow", f["elbow." + s], f, f"{s} elbow bent {f['elbow.' + s]}, the note says straight")
            if grip[s] is not None and held:
                best = min((p["hand"][s] for p in f["props"] if p["what"].split(":")[1] not in ("pad", "wood")), default=0)
                if not f["hands"][s]["flat"] and not any(p["hand"][s] <= 1.0 for p in f["props"]):   # it leans on a pad or box
                    flag("hand", best, f, f"{s} hand {best} cm from any handle, held in other postures")
        if held and grip["r"] is None and grip["l"] is None and f["props"]:
            best = min(p["arm"] for p in f["props"])
            flag("hand", best, f, f"neither hands nor arms hold the equipment ({best} cm away)")
        for p in f["props"]:
            if p["what"] == "sphere:accent" and max(p["size"]) >= BIG_BALL and LIMITS["gap"][0] < p["body"] < 12:
                flag("gap", p["body"], f, f"the body stops {p['body']} cm short of the ball #{p['i']}")
        for p in f["props"]:
            sinks(p, f)
            if p["what"].startswith("sphere") and p["center"][2] < 3:   # a dome (bosu) is drawn as a whole ball
                continue
            flag("prop_floor", p["below_floor"], f, f"{p['what']}#{p['i']} {p['below_floor']} cm below the floor")
        for i, j, d in f["prop_prop"]:
            ds = joined[(i, j)]
            if len(F) > 1 and len(ds) == len(F) and max(ds) - min(ds) < 2.5:
                continue
            a, b = f["props"][i], f["props"][j]
            if len(F) == 1 and not {a["what"].split(":")[1], b["what"].split(":")[1]} & SOFT:
                continue
            flag("prop_prop", d, f, f"{a['what']}#{i} {d} cm into {b['what']}#{j}")
    moves = [m for m in e["more"] if m["kind"] == "move"]
    per = len(moves) // len(F) if F and len(moves) % len(F) == 0 else 0      # pictures of each move
    of_move = {id(m): (F[i // per], F[i // per - 1]) for i, m in enumerate(moves)} if per else {}
    for f in F + e["more"]:
        where = {"mistake": "mistake at ", "move": "move into "}.get(f.get("kind"), "") + (f["phase"] or "-")
        if "kind" in f:                                       # the postures have this check above
            flag("floor", -f["lowest"], {"phase": where}, f"{f['lowest_part']} {-f['lowest']} cm below the floor")
            for p in f["into"]:                               # mistakes only: bars, handles, bells and plates
                sinks(p, {"phase": where})
        for what, v in f["limbs"].items():
            kind = "limb_upper" if "upper" in what else "limb_fist" if "fist" in what else "limb"
            flag("limb", v, {"phase": where}, f"middle line of {what}: {v} cm", LIMITS[kind])
        what = f["props"] if "props" in f else F[0]["props"] if e["same_props"] else []
        for part, i, v in f["pads"]:
            p = what[i]["what"] if i < len(what) else "prop"
            if p.startswith("cylinder") and p.split(":")[1] not in SOFT:
                continue                                      # bars and plates: "into_body"
            name = {"trunk": "back or chest", "hips": "hips"}.get(part, "head or neck")
            flag("pad", v, {"phase": where}, f"{name} {v} cm inside {p}#{i}", LIMITS["pad_" + part])
        for i, part, v, long, loose in f["lines"]:
            if HAND.match(part) or FOOT.match(part):          # it holds the line or stands on it
                continue
            if loose < 9 and not any(rx.match(part) for rx in PARTS.values()):
                continue                                      # tied round a limb: the end is inside
            flag("line", v, {"phase": where}, f"cable, band or strap goes through {part}: {v} cm deep, {long} cm long")
        for s in "rl":
            H = f["hands"][s]
            back, thumb = H["bend"]
            kind = hand_job(f, s, held)
            lim = LIMITS["wrist_" + kind]
            words = {"free": "free hand", "load": "hand with load", "flat": "flat hand", "rack": "front rack", "cup": "both hands round it"}[kind]
            # A hand on its way to or from its support is off it. Only a hand that stays in its place must not lift.
            two = [g["hands"][s] for g in of_move.get(id(f), ())]
            stays = not two or all(g["flat"] and g["off"] <= LIMITS["palm"][0] for g in two) and math.dist(two[0]["at"], two[1]["at"]) < 2.5
            if H["flat"] and stays:
                flag("palm", H["off"], {"phase": where}, f"{s} palm floats {H['off']} cm over the surface that it leans on")
            for v, way, l in ((back, "back", lim[0]), (-back, "to the palm", lim[1]), (thumb, "to the thumb", lim[2]), (-thumb, "to the little finger", lim[3])):
                if abs(thumb) > 60 and "thumb" not in way and "little" not in way:
                    continue                                  # the hand lies across the forearm: only the side bend has a meaning
                if "kind" in f:                               # a mistake or a move: the hand is not held up as an example
                    l = (l[1], l[1] + 20)
                flag("wrist", v, {"phase": where}, f"{s} wrist bent {v} deg {way} ({words})", l)
            back_, palm_, side_, turn_, back2, palm2, hinge = H["fingers"]
            for v, way, l in ((max(back_, back2), "bent back", "finger_back"), (max(palm_, palm2), "bent to the palm", "finger_palm"),
                              (side_, "bent to the side", "finger_side"), (turn_, "turned about its length", "finger_turn"),
                              (hinge, "bent to the side or turned at a middle or end joint", "finger_hinge")):
                flag("fingers", v, {"phase": where}, f"{s} finger {way} by {v} deg against its hand", LIMITS[l])
    # A hand that holds a handle in the posture must not leave it in the mistake or on the way.
    for m in e["more"]:
        if m["kind"] == "mistake":
            ends = [f for f in F if f["phase"] == m["phase"]]  # a phase name can come back, with the other hand
        else:
            ends = of_move.get(id(m), [])
        for s in "rl" if ends else "":
            H = m["hands"][s]
            on = set.intersection(*(set(f["hands"][s]["holds"]) for f in ends))
            if on and not H["holds"] and not H["flat"]:
                flag("let_go", H.get("gap", 0), {"phase": {"mistake": "mistake at ", "move": "move into "}[m["kind"]] + (m["phase"] or "-")},
                     f"{s} hand leaves its handle by {H.get('gap', 0)} cm")
    says = "kettlebell" in e["kinds"] or e.get("turns") or TURNS.search(e["name"]) or any(TURNS.search(f["note"]) for f in F)
    for n, f in enumerate(F if len(F) > 1 else []):
        g = F[n - 1]
        for s in "rl":
            a, b = g["hands"][s], f["hands"][s]
            if not set(a["holds"]) & set(b["holds"]) and e["same_props"] or not (a["holds"] and b["holds"]):
                continue                                      # a free hand, or another handle
            v = min(turned(a["turn"], b["turn"]), between(a["palm"], b["palm"]))
            if says and v > LIMITS["turn"][0]:
                out.append(["note", "turn", f["phase"] or "-", f"{s} hand turns {v} deg (the exercise says that it turns)", v])
            else:
                flag("turn", v, f, f"{s} hand turns {v} deg on the same handle since the posture before")
            for m in moves[per * n:per * n + per]:
                h = m["hands"][s]
                v = min(turned(a["turn"], h["turn"]) + turned(h["turn"], b["turn"]) - turned(a["turn"], b["turn"]),
                        between(a["palm"], h["palm"]) + between(h["palm"], b["palm"]) - between(a["palm"], b["palm"]))
                flag("spin", v, {"phase": "move into " + (f["phase"] or "-")}, f"{s} hand turns {v} deg more than it must, and back")
    if e["same_props"]:
        for i, p in enumerate(F[0]["props"]):
            if p["what"].split(":")[1] in STRETCHY:
                continue
            for f in F[1:]:
                d = max(abs(a - b) for a, b in zip(p["size"], f["props"][i]["size"]))
                if d > LIMITS["length"][0]:
                    text = f"{p['what']}#{i} size {p['size']} becomes {f['props'][i]['size']}"
                    if p["what"] in ("cylinder:dark", "cylinder:wood", "cylinder:rubber") and max(p["size"][:2]) <= LINE * 100 and ROPE.search(e["name"]):
                        out.append(["note", "length", f["phase"] or "-", text + " (a piece of rope between two hands?)", d])
                    else:
                        flag("length", round(d, 1), f, text)
                    break
    else:
        out.append(["note", "length", "-", "the number or kind of props changes between postures: lengths and prop-in-prop not checked", 0])
    # The same finding on both sides or in several postures is one line, with the worst value
    # Mistakes and moves have their own line, and only where the postures do not have the same finding.
    merged, order = {}, {"FAIL": 0, "WARN": 1, "note": 2, "none": 3}
    for lv, c, ph, tx, v in out:
        when = ph.split(" ")[0] if ph.startswith(("mistake at ", "move into ")) else ""
        key = (when, c, re.sub(r"-?\d[\d.]*( cm|%| deg)?|\bNone\b", "", re.sub(r"\.[rl]\b|^[rl] ", "", tx)))
        m = merged.setdefault(key, [lv, c, [], tx, v])
        if (order[lv], -v) < (order[m[0]], -m[4]):
            m[0], m[3], m[4] = lv, tx, v
        if ph not in m[2]:
            m[2].append(ph)
    merged = {k: m for k, m in merged.items() if not k[0] or order[merged.get(("", *k[1:]), ["none"])[0]] > order[m[0]]}
    e["flags"] = sorted(([m[0], m[1], ", ".join(m[2]), m[3]] for m in merged.values()), key=lambda x: order[x[0]])


def table(e, sub):
    print(f"\n{e['id']} {e['name']} <{sub}> [{', '.join(e['kinds'])}]")
    print("  posture        trunk knee    thigh   shin    elbow   toes    kneedir knee side   foot%(body/load/all) hand cm  lowest")
    two = lambda f, k: f"{'-' if f[k + '.r'] is None else f[k + '.r']}/{'-' if f[k + '.l'] is None else f[k + '.l']}"
    for f in e["frames"]:
        hd = "/".join(str(min((p["hand"][s] for p in f["props"]), default="-")) for s in "rl")
        bal = "/".join("-" if f[k] is None else str(f[k]) for k in ("body_pct", "load_pct", "balance_pct"))
        print(f"  {f['phase'][:14] or '(between)':14} {f['trunk']:4}  {two(f, 'knee'):7} {two(f, 'thigh'):7} {two(f, 'shin'):7} {two(f, 'elbow'):7} "
              f"{two(f, 'toe_out'):7} {two(f, 'knee_dir'):7} {two(f, 'knee_side'):11} {bal:20} {hd:8} {f['lowest']}")
    for lv, c, ph, tx in e["flags"]:
        print(f"    {lv:4} {c:11} {ph}: {tx}")


def main():
    t0, tmp = time.time(), tempfile.mkdtemp()
    jobs, parts = [], []
    for k in range(A.jobs):
        parts.append(f"{tmp}/{k}.json")
        cmd = [sys.executable, os.path.abspath(__file__), A.usdz, A.dump, "--json", parts[-1], "--shard", f"{k}/{A.jobs}"]
        if A.ids:
            cmd += ["--ids", A.ids]
        jobs.append(subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, env={**os.environ, "OPENBLAS_NUM_THREADS": "1"}))
    for j in jobs:
        err = j.communicate()[1].decode()
        if j.returncode:
            sys.exit("scan failed:\n" + err[-3000:])
    res = sorted((e for p in parts for e in json.load(open(p))), key=lambda e: e["id"])
    if not res:
        sys.exit("no exercises in the dump")
    maps = json.load(open(A.map)) if A.map else {}
    pend = json.load(open(A.pending)) if A.pending else {}
    n = {"FAIL": 0, "WARN": 0}
    for e in res:
        e["turns"] = bool(A.map) and says_turn(maps, os.path.dirname(A.map), e)
        judge(e)
        e["pending"] = e["id"] in pend
        lv = {x[0] for x in e["flags"]}
        if not e["pending"]:
            n["FAIL"] += "FAIL" in lv
            n["WARN"] += "WARN" in lv and "FAIL" not in lv
        if not A.quiet or lv & {"FAIL", "WARN"}:
            table(e, maps.get(e["id"], {}).get("subtype", "-") + (", pending: not shown" if e["pending"] else ""))
    if A.json:
        json.dump(res, open(A.json, "w"))
    print(f"\n{len(res)} exercises, {sum(len(e['frames']) for e in res)} postures: {n['FAIL']} with a FAIL, "
          f"{n['WARN']} with only a WARN ({time.time() - t0:.0f} s)")
    sys.exit(1 if n["FAIL"] else 0)


measure() if A.shard else main()

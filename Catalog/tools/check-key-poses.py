#!/usr/bin/env python3
"""Check the key-pose data of families (Body/anatomy/KEY-POSES.md).

    python3 Catalog/tools/check-key-poses.py push-up face-pull     # some families
    python3 Catalog/tools/check-key-poses.py --all                  # every family

It checks the format only. It cannot tell whether a posture is correct.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FAM = ROOT / "Catalog" / "families"
REFS = json.loads((FAM / "references.json").read_text())
NOT_POSE = {"t", "phase", "note", "refs"}


def pose(k):
    return {key: v for key, v in k.items() if key not in NOT_POSE}


def check_mistakes(where, keys, mistakes, problems):
    phases = {k.get("phase", "").lower() for k in keys if k.get("phase")}
    for mk in mistakes or []:
        if mk.get("phase") and mk["phase"].lower() not in phases:
            problems.append(f"{where}: mistake '{mk.get('name', '?')}' names phase "
                            f"'{mk['phase']}', which no keyframe has (give the subtype its own mistakes)")


def check_keys(where, keys, steps, problems):
    if not keys:
        problems.append(f"{where}: no keyframes")
        return
    ts = [k["t"] for k in keys]
    if ts != sorted(ts):
        problems.append(f"{where}: keyframes not in order of t")
    if len(keys) > 1:
        if keys[-1]["t"] != 1.0:
            problems.append(f"{where}: the last keyframe is not at t = 1.0")
        if pose(keys[-1]) != pose(keys[0]):
            problems.append(f"{where}: the last keyframe does not repeat the first (the loop does not close)")
    for k in keys:
        if k.get("phase") and not k.get("note"):
            problems.append(f"{where}: posture '{k['phase']}' at t={k['t']} has no note")
        if k.get("note") and len(k["note"]) > 160:
            problems.append(f"{where}: note at t={k['t']} is longer than 160 characters")
        for r in k.get("refs", []):
            if r not in REFS:
                problems.append(f"{where}: ref '{r}' is not in references.json")
    phases = {k.get("phase", "").lower() for k in keys if k.get("phase")}
    for s in steps or []:
        if s["phase"].lower() not in phases:
            problems.append(f"{where}: step '{s['phase']}' has no keyframe with that phase")


REVIEW = []


def check(fid):
    d = json.loads((FAM / f"{fid}.json").read_text())
    problems = []
    m = d["motion"]
    check_keys(fid, m["keyframes"], d.get("steps"), problems)
    check_mistakes(fid, m["keyframes"], d.get("mistakes"), problems)
    for sub in d.get("subtypes", []):
        if sub.get("keyframes"):
            keys = sorted(sub["keyframes"], key=lambda k: k["t"])
            check_keys(f"{fid}/{sub['id']}", keys, sub.get("steps") or d.get("steps"), problems)
            check_mistakes(f"{fid}/{sub['id']}", keys, sub.get("mistakes") or d.get("mistakes"), problems)
            missing = [f for f in ("setup", "cues", "mistakes") if not sub.get(f)]
            if missing:
                REVIEW.append(f"{fid}/{sub['id']}: uses the family {', '.join(missing)}; confirm the text fits")
    seen = set()
    for v in m.get("variations", []) + [v for s in d.get("subtypes", []) for v in s.get("variations", [])]:
        if v["id"] in seen:
            problems.append(f"{fid}: variation id '{v['id']}' twice")
        seen.add(v["id"])
        for f in ("name", "note"):
            if not v.get(f):
                problems.append(f"{fid}: variation '{v['id']}' has no {f}")
        for r in v.get("refs", []):
            if r not in REFS:
                problems.append(f"{fid}: variation '{v['id']}' ref '{r}' is not in references.json")
        if v.get("keyframes"):
            check_keys(f"{fid}/variation {v['id']}", v["keyframes"], None, problems)
    return problems


def missing_refs(node, where):
    """Each citation anywhere in a family file (cues, mistakes, reasons) that has no entry."""
    if isinstance(node, dict):
        for k, v in node.items():
            if k == "refs" and isinstance(v, list):
                for r in v:
                    if r not in REFS:
                        yield f"{where}: ref '{r}' is not in references.json"
            else:
                yield from missing_refs(v, f"{where}/{node.get('id') or k}")
    elif isinstance(node, list):
        for v in node:
            yield from missing_refs(v, where)


ids = [p.stem for p in FAM.glob("*.json") if "motion" in json.loads(p.read_text())] if "--all" in sys.argv else sys.argv[1:]
bad = 0
for fid in sorted(ids):
    extra = missing_refs(json.loads((FAM / f"{fid}.json").read_text()), fid)
    for p in dict.fromkeys([*check(fid), *extra]):
        print(p)
        bad += 1
for r in REVIEW:
    print("review:", r)
print("OK" if not bad else f"{bad} problems")
sys.exit(1 if bad else 0)

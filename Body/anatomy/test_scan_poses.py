"""Test the parts of scan_poses.py on saved postures.
Limbs: four postures with a forearm through the trunk (as the row family had them at 1612f30) and four correct ones.
Feet on a tilted plate of a machine: correct feet have no finding. A heel that lifts, knees that fall in and a foot
that slides on the plate are found.
Holds: each new check has a real fault that a review found, or that the scan found first (id-old: the pose before its
correction), and a correct pose that must have no finding: a head in a pad, a palm that turns on its handle, a bent
wrist, fingers that are turned against their hand, a palm that floats over its support, a foot under the floor in a move or a mistake, a hand that leaves its handle in a mistake, a band through the body, a foot off its plate,
a bar inside the chest in a mistake.

    /tmp/claude-0/body/.venv/bin/python Body/anatomy/test_scan_poses.py      (needs bpy and numpy)
"""
import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
BODY = os.path.join(HERE, "..", "..", "Accrue", "Body", "Body.usdz")


def scan(name):
    """The saved cases and what the scan finds in them."""
    cases = os.path.join(HERE, name)
    out = os.path.join(tempfile.mkdtemp(), "out.json")
    run = subprocess.run([sys.executable, os.path.join(HERE, "scan_poses.py"), BODY, cases, "--json", out, "--jobs", "1"],
                         capture_output=True, text=True)
    if not os.path.exists(out):
        sys.exit("the scan failed:\n" + run.stdout + run.stderr)
    fault = {e["id"]: e["fault"] for e in json.load(open(cases))}
    return [(e, fault[e["id"]]) for e in json.load(open(out))]


def main():
    wrong = 0
    for e, fault in scan("scan-limb-cases.json"):
        found = any(level == "FAIL" and check == "limb" for level, check, _, _ in e["flags"])
        depth = max((v for w, v in e["frames"][0]["limbs"].items() if "forearm" in w), default=None)
        ok = found == fault
        wrong += not ok
        print("ok  " if ok else "BAD ", e["id"], e["name"], "| forearm", depth, "cm | fault", fault, "| found", found)
    for e, fault in scan("scan-plate-cases.json"):
        found = {check for level, check, _, _ in e["flags"] if level != "note" and check in ("heel", "cave", "knee_out", "ankle", "slide")}
        on = all(f["on.r"] is not None or f["on.l"] is not None for f in e["frames"])
        ok = found == ({fault} if fault else set()) and on
        wrong += not ok
        print("ok  " if ok else "BAD ", e["id"], e["name"], "| on a plate", on, "| fault", fault, "| found", sorted(found))
    checks = ("floor", "pad", "turn", "spin", "wrist", "fingers", "palm", "line", "off_plate", "over_edge", "let_go", "gap", "length", "into_body")
    text = {e["id"]: e["text"] for e in json.load(open(os.path.join(HERE, "scan-hold-cases.json")))}
    for e, fault in scan("scan-hold-cases.json"):
        found = {(level, check): tx for level, check, _, tx in e["flags"] if check in checks and level != "note"}
        hit = [tx for (level, check), tx in found.items() if check == fault and (level == "FAIL" or fault == "off_plate")]
        ok = bool(hit) if fault else not found
        wrong += not ok
        print("ok  " if ok else "BAD ", e["id"], text[e["id"]], "| fault", fault, "| found", hit or found)
    sys.exit(1 if wrong else 0)


main()

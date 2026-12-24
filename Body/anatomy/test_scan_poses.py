"""Test two parts of scan_poses.py on saved postures.
Limbs: four postures with a forearm through the trunk (as the row family had them at 1612f30) and four correct ones.
Feet on a tilted plate of a machine: correct feet have no finding. A heel that lifts, knees that fall in and a foot
that slides on the plate are found.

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
    sys.exit(1 if wrong else 0)


main()

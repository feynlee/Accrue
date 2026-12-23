"""Test the limb check of scan_poses.py on saved postures: four with a forearm through the trunk
(as the row family had them at 1612f30) and four correct ones.

    /tmp/claude-0/body/.venv/bin/python Body/anatomy/test_scan_poses.py      (needs bpy and numpy)
"""
import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CASES = os.path.join(HERE, "scan-limb-cases.json")
BODY = os.path.join(HERE, "..", "..", "Accrue", "Body", "Body.usdz")


def main():
    out = os.path.join(tempfile.mkdtemp(), "out.json")
    run = subprocess.run([sys.executable, os.path.join(HERE, "scan_poses.py"), BODY, CASES, "--json", out, "--jobs", "1"],
                         capture_output=True, text=True)
    if not os.path.exists(out):
        sys.exit("the scan failed:\n" + run.stdout + run.stderr)
    fault = {e["id"]: e["fault"] for e in json.load(open(CASES))}
    wrong = 0
    for e in json.load(open(out)):
        found = any(level == "FAIL" and check == "limb" for level, check, _, _ in e["flags"])
        depth = max((v for w, v in e["frames"][0]["limbs"].items() if "forearm" in w), default=None)
        ok = found == fault[e["id"]]
        wrong += not ok
        print("ok  " if ok else "BAD ", e["id"], e["name"], "| forearm", depth, "cm | fault", fault[e["id"]], "| found", found)
    sys.exit(1 if wrong else 0)


main()

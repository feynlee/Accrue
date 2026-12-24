#!/bin/bash
# scan-poses.sh WORKTREE FAMILY|ID[,ID...] [more scan_poses.py options]
#   OUT=/dir     where dump-<name>.json, scan-<name>.json and .txt go (default: a new temp folder)
#   REUSE=1      keep an existing dump in OUT, only measure again
#   VARIATION=v  dump this variation of the exercises (as BODY_DUMP_VARIATION)
#   MOVES=9      pictures of each quick move (3 is faster, but it can miss a hand that goes through the body)
#   PY=python    a Python with bpy and numpy
set -euo pipefail
[ $# -ge 2 ] || { sed -n 2,8p "$0"; exit 2; }
wt=$(cd "$1" && pwd); what=$2; shift 2
here=$(cd "$(dirname "$0")" && pwd)
PY=${PY:-/tmp/claude-0/body/.venv/bin/python}
map=$wt/Catalog/families/exercise-map.json
ids=$(python3 - "$map" "$what" <<'P'
import json, sys
m, what = json.load(open(sys.argv[1])), sys.argv[2]
fam = [k for k, v in m.items() if isinstance(v, dict) and v.get("family") == what]
ids = fam or what.split(",")
bad = [i for i in ids if i not in m]
if bad: sys.exit("no family or exercise called " + ", ".join(bad))
print(",".join(ids))
P
)
name=$(echo "$what${VARIATION:+-$VARIATION}" | tr ',' '-' | cut -c1-40)
OUT=${OUT:-$(mktemp -d)}; mkdir -p "$OUT"
dump=$OUT/dump-$name.json
if [ -z "${REUSE:-}" ] || [ ! -s "$dump" ]; then
  in=$wt/AccrueKit/.build/scan-$$.json
  docker run --rm -e BODY_DUMP=/pkg/.build/scan-$$.json -e BODY_DUMP_IDS="$ids" -e BODY_DUMP_POSTURES=1 \
    -e BODY_DUMP_FAULTS=1 -e BODY_DUMP_MOVES="${MOVES:-9}" \
    ${VARIATION:+-e BODY_DUMP_VARIATION="$VARIATION"} -v "$wt/AccrueKit":/pkg -w /pkg swift:6.1-noble \
    swift test --filter BodyPropsTests/dumpForRenderer > "$OUT/swift-$name.log" 2>&1 || { tail -20 "$OUT/swift-$name.log"; exit 3; }
  [ -s "$in" ] || { echo "the dump is empty, see $OUT/swift-$name.log"; exit 3; }
  mv "$in" "$dump"
fi
rc=0
"$PY" "$here/scan_poses.py" "$wt/Accrue/Body/Body.usdz" "$dump" --map "$map" \
  --pending "$wt/Catalog/families/demo-pending.json" --json "$OUT/scan-$name.json" "$@" > "$OUT/scan-$name.txt" || rc=$?
cat "$OUT/scan-$name.txt"
echo "files: $OUT/scan-$name.txt  $OUT/scan-$name.json  $dump"
exit $rc

#!/bin/bash
# posture_check.sh <exercise id> <out dir> [variation id]
#
# Shows each checked posture of one exercise as the app holds it (KeyPoses), without a Mac:
#   <out>/postures.png   one row per posture (phase and note on the left), one column per view
#   <out>/measures.txt   joint angles and positions per posture, measured on the posed body
#   <out>/quick-move.mp4 the loop as the app plays it (quick move), with MOVIE=1
#
# FAULTS=1 adds a row per common mistake (each on the posture its "phase" names, else the
# middle posture). KEYS=/path/keys.json tries other keyframes without a rebuild (a JSON list, as in the
# family file). NAME="..." stages the exercise under another name. VIEWS replaces the views
# ("name:yaw:pitch[:bone:radius]"); the default is the app view, side, front, back, top and
# a close-up on the thorax. Run it from inside a checkout; it uses that checkout's AccrueKit.
set -e
id=$1; out=$2; variation=$3
root=$(git rev-parse --show-toplevel)
tools=${BODY_TOOLS:-/tmp/claude-0/body}
mkdir -p "$out"
docker info >/dev/null 2>&1 || { echo "posture_check: docker is not running (start: sudo dockerd)" >&2; exit 1; }
dump=$root/AccrueKit/.build/posture-$id.json
rm -f "$dump"
keys=""
if [ -n "$KEYS" ]; then cp "$KEYS" "$root/AccrueKit/.build/keys-$id.json"; keys="-e BODY_DUMP_KEYS=/pkg/.build/keys-$id.json"; fi
docker run --rm -e BODY_DUMP=/pkg/.build/posture-$id.json -e BODY_DUMP_IDS="$id" -e BODY_DUMP_POSTURES=1 $keys \
    ${FAULTS:+-e BODY_DUMP_FAULTS=1} \
    ${NAME:+-e "BODY_DUMP_NAME=$NAME"} ${variation:+-e BODY_DUMP_VARIATION=$variation} \
    -v "$root/AccrueKit":/pkg -w /pkg swift:6.1-noble \
    swift test --filter BodyPropsTests/dumpForRenderer 2>&1 | grep -E "error:|failed|passed after" | tail -20
[ -f "$dump" ] || { echo "posture_check: the build or the dump failed" >&2; exit 1; }
V=${VIEWS:-"app,side:-90:4,front:0:6,back:180:6,top:-90:75,close:-45:10:thorax:0.75"}
rm -rf "$out/frames"
SIZE=${SIZE:-320} VIEWS="$V" "$tools/.venv/bin/python" "$root/Body/anatomy/render_app.py" \
    "$root/Accrue/Body/Body.usdz" "$dump" "$out/frames" 2>&1 | grep -E "Error|Traceback" | tail -5 || true
python3 "$root/Body/anatomy/posture_sheet.py" "$dump" "$out/frames" "$V" "$out"
if [ -n "$MOVIE" ]; then
    mdump=$root/AccrueKit/.build/movie-$id.json
    docker run --rm -e BODY_DUMP=/pkg/.build/movie-$id.json -e BODY_DUMP_IDS="$id" -e BODY_DUMP_FRAMES=${FRAMES_N:-72} \
        -e BODY_DUMP_KEYPOSES=app $keys ${NAME:+-e "BODY_DUMP_NAME=$NAME"} ${variation:+-e BODY_DUMP_VARIATION=$variation} \
        -v "$root/AccrueKit":/pkg -w /pkg swift:6.1-noble \
        swift test --filter BodyPropsTests/dumpForRenderer 2>&1 | grep -E "error:|failed" | tail -5 || true
    rm -rf "$out/movie"
    SIZE=400 VIEWS="${MOVIE_VIEW:-app}" "$tools/.venv/bin/python" "$root/Body/anatomy/render_app.py" \
        "$root/Accrue/Body/Body.usdz" "$mdump" "$out/movie" >/dev/null 2>&1
    first=$(ls "$out/movie" | head -1); stem=${first%__*}
    ffmpeg -y -loglevel error -stream_loop 2 -framerate 24 -i "$out/movie/${stem}__%d.png" \
        -c:v libx264 -pix_fmt yuv420p -crf 20 "$out/quick-move.mp4"
fi
echo "posture_check: $out/postures.png $out/measures.txt"

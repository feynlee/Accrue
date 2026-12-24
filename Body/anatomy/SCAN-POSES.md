# Pose scan

Measures every held posture of the 3D demos before a review: the app's own skinned body and
equipment, checked against fixed limits. It reads one frame dump. The squat family (224 exercises,
916 postures) took 58 s with 3 processes on a busy 4-CPU machine, plus the dump itself.
It finds geometry faults. It does not replace looking at the renders or reading the text.

## Run

    T=/home/user/Accrue/Body/anatomy
    OUT=/tmp/scan bash $T/scan-poses.sh /home/user/wt/squat squat            # a whole family
    OUT=/tmp/scan bash $T/scan-poses.sh /home/user/wt/squat 0043,1540,7203   # some exercises
    OUT=/tmp/scan REUSE=1 bash $T/scan-poses.sh /home/user/wt/squat squat --quiet   # measure again, only flagged ones
    OUT=/tmp/scan VARIATION=parallel bash $T/scan-poses.sh /home/user/wt/squat 0043

Run `python3 Catalog/tools/build-app-catalog.py` in the worktree first if you changed a family JSON.
The script makes the dump in Docker (`swift:6.1-noble`), which builds what changed: seconds when
the worktree is built, 5 minutes or more in a new one. One Swift build at a time; never start a
second Docker daemon. It changes nothing in the repository.

`REUSE=1` keeps the old dump, so do not use it after a change to the poses.

With a dump of your own (it needs `BODY_DUMP_POSTURES=1`; `BODY_DUMP_FAULTS=1` adds the mistake
pictures and `BODY_DUMP_MOVES=1` three frames of each quick move, both for the limb check only):

    /tmp/claude-0/body/.venv/bin/python $T/scan_poses.py Accrue/Body/Body.usdz dump.json \
        --map Catalog/families/exercise-map.json --pending Catalog/families/demo-pending.json \
        --json out.json [--ids 0043,1540] [--jobs 3] [--quiet]

Inputs: the worktree path, then a family id or exercise ids with commas. `PY` names another Python;
it needs `bpy` and `numpy`.
Exit code: 0 no FAIL, 1 at least one FAIL (or a bad argument), 2 usage, 3 the dump failed.
Pending exercises are listed but not counted.

## Output

In `OUT` (default: a new temp folder; the last line prints the paths): `scan-<name>.txt` (also
printed), `scan-<name>.json`, `dump-<name>.json`, `swift-<name>.log`.

One block per exercise, one line per posture, then the findings:

    7203 resistance band squat step out <step-out> [band]
      posture   trunk knee    thigh   shin  elbow toes  kneedir knee side   foot%(body/load/all) hand cm   lowest
      Squat     22    130/130 -13/-13 52/52 22/22 10/10 25/25   -16.5/-16.5 68/-/68              42.5/42.5 -0.1
        FAIL cave  Squat: r knee 16.5 cm inside its foot (knees point 25, toes 10 deg out)

Pairs are right/left. Angles in degrees, lengths in cm.

| Column | Meaning |
|---|---|
| trunk | pelvis to neck, from vertical |
| knee, elbow | bend, 0 = straight |
| thigh | hip joint above (+) or below (-) the knee joint, 0 = level |
| shin | from vertical, in any direction |
| toes, kneedir | how far toes and thigh point outward |
| knee side | knee outside (+) or inside (-) the line of its foot |
| foot% | body, load, and both together, along the feet: 0 = heel, 50 = midfoot, 100 = toes |
| hand cm | hand to the nearest piece of equipment |
| lowest | lowest point of the body above the floor |

Finding: level, check, the postures, the worst value. The two sides are one line. `prop#n` is the
place in the dump's `props` list. JSON: a list of exercises with `flags` ([level, check, postures,
text]) and `frames`; each frame has the columns above plus `ankle`, `heel_gap`, `foot`, `props`
(`into_body`: depth per bone; `hand`; `below_floor`) and `prop_prop` ([prop, prop, depth]).

## Limits (WARN / FAIL)

They are in `LIMITS` at the top of `scan_poses.py`. They are working limits, not published ones.

| Check | WARN | FAIL |
|---|---|---|
| load_pct: barbell along the feet | outside 20-80 % | outside 0-100 % |
| balance_pct: body and load along the feet | outside 25-75 % | outside 10-90 % |
| slide: planted foot moves between postures (8 cm and more is noted as a step) | 1 cm | 2.5 cm |
| float: nothing touches floor or equipment | 1.5 | 3 |
| heel: heel up, toes down (off when a note says so, and for a kneeling foot that lies on its instep) | 1.5 | 3 |
| cave: knee inside its foot, knee bent over 40 | 4 | 8 |
| knee_out: knee outside its foot | 10 | 20 |
| ankle: shin forward over a planted sole | 45 deg | 50 deg |
| elbow: bend where the note says the arms are straight or locked | 15 deg | 25 deg |
| into_body: prop inside the body | 1.5 | 3 |
| into_foot: box, bench or plate inside a foot | 1 | 2.5 |
| into_hand: prop inside the hand | 3 | 5 |
| into_seat: pad, ball or box under trunk or thighs | 5 | 9 |
| gap: body does not reach the ball it leans on | 1.5 | 3 |
| prop_prop: a moving prop inside another one | 1 | 2.5 |
| floor: body below the floor | 1 | 3 |
| prop_floor: equipment below the floor | 0.6 | 2 |
| length: rigid part changes length (cables, straps, bands may) | 0.6 | 1.5 |
| limb: middle line of a forearm, shin or foot inside the skin of another part | 0 | 0.5 |
| limb, fist | 1 | 2.5 |
| limb, upper arm (outer two thirds) | 2 | 3.5 |
| hand: hand off a handle it holds in other postures, or nothing held at all | 2 | 5 |

## Limb in the body (`limb`)

The scan takes the middle line of each upper arm, forearm, fist, shin and foot. It measures how deep
the line is inside the posed skin of the trunk (with neck and head), of a leg, and of the other arm.
It does this in each held posture, in each mistake picture and at 30, 50 and 70 % of each quick move.
The finding names the frame: `Squeeze`, `mistake at Squeeze`, `move into Squeeze`.

- A forearm that lies on the skin has its middle line about 3 cm outside. A line at 0 is half sunk.
- The limits come from the row, deadlift, bench press, pull-up and squat families. Forearm: contact
  gives 0.4 cm or less, and each forearm that a user sees disappear has 1 cm or more.
- An upper arm at the side gives up to 2 cm (the skin of the armpit moves with the arm). A palm on
  the thigh gives a fist depth of up to 2 cm. Both are normal.
- `limbs` in the JSON holds the depth for each frame, also when it is negative (outside, up to 6 cm).
  `more` holds the mistake pictures and the moves.
- `test_scan_poses.py` runs the check on eight saved postures (four faults, four correct).

## Feet on a plate (`heel`, `cave`, `knee_out`, `ankle`, `slide`)

A foot of a machine exercise can stand on a tilted plate: a sled, a lever press, a hack squat. The scan
turns that plate level in its calculation, and then measures the foot as it measures a foot on the floor.

- It does this only for the prop kind `machine`, for a thin box that tilts 10 degrees or more, and only
  when the skin of the foot is within 1.5 cm of it. Other feet are measured against the floor.
- The slide is measured on the plate, so a sled that moves with the feet is not a slide. A foot that goes
  from one surface to another gives a note.
- The rule for a kneeling foot does not apply on a plate: there the shin is often level.
- `floor`, `prop_floor`, `into_foot` and `prop_prop` do not change.
- `on.r` and `on.l` in the JSON give the number of the plate, or null for the floor.
- `test_scan_poses.py` also runs seven saved cases: three correct ones, and heels that lift (two), knees
  that fall in and a foot that slides on the plate.

## What to check by eye

- **Load on machines, Smith, cable, band, suspension and landmine** is not judged against midfoot.
  Nor is balance when something besides the feet carries the body. The load's place for other
  exercises is estimated from the dark or plate pieces, with 60 kg for a barbell and 20 kg otherwise.
- **Props in props**: pieces that overlap by the same depth in every posture count as one assembly
  and are not flagged, so a box through a bench in all postures is missed.
- **A band that ends inside a limb** is only a note: loop bands are drawn that way.
- **Soft contact**: a bar pressed into the chest or a hip into a box shows as WARN. A dumbbell
  drawn between the thighs often does too. Look before you change a pose.
- **A step** under 8 cm looks like a slide.
- **Not covered**: depth against the text, the side the rack stands on, whether name and
  motion match. In mistake poses and in the moves between postures only the limbs are checked.

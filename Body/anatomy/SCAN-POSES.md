# Pose scan

Measures every held posture of the 3D demos before a review: the app's own skinned body and
equipment, checked against fixed limits. It reads one frame dump. With mistakes and moves in the dump and 3
processes, the pull-up family (103 exercises) took 71 s, and the squat family (233 exercises, 955 postures) took 161 s.
Other programs kept the 4 CPUs busy at that time. The dump itself is extra.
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
pictures and `BODY_DUMP_MOVES=9` nine frames of each quick move, for the checks that also run on them):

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

Finding: level, check, the postures, the worst value. A mistake picture (`mistake at Bottom`) or a quick move
(`move into Bottom`) has its own line, but only when the postures do not already have the same finding. The two sides are one line. `prop#n` is the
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
| into_seat: pad or box under the thighs, ball under trunk or thighs | 5 | 9 |
| pad: head or neck inside a pad, bench, box or wall | 1 | 2 |
| pad: back or chest | 2.2 | 3.5 |
| pad: hips | 7.2 | 9 |
| line: middle line of a cable, band or strap inside the skin | 0.5 | 1.5 |
| turn: hand turns on the same handle between two postures | 40 deg | 70 deg |
| spin: extra turn in a quick move, and back | 35 deg | 60 deg |
| wrist: see the table below | | |
| fingers: see "Fingers" below | | |
| palm: flat hand floats over the surface that it leans on | 1 | 2 |
| off_plate: foot in the air over a tilted machine plate that it stands on in other postures | 1.5 | 3 |
| over_edge: sole over the edge of a tilted machine plate | 2 | 5 |
| let_go: a hand is off the handle in a mistake or a move, but holds it in the postures | 1 | 2 |
| gap: body does not reach the ball it leans on (balls of 30 cm or more) | 1.5 | 3 |
| prop_prop: a moving prop inside another one | 1 | 2.5 |
| floor: body below the floor | 1 | 3 |
| prop_floor: equipment below the floor | 0.6 | 2 |
| length: rigid part changes length (cables, straps, bands may; a thin piece of a rope, towel or strap gives a note) | 0.6 | 1.5 |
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

## Head, back and hips in a pad (`pad`)

The depth is measured from the side of the box that the part rests on, not to the nearest face. A pad is 7 cm thick,
so the nearest face is never more than 3.5 cm away, and a head in the middle of a pad stayed under the old limit of
5 cm. Contact in the passed families: head 0-0.4 cm, back 0.5-1.9 cm, buttocks up to 7.0 cm. The limits start just above.
Balls stay in `into_seat`; bars and plates stay in `into_body`.

## Cables, bands and straps (`line`)

The scan follows the middle line of each cable, band or strap (thin cylinders with the finish `cable` or `accent`) in
steps of 1 cm and measures how deep it is inside the skin. It does not judge the hands that hold it, the feet that stand on
it, or the last 9 cm of a line that ends in an arm or a leg (tied round it). Contact on the skin gives 0.4 cm or less.

## Turn of the hand (`turn`, `spin`)

`turn` in the JSON is the rotation of the forearm: 0 palm up, 90 thumb up, 180 palm down. The finding is the smaller of
two values: the change of this rotation, and the change of the direction that the palm faces. A skullcrusher changes
only the second, a pull-up only the first, and both are correct. Ropes give up to 31 deg. The hand must hold the same
piece of equipment in both postures. The scan gives only a note when the exercise says that it turns: a word such as
Arnold, Zottman, supinating, rotating, twist or "palms turn" in the name, a note or the subtype, a `forearm` value
that changes by more than 40 in the keyframes, or a kettlebell (its press turns the palm out on the way up).

## Wrist (`wrist`)

The angle between the forearm (elbow to wrist) and the third metacarpal, as a goniometer measures it. `bend` in the JSON:
[back + or to the palm -, to the thumb + or to the little finger -].

| The hand | back | to the palm | to the thumb | to the little finger |
|---|---|---|---|---|
| free | 70 / 80 | 75 / 85 | 35 / 45 | 35 / 45 |
| holds a load | 35 / 45 | 15 / 30 | 35 / 45 | 35 / 45 |
| flat on a floor, bench or ball | 90 / 100 | 15 / 30 | 35 / 45 | 35 / 45 |
| front rack: a held weight at less than 24 cm from its shoulder joint, wrist bent back | 80 / 90 | 30 / 45 | 35 / 45 | 35 / 45 |
| both hands round one weight, palms facing, or a bag or ball in the arms | 70 / 80 | 65 / 80 | 35 / 45 | 35 / 45 |

A mistake or a move gives a WARN from the FAIL value, and a FAIL 20 deg above it.

- Normal range: AAOS reference values are flexion 60-80, extension 60-70, thumb side 20, little finger side 30
  ([Physiopedia, table 1](https://www.physio-pedia.com/Range_of_Motion_Normative_Values)). Means with a goniometer: 74, 67,
  29 (SD 11) and 39 (SD 12) ([PMC6535937, table 2](https://pmc.ncbi.nlm.nih.gov/articles/PMC6535937/table/table2-1558944717730604)); 74, 66, 19 and
  28 in 120 adults of 20-49 years ([KoreaMed 1122791](https://synapse.koreamed.org/articles/1122791)).
- The side bend has a wider limit than the table of the AAOS for one reason: the hand of the model holds each handle square to the
  palm. A handle that is square to the forearm then gives 20-25 deg to the thumb. A real hand lets a bar lie at a slant
  in the palm, and so it takes up part of a wide grip. 45 is the mean plus 1.5 SD. From 45 a viewer sees the kink.
- The limits for a loaded hand are working limits. Passed families have 15-33 deg back. The range tables do not cover a
  flat hand under load; 90 is a forearm square to the floor, as in a push-up.
- We found no source with degrees for the front rack. A coaching page says that the
  front squat needs more bend back than the back squat ([Torokhtiy](https://store.torokhtiy.com/blogs/guides/front-squat-wrist-pain)).
  So a hand that bends to the palm there is a fault.

## Fingers (`fingers`)

The turn of fingers 2 to 5 at each joint, from the open hand at rest: the first bone against the hand, and each next bone
against the one before it. The value is that of the worst finger. The thumb is not judged.

| The turn | WARN | FAIL |
|---|---|---|
| a joint bends back | 30 | 45 |
| a joint bends to the palm | 100 | 115 |
| a finger bends to the side at its knuckle | 30 | 45 |
| a finger turns about its length at its knuckle | 40 | 60 |
| a middle or end joint bends to the side or turns (it is a hinge) | 20 | 35 |

These are working limits. The 12 finished families (1467 exercises) have at most 24, 80, 27, 25 and 13 deg, with these exceptions, which
give a WARN: a crossed-arm front squat and a rope climb (38-41 to the side), a racked kettlebell (44 about the length) and a finger push-up (33
back). The donkey calf raise had 51 back and 88 about the length: a maker turned the hand and not its fingers. `into_body` and
`wrist` do not see that. The JSON has the seven values under `hands` / `fingers`.

## Hand on a support (`palm`)

A palm that faces a floor, bench or ball at 5 cm or less, and holds nothing, leans on it. It must touch it.

A dark ball or a plate is a held weight, not a support.
A move that takes the hand to its support or away from it has no finding: the hand is in the air on its way. A move has a
finding only when the hand is on the same place in the postures before and after it.
A ball with unequal sides (the dome of a balance trainer) is measured as an ellipsoid.

## Body below the floor (`floor`)

The scan measures the lowest point of the skin in each posture, in each mistake picture and in the nine pictures of each
move. The limits are the same: 1 cm WARN, 3 cm FAIL. In a move a free foot goes from one place to another in 0.25 s, and it
can go through the floor when both postures are right. The usual causes are a free foot that still counts as a support,
a foot that moves in a straight line, and a mistake `pose` that is added to a leg in the air.

## Hand off its handle (`let_go`)

A mistake can also push the body or the weight into the equipment. The scan therefore uses the limits of `into_body`,
`into_hand`, `into_foot` and `into_seat` in each mistake picture too (`mistake at Bottom`). It found the bar of nine Smith
presses 5 to 8 cm inside the chest in "Elbows flare out". The self-test holds the pose before and after the correction (0748).

A mistake picture bends the body, and the equipment can stay behind. The scan compares the mistake with the posture of
the same name, and a move with the postures before and after it. A hand that holds the same piece there must also hold it here.

## Rules that stop false findings

- `elbow`: "arms straight" means both arms. "The left arm stays long" means one arm, so the scan judges the straighter one.
- `hand`: a hand that lies on a pad or a box has not lost its handle.
- `heel`: the heel of the back foot may be up when the feet are more than 25 cm apart from front to back, and when a
  note says that the toes stay on something.
- `load_pct`: not for a bar with one end on the floor (landmine, T-bar), and not for a bar behind the head when body and
  load together are over the feet.
- `balance_pct`: a value below -50 % or above 150 % means that the hands carry the body (a plank, a strap). It is not judged.

## Feet on a plate (`heel`, `cave`, `knee_out`, `ankle`, `slide`)

A foot of a machine exercise can stand on a tilted plate: a sled, a lever press, a hack squat. The scan
turns that plate level in its calculation, and then measures the foot as it measures a foot on the floor.

- It does this only for the prop kind `machine`, for a thin box that tilts 10 degrees or more, when
  the skin of the foot is within 1.5 cm of it, or when the foot hangs over it at 12 cm or less (`off_plate`). Other
  feet are measured against the floor.
- The slide is measured on the plate, so a sled that moves with the feet is not a slide. A foot that goes
  from one surface to another gives a note.
- The rule for a kneeling foot does not apply on a plate: there the shin is often level.
- `floor`, `prop_floor`, `into_foot` and `prop_prop` do not change.
- `on.r` and `on.l` in the JSON give the number of the plate, or null for the floor.
- `test_scan_poses.py` also runs seven saved cases: three correct ones, and heels that lift (two), knees
  that fall in and a foot that slides on the plate.

`test_scan_poses.py` also runs 28 saved cases of `floor`, `pad`, `turn`, `wrist`, `fingers`, `palm`, `line`, `let_go` and `off_plate`: 12 real faults and
16 correct holds. A new limit must keep them all right.

## What to check by eye

- **Load on machines, Smith, cable, band, suspension and landmine** is not judged against midfoot.
  Nor is balance when something besides the feet carries the body. The load's place for other
  exercises is estimated from the dark or plate pieces, with 60 kg for a barbell and 20 kg otherwise.
- **Props in props**: pieces that overlap by the same depth in every posture count as one assembly
  and are not flagged, so a box through a bench in all postures is missed.
- **A band that ends inside a limb** is not judged in its last 9 cm.
- **The turn of a hand that goes round a fixed bar** and a forearm that is turned further than a joint allows (`turn` below 0 or
  above 180) are not judged.
- **Soft contact**: a bar pressed into the chest or a hip into a box shows as WARN. A dumbbell
  drawn between the thighs often does too. Look before you change a pose.
- **A step** under 8 cm looks like a slide.
- **Not covered**: depth against the text, the side the rack stands on, whether name and
  motion match. In mistake poses and in the moves between postures only these are checked: floor, limb, pad, line, wrist, fingers, palm, for mistakes also `into_body`,
  `into_hand`, `into_foot` and `into_seat`, and for moves spin.

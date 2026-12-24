# Key poses: how to check and fix one exercise family

The app plays every exercise demo as **quick move** (`KeyPoses`): it holds each checked
posture and moves to the next one in 0.25 s. It never shows the path between two postures.
So every posture must be **exactly right**. Li's standard: "each exercise flawlessly
represented. This is extremely important to the trust of our product."

The unit of work is one **family** (`Catalog/families/<family>.json`). All exercises of a
family share its motion, unless a subtype has its own keyframes.

## Rules

- Correct before complete. If you cannot back a posture with good sources, or the body
  model cannot show it correctly, do not guess. Mark the family `needs-work` in the report.
- An exercise that has no correct demo yet goes into `Catalog/families/demo-pending.json`
  (`"id": "family: reason"`). The app then shows "Demo is being checked" instead of a
  wrong demo. Take the id out when its demo passes the independent review.
- A family that has not passed the independent review shows no demo at all. When it passes,
  add it to `Catalog/families/checked-families.json` and to `onlyCheckedFamiliesShowDemos`
  in `CatalogTests.swift`. Tests that filter on `demoPending` see no member before that.
- Never use openGym or Gym images or clips, and never give them to an AI tool.
- Muscles are never transparent. Do not change the look of the body.
- Edit only your family: its JSON file, its entries in `references.json`, and the cases for
  its exercises in the staging maker files (`AccrueKit/Sources/AccrueKit/Logic/Stagings/`).
  Do not change shared code (`Body3D`, `BodyHold`, `CableKit`, `KeyPoses`, app views) without
  asking the lead first. Never edit `project.pbxproj` or `Info.plist`.
- Use technical English (short sentences, active voice) in notes and code comments.

## Data format

- `motion.keyframes`: the postures, in order, with `t` in 0...1. Each posture holds from
  its `t` until the next keyframe with a different pose. A keyframe that repeats the pose
  before it makes the hold longer. The **last keyframe repeats the first at t = 1.0**
  (without a phase), so the loop closes. If the way back passes a distinct position (a
  halfway point), list that posture again on the way back.
- Use the fewest postures that show the movement correctly: start, the key middle
  position(s), the end, and the way back where it matters. Time them to follow `tempo`.
- Each posture with a `phase` should have:
  - `note`: what to check in this position, at most about 140 characters, plain words
    ("Elbows level with the shoulders; fists beside the temples.").
  - `refs`: the ids (in `references.json`) that support it.
- `steps[].phase` must match the phases of the keyframes. Fix `steps`, `cues`, `setup`,
  and `mistakes` text when it is wrong.
- `motion.variations` (or `subtypes[].variations`): 0 to 4 recommended ways to do it
  differently, each a real option a coach would give:
  `{ "id", "name", "note", "why", "refs", "keyframes"?, "stage"?, "muscles"? }`. `keyframes` gives the
  variation its own postures. `stage` adds words to the exercise name, which the staging
  maker reads (for example "overhand" in the face pull). `muscles` (as in a subtype) replaces
  the exercise's muscles where the variation works other ones. Each variation must render
  correctly, the same as the main version.
- New sources go into `Catalog/families/references.json` as `"id": {"cite", "url"}`. Keep
  its indent of 1 space.
- Joint names and angle conventions: `Catalog/families/README.md`.
- After a JSON change, run `python3 Catalog/tools/build-app-catalog.py`, then
  `python3 Catalog/tools/check-key-poses.py <family>` (format checks; it must print OK).
- Users see the subtype `change` text, the notes, steps, cues and mistakes. Never put
  internal notes there ("reading to check", "tracking: hold"). Put doubts in the report.
- A subtype can also have its own `breathing` and `tempo` (`down`, `pause`, `up`, `hold`, `note`).
  Give them to holds, marches and pause exercises.
- A subtype without its own `setup`, `cues` or `mistakes` shows the family text, in the
  how-to and on the detail page. Give each subtype its own text when the family text does
  not fit word for word (other equipment, other body position, no bar). The check script
  lists these subtypes as `review:` lines; read each one.

Worked examples: `face-pull.json` (notes, refs, return posture, two variations with
`stage`) and `push-up.json`.

## Research

For each posture, find what correct form is: joint angles, the positions of the hands, feet
and equipment, the grip, stance, depth, and timing. Use at least three independent, good
sources per family. Prefer, in this order:

1. Peer-reviewed biomechanics or EMG studies (PubMed, journal pages).
2. NSCA, ACSM, ACE, NASM, physiotherapy or university material.
3. Well-known coaching sources, when they agree with each other.

Where good sources disagree, choose the most common teaching, and add the other way as a
variation with its reason. Write each finding with its source in the report.

## Check on the body

Use `Body/anatomy/posture_check.sh <exercise id> <out dir> [variation id]`. It renders each
posture as the app holds it, from six views (app, side, front, back, top, close-up), and
writes `measures.txt` with the measured joint angles and positions. `MOVIE=1` also writes
`quick-move.mp4`. `KEYS=/path/keys.json` tries other keyframes without a rebuild.
`NAME="..."` stages the exercise under another name.

Check at least: the most common exercise of the family, one exercise per equipment type,
each subtype that has its own keyframes, and each variation. For each posture, check:

- The measured numbers agree with the sources (write both in the report).
- Every view looks right to a coach: no limb through the body or the equipment, hands on
  the handles, feet on the floor or the platform, symmetry where it should be, a natural
  head and spine, equipment in the right place and at the right height.
- The working muscles are lit (green) and match the family's `muscles`.
- Each mistake pose (step "Common mistakes") still shows the mistake clearly. A mistake can
  name the posture it shows on with `"phase"` (for example a rounded back on the floor,
  not at lockout). Check them with `FAULTS=1 posture_check.sh ...`.

Measure as well as look. Look at every picture yourself.

## Wrists and handles

A hand that holds a load keeps its wrist near straight. Aim for a side bend of 20 degrees or less to the thumb and 30
or less to the little finger. A bend back of 20 to 30 degrees is normal for a grip. Do these steps in this order:

1. Find in the sources how the hand holds the handle: thumbs up, palms down, or palms up.
2. Correct the elbow path or the hand target. Example: at the top of a dumbbell row the forearm hangs straight down, so the
   dumbbell ends beside the lower ribs, under the elbow.
3. Correct the width of the grip on a bar.
4. Then use one of these tools (`BodyHold.swift`). `hold` itself did not change.

| Handle | Tool |
| --- | --- |
| A fixed bar or machine handle | `grip(..., square:)`. 0: the bar lies along the knuckles. 1: it lies straight across the hand. Each 0.5 takes about 10 degrees off the thumb side. `slant(degrees, from: square)` gives the value for a given side bend. Use one value for the whole exercise: a hand does not turn on a bar. Do not turn a fixed handle to please the scan. |
| A free handle (dumbbell, ring, stirrup, strap, end of a rope) | `holdFree(..., most:, side:)`. The handle turns with the hand, up to `most` degrees from `across`. It returns the line of the handle: draw the handle on that line. Under a hard pull a stirrup stays near square to its cable: `most` 20 or less. |
| A stirrup or a ring on a cable | `CableKit.ring` draws the ring square to the grip. |
| A plate held by its rim | `LegLoad.holdPlate`. The hands stay at the left and the right of the rim, thumbs on top. The plate turns with the forearms. |
| Bar on the front of the shoulders | `clasp`: the wrist bends back, never to the palm. The elbows are in front, as high as the shoulders when the lifter stands. |

`sideBend` measures the bend of a hand that is on its handle (more than 0: to the thumb).

A handle that the body holds in several postures keeps one palm direction. Give `across` the same rule in all postures.
A blend from the arm's own keyframes to a fixed line can turn the hand by more than 90 degrees.

Look at the quick moves too: a straight blend between two correct postures can still be wrong. A hand that goes in a straight
line past the shoulder bends a straight arm (a swing): move it on an arc about the shoulders. A hand that turns early on a
long arm kinks its wrist: turn it when the elbow bends. Empty forearms that rise in front can cross: take the elbows out.

## Bands round the legs

`roundLeg` (`LimbSkin.swift`) leads a tight band from the foot to the hand round the outside of a knee or a shin that is in
its way. `thighLoop` draws a loop band round both thighs. Both always return the same number of points.

## Mistakes on a bench or a machine

A mistake pose adds its angles to the correct posture, so the body can go into its support. Solve the contact again:

- Lying on a pad: `Recline.settleOnSkin` lifts the body until no skin of the back, the neck and the head is deeper in the pad
  than at rest. The head stays on the pad.
- Boards or bands that lie on the chest move with the chest.
- A machine bar stays on its way round the axle. When the trunk leans, the arms bend (`TricepsStaging.leanOver`).
- A weight between two hands stays between them: solve the palms, not the wrists (`placeClasp`).
- A wrist that is bent too far back stays below 65 degrees.
- A bar on rails stops on the chest, also when the free bar would go to the neck. The elbows alone show the mistake then.
- Shoulders that shrug do not bend the elbows: move the handles as far as the shoulders go.
- Legs that are hooked over a roller hold the body in place when the hips lift.
- A pad or a plate that the arms leave stays where it was on the trunk.
- Look at each mistake picture next to its correct posture, and read its text. A lean of 6 degrees or an elbow of 30 degrees is hard to
  see. An arch on a seat needs about 34 degrees in `lumbar` and the chest off the pad, a bent arm about 50 degrees.

## Tests of the wrists

`WristTests.swift` checks the wrists of the rows, squats, deadlifts, presses, dips, pull-ups and triceps extensions, and these tools. When you correct another family,
add the family to `noWristBendsFarToASide` and its kinds to `correctedKindsStayNearStraight`.

## Build and test

Work in your own git worktree. The machine has 4 CPUs, shared by all agents: run one Swift
build at a time. The Swift package builds in Docker; the daemon is shared,
so never start a second one:

```
git -C /home/user/Accrue worktree add /home/user/wt/<family> -b keypose-<family> claude/project-thread-8cslxj
cp -r /home/user/Accrue/AccrueKit/.build /home/user/wt/<family>/AccrueKit/
cd /home/user/wt/<family>
docker run --rm -v "$PWD/AccrueKit":/pkg -w /pkg swift:6.1-noble swift build --build-tests
```

`posture_check.sh` runs the dump with `--filter`, which rebuilds as needed. Before you
finish, run the tests of your staging group and `KeyPosesTests`, `CatalogTests`,
`FigureTests`, then the full suite (`swift test`, about 4 minutes). All must pass. Commit on
your branch. Do not push.

## Report

Write `/mnt/project-files/accrue-key-poses/<family>/REPORT.md` with Bash
(`cat > ... <<'EOF'`), because the Write tool can be refused there. Also return the full
report text in your final reply. Copy `postures.png` and
`quick-move.mp4` of the main exercise (and one sheet per variation) next to it. The folder is
a network mount: give paths a trailing slash, and do not search the whole folder.

Report content:

1. Status: `ready` or `needs-work` (with what is missing).
2. Sources (id, one line each).
3. Per posture: the note, the source values, and the measured values.
4. Variations: what, why, sources.
5. What you changed (keyframes, staging code, text) and why.
6. Exercises you checked, and any doubts left.

## Before a hand-back

1. Run `Body/anatomy/scan-poses.sh <worktree> <family>` (see SCAN-POSES.md). It checks each
   held posture: load over the midfoot, knee line, shin angle, planted feet, props through the
   body, rigid lengths. Fix each FAIL, or give the reason in the report. Look at each WARN.
2. Give each held posture a source that you opened and that supports the angle or the cue.
   Order of weight: peer-reviewed biomechanics; NSCA, ACSM, ACE, NASM; coaching sources that
   agree. If you find no good source, put the exercise in `demo-pending.json`.

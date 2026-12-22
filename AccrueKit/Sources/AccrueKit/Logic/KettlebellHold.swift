import Foundation

/// How one hand holds a kettlebell once the fist is up: racked at the shoulder, pressed, locked
/// out overhead, or bottoms up.
///
/// The handle lies deep in the palm, on a slant from the web of the thumb to the heel of the
/// hand. The wrist is straight. The ball rests on the back of the forearm just below the wrist:
/// on the outside of the arm in the rack, behind the arm at lockout (StrongFirst, "3 Key
/// Distinctions of the Kettlebell Press"; Dicus et al. 2018, Int J Exerc Sci 11(1):708). Bottoms
/// up, the handle lies square across the palm and the ball stands straight above the fist.
///
/// The elbow stays where the keyframes put it. Only the forearm's turn and the wrist change.
struct KettlebellHold: Sendable {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// The bell this hold draws: the ball's radius, and from the handle to the ball's middle.
    /// A 16 kg bell is about 28 cm tall with a ball about 19 cm across, so a closed fist fits in
    /// its window and the ball reaches past the wrist.
    static let ball = 0.09, drop = 0.18
    /// Half of the handle's length, and the handle's radius.
    static let half = 0.06, radius = 0.0165
    /// The forearm's half thickness from its middle line to the skin at the back, near the wrist.
    static let forearm = 0.027
    /// The forearm's own rise (the z of its direction) at which the bell starts to lie on it, and
    /// at which it lies on it fully. Below that it hangs from the hand.
    static let rise = (from: 0.25, to: 0.65)

    let bottomsUp: Bool
    /// The forearm turns so its back faces outward (rack) or backward (lockout). Without this it
    /// keeps the turn the keyframes give it, as in a curl.
    let turns: Bool
    /// The hand closed on a bell that lies on the arm.
    let grips: [String: HandGrip]

    /// The families that rack or press a bell from the shoulder.
    static let presses: Set<String> = ["overhead-press", "jerk-push-press", "clean", "snatch", "squat", "single-leg-squat",
                                       "lunge-split-squat", "turkish-get-up", "side-bend", "bench-press", "loaded-carry"]
    /// Families that bring the fist up with another turn of the forearm: the bell still lies on it.
    static let rests: Set<String> = ["biceps-curl", "chest-fly", "crunch-sit-up", "side-plank"]

    init?(_ body: Body3D, bottomsUp: Bool, turns: Bool = true) {
        self.bottomsUp = bottomsUp
        self.turns = turns
        var grips: [String: HandGrip] = [:]
        for s in ["r", "l"] {
            guard let grip = Self.grip(body, s, bottomsUp: bottomsUp, share: 1) else { return nil }
            grips[s] = grip
        }
        self.grips = grips
    }

    /// The closed hand: along the knuckles while the bell hangs, deep and slanted across the palm
    /// once it lies on the arm, square across the hand bottoms up.
    static func grip(_ body: Body3D, _ s: String, bottomsUp: Bool, share: Double) -> HandGrip? {
        bottomsUp ? body.grip(s, radius: radius, square: share)
            : body.grip(s, radius: radius, square: -share, setBack: 0.018 + 0.017 * share)
    }

    /// The hold for an exercise with a kettlebell in each hand, or nil where the fist never comes
    /// up or the bell hangs from the hand all the time.
    init?(_ guide: HowToGuide, _ body: Body3D, fists: Bool) {
        guard fists, Self.presses.contains(guide.familyID) || Self.rests.contains(guide.familyID),
              guide.subtypeID != "landmine" else { return nil }
        self.init(body, bottomsUp: Self.bottomsUp(guide.exerciseName), turns: Self.presses.contains(guide.familyID))
    }

    static func bottomsUp(_ name: String) -> Bool { ["bottoms up", "bottom up", "bottoms-up"].contains(where: name.contains) }

    /// How far the bell lies on the forearm (0 hangs from the hand, 1 rests on it).
    static func share(_ forearm: V) -> Double {
        let x = min(1, max(0, (forearm.unit.z - rise.from) / (rise.to - rise.from)))
        return x * x * (3 - 2 * x)
    }

    /// Which way the back of the forearm faces: outward with the elbow folded, and straight back
    /// over the shoulder with the arm long. `left` is the body's left across the rib cage.
    static func back(_ m: Double, forearm f: V, left: V, bend: Double) -> V {
        func square(_ v: V) -> V { v - f * v.dot(f) }
        let out = square(left * -m), behind = f.cross(left)
        let x = min(1, max(0, (bend - 30) / 80)), fold = x * x * (3 - 2 * x)
        let a = out.length > 0.2 ? out.unit : V(0, 0, 0), b = behind.length > 0.2 ? behind.unit : V(0, 0, 0)
        return a * fold + b * (1 - fold)
    }

    /// How far a long arm may turn at the shoulder, and the elbow bend at which it no longer does.
    static let swivel = (most: 80.0, bend: 40.0)

    /// Closes the hand of side `s` on the bell and turns the forearm under it. Returns the
    /// grip and the way from the handle to the ball.
    func take(_ s: String, _ body: Body3D, _ g: inout [String: M], _ h: [String: V]) -> (grip: PropPlan.Grip, toward: V)? {
        let m = s == "r" ? 1.0 : -1.0
        guard var elbow = h["ulna.\(s)"], let shoulder = h["humerus.\(s)"], var ulna = g["ulna.\(s)"], let upper = g["humerus.\(s)"],
              let radius = g["radius.\(s)"], let hand = g["hand.\(s)"], let rElbow = body.head["ulna.\(s)"],
              let rRadius = body.head["radius.\(s)"], let rWrist = body.head["hand.\(s)"],
              let rKnuckle = body.head["f3a.\(s)"] else { return nil }
        let axis = body.pronationAxis(s), toRadius = rRadius - rElbow, toWrist = rWrist - rRadius
        func turned(_ p: Double) -> M { ulna * M.axis(axis, -m * p) }
        func wrist(_ p: Double) -> V { elbow + ulna * (toRadius + M.axis(axis, -m * p) * toWrist) }

        // The turn the keyframes give the forearm.
        let q = (ulna.t * radius).quat
        var now = -m * 2 * atan2(q.x * axis.x + q.y * axis.y + q.z * axis.z, q.w) * 180 / .pi
        if now < -90 { now += 360 }
        now = min(175, max(0, now))
        let f = (wrist(now) - elbow).unit, share = Self.share(f)
        let bend = acos(min(1, max(-1, (elbow - shoulder).unit.dot(f)))) * 180 / .pi
        guard let grip = Self.grip(body, s, bottomsUp: bottomsUp, share: share) else { return nil }

        // With a straight wrist the hand goes on in line with the forearm.
        let reach = (rKnuckle - rWrist).unit, rest = (rWrist - rElbow).unit
        let straight = M.between(reach, rest)
        let palm = straight * grip.palm, across = straight * grip.across
        /// The bell on the back of the forearm turned by `p`: the handle, and the way to the ball.
        var lie = 0.0
        func lying(_ p: Double) -> (handle: V, toward: V, wrist: V) {
            let w = wrist(p), f = (w - elbow).unit
            let turn = turned(p)
            let a = (turn * across).unit
            let handle = w + turn * (straight * grip.centre)
            var on = f - a * f.dot(a)
            on = on.unit
            var back = turn * palm * -1
            back = (back - a * back.dot(a) - on * back.dot(on)).unit
            if bottomsUp {
                var up = V(0, 0, 1) - a * a.z
                up = up.length > 0.3 ? up.unit : on
                return (handle, up, w)
            }
            return (handle, back * cos(lie) - on * sin(lie), w)
        }

        if !bottomsUp {
            // The ball swings round the handle from over the back of the hand down onto the arm.
            // How far does not depend on the forearm's turn.
            let l = lying(now)
            func off(_ angle: Double) -> Double {
                lie = angle
                let c = l.handle + lying(now).toward * Self.drop - l.wrist, f = (l.wrist - elbow).unit
                return (c - f * c.dot(f)).length
            }
            var high = 0.0, low = Double.pi / 2
            if off(high) > Self.ball + Self.forearm {
                for _ in 0..<20 {
                    let mid = (high + low) / 2
                    if off(mid) > Self.ball + Self.forearm { high = mid } else { low = mid }
                }
            }
            lie = high
        }

        var goal = now
        if turns, !bottomsUp, share > 0 {
            let left = (g["thorax"] ?? .identity) * V(1, 0, 0)
            let want = Self.back(m, forearm: f, left: left, bend: bend)
            // Clear of the trunk, the head, the legs and the upper arm.
            let rods = body.bulk(g, h, walls: false) + [BulkRod(a: shoulder, b: elbow, ra: 0.06, rb: 0.045)]
            var best = Double.infinity
            let x = min(1, max(0, 1 - bend / Self.swivel.bend)), over = (Self.swivel.most * x * x * (3 - 2 * x)).rounded()
            func cost(_ p: Double) -> Double {
                let l = lying(p)
                let centre = l.handle + l.toward * Self.drop, out = centre - l.wrist
                // Where the arm leaves no way to face (it lies along the shoulders), it stays.
                let side = (out - f * out.dot(f)).unit
                let aim = want.length > 0.2 ? acos(min(1, max(-1, side.dot(want.unit)))) * 180 / .pi : abs(p - now)
                var cost = (aim / 40) * (aim / 40)
                for rod in rods {
                    let at = Body3D.nearest(centre, centre, rod.a, rod.b).1
                    let deep = rod.ra + (rod.rb - rod.ra) * at + Self.ball - (centre - mix(rod.a, rod.b, at)).length
                    if deep > 0 { cost += (deep / 0.012) * (deep / 0.012) }
                }
                return cost
            }
            for (step, reach) in [(6.0, 200.0), (1.0, 6.0), (0.1, 1.0)] {
                let centre = step == 6 ? 87.0 : goal
                for p in stride(from: max(-over, centre - reach), through: min(175 + over, centre + reach), by: step) {
                    let c = cost(p)
                    if c < best {
                        best = c
                        goal = p
                    }
                }
            }
        }
        var p = now + (goal - now) * share
        // What the forearm cannot turn, a long arm turns at the shoulder: the wrist stays.
        let most = min(175, max(0, p))
        if abs(p - most) > 1e-9 {
            let turn = M.axis(wrist(now) - shoulder, -m * (p - most))
            elbow = shoulder + turn * (elbow - shoulder)
            ulna = turn * ulna
            g["humerus.\(s)"] = turn * upper
            g["ulna.\(s)"] = ulna
            p = most
        }
        let lies = lying(p)
        // The hand as the keyframes bend it on the wrist, straightened as the bell comes to lie.
        let bent = radius.t * hand
        let to = (bent.t * straight).quat
        let angle = 2 * acos(min(1, max(-1, to.w))) * 180 / .pi, about = V(to.x, to.y, to.z)
        let set = about.length > 1e-9 ? bent * M.axis(about, angle * share) : straight
        let made = body.turnForearm(s, ulna: ulna, pronation: p, into: &g) * set
        g["hand.\(s)"] = made
        for (bone, turn) in grip.turns { g[bone] = made * turn }
        let held = PropPlan.Grip(point: wrist(p) + made * grip.centre, across: made * grip.across, palm: made * grip.palm,
                                 fingers: made * grip.along)
        guard share < 1 else { return (held, lies.toward) }

        // On the way up the bell swings round its handle, over the back of the hand.
        func swing(_ v: V) -> Double { atan2(-v.dot(held.palm), v.dot(held.fingers)) }
        let hang = swing(PropPlan.hanging(held, clear: body.bulk(g, h, walls: false), ball: Self.ball, drop: Self.drop))
        var way = swing(lies.toward) - hang
        while way > .pi { way -= 2 * .pi }
        while way < -.pi { way += 2 * .pi }
        let at = hang + way * share
        return (held, (held.fingers * cos(at) - held.palm * sin(at)).unit)
    }

    /// For a staging that knows where the wrist goes: fits the whole arm, elbow toward `pole`, and
    /// takes the bell. Returns what `take` returns.
    func hold(_ s: String, _ body: Body3D, wrist: V, pole: V, _ g: inout [String: M],
              _ h: [String: V]) -> (grip: PropPlan.Grip, toward: V)? {
        guard let shoulder = h["humerus.\(s)"], let rShoulder = body.head["humerus.\(s)"], let rElbow = body.head["ulna.\(s)"],
              let rRadius = body.head["radius.\(s)"], let rWrist = body.head["hand.\(s)"] else { return nil }
        let upper = rElbow - rShoulder, hinge = body.hingeAxis(s)
        var lower = rWrist - rElbow
        var made: (grip: PropPlan.Grip, toward: V)?
        // The forearm turns about a line beside its own, so its length changes a little with it.
        for _ in 0..<4 {
            let solved = Body3D.bend(root: shoulder, target: wrist, upper: upper.length, lower: lower.length, pole: pole)
            let n = pole.cross(solved.end - shoulder)
            let k = n.length > 1e-9 ? n.unit : hinge
            g["humerus.\(s)"] = Body3D.frameMap(upper, hinge, to: solved.joint - shoulder, k)
            let ulna = Body3D.frameMap(lower, hinge, to: solved.end - solved.joint, k)
            g["ulna.\(s)"] = ulna
            let radius = body.turnForearm(s, ulna: ulna, pronation: 90, into: &g)
            g["hand.\(s)"] = radius
            var at = h
            at["ulna.\(s)"] = solved.joint
            made = take(s, body, &g, at)
            guard let ulna = g["ulna.\(s)"], let turned = g["radius.\(s)"], made != nil else { return nil }
            lower = rRadius - rElbow + ulna.t * turned * (rWrist - rRadius)
        }
        return made
    }

    /// The same for a staging that knows where the middle of the handle goes.
    func hold(_ s: String, _ body: Body3D, at point: V, pole: V, _ g: inout [String: M],
              _ h: [String: V]) -> (grip: PropPlan.Grip, toward: V)? {
        guard let shoulder = h["humerus.\(s)"] else { return nil }
        var wrist = point - (point - shoulder).unit * 0.045
        var made: (grip: PropPlan.Grip, toward: V)?
        for _ in 0..<6 {
            made = hold(s, body, wrist: wrist, pole: pole, &g, h)
            guard let got = made else { return nil }
            let miss = point - got.grip.point
            if miss.length < 0.001 || miss.length > 0.15 { break }
            wrist = wrist + miss
        }
        return made
    }

    /// How far the wrist is from the shoulder of a long arm.
    static func long(_ body: Body3D, _ s: String) -> Double {
        guard let a = body.head["humerus.\(s)"], let b = body.head["ulna.\(s)"], let c = body.head["hand.\(s)"] else { return 0.55 }
        return Body3D.span((b - a).length, (c - b).length, bend: 4)
    }

    /// The bell in one hand.
    static func bell(_ grip: PropPlan.Grip, toward: V) -> [PropPiece] {
        PropPlan.kettlebell(handle: grip.point, across: grip.across, half: half, toward: toward, ball: ball, drop: drop)
    }
}

import Foundation

/// Triceps extensions that move the body: the hands stay on the floor, a bench edge or a bar, or
/// hold two straps, and the body is one straight line that turns about the toes or the knees.
///
/// The keyframes give the elbow bend. The first posture has straight arms and the body's lean
/// (`trunk`): this places the hands. In each other posture the lean and the upper arm follow
/// from the elbow bend, because the hands cannot move. On straps the keyframes also give the
/// upper arm, and the lean follows from the length of the straps.
struct TricepsBodyweightStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Hands: Sendable, Equatable {
        case floor
        /// The hands round the near edge of a bench of this height, the fingers over its top.
        case bench(Double)
        case bar(height: Double)
        /// Straps from an anchor behind and above.
        case straps
    }

    struct Setup: Sendable, Equatable {
        var hands: Hands
        var knees = false
        var half = 0.17
        /// The keyframes give the lean and the elbow bend follows from it. The hands are then above the
        /// shoulders in the low position, so one elbow bend can belong to two leans.
        var leans = false
    }

    static let setups: [String: Setup] = [
        "plank-floor": Setup(hands: .floor, half: 0.18),
        "plank-knees": Setup(hands: .floor, knees: true, half: 0.18),
        "press-knees": Setup(hands: .floor, knees: true, half: 0.18),
        "press-bench": Setup(hands: .bench(0.5), half: 0.15, leans: true),
        "press-bar": Setup(hands: .bar(height: 0.98), half: 0.15),
        "press-bar-high": Setup(hands: .bar(height: 1.3), half: 0.12),
        "press-bar-low": Setup(hands: .bar(height: 0.72), half: 0.15),
        "suspension": Setup(hands: .straps, half: 0.17),
    ]

    /// The round near edge of the bench's pad.
    static let edge = 0.035
    static let barRadius = 0.015, anchor = V(0, 0.75, 2.5)

    let body: Body3D
    let setup: Setup
    let grips: [String: HandGrip]
    let presses: [String: HandPress]
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []
    /// Midway between the closed hands, between the wrists of open ones, or on the middle line of a bench's round edge.
    private(set) var hold = V(0, 0, 0)
    private(set) var strap = 0.0
    private let firstAbd: Double, firstLean: Double

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.familyID == "triceps-extension", let id = guide.subtypeID, let setup = Self.setups[id],
              let first = guide.keyframes.first?.pose,
              let r = body.grip("r", radius: 0.016, square: 0.4), let l = body.grip("l", radius: 0.016, square: 0.4) else { return nil }
        let curl: [Double] = [0, 0, 0]
        guard let pr = body.flatHand("r", curl: curl), let pl = body.flatHand("l", curl: curl) else { return nil }
        self.body = body
        self.setup = setup
        grips = ["r": r, "l": l]
        presses = ["r": pr, "l": pl]
        firstAbd = first.angles["shoulderAbd"] ?? 0
        firstLean = first.angles["trunk"] ?? 40
        switch setup.hands {
        case .floor: kinds = []
        case .bench: kinds = [.bench]
        case .bar: kinds = [.pullUpBar]
        case .straps: kinds = [.suspension]
        }
        // The first posture has straight arms and gives the lean: the hands are where they reach.
        let made = turned(first, lean: firstLean)
        let shoulder = middle(made.h)
        let far = reach(first.angles["elbowFlex"] ?? 4)
        switch setup.hands {
        case .straps:
            let fist = shoulder + chord(first, lean: firstLean) * far
            hold = fist
            strap = (fist - Self.anchor).length
        case .bench(let top):
            // The wrists are where the straight arms reach, and the edge is under the palms.
            var roll = 0.0, wrist = shoulder
            for _ in 0..<6 {
                let off = edgeWrist("r", roll)
                let z = top - Self.edge + off.z
                wrist = V(0, shoulder.y - max(0.01, far * far - (shoulder.z - z) * (shoulder.z - z)).squareRoot(), z)
                roll = Self.roll(forearm: wrist - shoulder)
                hold = V(0, wrist.y - off.y, top - Self.edge)
            }
        case .floor, .bar:
            let z = height
            hold = V(0, shoulder.y - max(0.01, far * far - (shoulder.z - z) * (shoulder.z - z)).squareRoot(), z)
        }
        fixed = equipment()
    }

    /// How high the held line is: the bar, or the wrists over the surface that the hands lie on.
    private var height: Double {
        switch setup.hands {
        case .floor: return 0.027
        case .bench(let top): return top - Self.edge
        case .bar(let z): return z
        case .straps: return 0
        }
    }

    private var flat: Bool {
        switch setup.hands {
        case .floor, .bench: return true
        case .bar, .straps: return false
        }
    }

    /// From the shoulder to the held line with the elbow bent.
    private func reach(_ bend: Double) -> Double {
        guard !flat, let grip = grips["r"] else { return body.armSpan("r", bend: bend) }
        let upper = body.benchUpperArm("r") ?? 0.27
        return Body3D.span(upper, body.reach("r", grip, bend: 0) - upper, bend: bend)
    }

    // MARK: Hands round the edge of a bench

    /// How far (degrees) the palms are turned round the edge: 0 on its top, 90 on its front. The wrist is
    /// bent back a little less than 30 degrees until the palm is flat on the top.
    private static func roll(forearm: V) -> Double {
        let up = atan2(forearm.z, -forearm.y) * 180 / .pi
        return min(100, max(0, up + 25))
    }

    private static func edgeWay(_ roll: Double) -> (normal: V, fingers: V) {
        let a = roll * .pi / 180
        return (V(0, sin(a), cos(a)), V(0, -cos(a), sin(a)))
    }

    /// From the middle line of the round edge to the wrist.
    private func edgeWrist(_ s: String, _ roll: Double) -> V {
        guard let press = presses[s] else { return V(0, 0, 0) }
        let way = Self.edgeWay(roll), ahead = 0.022 * cos(roll * .pi / 180)
        return body.pressWrist(press, at: way.normal * Self.edge + way.fingers * ahead, fingers: way.fingers, normal: way.normal)
    }

    /// The bend of the three finger bones that lays them round the edge and on the top of the bench.
    private func edgeCurl(_ s: String, _ roll: Double) -> [Double] {
        guard let press = presses[s], let a = body.head["f3a.\(s)"], let b = body.head["f3b.\(s)"], let c = body.head["f3c.\(s)"],
              let d = body.tail["f3c.\(s)"] else { return [0, 0, 0] }
        let way = Self.edgeWay(roll), ahead = 0.022 * cos(roll * .pi / 180)
        var at = way.normal * (Self.edge + press.knuckleLift) + way.fingers * ahead
        /// How far a point is outside the pad.
        func out(_ p: V) -> Double { p.y > 0 ? (p.y * p.y + p.z * p.z).squareRoot() - Self.edge : p.z - Self.edge }
        var bent = 0.0, bends: [Double] = []
        for (long, pad) in [((b - a).length, 0.011), ((c - b).length, 0.010), ((d - c).length, 0.008)] {
            func end(_ turn: Double) -> V {
                let t = turn * .pi / 180
                return at + (way.fingers * cos(t) - way.normal * sin(t)) * long
            }
            var turn = bent
            while turn < bent + 85, turn < 130, out(end(turn + 1)) > pad, out((at + end(turn + 1)) * 0.5) > pad - 0.002 { turn += 1 }
            bends.append(turn - bent)
            at = end(turn)
            bent = turn
        }
        return bends
    }

    /// The angle between the upper arm and the line from the shoulder to the hand.
    private func inner(_ bend: Double) -> Double {
        let upper = body.benchUpperArm("r") ?? 0.27, lower = reach(0) - upper, e = bend * .pi / 180
        return atan2(lower * sin(e), upper + lower * cos(e)) * 180 / .pi
    }

    /// The way from the shoulder to the hand for the keyframe's own upper arm.
    private func chord(_ pose: JointPose, lean: Double) -> V {
        M.x(lean - (pose.angles["shoulderFlex"] ?? 90) - inner(pose.angles["elbowFlex"] ?? 0)) * Body3D.down
    }

    private func middle(_ h: [String: V]) -> V {
        let both = ((h["humerus.r"] ?? V(0, 0, 0)) + (h["humerus.l"] ?? V(0, 0, 0))) * 0.5
        return V(0, both.y, both.z)
    }

    static let kneePad = 0.088, shinUp = 62.0
    /// How far the ankles bend up before the heels rise.
    static let dorsi = 14.0

    /// The body as one line that leans forward by `lean`, on its toes or its knees at y = 0.
    private func turned(_ pose: JointPose, lean: Double) -> (g: [String: M], h: [String: V]) {
        var pose = pose
        pose.angles["trunk"] = lean
        if setup.knees { pose.angles["kneeFlex"] = lean - 90 + Self.shinUp + 90 }
        var g = body.rotations(pose)
        guard let print = body.footprint("r", x: 0, y: 0, turnout: 5) else { return (g, body.place(g, root: V(0, 0, 0.9))) }
        var h = body.place(g, root: V(0, 0, 0))
        let lift = setup.knees ? 0 : max(0, lean - (pose.angles["hipFlex"] ?? 0) - Self.dorsi)
        let foot = body.lifted(print, heel: lift)
        let at = setup.knees ? "shin.r" : "foot.r"
        guard let own = h[at] else { return (g, h) }
        let to = setup.knees ? V(own.x, 0, Self.kneePad) : V(own.x, foot.ankle.y - print.ball.y, foot.ankle.z)
        h = h.mapValues { $0 + to - own }
        if !setup.knees {
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                g["foot.\(s)"] = M.x(lift) * M.z(-m * 5)
                g["toes.\(s)"] = M.z(-m * 5)
            }
            h = body.place(g, root: h["pelvis"] ?? V(0, 0, 0))
        }
        return (g, h)
    }

    /// The lean that leaves the hands where they are.
    private func lean(_ pose: JointPose) -> Double {
        let bend = pose.angles["elbowFlex"] ?? 0
        func miss(_ lean: Double) -> Double {
            let shoulder = middle(turned(pose, lean: lean).h)
            if setup.hands == .straps {
                return (shoulder + chord(pose, lean: lean) * reach(bend) - Self.anchor).length - strap
            }
            return reach(bend) - (hold - shoulder).length
        }
        // The first lean from the start at which the hands meet their place.
        var low = max(0, firstLean - 25), step = low
        let sign = miss(low) > 0
        while step < 100, (miss(step) > 0) == sign { low = step; step += 1 }
        var high = min(step, 100)
        for _ in 0..<24 {
            let mid = (low + high) / 2
            if (miss(mid) > 0) == sign { low = mid } else { high = mid }
        }
        return (low + high) / 2
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let lean = setup.leans ? min(88, pose.angles["trunk"] ?? firstLean) : self.lean(pose)
        var bend = pose.angles["elbowFlex"] ?? 0
        if setup.leans {
            let far = (hold - middle(turned(pose, lean: lean).h)).length
            var low = 0.0, high = 150.0
            for _ in 0..<30 {
                let mid = (low + high) / 2
                if reach(mid) > far { low = mid } else { high = mid }
            }
            bend = (low + high) / 2
        }
        var (g, h) = turned(pose, lean: lean)
        let shoulder = middle(h)
        let to = setup.hands == .straps ? shoulder + chord(pose, lean: lean) * reach(bend) : hold
        let upper = M.x(inner(bend)) * (to - shoulder).unit
        let flare = (pose.angles["shoulderAbd"] ?? 0) - firstAbd
        var props: [PropPiece] = []
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            let pole = (upper - (to - shoulder).unit * upper.dot((to - shoulder).unit) + V(-m * sin(flare * .pi / 180), 0, 0)).unit
            let at = V(-m * setup.half, to.y, to.z)
            if case .bench = setup.hands, let press = presses[s] {
                // The hand rolls round the edge as the forearm turns, and the fingers stay over the top.
                var roll = Self.roll(forearm: to - shoulder)
                for _ in 0..<12 {
                    let wrist = hold + edgeWrist(s, roll) + V(-m * setup.half - edgeWrist(s, roll).x, 0, 0)
                    let way = Self.edgeWay(roll)
                    body.arm(s, wrist: wrist, hand: body.pressTurn(press, fingers: way.fingers, normal: way.normal), pole: pole, &g, h)
                    let placed = body.place(g, root: h["pelvis"] ?? V(0, 0, 0))
                    guard let elbow = placed["ulna.\(s)"], let hand = placed["hand.\(s)"] else { break }
                    roll += (Self.roll(forearm: hand - elbow) - roll) * 0.6
                }
                if let curled = body.flatHand(s, curl: edgeCurl(s, roll)), let hand = g["hand.\(s)"] {
                    for (bone, turn) in curled.turns { g[bone] = hand * turn }
                }
            } else if flat, let press = presses[s] {
                let hand = body.pressTurn(press, fingers: V(m * 0.08, -1, 0), normal: V(0, 0, 1))
                body.arm(s, wrist: at, hand: hand, pole: pole, &g, h)
                for (bone, turn) in press.turns { g[bone] = hand * turn }
            } else if let grip = grips[s] {
                body.hold(s, grip, at: at, across: V(-m, 0, 0), pole: pole, &g, h)
                if setup.hands == .straps {
                    var way = Self.anchor - at
                    way.x = 0
                    let eye = at + way.unit * 0.12
                    props += TricepsStaging.Gear.stirrup(at, V(-m, 0, 0), eye: eye) + [Plan.rod(eye, Self.anchor, 0.008, .dark)]
                }
            }
        }
        h = body.place(g, root: h["pelvis"] ?? V(0, 0, 0))
        return (body.made(g, h, floor: 0), props)
    }

    private func equipment() -> [PropPiece] {
        switch setup.hands {
        case .floor: return []
        case .bench(let top):
            // Across the hands: its near long edge is round, and the hands hold it.
            let mid = hold.y - 0.15
            var p = [Plan.box(V(0, mid, top - Self.edge), (1.1, 0.3, 2 * Self.edge), .pad),
                     Plan.rod(V(-0.55, hold.y, hold.z), V(0.55, hold.y, hold.z), Self.edge, .pad), Plan.box(V(0, mid, top - 0.09), (1.0, 0.07, 0.04), .metal)]
            for x in [-0.42, 0.42] {
                p.append(Plan.box(V(x, mid, (top - 0.11) / 2), (0.06, 0.06, top - 0.11), .metal))
                p.append(Plan.box(V(x, mid, 0.02), (0.06, 0.36, 0.04), .metal))
            }
            return p
        case .bar(let z):
            var p = [Plan.rod(V(-0.62, hold.y, z), V(0.62, hold.y, z), Self.barRadius, .metal)]
            for x in [-0.6, 0.6] {
                p.append(Plan.box(V(x, hold.y - 0.02, (z + 0.35) / 2), (0.06, 0.06, z + 0.35), .metal))
                p.append(Plan.box(V(x, hold.y - 0.02, 0.025), (0.08, 0.9, 0.05), .metal))
            }
            return p
        case .straps:
            let a = Self.anchor, side = V(1, 0, 0)
            var p = [Plan.rod(a - side * 0.7, a + side * 0.7, 0.025, .metal), Plan.ball(a, 0.02, .dark)]
            for x in [-0.7, 0.7] {
                p.append(Plan.box(V(x, a.y, a.z / 2), (0.06, 0.06, a.z), .metal))
                p.append(Plan.box(V(x, a.y, 0.025), (0.08, 1.0, 0.05), .metal))
            }
            return p
        }
    }
}

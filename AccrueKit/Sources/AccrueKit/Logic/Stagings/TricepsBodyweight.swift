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
        /// The heels of the hands on the near edge of a bench of this height.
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

    static let barRadius = 0.015, anchor = V(0, 0.75, 2.5)

    let body: Body3D
    let setup: Setup
    let grips: [String: HandGrip]
    let presses: [String: HandPress]
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []
    /// Midway between the closed hands, or between the wrists of open ones.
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
        case .floor, .bench, .bar:
            let z = height
            hold = V(0, shoulder.y - max(0.01, far * far - (shoulder.z - z) * (shoulder.z - z)).squareRoot(), z)
        }
        fixed = equipment()
    }

    /// How high the held line is: the bar, or the wrists over the surface that the hands lie on.
    private var height: Double {
        switch setup.hands {
        case .floor: return 0.027
        case .bench(let top): return top + 0.027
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
            if flat, let press = presses[s] {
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
            // Across the hands: its near long edge is under the heels of the hands.
            let near = hold.y - 0.015, mid = near - 0.15
            var p = [Plan.box(V(0, mid, top - 0.035), (1.1, 0.3, 0.07), .pad), Plan.box(V(0, mid, top - 0.09), (1.0, 0.07, 0.04), .metal)]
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

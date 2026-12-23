import Foundation

// MARK: - Monkey bars

/// Hand over hand along an overhead ladder that runs front to back. One loop is two moves:
/// the right hand passes the left to the next rung but one, then the left passes the right.
/// The ladder slides back under the hands by two rungs a loop, so the body stays in view and
/// the loop joins up; a hand that holds stays on its rung, and the body swings under it.
struct MonkeyBarsStaging: LoopStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// The space between rungs, and the ladder's half width.
    static let pitch = 0.38, halfWidth = 0.3
    static let rungRadius = PullUpStaging.barRadius
    /// The ends of the drawn ladder, front and back.
    static let reach = 1.5

    let body: Body3D
    let grips: [String: HandGrip]
    let kinds: [PropKind] = [.pullUpBar]
    private(set) var height = PullUpStaging.barHeight
    private(set) var fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let r = body.grip("r", radius: Self.rungRadius, square: 0.3),
              let l = body.grip("l", radius: Self.rungRadius, square: 0.3) else { return nil }
        self.body = body
        grips = ["r": r, "l": l]
        var low = Double.infinity
        for k in 0...12 {
            let t = Double(k) / 12
            low = min(low, BarHoldKit.toes(body, frame(Figure.smooth(guide.keyframes, at: t), at: t).body))
        }
        if low < BarHangStaging.toesClear { height += BarHangStaging.toesClear - low }
        fixed = frame0()
    }

    /// The two rails and the four posts: the parts that do not slide.
    func frame0() -> [PropPiece] {
        let z = height, w = Self.halfWidth, e = Self.reach
        var p: [PropPiece] = []
        for x in [-w, w] {
            p.append(Plan.rod(V(x, -e, z), V(x, e, z), 0.025, .metal))
            for y in [-e, e] {
                p.append(Plan.rod(V(x, y, 0), V(x, y, z + 0.03), 0.035, .metal))
                p.append(Plan.box(V(x, y, 0.02), (0.1, 0.4, 0.04), .metal))
            }
        }
        return p
    }

    /// How far the ladder has slid back at `t`.
    func travel(_ t: Double) -> Double { 2 * Self.pitch * t }

    /// Rung `k`'s y at `t` (rung 0 under the right hand at the start).
    func rung(_ k: Int, _ t: Double) -> Double { Double(k) * Self.pitch + Self.pitch / 2 + travel(t) }

    /// Each hand's rung while it holds, nil while it swings to the next.
    func rungs(_ t: Double) -> [String: Int] {
        var r: [String: Int] = [:]
        if t <= 0.1 { r["r"] = 0 } else if t >= 0.45 { r["r"] = -2 }
        if t <= 0.6 { r["l"] = -1 } else if t >= 0.95 { r["l"] = -3 }
        return r
    }

    /// How much of the weight the right hand carries: it hands over while both hold.
    func rightShare(_ t: Double) -> Double {
        func ramp(_ a: Double, _ b: Double, _ from: Double, _ to: Double) -> Double {
            let u = (t - a) / (b - a)
            return from + (to - from) * (u * u * (3 - 2 * u))
        }
        switch t {
        case ..<0.1: return ramp(0, 0.1, 0.5, 0)
        case ..<0.45: return 0
        case ..<0.6: return ramp(0.45, 0.6, 0, 1)
        case ..<0.95: return 1
        default: return ramp(0.95, 1, 1, 0.5)
        }
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) { frame(pose, at: 0) }

    func frame(_ pose: JointPose, at t: Double) -> (body: BodyFrame, props: [PropPiece]) {
        let t = t - t.rounded(.down)
        var g = body.rotations(pose)
        let held = rungs(t)
        var holds: [HoldFit.Hold] = []
        for s in ["r", "l"] {
            guard let k = held[s] else { continue }
            let m = s == "r" ? 1.0 : -1.0
            holds.append(HoldFit.Hold(side: s, at: V(-m * 0.15, rung(k, t), height), across: V(-m, 0, 0)))
        }
        let bends = BarHoldKit.bends(pose)
        let share = rightShare(t)
        var centre = holds[0].at
        var loose: Set<String> = []
        if holds.count == 2 {
            centre = mix(holds[1].at, holds[0].at, share)
            loose.insert(share < 0.5 ? "r" : "l")
        }
        let root = HoldFit.place(body, g, holds: holds, grips: grips, bends: bends, balance: [V(1, 0, 0), V(0, 1, 0)],
                                 rods: [], away: V(0, 1, 0), loose: loose, centre: centre, hanging: true)
        var h = body.place(g, root: root)
        let thorax = g["thorax"] ?? .identity
        for hold in holds {
            guard let hand = grips[hold.side] else { continue }
            let m = hold.side == "r" ? 1.0 : -1.0
            let pole = HoldFit.pole(hold.side, h, hold: hold.at, fallback: thorax * V(-m * 0.5, -0.15, -1))
            body.hold(hold.side, hand, at: hold.at, across: hold.across, pole: pole, &g, h)
        }
        h = body.place(g, root: root)
        // The rungs in view, slid back by the travel.
        var props: [PropPiece] = []
        for k in -8...8 {
            let y = rung(k, t)
            guard abs(y) < Self.reach - 0.05 else { continue }
            props.append(Plan.rod(V(-Self.halfWidth, y, height), V(Self.halfWidth, y, height), Self.rungRadius, .metal))
        }
        return (body.made(g, h, floor: 0), props)
    }
}

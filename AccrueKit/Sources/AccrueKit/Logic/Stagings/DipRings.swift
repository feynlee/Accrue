import Foundation

/// A dip on two rings, or in the two handles of a suspension trainer. Each hangs on its own
/// strap from a beam and carries the hand from above, so the strap runs straight up past the
/// outside of the arm. The hands turn out at the top and come to neutral at the bottom
/// ("forearm" in the keyframes, less than 0 is turned out). When the feet stay on the floor to
/// carry part of the weight, the handles hang lower.
struct DipRingStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Handles: Sendable { case rings, straps }

    /// The feet: off the floor, flat under the body, or in front on their heels with the legs long.
    enum Feet: Sendable { case free, under, legsOut }

    /// Half the distance between the hands, and between the straps on the beam.
    static let halfHands = 0.27, halfBeam = 0.42
    static let beam = 2.45, ringRadius = 0.104, gripRadius = 0.014
    /// How high the handles hang: free of the floor, low enough for the feet to help, or as high
    /// as the shoulders of a body that sits on the floor.
    static let high = 1.15, low = 0.74, near = 0.58
    static let lowest = 0.1
    /// How far a ring or a handle's webbing leans off the arm, outward from the strap's line, in degrees.
    static let lean = 9.0
    /// How much further a ring leans out when a forearm that tips back pushes it aside, and from which tip on
    /// (sine of the angle). The forearms of the correct postures stay below it.
    static let pushed = 16.0, tipped = 0.18
    /// Feet flat on the floor: they carry weight too, so the shoulders come further over the
    /// hands as the elbows bend. How far the ankles are in front of the hands.
    static let feetAhead = 0.02

    let body: Body3D
    let handles: Handles
    let feet: Feet
    let grips: [String: HandGrip]
    let kinds: [PropKind]
    let fixed: [PropPiece]
    let ankles: [String: V]
    let height: Double

    init?(_ guide: HowToGuide, _ body: Body3D, handles: Handles, feet: Feet) {
        guard let r = body.grip("r", radius: Self.gripRadius), let l = body.grip("l", radius: Self.gripRadius) else { return nil }
        self.body = body
        self.handles = handles
        self.feet = feet
        let grips = ["r": r, "l": l]
        self.grips = grips
        height = feet == .free ? Self.high : feet == .under ? Self.low : Self.near
        switch feet {
        case .free: ankles = [:]
        case .under: ankles = ["r": V(-0.12, -Self.feetAhead, body.ankleHeight), "l": V(0.12, -Self.feetAhead, body.ankleHeight)]
        case .legsOut:
            // As far out as the long legs reach at the top and at the bottom.
            let z = BenchDipStaging.heelLift(body, toesUp: 50), leg = body.legSpan(bend: 8), high = Self.near
            let at = ["r": V(-Self.halfHands, 0, high), "l": V(Self.halfHands, 0, high)]
            let out = guide.keyframes.compactMap { key -> Double? in
                let g = body.rotations(key.pose)
                let root = DipKit.root(body, g, grips: grips, at: at, bend: DipKit.bend(key.pose), lowest: Self.lowest, over: true)
                guard let hip = body.place(g, root: root)["femur.r"] else { return nil }
                return hip.y - max(0.01, leg * leg - (hip.z - z) * (hip.z - z)).squareRoot()
            }.max() ?? -0.8
            ankles = ["r": V(-0.09, out, z), "l": V(0.09, out, z)]
        }
        kinds = handles == .rings ? [.rings] : [.suspension]
        var p = [Plan.rod(V(-0.82, 0, Self.beam), V(0.82, 0, Self.beam), 0.025, .metal)]
        for x in [-0.8, 0.8] {
            p.append(Plan.box(V(x, 0, Self.beam / 2), (0.06, 0.06, Self.beam), .metal))
            p.append(Plan.box(V(x, 0, 0.02), (0.08, 1.0, 0.04), .metal))
        }
        for x in [-Self.halfBeam, Self.halfBeam] {
            p.append(Plan.disc(V(x, 0, Self.beam), axis: V(1, 0, 0), radius: 0.031, thickness: 0.04, .dark))
        }
        fixed = p
    }

    func hold(_ s: String) -> V { V(s == "r" ? -Self.halfHands : Self.halfHands, 0, height) }

    /// Along a hand's handle from the thumb to the little finger, turned out by `out` degrees.
    static func across(_ s: String, out: Double) -> V {
        let m = s == "r" ? 1.0 : -1.0, a = out * .pi / 180
        return V(m * sin(a), cos(a), 0)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var g = body.rotations(pose)
        let at = ["r": hold("r"), "l": hold("l")]
        let root = DipKit.root(body, g, grips: grips, at: at, bend: DipKit.bend(pose), lowest: Self.lowest,
                               back: feet == .under ? -0.0008 * DipKit.bend(pose) : 0, over: feet == .legsOut)
        var h = body.place(g, root: root)
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let ankle = ankles[s] else { continue }
            if feet == .under {
                body.plant(s, ankle: ankle, foot: M.z(-m * 12), pole: V(-m * 0.3, -1, 0.3), &g, h)
            } else {
                body.plant(s, ankle: ankle, foot: M.x(-50), pole: V(0, -0.2, 1), &g, h)
            }
        }
        let out = max(0, -(pose.angles["forearm"] ?? 0))
        var p: [PropPiece] = []
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let grip = grips[s] else { continue }
            let across = Self.across(s, out: out)
            body.hold(s, grip, at: hold(s), across: across, pole: DipKit.pole(s, pose), &g, h)
            // The strap runs straight from the handle to the beam.
            let anchor = V(-m * Self.halfBeam, 0, Self.beam)
            var aside = Self.lean
            let now = handles == .rings ? body.place(g, root: root) : [:]
            if let elbow = now["ulna.\(s)"], let wrist = now["hand.\(s)"] {
                aside += Self.pushed * max(0, min(1, ((elbow - wrist).unit.y - Self.tipped) / 0.08))
            }
            let up = M.y(-m * aside) * (anchor - hold(s)).unit
            let top: V
            switch handles {
            case .rings:
                let centre = hold(s) + up * Self.ringRadius
                p += Plan.ring(centre, axis: across.cross(up), radius: Self.ringRadius, .wood)
                top = hold(s) + up * (2 * Self.ringRadius)
                p.append(Plan.box(top + up * 0.01, (0.03, 0.045, 0.05), x: across.cross(up), z: up, .dark))
            case .straps:
                let a = hold(s) - across * 0.07, b = hold(s) + across * 0.07
                top = hold(s) + up * 0.2
                p.append(Plan.rod(a, b, Self.gripRadius, .dark))
                for end in [a, b] {
                    p.append(Plan.ball(end, 0.018, .dark))
                    p.append(Plan.rod(end, top, 0.006, .accent))
                }
                p.append(Plan.ball(top, 0.012, .metal))
            }
            p.append(Plan.rod(top, anchor, 0.007, handles == .rings ? .dark : .accent))
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), p)
    }
}

import Foundation

/// A dip on one straight bar: in front of the body (the straight bar dip), or behind the back
/// (the Korean dip). The hands hold the bar overhand. The body cannot pass through the bar, so
/// it goes down behind it, or in front of it, as near as the skin allows, with the weight as
/// near over the bar as that leaves room for.
struct DipOverBarStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    static let barRadius = 0.016, barHeight = 1.3
    static let lowest = 0.12
    /// A weight hangs from the belt between the thighs, on the body's side of the bar: the room for
    /// belt and chain between the skin and the bar, and how far each thigh opens (degrees).
    static let chainRoom = 0.024, thighsOpen = 5.0

    let body: Body3D
    /// The bar is behind the body.
    let behind: Bool
    let loaded: Bool
    let half: Double
    let grips: [String: HandGrip]
    let kinds: [PropKind] = [.pullUpBar]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D, behind: Bool) {
        guard let r = body.grip("r", radius: Self.barRadius, square: 0.6),
              let l = body.grip("l", radius: Self.barRadius, square: 0.6) else { return nil }
        self.body = body
        self.behind = behind
        loaded = guide.equipment == "weighted" || guide.exerciseName.contains("weighted")
        half = behind ? 0.24 : 0.25
        grips = ["r": r, "l": l]
        let z = Self.barHeight
        var p = [Plan.rod(V(-0.66, 0, z), V(0.66, 0, z), Self.barRadius, .metal)]
        for x in [-0.62, 0.62] {
            p.append(Plan.rod(V(x, 0, 0), V(x, 0, z + 0.04), 0.03, .metal))
            p.append(Plan.box(V(x, 0, 0.02), (0.09, 1.0, 0.04), .metal))
        }
        fixed = p
    }

    func hold(_ s: String) -> V { V(s == "r" ? -half : half, 0, Self.barHeight) }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = pose
        if loaded { pose.angles["hipAbd"] = Self.thighsOpen }
        var g = body.rotations(pose)
        let at = ["r": hold("r"), "l": hold("l")]
        // Away from the bar until the skin of the trunk and the legs only touches it.
        let step = behind ? -0.004 : 0.004
        let a = V(-0.2, 0, Self.barHeight), b = V(0.2, 0, Self.barHeight)
        var root = V(0, 0, 0), shift = 0.0
        var h: [String: V] = [:]
        for _ in 0..<80 {
            root = DipKit.root(body, g, grips: grips, at: at, bend: DipKit.bend(pose), lowest: Self.lowest, back: shift)
            h = body.place(g, root: root)
            let into = body.bulk(g, h, walls: false).contains { rod in
                let (s, t) = Body3D.nearest(a, b, rod.a, rod.b)
                return (mix(a, b, s) - mix(rod.a, rod.b, t)).length < rod.ra + (rod.rb - rod.ra) * t + Self.barRadius + (loaded ? Self.chainRoom : 0.002)
            }
            if !into { break }
            shift += step
        }
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let grip = grips[s] else { continue }
            let pole = behind ? V(-m * 0.15, 1, 0.4) : DipKit.pole(s, pose)
            body.hold(s, grip, at: hold(s), across: V(-m, 0, 0), pole: pole, &g, h)
        }
        h = body.place(g, root: root)
        let props = loaded ? DipKit.thighPlate(g, h) : []
        return (body.made(g, h, floor: 0), props)
    }
}

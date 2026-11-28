import Foundation

/// The one-arm press lying on the side along a flat bench: hips and shoulders stacked, knees
/// slightly bent, the lower arm folded under the head as a pillow, and the top arm pressing
/// a dumbbell from the front of the chest straight up over the shoulder.
struct BenchSideStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// The bench pad's top, how far the skin presses into it, and the upper leg brought in
    /// onto the lower one (degrees).
    static let top = 0.45, sink = 0.01, stack = 6.0
    /// What lies on the pad: the trunk, the lower leg and the lower arm under the head.
    static let rests = FloorSkin.trunk + ["femur.l", "shin.l", "humerus.l", "ulna.l"]

    let body: Body3D
    /// The plain picture of the same exercise: the dumbbell in the top hand.
    let plan: PropPlan
    let lowerHip, lowerKnee: Double
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.familyID == "bench-press", guide.subtypeID == "side-lying",
              let first = guide.keyframes.first?.pose else { return nil }
        let plan = PropPlan(guide: guide, body: body, plain: true)
        guard plan.hands?.bar == nil else { return nil }
        self.body = body
        self.plan = plan
        lowerHip = first.angles["hipFlexL"] ?? first.angles["hipFlex"] ?? 0
        lowerKnee = first.angles["kneeFlexL"] ?? first.angles["kneeFlex"] ?? 0
        kinds = plan.kinds.filter { ![.mat, .stabilityBall, .box, .step, .bench].contains($0) } + [.bench]
        let h = settle(first).h
        // The pad runs from below the knees to past the elbow above the head.
        let ends = ["head", "ulna.l", "humerus.l", "shin.l", "shin.r"].compactMap { h[$0]?.x }
        let low = (ends.min() ?? -0.8) - 0.15, high = (ends.max() ?? 0.8) + 0.1
        let y = ((h["pelvis"]?.y ?? 0) + (h["thorax"]?.y ?? 0)) / 2
        let pad = 0.07, mid = (low + high) / 2, length = high - low
        fixed = [Plan.box(V(mid, y, Self.top - pad / 2), (length, 0.3, pad), .pad),
                 Plan.box(V(mid, y, Self.top - pad - 0.02), (length - 0.1, 0.07, 0.04), .metal)]
        for x in [low + 0.15, high - 0.15] {
            let post = Self.top - pad - 0.04
            fixed.append(Plan.box(V(x, y, post / 2), (0.06, 0.06, post), .metal))
            fixed.append(Plan.box(V(x, y, 0.02), (0.06, 0.45, 0.04), .metal))
        }
    }

    /// The body for `pose` on its left side on the pad, its head toward +x and its front toward
    /// the viewer.
    func settle(_ pose: JointPose) -> (g: [String: M], h: [String: V], root: V) {
        var pose = pose
        // The lower leg lies still, in line with the trunk as seen from above.
        pose.angles["hipFlexL"] = lowerHip
        pose.angles["kneeFlexL"] = lowerKnee
        pose.angles["hipAbdL"] = 0
        pose.angles["hipRotL"] = 0
        pose.angles["hipAbd"] = (pose.angles["hipAbd"] ?? 0) - Self.stack
        // The lower arm reaches past the head with the elbow bent, the forearm under the head.
        pose.angles["shoulderFlexL"] = 165
        pose.angles["shoulderAbdL"] = 0
        pose.angles["shoulderRotL"] = 0
        pose.angles["elbowFlexL"] = 110
        let standing = body.rotations(pose)
        let upright = body.heads(standing)
        let turn = M.y(90)
        let g = standing.mapValues { turn * $0 }
        var h = upright.mapValues { turn * $0 }
        let pelvis = h["pelvis"] ?? V(0, 0, 0)
        let drop = V(-pelvis.x, -pelvis.y, Self.top - Self.sink - body.floorLow(Self.rests, g, h))
        for (k, v) in h { h[k] = v + drop }
        return (g, h, h["pelvis"] ?? V(0, 0, 0))
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var (g, h, root) = settle(pose)
        var held = Held()
        // The dumbbell is in the top hand only.
        if let hands = plan.hands, hands.each, let grip = hands.grips["r"], let hand = g["hand.r"] {
            for (bone, turn) in grip.turns { g[bone] = hand * turn }
            h = body.place(g, root: root)
            if let c = hands.centre("r", g, h) {
                held.grips["r"] = PropPlan.Grip(point: c, across: hand * grip.across, palm: hand * grip.palm, fingers: hand * grip.along)
            }
        }
        let frame = body.made(g, h, floor: 0)
        return (frame, plan.moving(frame, held))
    }
}

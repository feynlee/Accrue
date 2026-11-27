import Foundation

// MARK: - Face pull

/// A standing face pull: the rope on a pulley at eye height, held with the palms facing each
/// other and the thumbs on top, the end knobs under the little fingers. It starts at arm's
/// length with the hands together and comes straight to the face with the elbows high and
/// wide. At the face the ends pull apart and the fists finish beside the temples, knuckles
/// above the elbows. The pull's progress comes from the keyframes; the path is set here.
struct FacePullStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// The station's height, and how far beyond the outstretched hands the pulley stands.
    static let top = 2.2, away = 0.62
    /// Half the distance between the hands at arm's length, and the most the rope lets them
    /// spread at the face.
    static let together = 0.08, apart = 0.22
    /// Where the hands start to part, as a part of the pull.
    static let part = 0.55
    /// The eyes above the neck joint, and the temples ahead of it.
    static let eyes = 0.11, temple = 0.07

    let body: Body3D
    let progress: PullProgress
    let grips: [String: HandGrip]
    /// Standing, sitting on a bench, or kneeling.
    let footing: CableKit.Footing
    /// How the hands hold the rope.
    enum Grip: Sendable {
        /// Palms facing each other, thumbs on top and pointing back, the knobs under the little
        /// fingers. Most coaches teach this one.
        case neutral
        /// Palms down, knuckles on top, thumbs in toward the swivel.
        case overhand
        /// Palms up, thumbs out toward the knobs (a supinated face pull).
        case underhand
    }
    let grip: Grip
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []
    private(set) var pulley = V(0, -1.3, 1.6)
    private(set) var column = -1.6
    /// The cable's length out of the wheel at arm's length, where the stack rests.
    private(set) var slack = 0.0

    init?(_ guide: HowToGuide, _ body: Body3D, on support: PostureStaging.Support? = nil, grip: Grip = .neutral) {
        guard let first = guide.keyframes.first?.pose, let footing = CableKit.Footing(guide, body, on: support),
              let r = body.grip("r", radius: CableKit.rope), let l = body.grip("l", radius: CableKit.rope) else { return nil }
        self.body = body
        self.grip = grip
        progress = PullProgress(guide.keyframes)
        grips = ["r": r, "l": l]
        self.footing = footing
        kinds = footing.kinds
        // The pulley is set level with the eyes, a step beyond the outstretched hands. The
        // cable leaves from under the wheel.
        let start = reach(first)
        let hand = start.hands["r"] ?? V(0, -0.65, 1.45)
        let eyes = (start.h["neck"]?.z ?? 1.45) + 0.11
        pulley = V(0, hand.y - Self.away, eyes + CableKit.wheel)
        let station = CableKit.mastStation(pulley: pulley, top: Self.top)
        fixed = station.pieces + footing.pieces
        column = station.column
        slack = (layout(first).eye - pulley).length
    }

    /// The body standing on its feet, where each hand holds the rope, and where its elbow goes.
    /// The hands go in a straight line along the cable, from arm's length at eye height to
    /// beside the temples. They stay together most of the way and part only as the rope comes
    /// to the face. The elbows stay high and wide all the way (Gravitus, Breaking Muscle).
    func reach(_ pose: JointPose) -> (g: [String: M], h: [String: V], root: V, hands: [String: V], poles: [String: V]) {
        let (g, h, root) = footing.settle(body, pose)
        let thorax = g["thorax"] ?? .identity
        let u = progress(pose)
        let s = min(1, max(0, (u - Self.part) / (1 - Self.part)))
        let spread = Self.together + (Self.apart - Self.together) * s * s * (3 - 2 * s)
        let eyes = (h["neck"]?.z ?? 1.45) + Self.eyes
        let face = (h["neck"]?.y ?? -0.04) - Self.temple
        var hands: [String: V] = [:], poles: [String: V] = [:]
        for (side, m) in [("r", 1.0), ("l", -1.0)] {
            guard let shoulder = h["humerus.\(side)"], let grip = grips[side] else { continue }
            let far = CableKit.within(body, side, grip, shoulder: shoulder, V(-m * Self.together, shoulder.y - 1, eyes - 0.03))
            let near = V(0, face, eyes + 0.01)
            let y = far.y + (near.y - far.y) * u, z = far.z + (near.z - far.z) * u
            hands[side] = CableKit.within(body, side, grip, shoulder: shoulder, V(-m * spread, y, z))
            // Out to the side and up: the elbow at shoulder height or a little above.
            poles[side] = thorax * V(-m, 0.15, -0.1)
        }
        return (g, h, root, hands, poles)
    }

    struct Layout {
        var frame: BodyFrame
        /// The rope's middle line in each hand, and its direction from thumb to little finger.
        var hands: [String: V]
        var across: [String: V]
        /// The way the rope runs through each fist toward its end.
        var run: [String: V]
        /// The rope's swivel, and where the cable leaves the wheel.
        var eye, rim: V
    }

    func layout(_ pose: JointPose) -> Layout {
        var (g, h, root, hands, poles) = reach(pose)
        let held = CableKit.holdRope(body, grips, hands: hands, poles: poles, pulley: pulley, side: V(0, 0, -1),
                                   thumbsIn: grip != .underhand, lean: grip == .neutral ? V(0, 0, -1.6) : V(0, 0, 0),
                                   &g, h, root: root)
        h = body.place(g, root: root)
        return Layout(frame: body.made(g, h, floor: 0), hands: hands, across: held.across, run: held.run, eye: held.eye, rim: held.rim)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let at = layout(pose)
        var p = CableKit.ropePieces(eye: at.eye, hands: at.hands, run: at.run)
        p.append(Plan.rod(at.eye, at.rim, CableKit.cable, .cable))
        p += liftedPlates(y: column, height: Self.top, travel: max(0, (at.eye - pulley).length - slack))
        return (at.frame, p)
    }
}

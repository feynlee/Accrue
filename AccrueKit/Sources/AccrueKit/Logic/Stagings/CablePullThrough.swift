import Foundation

// MARK: - Cable pull-through

/// A cable pull-through: the rope on a low pulley behind the lifter, who stands facing away
/// from the station a step or two in front of it, the rope between the thighs and an end in
/// each hand. The band pull-through is the same lift with a band looped round a low post
/// behind the lifter in place of the cable. The lifter hinges at the hips with the knees soft and the back flat; the cable
/// draws the hands back between the legs. Driving the hips forward brings the body up tall
/// with the hands in front of the groin (StrengthLog). The legs and the trunk come from the
/// keyframes; the hands, the rope and the station are set here.
struct CablePullThroughStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// The station's height; how far behind the ankles the pulley is, and how high.
    static let top = 2.2, behind = 1.05, low = 0.15
    /// Half the distance between the fists on the rope.
    static let spread = 0.05
    /// How far back from straight down the cable draws the arms at the bottom, in degrees:
    /// enough to bring the hands in between the knees.
    static let drawn = 38.0
    /// How far in front of the hip joints the hands stay while they are as high as the groin.
    static let groin = 0.13

    let body: Body3D
    let footing: CableKit.Footing
    let grips: [String: HandGrip]
    let hips: FreeWeightRange
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []
    let pulley: V
    /// A band round a low post in place of the cable and its rope.
    let band: Bool
    private(set) var column = 1.6
    /// The cable's length out of the wheel when the stack rests: at the bottom, where the
    /// hands are nearest the pulley.
    private(set) var slack = 0.0

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let words = CableStagings.words(guide.exerciseName)
        guard guide.subtypeID == "pull-through",
              guide.equipment == "cable-stack" && words.isSubset(of: ["cable", "pull", "through", "with", "rope"])
                || guide.equipment == "band" && words.isSubset(of: ["band", "resistance", "pull", "through"]),
              let first = guide.keyframes.first?.pose,
              let bottom = guide.keyframes.max(by: { ($0.pose.angles["hipFlex"] ?? 0) < ($1.pose.angles["hipFlex"] ?? 0) })?.pose,
              let r = body.grip("r", radius: CableKit.rope), let l = body.grip("l", radius: CableKit.rope) else { return nil }
        self.body = body
        footing = CableKit.Footing(body, first: first)
        grips = ["r": r, "l": l]
        hips = FreeWeightRange(guide.keyframes, "hipFlex")
        band = guide.equipment == "band"
        kinds = band ? [.band] : footing.kinds
        pulley = V(0, Self.behind, Self.low)
        if band {
            // A short post with the band looped round it at the pulley's height.
            fixed = [Plan.box(V(0, Self.behind + 0.05, 0.2), (0.08, 0.08, 0.4), .metal),
                     Plan.box(V(0, Self.behind + 0.05, 0.015), (0.4, 0.4, 0.03), .metal)]
            return
        }
        // The station is built as if in front of the body and turned round to stand behind it.
        let station = CableKit.mastStation(pulley: V(0, -Self.behind, Self.low), top: Self.top)
        fixed = CableKit.moved(station.pieces, turn: M.z(180), by: V(0, 0, 0))
        column = -station.column
        slack = (layout(bottom).eye - pulley).length
    }

    struct Layout {
        var frame: BodyFrame
        var hands: [String: V]
        var run: [String: V]
        var eye, rim: V
    }

    /// The body on its feet with the arms long and both fists on the rope's ends. The arms
    /// hang from the shoulders, drawn back by the cable as the hips go back; while the hands
    /// are as high as the groin they stay in front of it.
    func layout(_ pose: JointPose) -> Layout {
        var (g, h, root) = footing.settle(body, pose)
        let depth = hips(pose)
        var hands: [String: V] = [:], poles: [String: V] = [:]
        if let rs = h["humerus.r"], let ls = h["humerus.l"], let hr = h["femur.r"], let hl = h["femur.l"],
           let r = grips["r"], let l = grips["l"] {
            let shoulders = (rs + ls) * 0.5, joints = (hr + hl) * 0.5
            let reach = (body.reach("r", r, bend: 6) + body.reach("l", l, bend: 6)) / 2
            let a = Self.drawn * depth * .pi / 180
            var mid = shoulders + V(0, sin(a), -cos(a)) * reach
            if mid.z > joints.z - 0.15 { mid.y = min(mid.y, joints.y - Self.groin) }
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                guard let shoulder = h["humerus.\(s)"], let grip = grips[s] else { continue }
                hands[s] = CableKit.within(body, s, grip, shoulder: shoulder, mid + V(-m * Self.spread, 0, 0))
                poles[s] = V(-m * 0.5, 1, 0)
            }
        }
        // Palms face each other; the rope comes up between the legs into the little-finger
        // side of each fist and its knobs stand out beyond the thumbs.
        let held = CableKit.holdRope(body, grips, hands: hands, poles: poles, pulley: pulley, side: V(0, 0, 1),
                                     thumbsIn: false, &g, h, root: root)
        h = body.place(g, root: root)
        return Layout(frame: body.made(g, h, floor: 0), hands: hands, run: held.run, eye: held.eye, rim: held.rim)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let at = layout(pose)
        if band {
            // Each end of the band from the post through its fist.
            var p: [PropPiece] = []
            for s in ["r", "l"] {
                guard let hand = at.hands[s], let run = at.run[s] else { continue }
                let edge = hand - run * CableKit.fist
                p.append(Plan.rod(pulley, edge, 0.007, .accent))
                p.append(Plan.rod(edge, hand + run * CableKit.fist, 0.007, .accent))
            }
            return (at.frame, p)
        }
        var p = CableKit.ropePieces(eye: at.eye, hands: at.hands, run: at.run)
        p.append(Plan.rod(at.eye, at.rim, CableKit.cable, .cable))
        p += liftedPlates(y: column, height: Self.top, travel: max(0, (at.eye - pulley).length - slack))
        return (at.frame, p)
    }
}

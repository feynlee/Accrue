import Foundation

// MARK: - Cable pull-through

/// A cable pull-through: the rope on a low pulley behind the lifter, who stands facing away
/// from the station a step or two in front of it, the rope between the thighs and an end in
/// each hand. The band pull-through is the same lift with a band looped round a low post
/// behind the lifter in place of the cable. The lifter hinges at the hips with the knees soft and the back flat; the cable
/// draws the hands back between the legs. Driving the hips forward brings the body up tall
/// with the hands in front of the groin (StrengthLog). The kneeling pull-through is the same
/// lift on both knees, the shins and insteps along the floor behind them: the hips sit back
/// toward the heels and drive forward to tall kneeling. The legs and the trunk come from the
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
    static let groin = 0.17
    /// The lowest the hands go between the knees of someone kneeling.
    static let kneelLow = 0.1
    /// How far a kneeler's wrists bend to the thumb side as the cable draws the hands back, degrees.
    static let kneelWrist = 20.0
    /// Kneeling, the groin is only some 45 cm up: the pulley is at the bottom of its mast and a
    /// little nearer, and the hands a little further forward, so the rope passes under the groin.
    /// The arms are drawn back less than when standing: the thighs are close together near the groin, and the
    /// fists, thumb to thumb, have room between them only nearer the knees.
    static let kneelBehind = 0.85, kneelPulley = 0.09, kneelGroin = 0.21, kneelDrawn = 22.0, kneelSpread = 0.038
    /// The bend of the long arms, in degrees, and how far outside the skin of the hips the middle line of
    /// each forearm stays (metres): the arm touches the front of the hips and does not go into it.
    static let soft = 9.0, onSkin = 0.012
    /// How far forward of the groin's room the hands are, standing tall (metres).
    static let lead = 0.08
    /// How much the groin presses the kneeling lifter's rope down, at its swivel.
    static let kneelPress = 0.04
    /// How much lower than the shared kneeling posture the knees and the insteps lie (metres): the hips turn out
    /// here, which rolls the skin of the knee a little off the floor.
    static let kneelDown = 0.003
    /// How far under the hip joints the band passes the groin, and how far from the middle each strand is there.
    static let crotch = 0.135, strand = 0.012
    /// How much further from the middle a strand may be for each metre under that.
    static let opens = 0.35

    let body: Body3D
    let footing: CableKit.Footing
    let grips: [String: HandGrip]
    let hips: FreeWeightRange
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []
    let pulley: V
    /// A band round a low post in place of the cable and its rope.
    let band: Bool
    /// On both knees instead of on the feet.
    let kneel: Bool
    private(set) var column = 1.6
    /// The cable's length out of the wheel when the stack rests: at the bottom, where the
    /// hands are nearest the pulley.
    private(set) var slack = 0.0

    /// How much further down the hips press the rope when the trunk leans back on the knees.
    static let kneelPushed = 0.025

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let words = CableStagings.words(guide.exerciseName)
        let kneel = guide.subtypeID == "kneeling-pull-through"
        // "Cable standing hip thrust" is the same lift: the rope between the legs, the hips
        // driven forward to stand tall.
        guard guide.subtypeID == "pull-through"
                && (guide.equipment == "cable-stack" && (words.isSubset(of: ["cable", "pull", "through", "with", "rope"])
                                                         || words == ["cable", "standing", "hip", "thrust"])
                    || guide.equipment == "band" && words.isSubset(of: ["band", "resistance", "pull", "through"]))
                || guide.subtypeID == "straight-leg-pull-through" && guide.equipment == "cable-stack"
                    && words.isSubset(of: ["cable", "straight", "legs", "leg", "pull", "through", "with", "rope"])
                || kneel && guide.equipment == "cable-stack" && words == ["cable", "kneeling", "pull", "through"],
              let first = guide.keyframes.first?.pose,
              let bottom = guide.keyframes.max(by: { ($0.pose.angles["hipFlex"] ?? 0) < ($1.pose.angles["hipFlex"] ?? 0) })?.pose,
              let r = body.grip("r", radius: CableKit.rope), let l = body.grip("l", radius: CableKit.rope) else { return nil }
        self.body = body
        footing = CableKit.Footing(body, first: first)
        grips = ["r": r, "l": l]
        hips = FreeWeightRange(guide.keyframes, "hipFlex")
        band = guide.equipment == "band"
        self.kneel = kneel
        kinds = band ? [.band] : footing.kinds
        pulley = V(0, kneel ? Self.kneelBehind : Self.behind, kneel ? Self.kneelPulley : Self.low)
        if band {
            // A short post with the band looped round it at the pulley's height.
            fixed = [Plan.box(V(0, Self.behind + 0.05, 0.2), (0.08, 0.08, 0.4), .metal),
                     Plan.box(V(0, Self.behind + 0.05, 0.015), (0.4, 0.4, 0.03), .metal)]
            return
        }
        // The station is built as if in front of the body and turned round to stand behind it.
        let station = CableKit.mastStation(pulley: V(0, -pulley.y, pulley.z), top: Self.top)
        fixed = CableKit.moved(station.pieces, turn: M.z(180), by: V(0, 0, 0))
        column = -station.column
        slack = (layout(bottom).eye - pulley).length
    }

    /// The posed body on its feet, or on its knees with the shins and insteps on the floor
    /// behind them: the knees stay where they are while the hips sit back and come forward.
    func settle(_ pose: JointPose) -> (g: [String: M], h: [String: V], root: V) {
        guard kneel else {
            // A trunk leaning back at the top (a mistake) hangs on the cable: the hips stay
            // where the upright trunk has them, the legs straight, and only the trunk goes back.
            let lean = pose.angles["trunk"] ?? 0
            guard lean < 0, let stance = footing.stance else { return footing.settle(body, pose) }
            var upright = pose
            upright.angles["trunk"] = 0
            upright.angles["lumbar"] = 0
            upright.angles["hipFlex"] = (pose.angles["hipFlex"] ?? 0) - lean
            let root = footing.settle(body, upright).root
            var g = body.rotations(pose)
            let h = body.place(g, root: root)
            for s in ["r", "l"] {
                guard let ankle = stance.ankles[s], let foot = stance.feet[s] else { continue }
                body.plant(s, ankle: ankle, foot: foot, pole: V(0, -1, 0.3), &g, h)
            }
            return (g, body.place(g, root: root), root)
        }
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        guard let kr = rel["shin.r"], let kl = rel["shin.l"], let rKnee = body.head["shin.r"],
              let rAnkle = body.head["foot.r"] else { return footing.settle(body, pose) }
        let knees = (kr + kl) * 0.5
        let sat = ((rel["femur.r"] ?? knees) + (rel["femur.l"] ?? knees)) * 0.5 - knees
        let pad: Double = PostureStaging.kneeHeight(back: sat.y) - Self.kneelDown, instep: Double = PostureStaging.instep - Self.kneelDown
        let root = V(0, 0, pad) - knees
        let h = body.place(g, root: root)
        let shin = (rAnkle - rKnee).length
        let reach: Double = max(0.05, shin * shin - pow(pad - instep, 2)).squareRoot()
        for s in ["r", "l"] {
            guard let knee = h["shin.\(s)"] else { continue }
            let ankle = V(knee.x, knee.y + reach, instep)
            // The knee stays on its place while the hips sit back: it does not slide in or sink.
            let hip = h["femur.\(s)"] ?? knee
            body.plant(s, ankle: ankle, foot: M.x(PostureStaging.footOver), pole: (knee - (hip + ankle) * 0.5).unit, &g, h)
        }
        return (g, body.place(g, root: root), root)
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
        var (g, h, root) = settle(pose)
        let depth = hips(pose)
        var hands: [String: V] = [:], poles: [String: V] = [:]
        if let rs = h["humerus.r"], let ls = h["humerus.l"], let hr = h["femur.r"], let hl = h["femur.l"],
           let r = grips["r"], let l = grips["l"] {
            let shoulders = (rs + ls) * 0.5, joints = (hr + hl) * 0.5
            let reach = (body.reach("r", r, bend: Self.soft) + body.reach("l", l, bend: Self.soft)) / 2
            let a = (kneel ? Self.kneelDrawn : Self.drawn) * depth * .pi / 180
            let spread = kneel ? Self.kneelSpread : Self.spread
            // On the knees the thighs slope down and forward from the hips as they sit back, so
            // the hands may pass under the groin as the hips go back; they stop short of the
            // floor between the knees.
            let groin = kneel ? Self.kneelGroin * (1 - depth) : Self.groin
            /// The hands with the arms `out` further forward than the groin needs.
            func fists(_ out: Double) -> [String: V] {
                var mid = shoulders + V(0, sin(a), -cos(a)) * reach
                // Fully in front of it from 15 cm under the hip joints up, fading out over the 10 cm below.
                let w = min(1, max(0, (mid.z - (joints.z - 0.25)) / 0.1))
                mid.y = min(mid.y, mid.y + (joints.y - groin - mid.y) * w) - out
                if kneel { mid.z = max(mid.z, Self.kneelLow) }
                var at: [String: V] = [:]
                for (s, m) in [("r", 1.0), ("l", -1.0)] {
                    guard let shoulder = h["humerus.\(s)"], let grip = grips[s] else { continue }
                    at[s] = CableKit.within(body, s, grip, shoulder: shoulder, mid + V(-m * spread, 0, 0), bend: Self.soft)
                }
                return at
            }
            // The elbows point out to the sides at the top, so the forearms pass in front of the hip
            // bones; at the bottom they point back.
            for (s, m) in [("r", 1.0), ("l", -1.0)] { poles[s] = V(-m, 0.3 + 1.2 * depth, 0) }
            // The forearms lie on the front of the hips, not in it: the hands go as far forward as that takes.
            let out = LimbSkin.least(0.2, limit: -Self.onSkin) { out in
                var t = g
                _ = CableKit.holdRope(body, grips, hands: fists(out), poles: poles, pulley: pulley, side: V(0, 0, 1),
                                      thumbsIn: false, most: kneel ? Self.kneelWrist : 35, &t, h, root: root)
                return max(body.forearmInTrunk("r", t, h), body.forearmInThigh("r", t, h))
            }
            // Standing up, they start forward before the hips come through, so they do not jump.
            let k: Double = kneel ? 0 : min(1, max(0, (0.6 - depth) / 0.3))
            hands = fists(max(out, Self.lead * k * k * (3 - 2 * k)))
        }
        // Palms face each other; the rope comes up between the legs into the little-finger
        // side of each fist and its knobs stand out beyond the thumbs.
        let held = CableKit.holdRope(body, grips, hands: hands, poles: poles, pulley: pulley, side: V(0, 0, 1),
                                     thumbsIn: false, most: kneel ? Self.kneelWrist : 35, &g, h, root: root)
        h = body.place(g, root: root)
        guard kneel else { return Layout(frame: body.made(g, h, floor: 0), hands: hands, run: held.run, eye: held.eye, rim: held.rim) }
        // Hips pushed forward (a mistake) press the rope further down.
        let pushed = Self.kneelPushed * min(1, max(0, -(pose.angles["trunk"] ?? 0) / 10))
        let eye = held.eye - V(0, 0, Self.kneelPress + pushed)
        return Layout(frame: body.made(g, h, floor: 0), hands: hands, run: held.run, eye: eye,
                      rim: pulley + (eye - pulley).unit * CableKit.wheel)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let at = layout(pose)
        if band {
            // Each end of the band from the post through its fist. Near the top the strands come
            // together under the groin and bend round it, as a band pulled back between the thighs does.
            var p: [PropPiece] = []
            let hips = ["femur.r", "femur.l"].compactMap { at.frame.heads[$0].map { V($0) } }
            let joints = hips.count == 2 ? (hips[0] + hips[1]) * 0.5 : V(0, 0, 1)
            for s in ["r", "l"] {
                guard let hand = at.hands[s], let run = at.run[s] else { continue }
                let edge = hand - run * CableKit.fist
                // The gap between the thighs opens downward from the groin.
                let w = min(0.98, max(0.02, (joints.y - edge.y) / (pulley.y - edge.y)))
                var via = mix(edge, pulley, w)
                via.z = min(via.z, joints.z - Self.crotch)
                let gap: Double = Self.strand + (joints.z - Self.crotch - via.z) * Self.opens
                via.x = min(gap, max(-gap, via.x))
                p.append(Plan.rod(pulley, via, 0.007, .accent))
                p.append(Plan.rod(via, edge, 0.007, .accent))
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

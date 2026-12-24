import Foundation

/// The face pulls that no pulley or post pulls: dumbbells with the trunk bent over, and a body
/// that hangs back from straps or rings.
enum FacePullStagings {
    static func make(_ guide: HowToGuide, _ body: Body3D) -> (any BodyStaging)? {
        guard guide.familyID == "face-pull" else { return nil }
        let words = LegLoad.words(guide)
        func said(_ any: String...) -> Bool { !words.isDisjoint(with: any) }
        let grip: FacePullArms.Grip = said("supinated", "underhand") ? .underhand : said("overhand", "pronated") ? .overhand : .neutral
        // No source shows how a lying body or a pair of towels does this pull.
        if said("lying", "towels", "towel") { return nil }
        let seat: PostureStaging.Support? = said("seated") ? .seat(back: false) : said("kneeling") ? .kneel(half: said("half")) : nil
        switch guide.equipment {
        case "cable-stack": return FacePullStaging(guide, body, on: seat, grip: grip)
        case "band": return FacePullStaging(guide, body, on: seat, grip: grip, line: .band)
        case "dumbbell": return FacePullDumbbells(guide, body, grip: grip)
        case "suspension":
            // The strap guides start palms down; the ring guide starts palms facing.
            let rings = said("ring", "rings")
            return FacePullStraps(guide, body, grip: rings || said("neutral") ? (grip == .overhand ? .overhand : .neutral) : .overhand, rings: rings)
        default: return nil
        }
    }
}

// MARK: - Dumbbells, bent over

/// Standing with the hips bent and the trunk near level, a light dumbbell in each hand. The arms
/// hang; the elbows go up and out to the height of the shoulders; then the forearms turn up until
/// the dumbbells are beside the temples and the thumbs point up (Rep Fitness).
struct FacePullDumbbells: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    let body: Body3D
    let arms: FacePullArms
    /// How far the hips go back so that the body, its raised arms and the dumbbells stay over the middle of the feet.
    static let back = 0.055

    let stance: CableKit.Stance
    let kinds: [PropKind] = [.dumbbell]
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D, grip: FacePullArms.Grip) {
        guard let first = guide.keyframes.first?.pose,
              let arms = FacePullArms(guide.keyframes, body, grip: grip, load: .dumbbell, radius: 0.016) else { return nil }
        self.body = body
        self.arms = arms
        stance = CableKit.Stance(body, first: first)
    }

    struct Layout { var frame: BodyFrame; var hands: [String: V]; var across: [String: V] }

    func layout(_ pose: JointPose) -> Layout {
        var g = body.rotations(pose)
        var (root, h) = stance.stand(body, &g)
        // The raised arms and the dumbbells pull forward: the hips go further back.
        root = root + V(0, Self.back, -0.025)
        h = body.place(g, root: root)
        for s in ["r", "l"] {
            guard let ankle = stance.ankles[s], let foot = stance.feet[s] else { continue }
            body.plant(s, ankle: ankle, foot: foot, pole: V(0, -1, 0.3), &g, h)
        }
        h = body.place(g, root: root)
        let neck = h["neck"] ?? V(0, 0, 1), thorax = g["thorax"] ?? .identity
        var hands: [String: V] = [:], across: [String: V] = [:]
        for s in ["r", "l"] {
            guard let grip = arms.grips[s], let shoulder = h["humerus.\(s)"] else { continue }
            let u = arms.course.progress(pose, s), fault = arms.course.fault(pose, s)
            let start = shoulder + V(0, 0, -body.reach(s, grip, bend: 4))
            let at = CableKit.within(body, s, grip, shoulder: shoulder,
                                     arms.fist(s, u, from: start, neck: neck, thorax: thorax, fault: fault), bend: 4)
            across[s] = arms.hold(s, at: at, u: u, fault: fault, &g, h, root: root)
            hands[s] = at
        }
        h = body.place(g, root: root)
        root = h["pelvis"] ?? root
        return Layout(frame: body.made(g, h, floor: 0), hands: hands, across: across)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let at = layout(pose)
        var p: [PropPiece] = []
        for s in ["r", "l"] {
            guard let hand = at.hands[s], let line = at.across[s] else { continue }
            // A light dumbbell: small heads.
            p.append(PropPlan.rod(hand - line * 0.1, hand + line * 0.1, 0.016, .metal))
            for side in [-1.0, 1.0] {
                p.append(PropPlan.disc(hand + line * (side * 0.085), axis: line, radius: 0.045, thickness: 0.05, .dark))
            }
        }
        return (at.frame, p)
    }
}

// MARK: - Straps and rings

/// Leaning back from two straps (or rings) tied high in front, the body one straight line from
/// the heels to the head. At arm's length the straps and the arms are one line. The pull brings
/// the handles to the temples, and the body comes up about the ankles as one piece. The straps
/// keep their length; that sets how far up the body comes (Physitrack, Motra).
struct FacePullStraps: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// The anchor's height, how far in front of the ankles it is, and half the distance between
    /// the two straps' hooks.
    static let anchorHeight = 2.3, ahead = 0.8, hooks = 0.03
    /// How far to the left of the anchor the post stands that carries it.
    static let post = 0.95
    /// How far the body leans back with the arms long, in degrees.
    static let lean = 32.0
    /// How far the hips fold in the mistake that lets them sag.
    static let fold = 34.0

    let body: Body3D
    let arms: FacePullArms
    let rings: Bool
    let kinds: [PropKind]
    let anchor: V
    private(set) var strap = 1.0
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D, grip: FacePullArms.Grip, rings: Bool) {
        guard let first = guide.keyframes.first?.pose,
              let arms = FacePullArms(guide.keyframes, body, grip: grip, load: .strap, radius: rings ? 0.014 : 0.017) else { return nil }
        self.body = body
        self.arms = arms
        self.rings = rings
        kinds = [rings ? .rings : .suspension]
        anchor = V(0, -Self.ahead, Self.anchorHeight)
        // The straps hang from the arm of one post, beside and in front of the body, so that no
        // post stands between the body and the viewer.
        let top = 2.45, post = V(Self.post, anchor.y, 0)
        let p = [PropPlan.rod(post, V(post.x, post.y, top), 0.035, .metal),
                 PropPlan.box(post + V(0, 0, 0.02), (0.5, 0.7, 0.04), .metal),
                 PropPlan.rod(V(post.x + 0.03, post.y, top), V(-0.06, anchor.y, top), 0.03, .metal),
                 PropPlan.rod(V(post.x, post.y, top - 0.35), V(post.x - 0.35, post.y, top), 0.02, .metal),
                 PropPlan.rod(anchor, V(0, anchor.y, top), 0.012, .dark), PropPlan.ball(anchor, 0.02, .metal)]
        fixed = p
        // With the arms long, the straps are what is left of the way from the shoulders.
        let (_, h, _) = lying(first, lean: Self.lean, sag: 0)
        if let shoulder = h["humerus.r"], let grip = arms.grips["r"] {
            strap = (shoulder - hook("r")).length - body.reach("r", grip, bend: 4)
        }
    }

    func hook(_ s: String) -> V { anchor + V(s == "r" ? -Self.hooks : Self.hooks, 0, 0) }

    /// The straight body leaning back `lean` degrees about its ankles, the feet flat. With `sag`
    /// the hips fold and drop back.
    func lying(_ pose: JointPose, lean: Double, sag: Double) -> (g: [String: M], h: [String: V], root: V) {
        var pose = pose
        let fold = Self.fold * sag
        for key in ["hipFlex", "kneeFlex", "ankleDorsi"] { pose.angles[key + "L"] = nil }
        pose.angles["trunk"] = -lean + fold * 0.55
        pose.angles["hipFlex"] = fold
        pose.angles["kneeFlex"] = 2
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        guard let r = rel["foot.r"], let l = rel["foot.l"] else { return (g, rel, V(0, 0, 0)) }
        let root = V(0, -(r.y + l.y) / 2, body.ankleHeight - (r.z + l.z) / 2)
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            let foot = M.z(-m * 7)
            g["foot.\(s)"] = foot
            g["toes.\(s)"] = foot
        }
        return (g, body.place(g, root: root), root)
    }

    struct Layout { var frame: BodyFrame; var hands: [String: V]; var across: [String: V]; var lean: Double }

    func layout(_ pose: JointPose) -> Layout {
        let u = arms.course.progress(pose, "r"), fault = arms.course.fault(pose, "r")
        // The fists' way in the body's own axes, from the long arm along the straps.
        let (g0, h0, _) = lying(pose, lean: Self.lean, sag: 0)
        let neck0 = h0["neck"] ?? V(0, 0, 1.4), thorax0 = g0["thorax"] ?? .identity
        func start(_ s: String) -> V {
            guard let shoulder = h0["humerus.\(s)"], let grip = arms.grips[s] else { return neck0 }
            return shoulder + (hook(s) - shoulder).unit * body.reach(s, grip, bend: 4)
        }
        func fists(_ g: [String: M], _ h: [String: V]) -> [String: V] {
            let neck = h["neck"] ?? neck0, thorax = g["thorax"] ?? .identity
            var out: [String: V] = [:]
            for s in ["r", "l"] {
                let from = neck + thorax * (thorax0.t * (start(s) - neck0))
                out[s] = arms.fist(s, u, from: from, neck: neck, thorax: thorax, fault: fault)
            }
            return out
        }
        // The body comes up until the straps are taut again.
        var low = -10.0, high = 60.0
        for _ in 0..<40 {
            let lean = (low + high) / 2, (g, h, _) = lying(pose, lean: lean, sag: fault.sag)
            let far = ((fists(g, h)["r"] ?? anchor) - hook("r")).length
            if far > strap { high = lean } else { low = lean }
        }
        let lean = (low + high) / 2
        var (g, h, root) = lying(pose, lean: lean, sag: fault.sag)
        let hands = fists(g, h)
        var across: [String: V] = [:]
        for s in ["r", "l"] {
            guard let at = hands[s] else { continue }
            across[s] = arms.hold(s, at: at, u: u, fault: fault, &g, h, root: root)
        }
        h = body.place(g, root: root)
        root = h["pelvis"] ?? root
        return Layout(frame: body.made(g, h, floor: 0), hands: hands, across: across, lean: lean)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let at = layout(pose)
        var p: [PropPiece] = []
        for s in ["r", "l"] {
            guard let hand = at.hands[s], let line = at.across[s] else { continue }
            p += InvertedRowStaging.strand(rings ? .rings : .suspension, hand, across: line, to: hook(s))
        }
        return (at.frame, p)
    }
}

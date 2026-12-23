import Foundation

// MARK: - Face pull

/// A face pull toward an anchor at eye height: a rope on a cable pulley, or a band tied to a
/// post. The body stands on both feet, sits on the end of a bench or kneels. The hands start
/// together at arm's length and come straight to the face with the elbows out to the sides. At
/// the face the ends part and the fists finish beside the temples, the forearms up. The pull's
/// progress comes from the keyframes; FacePullArms sets the path and the elbows.
///
/// With one arm, the hand holds one end of the rope and the other end hangs. The right arm does
/// a full rep, then the left. The free arm hangs at the side.
struct FacePullStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan
    typealias Grip = FacePullArms.Grip

    enum Line: Sendable { case rope, band }

    /// The station's height, and how far beyond the outstretched hands the pulley stands.
    static let top = 2.2, away = 0.62
    /// How far beyond the outstretched hands the band's post stands, and the band's half thickness.
    static let post = 0.8, band = 0.009
    /// The rope from its swivel to each fist: the hands hold it near the knobs, so that the
    /// parted ends stay clear of the face.
    static let strand = 0.31
    /// The eyes above the neck joint.
    static let eyes = 0.11
    /// How far a knelt body is raised so that the shin lies on the floor and not in it.
    static let shinLift = 0.024

    let body: Body3D
    let line: Line
    let arms: FacePullArms
    var grip: Grip { arms.grip }
    /// Standing, sitting on a bench, or kneeling.
    let footing: CableKit.Footing
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []
    /// The middle of the pulley's wheel, or where the band is tied.
    private(set) var pulley = V(0, -1.3, 1.6)
    private(set) var column = -1.6
    /// The cable's length out of the wheel at arm's length, where the stack rests.
    private(set) var slack = 0.0

    init?(_ guide: HowToGuide, _ body: Body3D, on support: PostureStaging.Support? = nil, grip: Grip = .neutral, line: Line = .rope) {
        guard let first = guide.keyframes.first?.pose, let footing = CableKit.Footing(guide, body, on: support),
              let arms = FacePullArms(guide.keyframes, body, grip: grip, load: .line,
                                      radius: line == .rope ? CableKit.rope : 0.012) else { return nil }
        self.body = body
        self.line = line
        self.arms = arms
        self.footing = footing
        kinds = line == .rope ? footing.kinds : footing.kinds.map { $0 == .cable ? .band : $0 }
        // The anchor is level with the eyes, a step beyond the outstretched hands. A cable
        // leaves from under its wheel.
        let (_, h, _) = settle(first)
        let neck = h["neck"] ?? V(0, 0, 1.45), eyes = neck.z + Self.eyes
        let hand = (h["humerus.r"]?.y ?? 0) - body.reach("r", arms.grips["r"]!, bend: 4)
        switch line {
        case .rope:
            pulley = V(0, hand - Self.away, eyes + CableKit.wheel)
            let station = CableKit.mastStation(pulley: pulley, top: Self.top)
            fixed = station.pieces + footing.pieces
            column = station.column
            slack = (layout(first).eye - pulley).length
        case .band:
            pulley = V(0, hand - Self.post, eyes)
            let base = V(0, pulley.y - 0.05, 0), height = max(1.9, eyes + 0.4)
            fixed = [Plan.rod(base, base + V(0, 0, height), 0.035, .metal),
                     Plan.box(base + V(0, 0, 0.015), (0.45, 0.45, 0.03), .metal),
                     Plan.disc(V(0, base.y, eyes), axis: V(0, 0, 1), radius: 0.043, thickness: 0.05, .accent)] + footing.pieces
        }
    }

    /// The posed body on its feet or its support. A knelt body is raised until the shin lies on
    /// the floor; the front foot stays flat.
    func settle(_ pose: JointPose) -> (g: [String: M], h: [String: V], root: V) {
        var (g, h, root) = footing.settle(body, pose)
        guard case .kneel = footing.support else { return (g, h, root) }
        let was = h
        root.z += Self.shinLift
        h = body.place(g, root: root)
        for s in ["r", "l"] {
            guard var ankle = was["foot.\(s)"], let foot = g["foot.\(s)"] else { continue }
            let knelt = ankle.y > (was["femur.\(s)"]?.y ?? 0)
            if knelt { ankle.z += Self.shinLift }
            body.plant(s, ankle: ankle, foot: foot, pole: knelt ? V(0, -1, -1) : V(0, -0.3, 1), &g, h)
        }
        return (g, body.place(g, root: root), root)
    }

    struct Layout {
        var frame: BodyFrame
        /// The middle of the rope or band in each hand that holds it, and its direction from
        /// thumb to little finger.
        var hands: [String: V]
        var across: [String: V]
        /// The way the rope runs through each fist toward its end.
        var run: [String: V]
        /// The rope's swivel, and where the cable leaves the wheel.
        var eye, rim: V
    }

    /// Where the fist of a long arm is: on the line from its shoulder to the anchor, the two
    /// fists close together.
    func reach(_ s: String, _ h: [String: V]) -> V {
        let m = s == "r" ? 1.0 : -1.0
        guard let shoulder = h["humerus.\(s)"], let grip = arms.grips[s] else { return pulley }
        let aim = line == .rope ? pulley - V(0, 0, CableKit.wheel) : pulley
        // As far as the arm reaches, on the line's height there.
        let long = body.reach(s, grip, bend: 4), x = -m * FacePullArms.together
        var to = V(x, shoulder.y - long, shoulder.z)
        for _ in 0..<4 {
            to.z = shoulder.z + (aim.z - shoulder.z) * (to.y - shoulder.y) / (aim.y - shoulder.y)
            let dx = x - shoulder.x, dz = to.z - shoulder.z
            to.y = shoulder.y - max(0.01, long * long - dx * dx - dz * dz).squareRoot()
        }
        return CableKit.within(body, s, grip, shoulder: shoulder, to, bend: 4)
    }

    func layout(_ pose: JointPose) -> Layout {
        var (g, h, root) = settle(pose)
        let neck = h["neck"] ?? V(0, 0, 1.45), thorax = g["thorax"] ?? .identity
        var hands: [String: V] = [:], across: [String: V] = [:]
        for s in ["r", "l"] {
            guard let grip = arms.grips[s], let shoulder = h["humerus.\(s)"] else { continue }
            let holds = arms.course.holds(pose, s), u = arms.course.progress(pose, s), fault = arms.course.fault(pose, s)
            if holds < 0.02 {
                // The free arm hangs as the keyframes have it.
                continue
            }
            let start = reach(s, h)
            var at = arms.fist(s, u, from: start, neck: neck, thorax: thorax, fault: fault)
            at = CableKit.within(body, s, grip, shoulder: shoulder, at, bend: 4)
            if holds < 1, let wrist = h["hand.\(s)"], let hand = g["hand.\(s)"] {
                // The arm comes up from the side, or goes down to it.
                at = mix(wrist + hand * grip.centre, at, FacePullArms.ease(holds))
                at = CableKit.within(body, s, grip, shoulder: shoulder, at, bend: 4)
            }
            let line = arms.hold(s, at: at, u: u, fault: fault, &g, h, root: root)
            if holds > 0.98 {
                hands[s] = at
                across[s] = line
            }
        }
        // While one arm gives the rope to the other, its end waits in front of the body.
        let waits = V(0, reach("r", h).y, reach("r", h).z)
        h = body.place(g, root: root)
        let run = across.mapValues { arms.run($0) }
        let edges = ["r", "l"].compactMap { s in hands[s].flatMap { p in run[s].map { p - $0 * CableKit.fist } } }
        let mid = edges.isEmpty ? waits : edges.reduce(V(0, 0, 0), +) * (1 / Double(edges.count))
        let apart = edges.count == 2 ? (edges[0] - edges[1]).length / 2 : 0
        let side = V(0, 0, -1)
        let rim = CableKit.rim(pulley, from: mid, side: side)
        let eye = line == .band ? pulley
            : mid + (rim - mid).unit * max(0.02, Self.strand * Self.strand - apart * apart).squareRoot()
        return Layout(frame: body.made(g, h, floor: 0), hands: hands, across: across, run: run, eye: eye,
                      rim: line == .band ? pulley : CableKit.rim(pulley, from: eye, side: side))
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let at = layout(pose)
        var p: [PropPiece] = []
        switch line {
        case .band:
            // Each end of the band runs from the post into its fist, and a short tail hangs out.
            for s in ["r", "l"] {
                guard let hand = at.hands[s], let run = at.run[s] else { continue }
                let m = s == "r" ? 1.0 : -1.0
                let edge = hand - run * CableKit.fist, end = hand + run * (CableKit.fist + 0.05)
                p.append(Plan.rod(pulley + V(-m * 0.043, 0, 0), edge, Self.band, .accent))
                p.append(Plan.ball(edge, Self.band, .accent))
                p.append(Plan.rod(edge, end, Self.band, .accent))
            }
        case .rope:
            p = CableKit.ropePieces(eye: at.eye, hands: at.hands, run: at.run)
            // An end that no hand holds hangs from the swivel.
            for s in ["r", "l"] where at.hands[s] == nil {
                let m = s == "r" ? 1.0 : -1.0
                let end = at.eye + V(-m * 0.02, 0.02, -(Self.strand + 0.1))
                p.append(Plan.rod(at.eye, end, CableKit.rope, .dark))
                p.append(Plan.ball(end, 0.024, .rubber))
            }
            p.append(Plan.rod(at.eye, at.rim, CableKit.cable, .cable))
            p += liftedPlates(y: column, height: Self.top, travel: max(0, (at.eye - pulley).length - slack))
        }
        return (at.frame, p)
    }
}

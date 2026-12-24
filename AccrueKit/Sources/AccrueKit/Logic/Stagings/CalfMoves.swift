import Foundation

extension Body3D {
    /// Puts the open hand of side `s` on the side of the hips, fingers forward, elbow out and back.
    func handOnHip(_ s: String, _ grip: HandGrip, _ g: inout [String: M], _ h: [String: V]) {
        let m = s == "r" ? 1.0 : -1.0
        guard let r = h["femur.r"], let l = h["femur.l"], let turn = g["pelvis"] else { return }
        let hip = (r + l) * 0.5
        hold(s, grip, at: hip + turn * V(-m * 0.195, -0.02, 0.13), across: turn * V(-m * 0.3, 0.55, -0.85).unit, pole: turn * V(-m, 0.7, 0.1), &g, h)
        if let hand = g["hand.\(s)"] { for (bone, _) in grip.turns { g[bone] = hand } }
    }
}

/// A calf raise in a split stance: the front foot is flat with its knee over it, the back foot is on its
/// ball with the knee low. The heel of the front foot goes up and down. The hips and the back
/// leg stay in place.
struct CalfSplitStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// The hips over the floor, and the balls of the back foot behind them.
    static let hipHeight = 0.52, backBall = 0.36, backTilt = 58.0

    let body: Body3D
    let stance: CalfStance
    let front: LegFootprint, back: LegFootprint
    let grips: [String: HandGrip]
    let kinds: [PropKind] = []
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "split-stance", let hip = body.head["femur.l"], let knee = body.head["shin.l"],
              let r = body.grip("r", radius: 0.016), let l = body.grip("l", radius: 0.016) else { return nil }
        let thigh = (hip - knee).length
        guard let front = body.footprint("r", x: -(hip.x + 0.02), y: -thigh + 0.03, turnout: 4),
              let trial = body.footprint("l", x: hip.x + 0.02, y: 0, turnout: 2),
              let back = body.footprint("l", x: hip.x + 0.02, y: Self.backBall - trial.ball.y, turnout: 2) else { return nil }
        self.body = body
        stance = CalfStance(body: body)
        self.front = front
        self.back = back
        grips = ["r": r, "l": l]
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let a = pose.angles
        var pose = pose
        pose.scapula = nil
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let mid: V = ((rel["femur.r"] ?? V(0, 0, 0)) + (rel["femur.l"] ?? V(0, 0, 0))) * 0.5
        let root = V(0, 0, Self.hipHeight + (a["hipsUp"] ?? 0) * 0.01) - mid
        var lead = CalfStance.Leg(print: front, dorsi: 0, knee: 90, floor: true)
        lead.tilt = a["heelUp"] ?? 0
        lead.roll = a["ankleEv"] ?? 0
        var rear = CalfStance.Leg(print: back, dorsi: 0, knee: 90, floor: true)
        rear.tilt = Self.backTilt
        rear.out = 2
        var h = stance.stand(&g, on: [lead, rear], place: .hips(root)).h
        for s in ["r", "l"] { if let grip = grips[s] { body.handOnHip(s, grip, &g, h) } }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), [])
    }
}

/// Walking on the toes, and walking with a calf raise on each step, shown on the spot as the other walks
/// are: the hips stay over one place and the feet pass under them. The keyframes place each foot:
/// `step` is how far the ball of the foot is in front of the hips and `lift` how high it is, in
/// centimetres, and `heelUp` is the tilt of the foot. The foot that carries the body has no lift.
struct CalfWalkStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    let body: Body3D
    let stance: CalfStance
    let carry: LegLoad
    let grips: [String: HandGrip]
    let half: Double
    let kinds: [PropKind]
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard ["toe-walk", "walking", "walking-dumbbell"].contains(guide.subtypeID ?? ""), let hip = body.head["femur.l"] else { return nil }
        carry = guide.subtypeID == "walking-dumbbell" ? .sides : .free
        guard let grips = carry.grips(body) else { return nil }
        self.body = body
        self.grips = grips
        stance = CalfStance(body: body)
        half = hip.x - 0.015
        kinds = carry.kinds
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let a = pose.angles
        var pose = pose
        carry.ready(&pose)
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let carried = carry.load(g, rel)
        var legs: [CalfStance.Leg] = []
        for (s, m, end) in [("r", 1.0, ""), ("l", -1.0, "L")] {
            let step: Double = -(a["step" + end] ?? 0) / 100, lift: Double = (a["lift" + end] ?? 0) / 100
            guard let trial = body.footprint(s, x: -m * half, y: 0, turnout: 5),
                  let print = body.footprint(s, x: -m * half, y: step - trial.ball.y, turnout: 5, floor: lift) else { continue }
            // A foot in the air does not decide how high the hips are.
            var leg = CalfStance.Leg(print: print, dorsi: 0, knee: lift > 0 ? 1 : a["kneeFlex" + end] ?? a["kneeFlex"] ?? 0, floor: true)
            leg.tilt = max(0, a["heelUp" + end] ?? 0)
            leg.toesUp = max(0, -(a["heelUp" + end] ?? 0))
            leg.out = 5
            legs.append(leg)
        }
        let ball: Double = legs.map(\.print.ball.y).reduce(0, +) / Double(max(1, legs.count))
        var h = stance.stand(&g, on: legs, place: .over(-ball)).h
        let root = h["pelvis"] ?? V(0, 0, 0)
        let held = carry.take(body, grips, at: carried.map { root + $0.at }, &g, h)
        if carry == .free { for s in ["r", "l"] { body.clearArm(s, &g, h) } }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), carry.props(held))
    }
}

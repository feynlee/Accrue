import Foundation

/// A calf raise that sits: the thighs are level and the knees bent about 90 degrees when the foot
/// is level. The hips stay on the seat. The knees go up and down with the heels and carry what
/// lies on the thighs.
struct CalfSeatedStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Weight: Sendable {
        case none, bar, smith, plate
        /// A dumbbell that stands on end on each working knee: thumbs up, palms toward each other.
        case hammer
        /// A dumbbell across the working thigh, the hand on top of its handle.
        case overhand
        /// A dumbbell in a hand that lies on the thigh with its palm up.
        case palmUp
    }

    struct Setup: Sendable {
        var weight = Weight.none
        var single = false
        /// The balls of the feet on a block, so the heels can go below them.
        var block = true
        var chair = false
    }

    static let all: [String: Setup] = [
        "seated": Setup(),
        "seated-chair-single": Setup(single: true, block: false, chair: true),
        "seated-barbell": Setup(weight: .bar),
        "seated-smith": Setup(weight: .smith),
        "seated-smith-single": Setup(weight: .smith, single: true),
        "seated-dumbbell": Setup(weight: .hammer),
        "seated-dumbbell-single": Setup(weight: .overhand, single: true),
        "seated-dumbbell-hammer": Setup(weight: .hammer, single: true),
        "seated-dumbbell-palm-up": Setup(weight: .palmUp, single: true),
        "seated-plate": Setup(weight: .plate),
        "seated-plate-single": Setup(weight: .plate, single: true),
    ]

    static let blockTop = 0.1, underHips = 0.095, overThigh = 0.095, barGrip = 0.27, railX = 0.62
    static let plateRadius = 0.14, plateThick = 0.03

    let body: Body3D
    let setup: Setup
    let stance: CalfStance
    let feet: [LegFootprint]
    let grips: [String: HandGrip]
    /// The pelvis joint.
    let root: V
    let thigh: Double
    /// Where the bar crosses the thighs, on its rails.
    let railY: Double
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let setup = Self.all[guide.subtypeID ?? ""], let rHip = body.head["femur.r"], let lHip = body.head["femur.l"],
              let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"] else { return nil }
        self.body = body
        self.setup = setup
        stance = CalfStance(body: body)
        let bar = setup.weight == .bar || setup.weight == .smith, radius = bar ? LegWeights.barRadius : LegWeights.dumbbellGrip
        guard let r = body.grip("r", radius: radius, square: bar ? 0.6 : 0),
              let l = body.grip("l", radius: radius, square: bar ? 0.6 : 0) else { return nil }
        grips = ["r": r, "l": l]
        let thigh = (rKnee - rHip).length, shin = (rAnkle - rKnee).length, top = setup.block ? Self.blockTop : 0
        self.thigh = thigh
        railY = -thigh + 0.12
        // Thighs level and shins upright when the feet are level.
        let hip = V(0, 0, top + body.ankleHeight + shin)
        let rel = body.place(body.rotations(guide.keyframes.first?.pose ?? JointPose()), root: V(0, 0, 0))
        root = hip - ((rel["femur.r"] ?? V(0, 0, 0)) + (rel["femur.l"] ?? V(0, 0, 0))) * 0.5
        let half: Double = (lHip.x - rHip.x) / 2 + 0.02
        let sides = setup.single ? [("r", -1.0)] : [("r", -1.0), ("l", 1.0)]
        feet = sides.compactMap { body.footprint($0.0, x: $0.1 * half, y: -thigh, turnout: 4, floor: top) }
        guard feet.count == sides.count else { return nil }

        let seat = hip.z - Self.underHips
        var pieces: [PropPiece] = [], kinds: [PropKind] = []
        if setup.chair {
            // The lifter sits away from the chair back, so there is room behind the shoulders.
            pieces.append(Plan.box(V(0, 0.06, seat - 0.02), (0.44, 0.5, 0.04), .wood))
            for x in [-0.2, 0.2] {
                pieces.append(Plan.rod(V(x, 0.29, 0), V(x, 0.33, seat + 0.45), 0.016, .wood))
                pieces.append(Plan.rod(V(x, -0.17, 0), V(x, -0.17, seat - 0.03), 0.016, .wood))
            }
            for z in [0.2, 0.42] { pieces.append(Plan.box(V(0, 0.31, seat + z), (0.42, 0.02, 0.06), .wood)) }
        } else {
            pieces.append(Plan.box(V(0, 0.05, seat - 0.04), (1.1, 0.3, 0.08), .pad))
            for x in [-0.4, 0.4] { pieces.append(Plan.box(V(x, 0.05, (seat - 0.08) / 2), (0.05, 0.24, seat - 0.08), .metal)) }
            kinds.append(.bench)
        }
        if setup.block {
            // The edge of the block is just behind the balls of the feet, so the heels hang free.
            let edge: Double = feet.map(\.ball.y).reduce(0, +) / Double(feet.count) + CalfGear.edge
            let x = setup.single ? feet[0].ball.x : 0, wide = setup.single ? 0.24 : 0.6
            pieces.append(Plan.box(V(x, edge - 0.125, top / 2), (wide, 0.25, top), .wood))
            kinds.append(.step)
        }
        switch setup.weight {
        case .none: break
        case .bar: kinds.append(.barbell)
        case .smith:
            kinds = [.smith, .bench]
            pieces += MachineSmithStaging.rails(x: Self.railX, y: railY)
        case .plate: kinds.append(.plate)
        case .hammer, .overhand, .palmUp: kinds.append(.dumbbell)
        }
        fixed = pieces
        self.kinds = kinds
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let a = pose.angles
        var pose = pose
        pose.scapula = nil
        var g = body.rotations(pose)
        var legs = feet.map { CalfStance.Leg(print: $0, dorsi: a["ankleDorsi"] ?? 0, knee: 90, floor: !setup.block) }
        for i in legs.indices {
            legs[i].tilt = a["heelUp"]
            legs[i].roll = a["ankleEv"] ?? 0
            let m = legs[i].print.side == "r" ? 1.0 : -1.0
            legs[i].pole = V(-m * (a["kneeOut"] ?? 0) * 0.03, -0.3, 1)
        }
        // The hips stay on the seat, also when the trunk leans.
        let rel = body.place(g, root: V(0, 0, 0))
        let mid = (rel["femur.r"] ?? V(0, 0, 0)) + (rel["femur.l"] ?? V(0, 0, 0))
        let hip = V(0, 0, root.z + (body.place(g, root: V(0, 0, 0))["femur.r"]?.z ?? 0))
        let root = V(-mid.x / 2, -mid.y / 2, hip.z - mid.z / 2 + (a["hipsUp"] ?? 0) * 0.01)
        var h = stance.stand(&g, on: legs, place: .hips(root)).h
        if setup.single {
            // The resting foot is flat on the floor, a little in front of the knee.
            body.plant("l", ankle: V(0.16, -thigh - (setup.chair ? 0.02 : 0.1), body.ankleHeight), foot: .identity, pole: V(0.05, -0.3, 1), &g, h)
            h = body.place(g, root: root)
        }

        // Where something that lies on a thigh touches it, `back` from the knee.
        func onThigh(_ s: String, back: Double) -> V {
            guard let knee = h["shin.\(s)"], let top = h["femur.\(s)"] else { return root }
            let along = (knee - top).unit
            return knee - along * back + V(0, along.z, -along.y).unit * Self.overThigh
        }
        func along(_ s: String) -> V {
            guard let knee = h["shin.\(s)"], let top = h["femur.\(s)"] else { return V(0, -1, 0) }
            return (knee - top).unit
        }
        /// An open hand that rests on the thigh.
        func rest(_ s: String, _ m: Double) {
            guard let grip = grips[s] else { return }
            let at = onThigh(s, back: 0.16) + V(0, 0, 0.012), ahead = along(s)
            let up = (V(0, 0, 1) - ahead * ahead.z).unit
            body.hold(s, grip, at: at, across: V(-m, 0, 0) + up * 0.05, pole: V(-m * 0.7, 0.6, -0.4), &g, h)
            if let hand = g["hand.\(s)"] { for (bone, _) in grip.turns { g[bone] = hand } }
        }
        var p: [PropPiece] = []
        switch setup.weight {
        case .none:
            rest("r", 1)
            rest("l", -1)
        case .bar, .smith:
            let r = onThigh("r", back: 0.12), l = setup.single ? r : onThigh("l", back: 0.12)
            var mid = V(0, (r.y + l.y) / 2, max(r.z, l.z) + LegWeights.barRadius)
            if setup.weight == .smith {
                // The bar stays on its rails; the thigh slides a little under it.
                let slope = along("r")
                mid = V(0, railY, mid.z + (railY - mid.y) * slope.z / min(-0.2, slope.y))
                for m in [-1.0, 1.0] {
                    p.append(Plan.rod(V(m * Self.railX, railY, mid.z - 0.07), V(m * Self.railX, railY, mid.z + 0.07), 0.032, .dark))
                }
            }
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                guard let grip = grips[s] else { continue }
                body.hold(s, grip, at: mid + V(-m * Self.barGrip, 0, 0), across: V(-m, 0, 0), pole: V(-m * 0.7, 0.5, -0.5), &g, h)
            }
            p += LegWeights.barbell(mid)
        case .plate:
            // The plate lies flat on both thighs (or on the working one), a hand on each side.
            let ahead = along("r"), up = V(0, ahead.z, -ahead.y).unit
            var mid = onThigh("r", back: 0.13) + up * (Self.plateThick / 2 + 0.008)
            if !setup.single { mid.x = 0 }
            p.append(Plan.disc(mid, axis: up, radius: Self.plateRadius, thickness: Self.plateThick, .plate))
            p.append(Plan.disc(mid, axis: up, radius: 0.03, thickness: Self.plateThick + 0.006, .metal))
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                guard let grip = grips[s] else { continue }
                body.hold(s, grip, at: mid + V(-m * (Self.plateRadius - 0.012), 0, 0), across: ahead * -1, pole: V(-m * 0.8, 0.6, -0.3), &g, h)
            }
        case .hammer:
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                guard let grip = grips[s], !setup.single || s == "r" else { continue }
                let mid = onThigh(s, back: 0.09) + V(0, 0, 0.135)
                body.hold(s, grip, at: mid, across: V(0, 0, 1), pole: V(-m * 0.6, 0.6, -0.3), &g, h)
                p += LegWeights.dumbbell(mid, along: V(0, 0, 1))
            }
        case .overhand, .palmUp:
            guard let grip = grips["r"] else { break }
            let ahead = along("r"), up = V(0, ahead.z, -ahead.y).unit, down = setup.weight == .overhand
            let mid = onThigh("r", back: down ? 0.1 : 0.07) + up * 0.06
            // The dumbbell turns a little with the hand, so that the wrist stays near straight.
            let line = body.holdFree("r", grip, at: mid, across: V(down ? -1 : 1, 0, 0),
                                     pole: down ? V(-0.7, 0.6, -0.4) : V(-0.25, 0.8, -0.6), &g, h)
            p += LegWeights.dumbbell(mid, along: line)
        }
        if setup.single, setup.weight == .hammer || setup.weight == .overhand || setup.weight == .palmUp { rest("l", -1) }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), p)
    }
}

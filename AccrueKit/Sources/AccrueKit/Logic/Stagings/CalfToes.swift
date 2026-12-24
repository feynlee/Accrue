import Foundation

/// The raises that lift the front of the foot: the toes come up toward the shin and the heel stays
/// in its place. The muscle on the front of the shin does the work.
struct CalfToesStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Form: Sendable { case wall, smith, band, plate, kettlebell, lever }
    static let all: [String: Form] = ["tibialis": .wall, "tibialis-smith": .smith, "tibialis-band": .band, "tibialis-plate": .plate,
                                      "tibialis-kettlebell": .kettlebell, "tibialis-machine": .lever]

    /// Wall: how far the heels are in front of it.
    static let fromWall = 0.3
    static let block = 0.1, railX = 0.62, barY = 0.075, lowFoot = 0.09, seatHigh = 0.72
    static let handleRadius = 0.012
    /// Sitting on a flat bench with long legs and a weight plate on the front of the feet.
    static let bench = 0.42, plateRadius = 0.13, plateThick = 0.03, feetApart = 0.05, instep = 22.0, overBench = 0.125

    let body: Body3D
    let form: Form
    let stance: CalfStance
    let grips: [String: HandGrip]
    /// The wall's face, or the hips of a lifter who sits.
    let place: V
    let feet: [LegFootprint]
    let kinds: [PropKind]
    let fixed: [PropPiece]
    let thigh: Double, shin: Double

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let form = Self.all[guide.subtypeID ?? ""], let hip = body.head["femur.l"], let knee = body.head["shin.l"],
              let ankle = body.head["foot.l"],
              let r = body.grip("r", radius: form == .smith ? LegWeights.barRadius : 0.016, square: form == .smith ? 0.6 : 0),
              let l = body.grip("l", radius: form == .smith ? LegWeights.barRadius : 0.016, square: form == .smith ? 0.6 : 0) else { return nil }
        self.body = body
        self.form = form
        stance = CalfStance(body: body)
        grips = ["r": r, "l": l]
        thigh = (hip - knee).length
        shin = (knee - ankle).length
        var pieces: [PropPiece] = [], kinds: [PropKind] = [], place = V(0, 0, 0), prints: [LegFootprint] = []
        func two(_ y: Double, floor: Double = 0, half: Double? = nil) -> [LegFootprint] {
            let x = half ?? hip.x + 0.01
            return [body.footprint("r", x: -x, y: y, turnout: 5, floor: floor), body.footprint("l", x: x, y: y, turnout: 5, floor: floor)].compactMap { $0 }
        }
        switch form {
        case .wall:
            // The hips and the back lie on the wall behind.
            let rest = body.place(body.rotations(guide.keyframes.first?.pose ?? JointPose()), root: V(0, 0, 0))
            let mid: Double = ((rest["femur.r"]?.y ?? 0) + (rest["femur.l"]?.y ?? 0)) / 2
            let face: Double = mid + MachineFit.back
            prints = two(face - Self.fromWall - 0.045)
            pieces = [Plan.box(V(0, face + 0.05, 1.0), (1.6, 0.1, 2.0), .wood)]
        case .smith:
            prints = two(0, floor: Self.block)
            let front: Double = (prints.first?.ankle.y ?? 0) + 0.012
            pieces = [Plan.box(V(0, front + 0.12, Self.block / 2), (0.6, 0.24, Self.block), .wood)] + MachineSmithStaging.rails(x: Self.railX, y: Self.barY)
            kinds = [.smith]
        case .band:
            // Sitting on the floor, the right leg long and the left knee bent.
            place = V(0, 0, 0.15)
            let ankle: Double = -Body3D.span(thigh, shin, bend: 8)
            guard let flat = body.footprint("r", x: -hip.x, y: ankle, turnout: 4) else { return nil }
            prints = [flat]
            pieces = [Plan.box(V(-hip.x, ankle - 0.75, 0.3), (0.07, 0.07, 0.6), .metal), Plan.box(V(-hip.x, ankle - 0.75, 0.015), (0.5, 0.4, 0.03), .dark)]
            kinds = [.band]
        case .plate:
            // The bench lies across. The heels are on the floor as far in front as the legs reach.
            // The thighs slope down, so the skin of the seat is lower under the hip joints than on a machine seat.
            place = V(0, 0, Self.bench + Self.overBench)
            let long = Body3D.span(thigh, shin, bend: guide.keyframes.first?.pose.angles["kneeFlex"] ?? 12)
            let drop: Double = place.z - Self.heelHigh, aside: Double = hip.x - Self.feetApart
            prints = two(-(long * long - drop * drop - aside * aside).squareRoot(), half: Self.feetApart)
            pieces = [Plan.box(V(0, 0.02, Self.bench - 0.04), (1.1, 0.3, 0.08), .pad)]
            for x in [-0.4, 0.4] { pieces.append(Plan.box(V(x, 0.02, (Self.bench - 0.08) / 2), (0.05, 0.24, Self.bench - 0.08), .metal)) }
            kinds = [.plate, .bench]
        case .kettlebell:
            place = V(0, 0, Self.seatHigh + MachineFit.seat)
            pieces = [Plan.box(V(0, 0.0, Self.seatHigh - 0.04), (0.6, 0.44, 0.08), .pad), Plan.box(V(0, 0.02, 0.02), (0.6, 0.44, 0.04), .metal)]
            for x in [-0.24, 0.24] { pieces.append(Plan.box(V(x, 0.02, (Self.seatHigh - 0.08) / 2), (0.05, 0.3, Self.seatHigh - 0.08), .metal)) }
            kinds = [.kettlebell, .box]
        case .lever:
            let top = Self.lowFoot
            place = V(0, 0, top + body.ankleHeight + shin)
            prints = two(-thigh, floor: top)
            let seat: Double = place.z - MachineFit.seat, front: Double = prints[0].ankle.y
            pieces = [Plan.box(V(0, 0.05, seat - 0.04), (1.1, 0.3, 0.08), .pad)]
            for x in [-0.4, 0.4] { pieces.append(Plan.box(V(x, 0.05, (seat - 0.08) / 2), (0.05, 0.24, seat - 0.08), .metal)) }
            // The heel plate, and the posts that the lever turns on, beside the heels.
            pieces.append(Plan.box(V(0, front + 0.02, top / 2), (0.44, 0.09, top), .dark))
            pieces.append(Plan.box(V(0, front - 0.25, 0.012), (0.5, 0.62, 0.024), .metal))
            for x in [-0.27, 0.27] { pieces.append(Plan.box(V(x, front + Self.pivotBack, 0.06), (0.05, 0.08, 0.12), .metal)) }
            kinds = [.machine, .bench]
        }
        self.place = place
        feet = prints
        self.kinds = kinds
        fixed = pieces
    }

    /// The ankle joint over the floor when the back of the heel rests on it.
    static let heelHigh = 0.09
    /// The axle of the lever, beside the heels.
    static let pivotBack = 0.03, pivotHigh = 0.09

    /// Sits the posed body with its hip joints at `place`.
    private func sat(_ g: [String: M]) -> V {
        let rel = body.place(g, root: V(0, 0, 0))
        return place - ((rel["femur.r"] ?? V(0, 0, 0)) + (rel["femur.l"] ?? V(0, 0, 0))) * 0.5
    }

    /// The tilt of the foot with the toes up that gives the ankle angle in `dorsi`.
    private func toesUp(_ dorsi: Double, _ made: ([CalfStance.Leg]) -> ([String: M], [String: V])) -> [CalfStance.Leg] {
        var legs = feet.map { CalfStance.Leg(print: $0, dorsi: dorsi, knee: 0, floor: true) }
        for i in legs.indices { legs[i].tilt = 0 }
        for _ in 0..<10 {
            let (g, h) = made(legs)
            var off = 0.0
            for i in legs.indices {
                let miss: Double = dorsi - CalfStance.dorsi(body, legs[i].print.side, g, h)
                // The floor stops the toes; over the edge of a block they can go lower.
                let low = form == .wall ? 0.0001 : -40.0
                let next: Double = max(low, legs[i].toesUp + miss)
                off = max(off, abs(next - legs[i].toesUp))
                legs[i].toesUp = next == 0 ? 0.0001 : next
            }
            // The two feet do the same.
            let mean: Double = legs.map(\.toesUp).reduce(0, +) / Double(max(1, legs.count))
            for i in legs.indices { legs[i].toesUp = mean }
            if off < 0.03 { break }
        }
        return legs
    }

    /// Long legs with the back of each heel on the floor: the ankle stays in its place while the foot turns.
    private func onHeels(_ dorsi: Double, roll: Double = 0, _ root: V, _ g: inout [String: M], _ h: [String: V]) {
        let roll = M.axis(V(0, 1, 0), -roll)
        for print in feet {
            let s = print.side
            var tilt = 80.0
            for _ in 0..<8 {
                let foot = roll * M.axis(V(0, 0, 1).cross(print.toe), -tilt) * print.turn
                body.plant(s, ankle: V(print.ankle.x, print.ankle.y, Self.heelHigh), foot: foot, pole: roll * V(0, 0, 1), &g, h)
                g["toes.\(s)"] = foot
                let miss: Double = dorsi - CalfStance.dorsi(body, s, g, body.place(g, root: root))
                tilt += miss
                if abs(miss) < 0.03 { break }
            }
        }
    }

    /// Open hands on the thighs of a lifter who sits.
    private func handsOnThighs(_ g: inout [String: M], _ h: [String: V]) {
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let grip = grips[s], let knee = h["shin.\(s)"], let hip = h["femur.\(s)"] else { continue }
            let along = (knee - hip).unit
            body.hold(s, grip, at: knee - along * 0.16 + V(0, along.z, -along.y).unit * 0.107, across: V(-m, 0, 0), pole: V(-m * 0.7, 0.6, -0.4), &g, h)
            if let hand = g["hand.\(s)"] { for (bone, _) in grip.turns { g[bone] = hand } }
        }
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let a = pose.angles, dorsi = a["ankleDorsi"] ?? 0, knee = a["kneeFlex"] ?? 4
        var pose = pose
        if form == .smith { LegLoad.back.ready(&pose) } else { pose.scapula = nil }
        // The shoulders push down so that the palms reach the bench.
        if form == .plate { pose.scapula = Scapula(elevation: -1) }
        let start = body.rotations(pose)
        var g = start, h: [String: V] = [:], p: [PropPiece] = []
        switch form {
        case .wall, .smith:
            let where_: CalfStance.Place
            if form == .wall {
                let ball: Double = feet.map(\.ball.y).reduce(0, +) / Double(max(1, feet.count))
                let rel = body.place(start, root: V(0, 0, 0))
                where_ = .over((rel["femur.r"]?.y ?? 0) - ball + (a["hipsOff"] ?? 0) * -0.01)
            } else {
                where_ = .rail(point: LegLoad.onBack, y: Self.barY)
            }
            func made(_ legs: [CalfStance.Leg]) -> ([String: M], [String: V]) {
                var t = start
                var legs = legs
                for i in legs.indices { legs[i].knee = knee }
                let h = stance.stand(&t, on: legs, place: where_).h
                return (t, h)
            }
            (g, h) = made(toesUp(dorsi, made))
            let root = h["pelvis"] ?? V(0, 0, 0)
            if form == .smith, let neck = h["neck"], let thorax = g["thorax"] {
                let bar = LegLoad.back.take(body, grips, at: neck + thorax * LegLoad.onBack, &g, h)
                p += LegLoad.back.props(bar)
                if let bar = bar.first {
                    for m in [-1.0, 1.0] {
                        p.append(Plan.rod(V(m * Self.railX, bar.y, bar.z - 0.07), V(m * Self.railX, bar.y, bar.z + 0.07), 0.032, .dark))
                    }
                }
            } else {
                // The arms hang, the palms on the wall beside the hips.
                for s in ["r", "l"] { body.clearArm(s, &g, h) }
            }
            h = body.place(g, root: root)

        case .band:
            let root = sat(start)
            h = body.place(g, root: root)
            // A leg that rolls outward on its heel.
            onHeels(dorsi, roll: a["legOut"] ?? 0, root, &g, h)
            h = body.place(g, root: root)
            body.plant("l", ankle: V(0.14, -0.42, body.ankleHeight), foot: .identity, pole: V(0.1, -0.2, 1), &g, h)
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                // The hands on the floor behind the hips.
                guard let grip = grips[s] else { continue }
                body.clasp(s, grip, at: V(-m * 0.24, 0.33, -0.003), across: V(m, 0, 0), fingers: V(-m * 0.35, 1, 0).unit, pole: V(-m * 0.3, 1, 0.3), &g, h)
                if let hand = g["hand.\(s)"] { for (bone, _) in grip.turns { g[bone] = hand } }
            }
            h = body.place(g, root: root)
            if let ball = h["toes.r"], let turn = g["foot.r"] {
                // The band goes over the top of the foot, near the toes, to the post in front.
                let up = turn * V(0, 0, 1), over = ball + up * 0.036
                let post = V(ball.x, (feet.first?.ankle.y ?? 0) - 0.715, 0.2)
                for x in [-0.05, 0.05] {
                    p.append(Plan.rod(over + V(x, 0, 0), post, 0.006, .accent))
                    p.append(Plan.ball(over + V(x, 0, 0), 0.007, .accent))
                }
                p.append(Plan.rod(over - V(0.05, 0, 0), over + V(0.05, 0, 0), 0.007, .accent))
            }

        case .plate:
            let root = sat(start)
            h = body.place(g, root: root)
            onHeels(dorsi, root, &g, h)
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                // The open hands on the bench beside the hips.
                guard let grip = grips[s] else { continue }
                body.clasp(s, grip, at: V(-m * 0.22, 0.14, Self.bench - 0.003), across: V(-m, 0, 0), fingers: V(-m * 0.3, -1, 0).unit, pole: V(-m * 0.4, 1, 0.2), &g, h)
                if let hand = g["hand.\(s)"] { for (bone, _) in grip.turns { g[bone] = hand } }
            }
            h = body.place(g, root: root)
            if let r = h["toes.r"], let l = h["toes.l"], let turn = g["foot.r"] {
                // The plate lies on the front of both feet and turns with them.
                let ball = (r + l) * 0.5, sole = turn * V(0, 0, 1)
                // The top of the foot slopes down to the toes.
                let up = M.x(Self.instep) * V(0, sole.y, sole.z).unit
                let at = ball + up * (0.035 + Self.plateThick / 2)
                p.append(Plan.disc(at, axis: up, radius: Self.plateRadius, thickness: Self.plateThick, .plate))
                p.append(Plan.disc(at, axis: up, radius: 0.028, thickness: Self.plateThick + 0.006, .metal))
            }

        case .kettlebell:
            // The shins hang straight down over the edge; the right foot carries the kettlebell.
            let root = sat(start)
            h = body.place(g, root: root)
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                guard let hip = h["femur.\(s)"], let print = body.footprint(s, x: 0, y: 0, turnout: 4) else { continue }
                let ankle = V(hip.x, hip.y - thigh + 0.01, hip.z - shin - 0.005)
                let tilt = s == "r" ? dorsi : -18
                let foot = M.axis(V(0, 0, 1).cross(print.toe), -tilt) * print.turn
                body.plant(s, ankle: ankle, foot: foot, pole: V(-m * 0.02, -0.4, 1), &g, h)
            }
            h = body.place(g, root: root)
            handsOnThighs(&g, h)
            h = body.place(g, root: root)
            if let ball = h["toes.r"], let ankle = h["foot.r"], let turn = g["foot.r"] {
                // The handle lies across the top of the foot, behind the toes, and the bell hangs under the sole.
                let across = V(1, 0, 0), up = turn * V(0, 0, 1)
                let handle = mix(ball, ankle, 0.12) + up * 0.044
                p += Plan.kettlebell(handle: handle, across: across, half: 0.066, toward: V(0, 0, -1), ball: 0.085, drop: 0.19)
            }

        case .lever:
            let root = sat(start)
            func made(_ legs: [CalfStance.Leg]) -> ([String: M], [String: V]) {
                var t = start
                let h = stance.stand(&t, on: legs.map { var l = $0; l.pole = V(0, -0.3, 1); return l }, place: .hips(root)).h
                return (t, h)
            }
            (g, h) = made(toesUp(dorsi, made))
            handsOnThighs(&g, h)
            h = body.place(g, root: root)
            if let r = h["toes.r"], let l = h["toes.l"], let turn = g["foot.r"], let first = feet.first {
                // The padded bar lies on the top of both feet and turns with them about the axle at the heels.
                let pad = (r + l) * 0.5 + turn * V(0, 0, 1) * 0.072
                let bar = V(0, pad.y, pad.z), axle = V(0, first.ankle.y + Self.pivotBack, Self.pivotHigh)
                p.append(Plan.rod(bar - V(0.19, 0, 0), bar + V(0.19, 0, 0), 0.04, .pad))
                p.append(Plan.rod(bar - V(0.4, 0, 0), bar + V(0.4, 0, 0), 0.014, .metal))
                for m in [-1.0, 1.0] {
                    p.append(Plan.rod(bar + V(m * 0.27, 0, 0), axle + V(m * 0.27, 0, 0), 0.016, .metal))
                    p.append(Plan.disc(axle + V(m * 0.27, 0, 0), axis: V(1, 0, 0), radius: 0.035, thickness: 0.06, .dark))
                    p.append(Plan.disc(bar + V(m * 0.34, 0, 0), axis: V(1, 0, 0), radius: 0.06, thickness: 0.03, .plate))
                }
            }
        }
        return (body.made(g, h, floor: 0), p)
    }
}

/// A rotary calf machine: the lifter sits with the legs almost straight, and the foot plate turns on
/// an axle in line with the ankles. The balls of the feet push the plate away and it turns under them.
struct CalfRotaryStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    static let hipHigh = 0.6, lean = 25.0, gripRadius = 0.016

    let body: Body3D
    let rest: MachineRest
    let grips: [String: HandGrip]
    let ankleY: Double
    let half: Double
    let shin: V
    let kinds: [PropKind] = [.machine]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "rotary", let hip = body.head["femur.l"], let knee = body.head["shin.l"], let ankle = body.head["foot.l"],
              let r = body.grip("r", radius: Self.gripRadius), let l = body.grip("l", radius: Self.gripRadius) else { return nil }
        self.body = body
        rest = MachineRest(body, hip: V(0, 0, Self.hipHigh), lean: Self.lean)
        grips = ["r": r, "l": l]
        half = hip.x + 0.015
        let bend = guide.keyframes.first?.pose.angles["kneeFlex"] ?? 20
        ankleY = -Body3D.span((hip - knee).length, (knee - ankle).length, bend: bend)
        shin = ankle - knee
        let z = Self.hipHigh
        var p = [rest.backPad(from: -0.12, to: 0.6), Plan.box(V(0, -0.1, z - MachineFit.seat - 0.035), (0.42, 0.42, 0.07), .pad),
                 Plan.box(V(0, -0.05, (z - 0.16) / 2), (0.1, 0.1, z - 0.16), .metal),
                 Plan.box(V(0, ankleY / 2 + 0.1, 0.025), (0.09, -ankleY + 0.6, 0.05), .metal)]
        let high = rest.behind(0.3, 0.1)
        p.append(Plan.box(V(0, high.y, high.z / 2), (0.08, 0.08, high.z), .metal))
        p.append(Plan.box(V(0, high.y, 0.025), (0.5, 0.08, 0.05), .metal))
        // The posts of the plate's axle, in line with the ankles.
        for x in [-0.27, 0.27] {
            p.append(Plan.box(V(x, ankleY, z / 2 + 0.02), (0.05, 0.1, z + 0.04), .metal))
        }
        p.append(Plan.box(V(0, ankleY, 0.025), (0.62, 0.09, 0.05), .metal))
        // The frame of the weight stack. The plates move with the foot plate, so `frame` draws them.
        p += stackFrame(y: ankleY - 0.55, height: 1.35).filter { $0.finish != .plate }
        p.append(Plan.rod(V(0.23, ankleY, z), V(Self.crankX, ankleY, z), 0.02, .metal))
        for m in [-1.0, 1.0] {
            let at = Self.handle(m)
            p.append(Plan.rod(at - V(0, 0.07, 0), at + V(0, 0.07, 0), Self.gripRadius, .dark))
            p.append(Plan.rod(at + V(0, 0.06, 0), V(m * 0.2, 0.06, z - 0.16), 0.014, .metal))
        }
        fixed = p
    }

    static func handle(_ side: Double) -> V { V(side * 0.31, 0.0, hipHigh - 0.05) }

    /// The crank on the axle outside the left post, and the farthest tilt of the foot plate toward the shins.
    static let crankX = 0.33, crank = 0.14, fullTilt = 120.0

    /// The crank, its cable over the pulley, and the weights that it lifts when the toes push away.
    func stack(_ tilt: Double) -> [PropPiece] {
        let axle = V(Self.crankX, ankleY, Self.hipHigh), y: Double = ankleY - 0.55, pulley = V(0, y + 0.055, 1.35 - 0.075)
        func end(_ tilt: Double) -> V { axle + M.x(80 - tilt) * V(0, -1, 0) * Self.crank }
        let at = end(tilt)
        let rise: Double = max(0, (pulley - at).length - (pulley - end(Self.fullTilt)).length)
        let low: Double = 0.05 + rise
        return [Plan.rod(axle, at, 0.014, .metal), Plan.rod(at, pulley, 0.004, .cable),
                Plan.box(V(0, y, low + 0.16), (0.26, 0.1, 0.32), .plate),
                Plan.rod(V(0, y, low + 0.32), V(0, y, 1.29), 0.004, .cable)]
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let dorsi = pose.angles["ankleDorsi"] ?? 0
        var pose = pose
        pose.scapula = nil
        var (g, h) = rest.settle(pose)
        let root = h["pelvis"] ?? V(0, 0, Self.hipHigh)
        var tilt = 90.0, sole = V(0, 0, 0), face = V(0, 1, 0), along = V(0, 0, 1)
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let print = body.footprint(s, x: 0, y: 0, turnout: 5) else { continue }
            let ankle = V(-m * half, ankleY + (pose.angles["kneeFlex"] ?? 0 > 40 ? 0.12 : 0), Self.hipHigh)
            // The toes point up when the ankle is square; the plate turns the foot about the ankle.
            for _ in 0..<8 {
                let foot = M.x(-tilt) * print.turn
                body.plant(s, ankle: ankle, foot: foot, pole: V(0, 0, 1), &g, h)
                let made = body.place(g, root: root)
                let miss = dorsi - CalfStance.dorsi(body, s, g, made)
                tilt += miss
                if abs(miss) < 0.03 { break }
            }
            if let ball = body.head["toes.\(s)"], let a = body.head["foot.\(s)"] {
                let foot = M.x(-tilt) * print.turn
                g["foot.\(s)"] = foot
                g["toes.\(s)"] = foot
                sole = sole + (ankle + foot * (ball - a)) * 0.5
            }
        }
        along = M.x(-tilt) * V(0, -1, 0)
        face = M.x(-tilt) * V(0, 0, -1)
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let grip = grips[s] else { continue }
            body.hold(s, grip, at: Self.handle(-m), across: V(0, 1, 0), pole: V(-m * 0.5, 1, 0), &g, h)
        }
        h = body.place(g, root: root)
        // The plate under the balls of the feet, on two arms from the axle.
        let plate = V(0, sole.y, sole.z) + face * (0.018 + 0.015) + along * 0.045
        var p = [Plan.box(plate, (0.42, 0.16, 0.03), z: face, .dark)] + stack(tilt)
        for m in [-1.0, 1.0] {
            let axle = V(m * 0.23, ankleY, Self.hipHigh)
            p.append(Plan.rod(axle, V(m * 0.23, plate.y, plate.z), 0.018, .metal))
            p.append(Plan.rod(axle - V(0.05, 0, 0), axle + V(0.05, 0, 0), 0.03, .dark))
            p.append(Plan.rod(V(m * 0.23, plate.y, plate.z), V(m * 0.19, plate.y, plate.z), 0.018, .metal))
        }
        return (body.made(g, h, floor: 0), p)
    }
}

import Foundation

/// How a standing calf raise is set up: what is under the balls of the feet, what the lifter
/// carries and what the hands hold for balance. The subtype of the exercise gives it.
struct CalfSetup: Sendable {
    enum Surface: Sendable { case floor, step, stairs, dumbbell }
    /// What the hands hold that does not move.
    enum Support: Sendable { case none, rail, chair, handRail, post, straps, chest }
    enum Load: Sendable, Equatable {
        case squat(LegLoad)
        /// A dumbbell in the hand on the side of the leg that works.
        case oneDumbbell
        case kettlebells
        /// A straight bar on a low cable in front.
        case cable
        /// A band from under the balls of the feet to the hands, which hang at the sides.
        case lowBand
    }

    var surface = Surface.step
    var support = Support.none
    var load = Load.squat(.free)
    var single = false
    var smith = false
    /// How much wider than the hips each foot stands.
    var wide = 0.0
    /// How much farther than normal the chair stands.
    var away = 0.0

    static let all: [String: CalfSetup] = [
        "step": CalfSetup(),
        "floor": CalfSetup(surface: .floor),
        "support": CalfSetup(support: .rail),
        "chair": CalfSetup(support: .chair),
        "stairs": CalfSetup(surface: .stairs, support: .handRail),
        "stairs-single": CalfSetup(surface: .stairs, support: .handRail, single: true),
        "single": CalfSetup(support: .rail, single: true),
        "single-floor": CalfSetup(surface: .floor, support: .chair, single: true),
        "single-balance": CalfSetup(surface: .floor, single: true),
        "barbell": CalfSetup(load: .squat(.back)),
        "barbell-floor": CalfSetup(surface: .floor, load: .squat(.back)),
        "dumbbell": CalfSetup(load: .squat(.sides)),
        "dumbbell-single": CalfSetup(support: .post, load: .oneDumbbell, single: true),
        "on-dumbbell": CalfSetup(surface: .dumbbell, support: .post, single: true),
        "kettlebell": CalfSetup(load: .kettlebells),
        "cable": CalfSetup(load: .cable),
        "cable-single": CalfSetup(load: .cable, single: true),
        "band": CalfSetup(surface: .floor, load: .squat(.band)),
        "band-step": CalfSetup(load: .lowBand),
        "band-single": CalfSetup(surface: .floor, load: .squat(.band), single: true),
        "smith": CalfSetup(load: .squat(.back), smith: true),
        "smith-single": CalfSetup(surface: .floor, load: .squat(.back), single: true, smith: true),
        "bent-knee": CalfSetup(support: .chair, away: 0.1),
        "bent-knee-alternate": CalfSetup(support: .chair, away: 0.1),
        "bent-knee-barbell": CalfSetup(load: .squat(.back)),
        "hold": CalfSetup(support: .rail),
        "pulse": CalfSetup(surface: .floor),
        "suspension": CalfSetup(surface: .floor, support: .straps),
        "rocking": CalfSetup(surface: .floor, load: .squat(.back)),
        "squat-hold": CalfSetup(surface: .floor, support: .chest, wide: 0.12),
        "squat-hold-dumbbell": CalfSetup(surface: .floor, load: .squat(.goblet(kettlebell: false)), wide: 0.12),
        "goblet-squat": CalfSetup(surface: .floor, load: .squat(.goblet(kettlebell: false)), wide: 0.07),
        "kettlebell-squat": CalfSetup(surface: .floor, load: .squat(.racked(kettlebell: true, single: false)), wide: 0.07),
        "heel-drop": CalfSetup(support: .rail),
    ]
}

/// A calf raise on the feet. The balls of the feet stay in one place, on the edge of a step with
/// the heels free or on the floor. The heels go down and up as far as the keyframes point the
/// ankles, the toes stay flat, and the weight stays over the balls of the feet. On one leg the
/// right foot stands and the left foot is held up behind.
struct CalfStandStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    static let railX = 0.62, bandRadius = 0.007
    /// Where the hands find each support, from the balls of the feet and the surface.
    static let railAt = V(0, -0.36, 1.07), postAt = V(0.3, -0.3, 1.1)
    /// The top of a chair back: closer when a step makes the lifter taller.
    /// The chair back: a little farther away where the knees bend and go forward.
    static func chairAt(_ top: Double, away: Double = 0) -> V { (top > 0 ? V(0, -0.23, 1.03) : V(0, -0.34, 0.95)) - V(0, away, 0) }
    static let handRailAt = V(0.4, -0.22, 0.98)
    static let pulleyAt = V(0, -0.5, 0.14)
    /// How far the middle of a flat foot is behind its ball.
    static let midFoot = 0.054

    let body: Body3D
    let setup: CalfSetup
    let stance: CalfStance
    let feet: [LegFootprint]
    let grips: [String: HandGrip]
    /// The height of what the feet stand on.
    let top: Double
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        // The plain raise stands on a step. Keyframes that give the heel height stand on the floor.
        let plain = guide.keyframes.first?.pose.angles["heelUp"] == nil ? "step" : "floor"
        guard let setup = CalfSetup.all[guide.subtypeID ?? plain], let hip = body.head["femur.l"] else { return nil }
        self.body = body
        self.setup = setup
        stance = CalfStance(body: body)
        switch setup.surface {
        case .floor: top = 0
        case .step: top = CalfGear.step
        case .stairs: top = CalfGear.riser
        case .dumbbell: top = 0.06 + LegWeights.dumbbellGrip
        }
        let out = guide.keyframes.first?.pose.angles["toeOut"] ?? 6
        let sides = setup.single ? [("r", -0.02)] : [("r", -(hip.x + 0.01 + setup.wide)), ("l", hip.x + 0.01 + setup.wide)]
        var prints: [LegFootprint] = []
        for (s, x) in sides {
            // The ball of the foot is at y = 0 whichever way the toes point.
            guard let trial = body.footprint(s, x: x, y: 0, turnout: out, floor: top),
                  let print = body.footprint(s, x: x, y: -trial.ball.y, turnout: out, floor: top) else { return nil }
            prints.append(print)
        }
        feet = prints

        let square = V(0, 0, top)
        var pieces: [PropPiece] = [], kinds: [PropKind] = []
        switch setup.surface {
        case .floor: break
        case .step:
            pieces += CalfGear.block(0)
            kinds.append(.step)
        case .stairs:
            pieces += CalfGear.stairs(0)
            kinds.append(.step)
        case .dumbbell:
            let x = prints[0].ball.x
            pieces += LegWeights.dumbbell(V(x, 0, 0.06), along: V(1, 0, 0))
            kinds.append(.dumbbell)
        }
        var radius = LegWeights.dumbbellGrip
        switch setup.support {
        case .none: break
        case .rail:
            pieces += CalfGear.rail(square + Self.railAt)
            radius = CalfGear.railRadius
        case .chair:
            pieces += CalfGear.chair(Self.chairAt(top, away: setup.away))
            radius = CalfGear.railRadius
        case .handRail:
            pieces += CalfGear.handRail(square + Self.handRailAt)
            radius = CalfGear.railRadius
        case .post:
            pieces += CalfGear.post(V(Self.postAt.x, Self.postAt.y, 0))
            radius = 0.022
        case .straps:
            pieces += Self.strapFrame()
            kinds.append(.suspension)
        case .chest: break
        }
        if setup.smith { pieces += MachineSmithStaging.rails(x: Self.railX, y: Self.barY) }
        if setup.load == .cable { pieces += SquatGear.tower(Self.pulleyAt, band: false) }
        fixed = pieces

        var grips: [String: HandGrip]?
        if case .squat(let load) = setup.load {
            grips = load.grips(body)
            kinds += load.kinds
        }
        if grips == nil {
            let bar = setup.load == .cable
            let r = bar ? LegWeights.barRadius : setup.load == .kettlebells ? LegLoad.hornRadius : LegWeights.dumbbellGrip
            guard let a = body.grip("r", radius: r, square: bar ? 0.6 : 0), let b = body.grip("l", radius: r, square: bar ? 0.6 : 0)
            else { return nil }
            grips = ["r": a, "l": b]
            switch setup.load {
            case .oneDumbbell: kinds.append(.dumbbell)
            case .kettlebells: kinds.append(.kettlebell)
            case .cable: kinds.append(.cable)
            default: kinds.append(.band)
            }
        }
        if setup.support != .none, setup.support != .straps, setup.support != .chest {
            // The hands that hold the support close to its size.
            for s in ["r", "l"] where s == "l" || setup.support == .rail || setup.support == .chair {
                grips?[s] = body.grip(s, radius: radius, square: setup.support == .post ? 1.6 : 0.6)
            }
        }
        guard let grips else { return nil }
        self.grips = grips
        if setup.smith { kinds = [.smith] }
        self.kinds = kinds
    }

    /// Where the bar of a Smith machine runs, behind the balls of the feet.
    static let barY = 0.03

    /// How far in front of the balls of the feet the straps let the weight go, where they hang
    /// from behind the lifter, and the handles from the middle of the shoulders.
    static let strapLean = 0.09, strapAnchor = V(0.42, 1.25, 2.3), strapHandle = V(0.27, -0.24, -0.27)
    static func strapFrame() -> [PropPiece] {
        let a = strapAnchor
        var p = [Plan.rod(V(-0.6, a.y, a.z + 0.03), V(0.6, a.y, a.z + 0.03), 0.025, .metal)]
        for x in [-0.6, 0.6] { p.append(Plan.rod(V(x, a.y, 0), V(x, a.y, a.z + 0.05), 0.03, .metal)) }
        return p
    }

    /// The legs that the pose asks for.
    func legs(_ pose: JointPose) -> [CalfStance.Leg] {
        let a = pose.angles
        return feet.map { print in
            func own(_ key: String) -> Double? { print.side == "l" ? a[key + "L"] ?? a[key] : a[key] }
            var leg = CalfStance.Leg(print: print, dorsi: own("ankleDorsi") ?? 0, knee: own("kneeFlex") ?? 0, floor: top == 0)
            leg.tilt = own("heelUp")
            leg.roll = own("ankleEv") ?? 0
            leg.toesUp = own("toesUp") ?? 0
            leg.out = a["kneeOut"] ?? a["toeOut"] ?? leg.out
            return leg
        }
    }

    /// The body, what the hands hold, and how far each foot is tilted.
    func solve(_ pose: JointPose) -> (frame: BodyFrame, held: [V], g: [String: M], h: [String: V]) {
        var pose = pose
        if case .squat(let load) = setup.load { load.ready(&pose) }
        if setup.load != .squat(.free) || setup.support != .none { pose.scapula = pose.scapula ?? nil }
        // The leg that does not stand is bent, its foot up behind.
        if setup.single { pose.angles.merge(["kneeFlexL": 70, "hipFlexL": setup.load == .squat(.band) ? -14 : 4, "ankleDorsiL": -10]) { $1 } }
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        var carried: (at: V, mass: Double)?
        let shoulders: V = ((rel["humerus.r"] ?? V(0, 0, 0)) + (rel["humerus.l"] ?? V(0, 0, 0))) * 0.5
        switch setup.load {
        case .squat(let load): carried = load.load(g, rel)
        case .kettlebells: carried = (shoulders + V(0, 0, -0.6), 0.4)
        case .oneDumbbell: carried = (shoulders + V(0, 0, -0.58), 0.2)
        case .cable: carried = (shoulders + V(0, -0.16, -0.56), 0.4)
        case .lowBand: carried = nil
        }
        let legs = legs(pose)
        let place: CalfStance.Place
        if setup.smith {
            place = .rail(point: LegLoad.onBack, y: Self.barY)
        } else {
            // With one heel up and the other foot flat, the flat foot keeps the weight back.
            // On the floor the weight goes from the middle of the feet to the balls as the heels
            // leave the floor. At the top it is a little in front of the joint, toward the toes.
            let rise: [Double] = legs.map { (leg: CalfStance.Leg) -> Double in leg.tilt ?? -leg.dorsi }
            let up: Double = top == 0 ? rise.min() ?? 0 : rise.reduce(0, +) / Double(max(1, legs.count))
            let flat: Double = top == 0 ? 1 - min(1, max(0, up / 14)) : 0
            // With the toes up the weight goes back toward the heels. Straps let the body lean forward.
            let toes: Double = legs.map(\.toesUp).min() ?? 0
            let back: Double = 0.075 * min(1, toes / 14)
            let lean: Double = setup.support == .straps ? Self.strapLean : 0
            let ahead: Double = 0.012 * min(1, max(0, up / 30))
            let point: Double = Self.midFoot * flat - ahead + back - lean
            place = .balanced(point)
        }
        var h = stance.stand(&g, on: legs, place: place, load: carried).h
        let root = h["pelvis"] ?? V(0, 0, 0)
        var held: [V] = []
        if case .squat(let load) = setup.load {
            held = load.take(body, grips, at: carried.map { root + $0.at }, &g, h)
        } else {
            held = take(&g, h)
        }
        support(&g, h)
        if setup.load == .squat(.free), setup.support == .none {
            for s in ["r", "l"] { body.clearArm(s, &g, h) }
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), held, g, h)
    }

    /// Closes the hands on weights and bands that hang from straight arms.
    private func take(_ g: inout [String: M], _ h: [String: V]) -> [V] {
        var held: [V] = []
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            if setup.load == .oneDumbbell, s == "l" { continue }
            guard let grip = grips[s], let shoulder = h["humerus.\(s)"], let hip = h["femur.\(s)"] else { continue }
            if setup.load == .cable {
                // The straight arms are in line with the cable.
                let x = -m * 0.19, reach = body.reach(s, grip, bend: 5)
                let line = V(0, Self.pulleyAt.y - shoulder.y, Self.pulleyAt.z - shoulder.z).unit
                let side = x - shoulder.x
                let point = V(x, shoulder.y, shoulder.z) + line * max(0.04, reach * reach - side * side).squareRoot()
                body.hold(s, grip, at: point, across: V(-m, 0, 0), pole: V(-m * 0.6, 1, 0), &g, h)
                held.append(point)
                continue
            }
            let mid = h["pelvis"]?.x ?? 0
            let x = mid - m * max(abs(shoulder.x - mid) + 0.12, abs(hip.x - mid) + 0.225)
            let reach = body.reach(s, grip, bend: 10), dx = x - shoulder.x
            let point = V(x, shoulder.y, shoulder.z - max(0.04, reach * reach - dx * dx).squareRoot())
            body.hold(s, grip, at: point, across: V(0, 1, 0), pole: V(-m * 0.3, 1, 0), &g, h)
            held.append(point)
        }
        return held
    }

    /// Puts the hands on what stands beside or in front of the lifter.
    private func support(_ g: inout [String: M], _ h: [String: V]) {
        let base = V(0, 0, top)
        switch setup.support {
        case .none: break
        case .rail, .chair:
            let at = setup.support == .rail ? base + Self.railAt : Self.chairAt(top, away: setup.away)
            let half = setup.support == .rail ? 0.22 : 0.15
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                guard let grip = grips[s] else { continue }
                body.hold(s, grip, at: at + V(-m * half, 0, 0), across: V(-m, 0, 0), pole: V(-m * 0.7, 0.6, -1), &g, h)
            }
        case .handRail:
            guard let grip = grips["l"] else { return }
            body.hold("l", grip, at: base + Self.handRailAt, across: CalfGear.slope * -1, pole: V(0.4, 1, -0.4), &g, h)
            body.clearArm("r", &g, h)
        case .post:
            guard let grip = grips["l"] else { return }
            body.hold("l", grip, at: Self.postAt + base, across: V(0, 0, -1), pole: V(0.6, 0.4, -1), &g, h)
            if setup.load == .squat(.free) { body.clearArm("r", &g, h) }
        case .straps:
            guard let r = h["humerus.r"], let l = h["humerus.l"] else { return }
            let mid = (r + l) * 0.5
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                guard let grip = grips[s] else { continue }
                body.hold(s, grip, at: mid + V(-m * Self.strapHandle.x, Self.strapHandle.y, Self.strapHandle.z), across: V(-m, 0, 0),
                          pole: V(-m * 0.15, 0.6, -1), &g, h)
            }
        case .chest:
            // Hands together in front of the chest, palms facing, elbows down and out.
            guard let neck = h["neck"], let thorax = g["thorax"] else { return }
            let along = thorax * V(0, -0.75, -0.66), up = thorax * V(0, -0.66, 0.75)
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                guard let grip = grips[s] else { continue }
                body.clasp(s, grip, at: neck + thorax * V(-m * 0.016, -0.23, -0.16), across: along, fingers: up,
                           pole: thorax * V(-m, 0, -0.8), &g, h)
                if let hand = g["hand.\(s)"] { for (bone, _) in grip.turns { g[bone] = hand } }
            }
        }
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, held, _, _) = solve(pose)
        var p: [PropPiece] = []
        switch setup.load {
        case .squat(let load):
            p = load.props(held)
            if setup.smith, let bar = held.first {
                for m in [-1.0, 1.0] {
                    p.append(Plan.rod(V(m * Self.railX, bar.y, bar.z - 0.07), V(m * Self.railX, bar.y, bar.z + 0.07), 0.032, .dark))
                }
            }
            if load == .band { p += band(to: held, frame) }
            if setup.support == .straps {
                for m in [1.0, -1.0] {
                    guard let r = frame.heads["humerus.r"], let l = frame.heads["humerus.l"] else { continue }
                    let hand = (V(r) + V(l)) * 0.5 + V(-m * Self.strapHandle.x, Self.strapHandle.y, Self.strapHandle.z)
                    let end = V(-m * Self.strapAnchor.x, Self.strapAnchor.y, Self.strapAnchor.z)
                    let eye = hand + (end - hand).unit * 0.1
                    p.append(Plan.rod(hand - V(0.065, 0, 0), hand + V(0.065, 0, 0), 0.016, .dark))
                    p.append(Plan.rod(hand - V(0.065, 0, 0), eye, 0.006, .dark))
                    p.append(Plan.rod(hand + V(0.065, 0, 0), eye, 0.006, .dark))
                    p.append(Plan.rod(eye, end, 0.01, .dark))
                }
            }
        case .oneDumbbell: p = held.flatMap { LegWeights.dumbbell($0, along: V(0, 1, 0)) }
        case .kettlebells:
            p = held.flatMap { Plan.kettlebell(handle: $0, across: V(0, 1, 0), half: 0.06, toward: V(0, 0, -1)) }
        case .cable:
            guard held.count == 2 else { break }
            let mid = (held[0] + held[1]) * 0.5, eye = mid + (Self.pulleyAt - mid).unit * 0.05
            p = [Plan.rod(mid - V(0.27, 0, 0), mid + V(0.27, 0, 0), LegWeights.barRadius, .metal),
                 Plan.ball(eye, 0.016, .metal), Plan.rod(mid, eye, 0.008, .metal), Plan.rod(eye, Self.pulleyAt, 0.005, .cable)]
        case .lowBand:
            p = held.map { Plan.rod($0 - V(0, 0.06, 0), $0 + V(0, 0.06, 0), 0.014, .dark) } + band(to: held, frame)
        }
        return (frame, p)
    }

    /// The band: flat under the balls of the feet, then from the outside of each foot to the hand on that side.
    /// It is tight, but it goes round the outside of the leg and not through it.
    private func band(to held: [V], _ frame: BodyFrame) -> [PropPiece] {
        guard held.count == 2, let a = feet.first?.ball.x, let b = feet.last?.ball.x else { return [] }
        let z = top + Self.bandRadius
        let r = V(min(a, b) - 0.055, 0, z), l = V(max(a, b) + 0.055, 0, z)
        var pieces = [Plan.rod(r, l, Self.bandRadius, .accent)]
        for (s, m, foot, hand) in [("r", 1.0, r, held[0]), ("l", -1.0, l, held[1])] {
            let path: [V] = Self.outside(s, m, from: foot, to: hand, frame)
            pieces += path.dropLast().map { Plan.ball($0, Self.bandRadius, .accent) }
            pieces += zip(path, path.dropFirst()).map { Plan.rod($0, $1, Self.bandRadius, .accent) }
        }
        return pieces
    }

    /// The corners of the shortest line from `a` to `b` that stays outside the leg of side `s`.
    private static func outside(_ s: String, _ m: Double, from a: V, to b: V, _ frame: BodyFrame) -> [V] {
        guard let f = frame.heads["femur.\(s)"], let k = frame.heads["shin.\(s)"], let t = frame.heads["foot.\(s)"] else { return [a, b] }
        let hip = V(f), knee = V(k), ankle = V(t)
        // The radius of the skin at the hip, the knee and the ankle, with the band. The calf is thicker.
        let parts: [(V, V, Double, Double, Double)] = [(hip, knee, 0.125, 0.115, 0.085), (knee, ankle, 0.085, 0.075, 0.05)]
        let count = 16
        var points: [V] = []
        for i in 0...count {
            let share: Double = Double(i) / Double(count)
            let p: V = a + (b - a) * share
            var out = 0.0
            for (from, to, r0, r1, r2) in parts where i > 0 && i < count {
                let d: V = to - from
                for step in 0...20 {
                    let u: Double = Double(step) / 20
                    let radius: Double = u < 0.5 ? r0 + (r1 - r0) * u * 2 : r1 + (r2 - r1) * (u * 2 - 1)
                    let c: V = from + d * u
                    let dy: Double = p.y - c.y, dz: Double = p.z - c.z
                    let left: Double = radius * radius - dy * dy - dz * dz
                    if left > 0 { out = max(out, m * (p.x - c.x) + left.squareRoot()) }
                }
            }
            points.append(p + V(-m * out, 0, 0))
        }
        // Tight: only the corners that hold the band out stay.
        func far(_ p: V) -> Double { -m * p.x }
        var path: [V] = []
        for p in points {
            while path.count > 1 {
                let u = path[path.count - 2], v = path[path.count - 1]
                let share: Double = (v.z - u.z) / max(1e-6, p.z - u.z)
                guard far(v) <= far(u) + (far(p) - far(u)) * share + 1e-6 else { break }
                path.removeLast()
            }
            path.append(p)
        }
        return path
    }
}

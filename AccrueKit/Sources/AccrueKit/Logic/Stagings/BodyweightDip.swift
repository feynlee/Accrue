import Foundation

// MARK: - Dip on parallel bars

/// A dip between two parallel bars. The hands never move: each is closed on its bar with the
/// wrist over it, and the body is carried between the bars with its weight over the hands, so
/// it leans forward as it sinks. How deep it sinks is the elbow bend the keyframes give, which
/// keeps the "too deep" and "shrug" mistakes showing.
struct DipStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// A band from bar to bar that carries part of the weight: the shins lie on it with the
    /// knees bent, or the right foot stands in it with the leg long.
    enum Band: Sendable { case shins, foot }

    static let barHeight = 1.2, halfWidth = 0.27, barRadius = 0.019
    /// High bars leave room for long legs under them.
    static let highBars = 1.42
    /// The shoulders never sink closer to the bars than this, however deep the elbows are asked to
    /// bend. No correct dip comes near it; the "too deep" mistake does.
    static let lowest = 0.1
    /// Where the band is tied: behind the hands for the shins, in front of them for the foot.
    static let tie = (shins: 0.13, foot: -0.1)
    /// How far from the middle of the shin the middle of a band lies that carries it, a hand below the knee.
    static let onShin = 0.074

    let body: Body3D
    let grips: [String: HandGrip]
    let kinds: [PropKind]
    let fixed: [PropPiece]
    /// A plate hung from a belt, for the weighted dips.
    let loaded: Bool
    let band: Band?
    /// Half the distance between the bars: wider than the standard for a wide-grip dip.
    let half: Double
    let height: Double

    init?(_ guide: HowToGuide, _ body: Body3D, band: Band? = nil) {
        // The bars run front to back and the forearms lean out to them: the bar lies at a slant in the palm.
        let square = body.slant(12, from: 0)
        guard let r = body.grip("r", radius: Self.barRadius, square: square), let l = body.grip("l", radius: Self.barRadius, square: square) else { return nil }
        self.body = body
        self.band = band
        kinds = band == nil ? [.dipBars] : [.dipBars, .band]
        grips = ["r": r, "l": l]
        let name = guide.exerciseName
        loaded = guide.equipment == "weighted" || name.contains("weighted")
        let half = name.contains("wide") ? Self.halfWidth + 0.07 : Self.halfWidth
        self.half = half
        let z = name.contains("high") || band == .foot ? Self.highBars : Self.barHeight
        height = z
        var p: [PropPiece] = []
        // Each bar on two uprights, on a runner along the floor; a brace joins the two at the back.
        // The uprights of a cage go up past the head and carry its pull-up bar.
        let front = -0.42, back = 0.4, cage = name.contains("cage")
        for x in [-half, half] {
            p.append(Plan.rod(V(x, front, z), V(x, back, z), Self.barRadius, .metal))
            for y in [front, back] { p.append(Plan.ball(V(x, y, z), Self.barRadius, .metal)) }
            for y in [front + 0.07, back - 0.07] {
                let top = cage && y > 0 ? 2.25 : z - Self.barRadius * 0.5
                p.append(Plan.box(V(x, y, top / 2), (0.05, 0.05, top), .metal))
            }
            p.append(Plan.box(V(x, (front + back) / 2, 0.02), (0.07, back - front + 0.1, 0.04), .metal))
        }
        p.append(Plan.box(V(0, back - 0.07, 0.02), (2 * half, 0.07, 0.04), .metal))
        if cage { p.append(Plan.rod(V(-half - 0.3, back - 0.07, 2.25), V(half + 0.3, back - 0.07, 2.25), 0.016, .metal)) }
        fixed = p
    }

    func hold(_ s: String) -> V { V(s == "r" ? -half : half, 0, height) }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = pose
        if height == Self.highBars {
            // Long legs hang from the hips, a little behind the body as the trunk leans.
            let trunk = pose.angles["trunk"] ?? 0
            pose.angles["kneeFlex"] = 4
            pose.angles["hipFlex"] = trunk + (band == .foot ? 4 : -0.7 * max(0, trunk))
            if band == .foot {
                // The other leg goes behind the band.
                pose.angles["hipFlexL"] = (pose.angles["trunk"] ?? 0) - 14
                pose.angles["kneeFlexL"] = 45
            }
        }
        var g = body.rotations(pose)
        let root = DipKit.root(body, g, grips: grips, at: ["r": hold("r"), "l": hold("l")],
                               bend: DipKit.bend(pose), lowest: Self.lowest)
        var h = body.place(g, root: root)
        if band == .foot, let hip = h["femur.r"], let ankle = h["foot.r"] {
            // The foot in the band comes under the middle of the body.
            let y = ankle.y - hip.y, z = ankle.z - hip.z, x = 0.02 + hip.x
            body.plant("r", ankle: V(-0.02, ankle.y, hip.z - max(0, y * y + z * z - x * x).squareRoot()), foot: .identity, pole: V(0, -1, 0), &g, h)
        }
        for s in ["r", "l"] {
            guard let grip = grips[s] else { continue }
            body.hold(s, grip, at: hold(s), across: V(0, 1, 0), pole: DipKit.pole(s, pose), &g, h)
        }
        h = body.place(g, root: root)
        var props = loaded ? DipKit.beltPlate(body, g, h) : []
        if let band { props += bandPieces(band, g, h) }
        return (body.made(g, h, floor: 0), props)
    }

    /// The band: round each bar behind the hand, down past the outside of the legs, and under
    /// the shins near the knees or under the middle of the right foot.
    func bandPieces(_ band: Band, _ g: [String: M], _ h: [String: V]) -> [PropPiece] {
        var low: [V] = []
        for s in ["r", "l"] {
            let m = s == "r" ? 1.0 : -1.0
            guard let knee = h["shin.\(s)"], let ankle = h["foot.\(s)"] else { return [] }
            switch band {
            case .shins:
                // Under the front of the shin, a hand below the knee, and round its outside.
                let line = (ankle - knee).unit
                let under = line.cross(V(1, 0, 0)).unit
                let down = under.z < 0 ? under : under * -1
                let c = knee + line * 0.1
                // On the skin all the way round, not straight through the corner.
                for a in [0.0, 30, 60, 90] {
                    let out: Double = cos(a * .pi / 180) * Self.onShin, under: Double = sin(a * .pi / 180) * Self.onShin
                    low.append(c + V(-m * out, 0, 0) + down * under)
                }
            case .foot:
                let foot = g["foot.\(s)"] ?? .identity
                let sole = ankle + foot * V(0, -0.06, -(body.ankleHeight + BandKit.radius))
                guard s == "r" else { continue }
                low = [sole + foot * V(-0.055, 0, 0.012), sole + foot * V(-0.045, 0, 0), sole + foot * V(0.055, 0, 0.012), sole + foot * V(0.045, 0, 0)]
            }
        }
        guard low.count >= 4 else { return [] }
        let tie = band == .shins ? Self.tie.shins : Self.tie.foot
        let r = hold("r") + V(0, tie, 0), l = hold("l") + V(0, tie, 0)
        let half = low.count / 2, bar = V(0, 0, -Self.barRadius)
        var way: [V] = [r + bar]
        way += low[..<half]
        way += low[half...].reversed()
        way.append(l + bar)
        var p = BandKit.pieces(way)
        for at in [r, l] { p.append(Plan.disc(at, axis: V(0, 1, 0), radius: Self.barRadius + 0.006, thickness: 0.035, .accent)) }
        return p
    }
}

// MARK: - Bench dip

/// A dip off the edge of a bench: the hands on the edge behind the hips with the fingers over
/// it, the heels on the floor (or on a second bench), and the hips sliding down and up just in
/// front of the bench as the elbows bend back.
struct BenchDipStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// Where the feet rest.
    enum Feet: Sendable { case heels, flat, raised }

    static let top = 0.44, depth = 0.3
    /// Half the distance between the hands: on one bench, and on the ends of a bench at each side.
    static let halfHands = 0.21, halfApart = 0.26
    /// How far the hips are in front of the bench's edge with straight arms and at the bottom. The
    /// legs stay long and the heels stay in place, so the hips glide: back to the edge as they sink
    /// toward the heels' height, forward when the heels are as high as the hands.
    static func hipsOut(_ feet: Feet) -> (top: Double, bottom: Double) {
        switch feet {
        case .heels: (0.185, 0.145)
        case .raised: (0.14, 0.195)
        case .flat: (0.16, 0.16)
        }
    }
    static let hipsLowest = 0.19
    /// Between two benches or chairs the hands are beside the hips: this much less far out.
    static let hipsBetween = 0.04

    let body: Body3D
    let hands: [String: HandPress]
    let kinds: [PropKind]
    let fixed: [PropPiece]
    let feet: Feet
    let ankles: [String: V]
    let foot: M
    /// What lies on the lap, if anything.
    let load: PropKind?

    /// Each hand on the end of a bench of its own, the hips between the two.
    let apart: Bool
    /// The elbow bend at the top and at the bottom of the loop.
    let bend: (top: Double, bottom: Double)

    /// How far in front of the edge the hips are with the elbows bent by `now`.
    static func out(_ now: Double, _ bend: (top: Double, bottom: Double), _ feet: Feet, apart: Bool) -> Double {
        let out = hipsOut(feet), u = min(1, max(0, (now - bend.top) / (bend.bottom - bend.top)))
        return out.top + (out.bottom - out.top) * u - (apart ? hipsBetween : 0)
    }

    init?(_ guide: HowToGuide, _ body: Body3D, feet: Feet, apart: Bool = false, chairs: Bool = false) {
        guard let r = body.flatHand("r", curl: [78, 38, 15]), let l = body.flatHand("l", curl: [78, 38, 15]),
              let rHip = body.head["femur.r"] else { return nil }
        self.body = body
        self.feet = feet
        self.apart = apart
        let hands = ["r": r, "l": l]
        self.hands = hands
        load = guide.equipment == "dumbbell" ? .dumbbell : guide.equipment == "weighted" ? .plate : nil
        kinds = [.bench] + (load.map { [$0] } ?? [])

        var p = apart ? [-1.0, 1.0].flatMap { chairs ? Self.sideChair($0) : Self.sideBench($0) } : Self.bench(front: 0)
        // The hips with the arms straight and at the deepest that the loop takes them.
        func elbows(_ pose: JointPose) -> Double { pose.angles["elbowFlex"] ?? 0 }
        let poses = guide.keyframes.map(\.pose).sorted { elbows($0) < elbows($1) }
        guard let high = poses.first, let low = poses.last else { return nil }
        let bend = (top: elbows(high), bottom: max(elbows(low), elbows(high) + 1))
        self.bend = bend
        let hips = [high, low].map { pose in
            Self.root(pose, bend: elbows(pose), out: Self.out(elbows(pose), bend, feet, apart: apart), body: body, hands: hands, apart: apart)
        }
        // The feet go as far out as the legs reach all the way down and up without sliding.
        let toesUp: Double, ankleZ: Double, knee: Double
        switch feet {
        case .heels: (toesUp, ankleZ, knee) = (50, Self.heelLift(body, toesUp: 50), 8)
        case .raised: (toesUp, ankleZ, knee) = (50, Self.top + Self.heelLift(body, toesUp: 50), 8)
        case .flat: (toesUp, ankleZ, knee) = (0, body.ankleHeight, 75)
        }
        let leg = body.legSpan(bend: knee)
        let y = hips.map { $0.y - max(0.01, leg * leg - ($0.z - ankleZ) * ($0.z - ankleZ)).squareRoot() }.max() ?? -0.7
        ankles = ["r": V(rHip.x - 0.015, y, ankleZ), "l": V(-rHip.x + 0.015, y, ankleZ)]
        foot = M.x(-toesUp)
        if feet == .raised { p += Self.bench(front: y - Self.depth + 0.07) }
        fixed = p
    }

    /// A flat bench lying across behind the body, its front edge at `front`.
    static func bench(front: Double) -> [PropPiece] {
        var p = [Plan.box(V(0, front + depth / 2, top - 0.04), (1.1, depth, 0.08), .pad)]
        for x in [-0.43, 0.43] {
            p.append(Plan.box(V(x, front + depth / 2, (top - 0.08) / 2), (0.05, 0.24, top - 0.08), .metal))
        }
        return p
    }

    /// A flat bench that runs back from the hand of side `m`, its end at the hand.
    static func sideBench(_ m: Double) -> [PropPiece] {
        let x = m * (halfApart + 0.08)
        return [Plan.box(V(x, 0.55, top - 0.04), (0.28, 1.1, 0.08), .pad)] + [0.15, 0.95].flatMap { y in
            [Plan.box(V(x, y, (top - 0.08) / 2), (0.06, 0.06, top - 0.08), .metal), Plan.box(V(x, y, 0.02), (0.3, 0.06, 0.04), .metal)]
        }
    }

    /// A chair at the hand of side `m` that faces the same way as the body: the hand is on the
    /// front edge of its seat.
    static func sideChair(_ m: Double) -> [PropPiece] {
        let x = m * (halfApart + 0.16)
        var p = [Plan.box(V(x, 0.21, top - 0.02), (0.42, 0.42, 0.04), .wood)]
        for side in [-0.18, 0.18] {
            p.append(Plan.box(V(x + side, 0.04, (top - 0.04) / 2), (0.04, 0.04, top - 0.04), .wood))
            p.append(Plan.box(V(x + side, 0.4, 0.44), (0.04, 0.04, 0.88), .wood))
        }
        p.append(Plan.box(V(x, 0.4, 0.76), (0.34, 0.025, 0.2), .wood))
        return p
    }

    /// How high the ankle is when the foot rests on the back of its heel with the toes up.
    static func heelLift(_ body: Body3D, toesUp: Double) -> Double {
        let heel = M.x(-toesUp) * V(0, 0.03, -(body.ankleHeight - 0.036))
        return 0.046 - heel.z
    }

    /// The heel of the hand is on the bench, and the palm slopes down over the edge by `over` degrees: a wrist
    /// does not bend back much more than 90 degrees, and the arm leans over the hand at the top.
    /// `heel` is how far behind the edge the wrist joint is, and `sink` how far the edge gives way under the palm.
    static let over = 18.0, heel = 0.04, sink = 0.008
    static let fingers = V(0, -cos(over * .pi / 180), -sin(over * .pi / 180))
    static let normal = V(0, -sin(over * .pi / 180), cos(over * .pi / 180))

    /// Where the middle knuckle of each hand is: in front of the edge, so the fingers hang over it.
    static func knuckle(_ s: String, _ hand: HandPress, apart: Bool) -> V {
        let x = apart ? halfApart : halfHands
        return V(s == "r" ? -x : x, 0, top - sink) + fingers * (hand.knuckle.length - heel)
    }

    /// The pelvis for one pose with the elbows bent by `bend`: `out` in front of the edge, as
    /// high as the arms hold the shoulders over the hands.
    static func root(_ pose: JointPose, bend: Double, out: Double, body: Body3D, hands: [String: HandPress], apart: Bool) -> V {
        let g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let y = -out
        var sum = 0.0, n = 0.0
        for s in ["r", "l"] {
            guard let shoulder = rel["humerus.\(s)"], let hand = hands[s] else { continue }
            let wrist = body.pressWrist(hand, at: knuckle(s, hand, apart: apart), fingers: fingers, normal: normal)
            let reach = body.armSpan(s, bend: bend)
            let dx = wrist.x - shoulder.x, dy = wrist.y - (shoulder.y + y)
            sum += wrist.z + max(0, reach * reach - dx * dx - dy * dy).squareRoot() - shoulder.z
            n += 1
        }
        return V(0, y, max(hipsLowest, n > 0 ? sum / n : 0.5))
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var g = body.rotations(pose)
        let bend = min(125, max(4, pose.angles["elbowFlex"] ?? 0))
        let root = Self.root(pose, bend: bend, out: Self.out(bend, self.bend, feet, apart: apart), body: body, hands: hands, apart: apart)
        var h = body.place(g, root: root)
        for s in ["r", "l"] {
            guard let ankle = ankles[s] else { continue }
            body.plant(s, ankle: ankle, foot: foot, pole: V(0, -0.2, 1), &g, h)
        }
        // Elbows point straight back, and out only as far as the upper arms are held from the sides.
        let flare = tan(min(60, max(0, (pose.angles["shoulderAbd"] ?? 15) - 15)) * .pi / 180)
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let hand = hands[s] else { continue }
            body.press(s, hand, at: Self.knuckle(s, hand, apart: apart), fingers: Self.fingers, normal: Self.normal, pole: V(-m * flare, 1, 0.1), &g, h)
        }
        h = body.place(g, root: root)

        var props: [PropPiece] = []
        // A weight rests across the thighs, close to the hips.
        if let load, let hip = h["femur.r"], let knee = h["shin.r"] {
            let line = (knee - hip).unit
            let up = V(1, 0, 0).cross(line).unit * (line.y < 0 ? -1 : 1)
            // The more the thighs tip up, the further from the belly it has to lie.
            let tip = max(0, line.z), radius = load == .plate ? 0.125 : 0.06
            var along = min(0.36, radius + (load == .plate ? 0 : 0.035) + (0.14 + 0.16 * tip) / max(0.5, -line.y))
            // A chest that leans over the thighs (the "lean" picture) pushes it toward the knees.
            if let low = h["pelvis"], let high = h["thorax"] {
                let c = (high - low).unit.dot(line), s = max(0.3, (1 - c * c).squareRoot())
                let (clear, lift) = load == .plate ? (0.29, 0.105) : (0.225, 0.15)
                along = max(along, min(0.5, (clear + lift * c) / s))
            }
            let lap = V(0, hip.y, hip.z) + line * along
            // The thighs get thinner toward the knees.
            let thin = (load == .plate ? 0.12 : 0.06) * max(0, min(along, 0.36) - 0.25)
            if load == .plate {
                props.append(Plan.disc(lap + up * (0.105 - thin), axis: up, radius: radius, thickness: 0.035, .plate))
            } else {
                let c = lap + up * (0.15 - thin)
                props.append(Plan.rod(c - V(0.13, 0, 0), c + V(0.13, 0, 0), 0.016, .metal))
                for side in [-1.0, 1.0] {
                    props.append(Plan.disc(c + V(side * 0.1, 0, 0), axis: V(1, 0, 0), radius: 0.06, thickness: 0.07, .dark))
                }
            }
        }
        return (body.made(g, h, floor: 0), props)
    }
}

import Foundation

/// A bench press with a barbell, dumbbells, kettlebells or a band: lying on a flat, inclined or
/// declined bench, on the floor or on a ball, with the feet planted, the weight travelling from
/// straight arms over the shoulders down to the chest. Also the shorter presses that stop on
/// boards or pins, the JM press, presses with the hips up in a bridge, and presses with the
/// legs held up. Also the lying presses on cables (one arm, on a decline or on a ball), the
/// plate-loaded lying lever press, and water bottles pressed lying on the floor.
struct BenchPressStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan
    typealias Skin = BenchStagings.Skin

    enum Load: Sendable, Equatable { case barbell, ezBar, dumbbells, kettlebells, band, cable, lever, bottles }

    static let barRadius = 0.014
    /// How close the elbow joint may come to the floor: the thickness of the arm behind it.
    static let elbowRoom = 0.045
    /// A plate's radius, which keeps the bar that far off the floor.
    static let plate = 0.225
    /// One press board (a 2x4 or 2x6 laid flat), and a stability ball's radius.
    static let board = 0.045, ballRadius = 0.325
    /// The top of a flat bench that the upper back lies across (sprinter thrust press).
    static let benchTop = 0.43
    /// How far above the chest the pins stop the bar: about where the elbows are at a right angle.
    static let pinGap = 0.16
    /// How far the hips tip up off the floor in a glute bridge; how far the body slopes down
    /// from the ball under the upper back to the hips, in line with the thighs.
    /// How much more a bar held with the palms to the face slants in the palm, in degrees.
    static let reverseSlant = 14.0
    static let bridgeLift = 38.0, ballSlope = -6.0

    let body: Body3D
    let travel: BenchStagings.Travel
    let flare: BenchStagings.Expected
    let hipFlex: Double
    let grips: [String: HandGrip]
    /// How each hand holds its kettlebell.
    let bell: KettlebellHold?
    /// A loosely curled hand, for the arm that rests while the other presses.
    let idle: HandGrip?
    let recline: BenchStagings.Recline
    let load: Load
    /// A bar held at about shoulder width.
    let closeGrip: Bool
    let halfGrip: Double
    /// Palms turned toward the face; palms turned toward each other; turning from one to the
    /// other on the way up; the dumbbells pressed together all the way.
    let reverse, neutral, twist, squeeze: Bool
    /// Only the right arm presses; the right arm presses while the left holds its weight up.
    let oneArm, alternate: Bool
    /// Dumbbells, bells or handles held about shoulder width with the elbows tucked (a close press
    /// on cables); hands further out than usual with a dumbbell.
    let tucked: Bool
    /// The bar comes down over the throat with the elbows kept high (a JM press).
    let jm: Bool
    /// Elbows flared about 80-90 deg, the bar to the neck.
    let guillotine: Bool
    /// The legs held up with hips and knees at right angles.
    let legsUp: Bool
    /// The hips held up off the floor in a glute bridge.
    let bridge: Bool
    /// The height on the chest (standing, at rest) where the bar comes down.
    let touch: Double
    /// How far above the chest the bar stops: on boards, or on pins.
    let stop: Double
    let pins: Bool
    /// The back lies on a stability ball instead of a bench.
    let ball: Bool
    /// The upper back lies across a bench, hips level, the left knee driven up (sprinter thrust).
    let sprinter: Bool
    /// The share of the way down to the chest the weight may go before the elbows meet the floor.
    private(set) var depth = 1.0
    /// Where the middle between the shoulder joints is from the chest's joint at the bottom of the movement.
    let shoulders: V?
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []
    /// A lever press's axle (its middle) and the arms' length, which put the handles on an arc.
    private(set) var lever: (pivot: V, radius: Double)?
    /// Where each cable leaves its low wheel beside the bench.
    private(set) var wheels: [String: V] = [:]
    /// The stability ball's centre; the head rests on the ball.
    private(set) var ballCentre: V?

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let name = guide.exerciseName
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        guard guide.familyID == "bench-press", let first = guide.keyframes.first?.pose else { return nil }
        // An alternating press is staged as the press it alternates: "floor-alternate" as
        // "floor", "alternate" as the flat press.
        let subtype = BenchStagings.base(guide.subtypeID).flatMap { $0 == "alternate" ? nil : $0.hasSuffix("-alternate") ? String($0.dropLast(10)) : $0 }
        switch subtype {
        case nil, "close", "larsen", "jm", "board", "pin", "legs-up", "ball", "incline-ball", "bridge", "incline", "decline", "floor",
             "lever-lying", "sprinter", "guillotine": break
        default: return nil
        }
        // Presses that are not this picture: on a chair, lying on the side, or in a Smith machine.
        guard !has("chair", "side lying", "smith", "standing", "kneeling") else { return nil }
        switch guide.equipment {
        case "barbell": load = .barbell
        case "ez-bar": load = .ezBar
        case "dumbbell": load = .dumbbells
        case "kettlebell": load = .kettlebells
        case "band": load = .band
        // The cable presses the two-stack staging does not show: one arm, an incline, a decline,
        // a close press, a ball.
        case "cable-stack" where has("one arm", "ball", "close") || subtype == "decline" || subtype == "incline": load = .cable
        case "machine" where has("lying"): load = .lever
        case "weighted" where has("bottle"): load = .bottles
        default: return nil
        }
        // Bands or chains on the bar or the dumbbells are not drawn yet: those presses are not this picture.
        if load != .band, has("band", "chain") { return nil }
        let bar = load == .barbell || load == .ezBar
        alternate = has("alternat")
        // "Single arm alternate": one arm at a time, both arms holding a weight.
        oneArm = has("one arm", "single arm") && !alternate
        jm = has("jm")
        guillotine = has("guillotine")
        // A sprinter thrust press lies like a ball press, the upper back across a bench instead.
        sprinter = subtype == "sprinter"
        ball = has("ball") || sprinter
        legsUp = has("knees at 90")
        pins = name.range(of: #"\bpins?\b"#, options: .regularExpression) != nil
        let boards: Double = [1.0, 2, 3].last { name.contains("\(Int($0)) board") } ?? 0
        // A bar in one hand only on the floor, where it can rest; one band end in each hand;
        // alternating needs a weight in each hand; a JM press needs a bar.
        if oneArm && (load == .ezBar || load == .band || load == .lever || load == .bottles
                      || load == .barbell && subtype != "floor") { return nil }
        if alternate && bar || jm && !bar || (boards > 0 || pins) && !bar { return nil }
        stop = boards > 0 ? boards * Self.board : pins ? Self.pinGap : 0
        // Kettlebells press like dumbbells here; each bell's handle lies across the palm.
        let bells = load == .kettlebells
        let bridged = has("bridge")
        bridge = bridged
        let onFloor = subtype == "floor" && stop == 0 || bridged
        let free = load == .dumbbells || bells || load == .band || load == .cable || load == .bottles
        let radius = free ? BenchStagings.dumbbellHandle : Self.barRadius
        // With the palms to the face and the elbows wider than the hands, a bar lies at more of a
        // slant in the palm, or the wrist bends to the thumb.
        let square = free ? (has("reverse") && has("squeeze") ? body.slant(Self.reverseSlant, from: 0) : 0) : has("reverse") ? body.slant(Self.reverseSlant, from: 0.5)
            : has("wide") || has("guillotine") ? body.slant(FreeWeightPressStaging.wideSlant, from: 0.5) : 0.5
        guard let r = body.grip("r", radius: radius, square: square), let l = body.grip("l", radius: radius, square: square),
              let shoulder = body.head["humerus.l"] else { return nil }
        self.body = body
        grips = ["r": r, "l": l]
        bell = bells ? KettlebellHold(body, bottomsUp: has("bottom"), turns: false) : nil
        idle = body.grip("l", radius: BenchStagings.openHand)
        travel = BenchStagings.Travel("elbowFlex", guide.keyframes)
        flare = BenchStagings.Expected("shoulderAbd", guide.keyframes, along: travel)
        hipFlex = first.angles["hipFlex"] ?? 0
        if let deep = guide.keyframes.max(by: { [travel] in travel($0.pose) < travel($1.pose) })?.pose {
            let g = body.rotations(deep)
            shoulders = Self.shoulders(g, body.place(g, root: V(0, 0, 0)))
        } else {
            shoulders = nil
        }
        let lying = Self.flatBack(first, legsUp || ball || bridged), larsen = has("larsen"), up = legsUp, onBall = ball
        let knees = onFloor ? (bridged ? 90.0 : 95) : onBall ? 90 : 85
        // On a ball the body slopes down to the hips; on an incline ball the slope is the incline.
        let ballSlope = subtype == "incline-ball" || sprinter ? 0 : Self.ballSlope
        let lifted: String? = sprinter ? "l" : nil
        func lie(raise: Double) -> BenchStagings.Recline {
            BenchStagings.Recline(body, lying: lying, onFloor: onFloor, knees: knees, legsOut: larsen,
                                  legsUp: up, upLeg: lifted, bridge: bridged ? Self.bridgeLift : onBall ? ballSlope : 0, raise: raise,
                                  restsHead: !onBall)
        }
        var recline = lie(raise: 0)
        var ballCentre: V?
        if sprinter {
            // Raise the pad's line until the bench under the upper back stands on the floor.
            let contact = Self.backContact(recline, lying)
            recline = lie(raise: Self.benchTop - contact.z)
        } else if onBall, let rest = Self.ballRest(body, recline, lying) {
            // The ball holds the top of the upper back and the back of the head, the neck in
            // line with the back; the body is raised until the ball stands on the floor.
            recline = lie(raise: rest.raise)
            ballCentre = rest.centre
        } else if onBall {
            return nil
        }
        self.ballCentre = ballCentre
        self.recline = recline
        reverse = has("reverse")
        squeeze = has("squeeze") || load == .dumbbells && has("close")
        tucked = load == .cable && has("close")
        twist = has("twist", "rotational")
        neutral = squeeze && !has("reverse") || tucked || bells || has("hammer", "neutral", "palm-in", "palms in", "palm in")
        closeGrip = bar && has("close")
        halfGrip = shoulder.x * (has("guillotine") ? 2.4 : has("wide") ? 2.2 : has("close") || jm ? 1.1 : 1.75)
        touch = jm ? 1.48 : has("guillotine") ? 1.38 : recline.kind == .incline ? 1.33 : recline.kind == .decline ? (has("reverse") ? 1.18 : 1.15) : 1.22
        var kinds: [PropKind]
        switch load {
        case .barbell: kinds = [.barbell]
        case .ezBar: kinds = [.ezBar]
        case .kettlebells: kinds = [.kettlebell]
        case .band: kinds = [.band]
        case .cable: kinds = [.cable]
        case .lever: kinds = [.machine]
        case .bottles: kinds = []
        case .dumbbells: kinds = [.dumbbell]
        }
        if sprinter { kinds.append(.bench) } else if ball { kinds.append(.stabilityBall) } else if !onFloor { kinds.append(.bench) }
        self.kinds = kinds

        if onFloor, let deep = guide.keyframes.max(by: { travel($0.pose) < travel($1.pose) })?.pose {
            depth = reachable(deep, within: 1)
        }
        if load == .lever, let topHand = solve(first, depth: depth).holds.first?.at,
           let lowHand = staged(guide.keyframes.max { travel($0.pose) < travel($1.pose) }?.pose ?? first, depth: depth).holds.first?.at {
            // The axle stands behind the head a little above the shoulders, as far from the
            // handles' top as from their bottom, so the handles' arc runs through both.
            let mid = (topHand + lowHand) * 0.5, run = topHand - lowHand
            let square = V(0, run.z, -run.y).unit * (run.z > 0 ? 1 : -1)
            let pivot = V(0, mid.y, mid.z) + square * 0.8
            lever = (pivot, (V(0, topHand.y, topHand.z) - pivot).length)
        }
        var pieces: [PropPiece] = []
        if ball {
            let contact = Self.backContact(recline, Self.flatBack(first, true))
            if sprinter {
                // A flat bench across the body under the upper back: pad, frame and two posts.
                let pad = BenchStagings.Recline.padThick, top = contact.z
                pieces.append(Plan.box(V(0, contact.y, top - pad / 2), (1.2, BenchStagings.Recline.padWidth, pad), .pad))
                pieces.append(Plan.box(V(0, contact.y, top - pad - 0.02), (1.1, 0.07, 0.04), .metal))
                for x in [-0.45, 0.45] {
                    pieces.append(Plan.box(V(x, contact.y, (top - pad) / 2), (0.06, 0.06, top - pad), .metal))
                    pieces.append(Plan.box(V(x, contact.y, 0.02), (0.06, 0.36, 0.04), .metal))
                }
            } else if let ballCentre {
                pieces.append(Plan.ball(ballCentre, Self.ballRadius, .rubber))
            }
        } else {
            pieces = recline.bench()
        }
        let low = staged(guide.keyframes.max { travel($0.pose) < travel($1.pose) }?.pose ?? first, depth: depth)
        if bar, !onFloor, !ball, let hand = solve(first, depth: depth).holds.first?.at {
            // The rack stands behind the bar's highest place, its hooks just under the bar there.
            let rackY = hand.y + 0.15
            pieces += BenchStagings.rack(y: rackY, height: hand.z - 0.05, from: recline.point(recline.headFoot).y)
            if pins, let at = low.holds.first?.at {
                // Safety pins from the rack toward the feet, the bar resting on them at the bottom.
                let top = at.z - Self.barRadius, far = at.y - 0.25
                for x in [-0.56, 0.56] {
                    pieces.append(Plan.rod(V(x, rackY, top - 0.015), V(x, far, top - 0.015), 0.015, .metal))
                    pieces.append(Plan.box(V(x, far, (top - 0.03) / 2), (0.05, 0.05, top - 0.03), .metal))
                }
            }
        }
        if let lever {
            // Two uprights up to the axle, and the axle across.
            let x = halfGrip + 0.14
            for side in [-1.0, 1.0] {
                pieces.append(Plan.box(V(side * x, lever.pivot.y, lever.pivot.z / 2), (0.08, 0.08, lever.pivot.z), .metal))
                pieces.append(Plan.box(V(side * x, lever.pivot.y, 0.02), (0.1, 0.7, 0.04), .metal))
            }
            pieces.append(Plan.rod(lever.pivot - V(x, 0, 0), lever.pivot + V(x, 0, 0), 0.03, .metal))
        }
        if load == .cable, let hand = low.holds.first?.at {
            // A mast with a low wheel on each working side, level with the chest, clear of the bench.
            for (s, side) in [("r", 1.0), ("l", -1.0)] where !(oneArm && s == "l") {
                let out = 0.9, wheel = V(0, hand.y, 0.22)
                let turn = M.z(-side * 90), base = V(-side * out, wheel.y, 0)
                let station = CableKit.mastStation(pulley: V(0, 0, wheel.z), top: CableHandlesStaging.top)
                wheels[s] = base + V(0, 0, wheel.z)
                pieces += CableKit.moved(station.pieces, turn: turn, by: base)
            }
        }
        fixed = pieces
    }

    /// The middle between the shoulder joints, from the chest's joint and as the chest turns.
    static func shoulders(_ g: [String: M], _ h: [String: V]) -> V? {
        guard let r = h["humerus.r"], let l = h["humerus.l"], let chest = h["thorax"], let turn = g["thorax"] else { return nil }
        return turn.t * ((r + l) * 0.5 - chest)
    }

    /// The pose with the lower back flat, as it lies with the legs held up, on a ball or in a bridge.
    static func flatBack(_ pose: JointPose, _ flat: Bool) -> JointPose {
        guard flat else { return pose }
        var p = pose
        p.angles["lumbar"] = 0
        return p
    }

    /// Where the upper back, between the shoulder blades, meets the pad's line.
    static func backContact(_ recline: BenchStagings.Recline, _ pose: JointPose) -> V {
        let (_, h) = recline.settle(pose)
        let mid = ((h["thorax"] ?? V(0, 0, 0)) + (h["neck"] ?? V(0, 0, 0))) * 0.5
        return recline.point((mid - recline.hinge).dot(recline.along))
    }

    /// How far the measured skull points sit inside the drawn scalp: the head rests on the ball
    /// when they are this far inside it.
    static let skullSink = 0.035

    /// Where a stability ball stands, and how far the body is raised onto it, so that the ball
    /// touches both the top of the upper back and the back of the head with the neck in line
    /// with the trunk (the head supported, not hanging back).
    static func ballRest(_ body: Body3D, _ recline: BenchStagings.Recline, _ pose: JointPose) -> (centre: V, raise: Double)? {
        var (g, h) = recline.settle(pose)
        guard let thorax = g["thorax"], let pelvis = h["pelvis"] else { return nil }
        g["neck"] = thorax
        g["head"] = thorax
        h = body.place(g, root: pelvis)
        let back = BenchStagings.Skin.back.compactMap { body.benchSkin("thorax", back: $0.0, up: $0.1, g, h) }
        let skull = BenchStagings.Skin.skull.compactMap { body.benchSkin("head", back: $0.0, up: $0.1, g, h) }
        guard let top = back.max(by: { $0.y < $1.y }), let head = skull.min(by: { $0.z < $1.z }) else { return nil }
        // How far the body must rise for every point to clear a sphere of radius r about the
        // middle of a ball that stands on the floor at y.
        func raise(_ points: [V], _ y: Double, _ r: Double) -> Double {
            points.filter { abs($0.y - y) < r }.map { Self.ballRadius + (r * r - ($0.y - y) * ($0.y - y)).squareRoot() - $0.z }.max() ?? -1
        }
        // The ball's middle lies where raising the body puts the upper back and the back of the
        // head on the ball at once: search the floor under both for the place where they agree.
        let r = Self.ballRadius, rh = r - Self.skullSink
        let from = max(top.y - r, head.y - rh) + 0.001, to = min(top.y + r, head.y + rh) - 0.001
        guard to > from else { return nil }
        func f(_ y: Double) -> Double { raise(back, y, r) - raise(skull, y, rh) }
        var best = from, worst = Double.infinity
        for k in 0...400 {
            let y = from + (to - from) * Double(k) / 400
            if abs(f(y)) < worst { (best, worst) = (y, abs(f(y))) }
        }
        let y = best
        return (V(0, y, r), max(raise(back, y, r), raise(skull, y, rh)))
    }

    /// Lays the head back on the ball, the neck in line with the back: the head turns back
    /// (at most 12 deg) or the chin comes in until the back of the skull touches the ball.
    func restHeadOnBall(_ g: inout [String: M], _ h: inout [String: V], centre: V) {
        guard let thorax = g["thorax"], let neck = h["neck"], let rNeck = body.head["neck"],
              let rHead = body.head["head"] else { return }
        func gap(_ nod: Double) -> Double {
            let base = neck + thorax * M.x(nod / 2) * (rHead - rNeck)
            let turn = thorax * M.x(nod)
            return Skin.skull.map { (base + turn * (V(0, $0.0, $0.1) - rHead) - centre).length - (Self.ballRadius - Self.skullSink) }.min() ?? 0
        }
        // The turn nearest neutral that leaves the skull on the ball, not in it; then as near
        // to touching as that allows.
        let turns = stride(from: -12.0, through: 25.0, by: 0.5).map { $0 }
        let clear = turns.filter { gap($0) > -0.003 }
        let touching = clear.filter { gap($0) < 0.01 }
        let nod = (touching.isEmpty ? clear : touching).min { abs($0) < abs($1) } ?? 0
        g["neck"] = thorax * M.x(nod / 2)
        g["head"] = thorax * M.x(nod)
        h["head"] = neck + thorax * M.x(nod / 2) * (rHead - rNeck)
    }

    /// The body for one pose, where each hand holds its weight (right then left) and along
    /// which line, how low the lower elbow is, the boards' place on the chest, and the band.
    func solve(_ pose: JointPose, depth: Double) -> (frame: BodyFrame, holds: [(at: V, across: V)], elbow: Double) {
        let all = staged(pose, depth: depth)
        return (all.frame, all.holds, all.elbow)
    }

    /// The share of a twist on the floor that the hips roll with.
    static let hipShare = 0.4
    /// How high a shoulder joint is when that shoulder rests on the floor.
    static let shoulderRoom = 0.075

    /// Rolls the hips by `angle` degrees toward the right side and lays the body back on the
    /// floor: the hips first, then the shoulders, which come up as far as the lower one needs.
    func rollOver(_ g: inout [String: M], _ h: inout [String: V], by angle: Double) {
        guard var root = h["pelvis"] else { return }
        let level = -recline.sink
        let turn = M.y(-angle)
        for (bone, own) in g { g[bone] = turn * own }
        h = body.place(g, root: root)
        for _ in 0..<4 {
            root = root + V(0, 0, level - body.floorLow(["pelvis"], g, h))
            h = body.place(g, root: root)
            guard let chest = h["thorax"], let back = body.floorLowest(["thorax"], g, h)?.at else { return }
            // The arms are not in place yet: a shoulder counts by its joint.
            let joints = ["humerus.r", "humerus.l"].compactMap { h[$0] }.map { $0 - V(0, 0, Self.shoulderRoom) }
            let low = joints.reduce(back) { $1.z < $0.z ? $1 : $0 }
            let up = M.x(asin(min(0.3, max(-0.3, (level - low.z) / max(0.2, abs(low.y - root.y))))) * 180 / .pi * (chest.y > root.y ? 1 : -1))
            for (bone, own) in g { g[bone] = up * own }
            h = body.place(g, root: root)
        }
        recline.restHead(&g, &h)
    }

    /// How far hips that lift on a decline would pull the knees off their roller, in metres.
    static let hookedShift = 0.035

    /// How far down the left arm is in an alternating press: its own elbow bend when the
    /// posture gives one, else it holds its weight up.
    func leftTravel(_ pose: JointPose) -> Double {
        guard let bend = pose.angles["elbowFlexL"] else { return 0 }
        var left = pose
        left.angles["elbowFlex"] = bend
        return travel(left)
    }

    /// `solve`, with the boards' place on the chest and the band.
    func staged(_ pose: JointPose, depth: Double)
        -> (frame: BodyFrame, holds: [(at: V, across: V)], elbow: Double, board: (at: V, up: V)?, band: [PropPiece], bells: [PropPiece]) {
        var pose = Self.flatBack(pose, legsUp || ball || bridge)
        // On the floor a trunk that twists rolls over the lower shoulder, which cannot sink.
        let roll = recline.kind == .floor ? pose.angles["trunkRot"] ?? 0 : 0
        if roll != 0 { pose.angles["trunkRot"] = roll * (1 - Self.hipShare) }
        let u = travel(pose)
        // Hips pushed straighter than the keyframes have them lift off the pad.
        let rise = max(0, min(1, (hipFlex - (pose.angles["hipFlex"] ?? hipFlex)) / 25))
        // On a ball or in a bridge the hips have nothing under them: hips folded more than the
        // keyframes have them sag toward the floor.
        let fold = max(0, min(1, ((pose.angles["hipFlex"] ?? hipFlex) - hipFlex) / 25))
        var (g, h) = ball || bridge ? recline.settle(pose, lift: -14 * fold)
            : roll != 0 ? recline.settle(pose, lift: 11 * rise) : recline.settleOnSkin(pose, lift: 11 * rise)
        if roll != 0 { rollOver(&g, &h, by: roll * Self.hipShare) }
        if let ballCentre { restHeadOnBall(&g, &h, centre: ballCentre) }
        if recline.kind == .decline, rise > 0 {
            // The knees stay hooked over the roller: the body goes with them when the hips lift.
            for (bone, p) in h { h[bone] = p - recline.along * (Self.hookedShift * rise) }
        }
        let root = h["pelvis"] ?? V(0, 0, 0)
        recline.plant(&g, h)
        let thorax = g["thorax"] ?? .identity
        // Elbows further out than the keyframes have them bring the weight toward the neck.
        // In a JM press they drop, and the bar comes to the chest.
        // A guillotine press flares the elbows on purpose: the bar comes down to the neck.
        let wide = guillotine ? 1 : max(0, min(1, (flare.excess(pose, at: u) - 8) / 22))
        let feetward = thorax * V(0, 0, -1), outOfChest = thorax * V(0, -1, 0)
        var holds: [(at: V, across: V)] = []
        var board: (at: V, up: V)?
        if let rs = h["humerus.r"], let ls = h["humerus.l"], let chest = h["thorax"], let rChest = body.head["thorax"] {
            /// The point `clear` off the chest at the height where the weight comes down, or `low` below it.
            func onChest(_ clear: Double, low: Double = 0) -> V {
                let up = touch - low + ((jm ? 1.25 : 1.37) - touch) * wide
                return chest + thorax * (V(0, -(Skin.front(up) + clear), up) - rChest)
            }
            switch load {
            case .barbell, .ezBar, .lever:
                // Arms straight: the bar over the shoulders.
                let mid = (rs + ls) * 0.5
                let reaches: [Double] = ["r", "l"].compactMap { s in grips[s].map { body.reach(s, $0, bend: 8) } }
                let reach: Double = reaches.reduce(0, +) / 2
                let aside = halfGrip - abs(rs.x - ls.x) / 2
                let top = V(0, mid.y, mid.z + max(0.01, reach * reach - aside * aside).squareRoot())
                // The bottom: the bar just on the chest (or on the boards or pins above it, or
                // over the throat with the forearms folded in a JM press), its plates clear of
                // the floor.
                var low = onChest(Self.barRadius + 0.006 + stop + (jm ? 0.12 * (1 - wide) : 0))
                // In a JM press the forearms stop on the biceps: shoulders that roll forward take the bar along.
                if jm, let shoulders, let now = Self.shoulders(g, h) { low = low + thorax * (now - shoulders) }
                low = V(0, low.y, max(low.z, Self.plate + 0.01))
                if stop > 0, !pins {
                    // The boards stay on one place of the chest, and move with it.
                    let place = V(0, -(Skin.front(touch) + stop / 2), touch)
                    board = (chest + thorax * (place - rChest), outOfChest)
                }
                var bar = mix(top, mix(top, low, depth), u)
                if closeGrip { bar = bar - V(0, underway(u, 0.045), 0) }
                if let lever {
                    // The handles swing on the lever arms' arc about the axle.
                    let from = V(0, bar.y, bar.z) - lever.pivot
                    bar = lever.pivot + from.unit * lever.radius
                }
                // Hips that lift bring the chin to the chest: the bar stays clear of the face.
                if rise > 0, lever == nil { bar.z += faceRoom(bar, g, h) }
                for m in [1.0, -1.0] {
                    holds.append((bar + V(-m * halfGrip, 0, 0), V(reverse ? m : -m, 0, 0)))
                }
            case .dumbbells, .kettlebells, .band, .cable, .bottles:
                for (s, m, shoulder) in [("r", 1.0, rs), ("l", -1.0, ls)] {
                    // Alternating: the left arm holds its weight up while the right presses, and
                    // goes down in its turn as far as its own elbow bend (elbowFlexL) says.
                    let u = alternate && s == "l" ? leftTravel(pose) : u
                    let reach = grips[s].map { body.reach(s, $0, bend: 8) } ?? 0.6
                    // Arms straight: the dumbbells side by side over the shoulders. Pressed together
                    // with the palms turned to the face, their ends touch.
                    let near = squeeze ? (reverse ? 0.142 : BenchStagings.dumbbellHead + 0.002) : neutral ? 0.075 : 0.155
                    let aside = abs(shoulder.x) - near
                    let top = V(-m * near, shoulder.y, shoulder.z + max(0.01, reach * reach - aside * aside).squareRoot())
                    // The bottom: beside the chest, the elbows under the wrists. On an incline that
                    // is just below the collarbones, on a flat bench beside the lower chest. On the
                    // floor and in a bridge the elbows stop higher, so the hands stay further out.
                    let grounded = recline.kind == .floor
                    let far = abs(shoulder.x) + (tucked ? 0.03 : neutral || twist ? (grounded ? 0.17 : 0.12) : bridge ? 0.15 : grounded ? 0.20 : recline.tilt > 8 ? 0.13 : 0.16) + 0.06 * wide
                    let down = (recline.tilt > 8 ? 0.07 : bridge ? 0.31 : neutral || twist ? 0.17 : grounded ? 0.20 : 0.15) + (recline.kind == .decline ? 0.04 : 0)
                    // In a bridge the trunk slopes down to the head: the hands go by the floor, not by the trunk.
                    let (toFeet, up) = bridge ? (V(0, -1, 0), V(0, 0, 1)) : (feetward, outOfChest)
                    var low = V(-m * far, shoulder.y, shoulder.z) + up * 0.15 + toFeet * (down * (1 - wide))
                    // A kettlebell's ball lies between the forearm and the upper arm: on a bench
                    // the hand stops a little higher and further out, so the ball stays off the arm.
                    if bell != nil, !grounded { low = low + up * 0.035 + toFeet * 0.025 + V(-m * 0.02, 0, 0) }
                    // A bottoms-up bell tips unless the forearm is upright under it.
                    if bell?.bottomsUp == true { low = low + toFeet * 0.04 }
                    if squeeze {
                        let centre = onChest(BenchStagings.dumbbellHead + 0.01, low: 0.06)
                        low = V(-m * near, centre.y, centre.z)
                    }
                    let level = V(reverse ? m : -m, 0, 0)
                    let across = neutral ? feetward : twist ? (level * (1 - u) + feetward * u).unit : level
                    var at = mix(top, mix(top, low, depth), u)
                    // The hands spread early on the way down, so the forearms stay near upright.
                    if !squeeze { at.x = top.x + (low.x - top.x) * pow(u, 0.6) }
                    at.y -= underway(u, twist ? 0.09 : neutral ? 0.065 : 0.05)
                    if bell?.bottomsUp == true { at = at + V(-m * 0.09, -0.11, 0) * (4 * u * (1 - u)) }
                    holds.append((at, across))
                }
            }
        }
        // How far toward the feet the elbows aim: on an incline the bar comes down to the upper
        // chest, so the elbows need more pull toward the feet to stay under it.
        let tuck = recline.kind == .incline ? 0.8 : 0.3
        var bells: [PropPiece] = []
        for (i, (s, m)) in [("r", 1.0), ("l", -1.0)].enumerated() where i < holds.count {
            guard let grip = grips[s] else { continue }
            if oneArm, s == "l" {
                if let idle { BenchStagings.rest(body, idle, &g, h) }
                continue
            }
            // A JM press keeps the elbows up, pointing toward the feet, instead of under the bar.
            // They flare about 45 deg from the middle line, seen from above.
            // Dropped elbows go down under the bar and to the sides, as in a close-grip press.
            // With the hands close on a bar the elbows do not go out as far, or the wrists fold.
            let out = jm ? min(1, 2.5 * wide) : closeGrip ? 0.45 * wide : wide
            var pole = jm ? thorax * mix(V(-m * 0.85, -1.4, -0.6), V(-m * 0.7, 1, 0), out) : thorax * V(-m * (0.6 + 0.8 * out), 1, -tuck * (1 - out))
            // Dumbbells pressed together with the palms to the face: the elbows stay by the ribs.
            if squeeze, reverse { pole = thorax * V(-m * (0.25 + 0.5 * wide), 1, -tuck) }
            if stacks, wide < 1, let best = stacked(s, m, grip, holds[i], thorax, g, h) { pole = mix(best, pole, wide) }
            if let bell, let held = bell.hold(s, body, at: holds[i].at, pole: pole, &g, h) {
                // The wrist is straight and the bell lies on the back of the forearm; bottoms up
                // it stands over the fist.
                holds[i].across = held.grip.across
                bells += KettlebellHold.bell(held.grip, toward: held.toward)
                continue
            }
            if free {
                // A dumbbell or a handle turns a little with the hand, so the wrist stays straight.
                holds[i].across = body.holdFree(s, grip, at: holds[i].at, across: holds[i].across, pole: pole, most: squeeze ? 6 : 20, &g, h)
            } else {
                body.hold(s, grip, at: holds[i].at, across: holds[i].across, pole: pole, &g, h)
            }
        }
        if oneArm { holds.removeLast(max(0, holds.count - 1)) }
        h = body.place(g, root: root)
        let elbow = ["r", "l"].compactMap { h["ulna.\($0)"]?.z }.min() ?? 1
        var band: [PropPiece] = []
        if load == .band {
            for hold in holds {
                band.append(Plan.rod(hold.at - hold.across * 0.06, hold.at + hold.across * 0.06, 0.016, .dark))
            }
            if holds.count == 2 { band += BandKit.pieces(bandWay(holds.map(\.at), g, h)) }
        }
        return (body.made(g, h, floor: 0), holds, elbow, board, band, bells)
    }

    /// The height on the back (standing, at rest) where the band lies: across the shoulder blades,
    /// just under the armpits.
    static let bandHeight = 1.22

    /// The way of the band from the right hand to the left: down past the arm on the side of the
    /// feet, under the armpit, and round the back on the skin, between the back and the bench.
    func bandWay(_ hands: [V], _ g: [String: M], _ h: [String: V]) -> [V] {
        guard hands.count == 2, let chest = h["thorax"], let rChest = body.head["thorax"], let turn = g["thorax"] else { return [] }
        func onBack(_ m: Double, _ angle: Double) -> V {
            let row = (Self.bandHeight - LimbSkin.low) / LimbSkin.step
            let far: Double = LimbSkin.between(LimbSkin.trunk, row, angle / 15, round: false) + BandKit.air
            let a = angle * .pi / 180
            return chest + turn * (V(-m * far * sin(a), -far * cos(a), Self.bandHeight) - rChest)
        }
        func half(_ s: String, _ m: Double, _ hand: V) -> [V] {
            let round = [105.0, 120, 135, 150, 165].map { onBack(m, $0) }
            let way = BandKit.route(from: hand, to: round[0], round: BandKit.arm(s, h), out: turn * V(-m * 0.5, 0, -1))
            return way + round.dropFirst()
        }
        return half("r", 1, hands[0]) + [onBack(1, 180)] + half("l", -1, hands[1]).reversed()
    }

    /// How far toward the feet the hands go on their way down an incline, `most` in the middle and
    /// nothing at both ends: the elbows cannot get behind hands that come down in a straight line,
    /// so the forearms would lean toward the head.
    func underway(_ u: Double, _ most: Double) -> Double {
        recline.kind == .incline ? most * 4 * u * (1 - u) : 0
    }

    /// The elbows of dumbbells, handles and bands are set right under the weight, as far as the
    /// angle between the upper arm and the trunk allows. A bar's grip is fixed, and its elbows
    /// already follow it.
    var stacks: Bool { free && !squeeze }

    /// Held in each hand on its own, so it can turn with the hand.
    var free: Bool {
        switch load {
        case .barbell, .ezBar, .lever: return false
        default: return true
        }
    }

    /// Where the elbow of side `s` must aim so the forearm stands as upright as it can with
    /// the upper arm 46-60 deg from the trunk, about 45 with the palms facing in or on the floor.
    func stacked(_ s: String, _ m: Double, _ grip: HandGrip, _ hold: (at: V, across: V), _ thorax: M, _ g: [String: M], _ h: [String: V]) -> V? {
        guard let rShoulder = body.head["humerus.\(s)"], let rElbow = body.head["ulna.\(s)"], let shoulder = h["humerus.\(s)"] else { return nil }
        let window = tucked ? 28.0...40 : neutral || twist || recline.kind == .floor ? 38.0...50 : 46.0...60
        var best: V?, least = Double.infinity
        for k in 0...24 {
            let pole = thorax * V(-m * 0.6, 1, 0.9 - Double(k) * 0.125)
            var turned = g
            body.hold(s, grip, at: hold.at, across: hold.across, pole: pole, &turned, h)
            guard let arm = turned["humerus.\(s)"], let hand = turned["hand.\(s)"] else { continue }
            let upper = arm * (rElbow - rShoulder)
            let fore = hold.at - hand * grip.centre - (shoulder + upper)
            let lean = acos(min(1, max(-1, fore.unit.z))) * 180 / .pi
            let own = thorax.t * upper.unit
            let angle = acos(min(1, max(-1, -own.z))) * 180 / .pi
            let over = max(0, angle - window.upperBound) + max(0, window.lowerBound - angle)
            let cost = lean * lean + 9 * over * over
            if cost < least { (best, least) = (pole, cost) }
        }
        return best
    }

    /// The share of the way down the weight can go in this pose with the elbows off the floor.
    func reachable(_ pose: JointPose, within depth: Double) -> Double {
        guard solve(pose, depth: depth).elbow < Self.elbowRoom else { return depth }
        var short = 0.0, long = depth
        for _ in 0..<12 {
            let mid = (short + long) / 2
            if solve(pose, depth: mid).elbow < Self.elbowRoom { long = mid } else { short = mid }
        }
        return short
    }

    /// How far a bar at `bar` must go up to be 3.6 cm clear of the face and the skull.
    private func faceRoom(_ bar: V, _ g: [String: M], _ h: [String: V]) -> Double {
        guard let neck = h["neck"], let base = h["head"], let turn = g["head"], let rest = body.head["head"] else { return 0 }
        var points: [V] = PullUpStaging.face.map { neck + turn * V(0, -$0.0, $0.1) }
        points += BenchStagings.Skin.skull.map { base + turn * (V(0, $0.0, $0.1) - rest) }
        let clear = 0.036
        return points.map { p -> Double in
            let aside = p.y - bar.y
            guard abs(aside) < clear, p.z > bar.z - clear else { return 0 }
            return max(0, p.z + (clear * clear - aside * aside).squareRoot() - bar.z)
        }.max() ?? 0
    }

    /// The pose as it is shown: on the floor, a mistake that drops the elbows stops higher.
    func shown(_ pose: JointPose) -> (frame: BodyFrame, holds: [(at: V, across: V)], elbow: Double) {
        let all = staged(pose)
        return (all.frame, all.holds, all.elbow)
    }

    /// `shown`, with the boards' place on the chest and the band.
    func staged(_ pose: JointPose) -> (frame: BodyFrame, holds: [(at: V, across: V)], elbow: Double, board: (at: V, up: V)?, band: [PropPiece], bells: [PropPiece]) {
        let whole = staged(pose, depth: depth)
        guard recline.kind == .floor, whole.elbow < Self.elbowRoom - 0.002 else { return whole }
        return staged(pose, depth: reachable(pose, within: depth))
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, holds, _, board, band, bells) = staged(pose)
        var p: [PropPiece] = []
        // The boards stand on the chest under the bar, along the breastbone.
        if let board { p.append(Plan.box(board.at, (0.14, 0.38, stop), x: V(1, 0, 0), z: board.up, .wood)) }
        switch load {
        case .barbell:
            // One hand holds the bar at its middle.
            if oneArm, let hold = holds.first { p += BenchStagings.barbell(hold.at) }
            if holds.count == 2 { p += BenchStagings.barbell((holds[0].at + holds[1].at) * 0.5) }
        case .ezBar:
            if holds.count == 2 { p += BenchStagings.barbell((holds[0].at + holds[1].at) * 0.5, length: 1.3, plate: 0.15) }
        case .dumbbells:
            for hold in holds { p += BenchStagings.dumbbell(hold.at, axis: hold.across) }
        case .kettlebells:
            p += bells
        case .band:
            p += band
        case .cable:
            for (i, hold) in holds.enumerated() {
                guard let wheel = wheels[i == 0 ? "r" : "l"] else { continue }
                // A stirrup's grip across the palm, its cable down to the wheel's inner side.
                let rim = CableKit.rim(wheel, axis: V(0, 1, 0), from: hold.at, side: V(wheel.x > 0 ? -1 : 1, 0, 1))
                p.append(Plan.rod(hold.at - hold.across * 0.06, hold.at + hold.across * 0.06, CableHandlesStaging.gripRadius, .dark))
                p.append(Plan.rod(hold.at, rim, CableKit.cable, .cable))
            }
        case .lever:
            guard let lever, holds.count == 2 else { break }
            let x = halfGrip + 0.14
            for (i, side) in [-1.0, 1.0].enumerated() {
                // Each arm runs from the axle to its handle, with plates on a horn beside it.
                let hand = holds[i].at, hinge = lever.pivot + V(side * x, 0, 0)
                let end = V(side * x, hand.y, hand.z)
                p.append(Plan.rod(hinge, end, 0.025, .metal))
                p.append(Plan.rod(end, hand - V(side * 0.07, 0, 0), BenchStagings.dumbbellHandle, .dark))
                let horn = hinge + (end - hinge) * 0.5
                p.append(Plan.rod(horn, horn + V(side * 0.12, 0, 0), 0.02, .metal))
                p.append(Plan.disc(horn + V(side * 0.08, 0, 0), axis: V(1, 0, 0), radius: 0.2, thickness: 0.04, .dark))
            }
        case .bottles:
            for hold in holds {
                // A water bottle held round its middle, its cap toward the thumb.
                p.append(Plan.rod(hold.at - hold.across * 0.1, hold.at + hold.across * 0.1, 0.035, .accent))
                p.append(Plan.rod(hold.at + hold.across * 0.1, hold.at + hold.across * 0.125, 0.015, .dark))
            }
        }
        return (frame, p)
    }
}

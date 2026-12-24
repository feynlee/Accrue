import Foundation

/// Leg work under a bar or with weights in the hands: squat, one-leg squat, jump squat, lunge, step-up,
/// standing and seated calf raise, good morning.
/// Each exercise is staged as BodyStaging describes: the equipment first, the body fitted to it.
enum LegStagings {
    static func make(_ guide: HowToGuide, _ body: Body3D) -> (any BodyStaging)? {
        switch guide.familyID {
        case "squat" where WallSitStaging.subtypes.contains(SquatSetup.base(guide.subtypeID) ?? ""): return WallSitStaging(guide, body)
        case "squat", "back-extension": return SquatStaging(guide, body)
        case "calf-raise": return guide.subtypeID == "seated" ? SeatedCalfRaiseStaging(guide, body) : CalfRaiseStaging(guide, body)
        case "lunge-split-squat": return LungeStaging(guide, body)
        case "step-up": return guide.subtypeID == "lateral" ? SideStepUpStaging(guide, body) : StepUpStaging(guide, body)
        case "single-leg-squat": return SingleLegSquatStaging(guide, body)
        case "jump-squat-tuck": return JumpSquatStaging(guide, body)
        default: return nil
        }
    }
}

// MARK: - Feet on the floor

/// Where one foot stands: the ankle joint with the foot flat, the ball of the foot (the joint
/// the toes bend at, which a rising heel turns on), and the foot's turn about the vertical.
struct LegFootprint: Sendable {
    let side: String
    let ankle: Body3D.V
    let ball: Body3D.V
    let turn: Body3D.M
    /// Along the floor from heel to toe.
    let toe: Body3D.V
}

/// How far a leg movement has gone, read from the knee bend the keyframes give: 0 with the legs
/// long, 1 at the bottom. It also knows what the hips and ankles do at each depth when the
/// movement is done well, so a mistake that changes them can be told from the movement itself.
struct LegDepth: Sendable {
    let low, high: Double
    private let top: JointPose, bottom: JointPose

    init(_ keys: [Keyframe]) {
        let bends = keys.map { $0.pose.angles["kneeFlex"] ?? 0 }
        low = bends.min() ?? 0
        high = max(bends.max() ?? 100, low + 1)
        top = keys.min { ($0.pose.angles["kneeFlex"] ?? 0) < ($1.pose.angles["kneeFlex"] ?? 0) }?.pose ?? JointPose()
        bottom = keys.max { ($0.pose.angles["kneeFlex"] ?? 0) < ($1.pose.angles["kneeFlex"] ?? 0) }?.pose ?? JointPose()
    }

    func callAsFunction(_ pose: JointPose) -> Double {
        min(1, max(0, ((pose.angles["kneeFlex"] ?? 0) - low) / (high - low)))
    }

    /// How far the pose's `key` is from where good form has it at this depth, in degrees.
    func off(_ key: String, _ pose: JointPose) -> Double {
        let a = top.angles[key] ?? 0, b = bottom.angles[key] ?? 0
        return (pose.angles[key] ?? 0) - (a + (b - a) * self(pose))
    }
}

extension Body3D {
    /// A foot standing at (`x`, `y`) on the floor with its toes turned out by `turnout` degrees.
    func footprint(_ s: String, x: Double, y: Double, turnout: Double, floor: Double = 0) -> LegFootprint? {
        guard let a = head["foot.\(s)"], let b = head["toes.\(s)"], let t = tail["toes.\(s)"] else { return nil }
        let m = s == "r" ? 1.0 : -1.0
        // The foot already points a little outward at rest.
        let rest = atan2(-m * (t.x - a.x), -(t.y - a.y)) * 180 / .pi
        let turn = M.z(-m * (turnout - rest))
        let ankle = V(x, y, floor + ankleHeight)
        return LegFootprint(side: s, ankle: ankle, ball: ankle + turn * (b - a), turn: turn, toe: (turn * (t - a)).flat.unit)
    }

    /// The ankle and the foot's rotation when the heel has risen by `degrees` on the ball of the foot.
    func lifted(_ f: LegFootprint, heel degrees: Double) -> (ankle: V, foot: M) {
        guard degrees != 0, let a = head["foot.\(f.side)"], let b = head["toes.\(f.side)"] else { return (f.ankle, f.turn) }
        let foot = M.axis(V(0, 0, 1).cross(f.toe), degrees) * f.turn
        return (f.ball + foot * (a - b), foot)
    }

    /// Stands a posed body on its two planted feet. The trunk keeps the lean the pose gives it;
    /// the knees bend by `knee` degrees and point `kneeTurn` degrees outward; the hips go where
    /// that leaves the weight of the body and its `load` (a point from the pelvis, and its mass
    /// as a share of the body's) over the middle of the feet, as a lifter who is not falling
    /// over must have it: `over` is where along the feet that is, when it is not their middle,
    /// and `sitBack` how far behind it the hips may go. Returns the bone heads.
    func stand(_ g: inout [String: M], on feet: [LegFootprint], knee: Double, kneeTurn: Double, heel: Double = 0,
               load: (at: V, mass: Double)? = nil, over: Double? = nil, sitBack: Double = 0.35) -> [String: V] {
        let rel = place(g, root: V(0, 0, 0))
        guard let rHip = head["femur.r"], let rKnee = head["shin.r"], let rAnkle = head["foot.r"], !feet.isEmpty else { return rel }
        let leg = Self.span((rKnee - rHip).length, (rAnkle - rKnee).length, bend: max(1, knee))
        let stood = feet.map { (print: $0, at: lifted($0, heel: heel)) }
        // The middle of the foot is a little in front of the ankle.
        let middles: [Double] = stood.map { (f) -> Double in
            let toe: Double = abs(f.print.toe.y)
            return f.print.ankle.y - 0.055 * toe
        }
        let middle: Double = over ?? middles.reduce(0, +) / Double(stood.count)

        func root(_ y: Double) -> V {
            var z = 0.0
            for f in stood {
                guard let hip = rel["femur.\(f.print.side)"] else { continue }
                let dx = hip.x - f.at.ankle.x, dy = y + hip.y - f.at.ankle.y
                z += f.at.ankle.z + max(0, leg * leg - dx * dx - dy * dy).squareRoot() - hip.z
            }
            return V(0, y, z / Double(stood.count))
        }
        func legs(_ root: V, _ g: inout [String: M]) -> [String: V] {
            let h = place(g, root: root)
            for f in stood {
                let m = f.print.side == "r" ? 1.0 : -1.0, a = kneeTurn * .pi / 180
                plant(f.print.side, ankle: f.at.ankle, foot: f.at.foot, pole: V(-m * sin(a), -cos(a), 0), &g, h)
                g["toes.\(f.print.side)"] = f.print.turn
            }
            return place(g, root: root)
        }
        var y = middle
        for _ in 0..<6 {
            let r = root(y)
            let h = legs(r, &g)
            var weight = balance(g, h)
            if let load { weight = (weight + (r + load.at) * load.mass) * (1 / (1 + load.mass)) }
            y = min(middle + sitBack, max(middle - 0.25, y - (weight.y - middle)))
        }
        return legs(root(y), &g)
    }
}

extension Body3D {
    /// As `hold`, for a hand whose fingers point a set way whatever the forearm does: a bar that
    /// lies in the fingers of a wrist bent back, or a weight cupped from the side. The wrist
    /// takes up the difference between the hand and the forearm.
    func clasp(_ s: String, _ grip: HandGrip, at point: V, across: V, fingers: V, pole: V,
               _ g: inout [String: M], _ h: [String: V]) {
        let m = s == "r" ? 1.0 : -1.0
        guard let shoulder = h["humerus.\(s)"], let rShoulder = head["humerus.\(s)"], let rElbow = head["ulna.\(s)"],
              let rRadius = head["radius.\(s)"], let rWrist = head["hand.\(s)"] else { return }
        let upper = rElbow - rShoulder
        let hinge = hingeAxis(s), axis = pronationAxis(s)
        let toRadius = rRadius - rElbow, toWrist = rWrist - rRadius
        let hand = Self.frameMap(grip.across, grip.along, to: across, fingers)
        let target = point - hand * grip.centre
        var pronation = 90.0
        var ulna = M.identity
        var elbow = shoulder
        var k = hinge
        for _ in 0..<6 {
            let v = toRadius + M.axis(axis, -m * pronation) * toWrist
            let solved = Self.bend(root: shoulder, target: target, upper: upper.length, lower: v.length, pole: pole)
            elbow = solved.joint
            let n = pole.cross(solved.end - shoulder)
            if n.length > 1e-9 { k = n.unit }
            ulna = Self.frameMap(v, hinge, to: solved.end - elbow, k)
            // The forearm's turn is the part of the hand's rotation about the forearm's own line.
            let q = (ulna.t * hand).quat
            var p = -m * 2 * atan2(q.x * axis.x + q.y * axis.y + q.z * axis.z, q.w) * 180 / .pi
            if p < -90 { p += 360 }
            pronation = min(175, max(0, p))
        }
        g["humerus.\(s)"] = Self.frameMap(upper, hinge, to: elbow - shoulder, k)
        g["ulna.\(s)"] = ulna
        turnForearm(s, ulna: ulna, pronation: pronation, into: &g)
        g["hand.\(s)"] = hand
        for (bone, turn) in grip.turns { g[bone] = hand * turn }
    }
}

// MARK: - Weights

/// The free weights of leg day, drawn to the sizes PropPlan gives them everywhere else.
enum LegWeights {
    typealias V = Body3D.V
    typealias Plan = PropPlan

    static let barRadius = 0.014, plateRadius = 0.225, dumbbellGrip = 0.016

    /// An Olympic bar with a plate on each end, its middle at `mid`, lying along `axis`.
    static func barbell(_ mid: V, along axis: V = V(1, 0, 0)) -> [PropPiece] {
        let a = axis.unit
        var p = [Plan.rod(mid - a, mid + a, barRadius, .metal)]
        for side in [-1.0, 1.0] {
            p.append(Plan.disc(mid + a * (side * 0.8), axis: a, radius: plateRadius, thickness: 0.07, .plate))
            p.append(Plan.disc(mid + a * (side * 0.73), axis: a, radius: 0.03, thickness: 0.03, .metal))
        }
        return p
    }

    /// A half rack in front of the lifter, who has stepped back out of it: two uprights at `y`
    /// with hooks for the bar at `height` on the side that faces the lifter, spotter arms from the
    /// uprights to `back` at height `spot`, just under the bar at the bottom of the lift, and a
    /// floor runner under each arm. The uprights are inside the plates and outside the hands.
    /// Every piece is out at the sides, so a lift that has no use for the rack can leave it out by
    /// where its pieces are.
    static func rack(y: Double, height: Double, spot: Double, back: Double) -> [PropPiece] {
        var p: [PropPiece] = []
        for x in [-0.56, 0.56] {
            p.append(Plan.box(V(x, y, (height + 0.25) / 2), (0.05, 0.05, height + 0.25), .metal))
            p.append(Plan.box(V(x, (y - 0.48 + back) / 2, 0.02), (0.07, back - y + 0.48, 0.04), .metal))
            p.append(Plan.box(V(x, y - 0.48, 0.02), (0.4, 0.07, 0.04), .metal))
            // The hook: a ledge the bar sits on, with a lip on the lifter's side.
            p.append(Plan.box(V(x, y + 0.06, height - 0.012), (0.05, 0.07, 0.016), .metal))
            p.append(Plan.box(V(x, y + 0.09, height + 0.008), (0.05, 0.012, 0.04), .metal))
            // The spotter arm that catches the bar if the lift fails.
            p.append(Plan.box(V(x, (y + back) / 2, spot), (0.05, back - y, 0.03), .metal))
        }
        return p
    }

    /// A dumbbell with the middle of its handle at `mid`.
    static func dumbbell(_ mid: V, along axis: V) -> [PropPiece] {
        let a = axis.unit
        var p = [Plan.rod(mid - a * 0.13, mid + a * 0.13, dumbbellGrip, .metal)]
        for side in [-1.0, 1.0] {
            p.append(Plan.disc(mid + a * (side * 0.1), axis: a, radius: 0.06, thickness: 0.07, .dark))
        }
        return p
    }

    /// A kettlebell hanging upright under its handle: the horns the hands close on are
    /// `halfHorns` either side of `handle`, the middle of the handle's height.
    static func kettlebell(handle: V, halfHorns: Double, radius: Double) -> [PropPiece] {
        let ball = handle - V(0, 0, 0.14)
        var p = [Plan.ball(ball, 0.1, .dark)]
        let top = handle + V(0, 0, 0.055)
        for side in [-1.0, 1.0] {
            let corner = top + V(side * halfHorns, 0, 0)
            p.append(Plan.rod(ball + V(side * 0.045, 0, 0.08), corner, radius, .dark))
            p.append(Plan.ball(corner, radius, .dark))
        }
        p.append(Plan.rod(top - V(halfHorns, 0, 0), top + V(halfHorns, 0, 0), radius, .dark))
        return p
    }
}

// MARK: - What the lifter carries

/// What a lifter holds up over the head on straight arms.
enum LegOverhead: Sendable, Equatable {
    case bar, dumbbells, hands
    /// One dumbbell or kettlebell in the right hand; the left arm is held out to the side.
    case one(kettlebell: Bool)
}

/// What a standing lifter carries and where: a bar on the upper back or on the front of the
/// shoulders, one weight held at the chest, a dumbbell in each hand at the sides, a bar or
/// dumbbells (or just the hands) held up overhead, or nothing.
enum LegLoad: Sendable, Equatable {
    case back, front, goblet(kettlebell: Bool), sides, overhead(LegOverhead), free
    /// The squat's other holds (LegSquatHolds.swift): a bar in the crooks of the elbows, a
    /// dumbbell or kettlebell racked on the front of each shoulder (or the right one only), one
    /// weight hanging between the legs, a plate at the chest or held out in front, the ends of a
    /// band at the shoulders, hands behind the head, the end of a landmine bar at the chest, a
    /// bar on the front of the shoulders with the arms held out straight, a trap bar, and a
    /// safety squat bar on the upper back held by its handles in front.
    case zercher, racked(kettlebell: Bool, single: Bool), hang(kettlebell: Bool), plate(reach: Bool), band, prisoner,
         landmine, frankenstein, trapBar, safetyBar
    /// Holds that fit the arms as another hold does (`proxy`) but draw their own weight: a
    /// water bottle (at the chest or hanging), a sandbag hugged to the chest, and a
    /// handle (or a bar in the elbows) on a low cable in front.
    case bottle(hang: Bool), sandbag, cable(zercher: Bool)
    /// Arms that move as the keyframes say, for a squat combined with an arm movement (a press,
    /// a curl, a reach), with a dumbbell closed in each hand or empty hands; and both hands on
    /// a fixed support in front (the two sides of a door frame) for balance.
    case keyframed(LegHands), support
    /// A weight carried along a set way by the hands (LegSquatPaths.swift), and suspension
    /// straps or a towel round a post.
    case path(LegPath), straps(LegStrap)

    typealias V = Body3D.V
    typealias M = Body3D.M

    /// The bar's centre from the joint at the base of the neck, in the rib cage's own axes. On
    /// the back it lies on the trapezius just under the bone that sticks out at the bottom of
    /// the neck; in front it lies in the hollow between the shoulders and the throat.
    static let onBack = V(0, 0.079, 0.004), onFront = V(0, -0.105, -0.012)
    static let backGrip = 0.37, frontGrip = 0.36
    /// In the front rack the fingers point back over the shoulders and this far down (degrees), under the bar.
    static let rackDip = 18.0
    /// Between the hands of a goblet hold: the middle of a kettlebell's handle, or of a
    /// dumbbell's upper head.
    static let atChest = V(0, -0.28, -0.105), headAtChest = V(0, -0.24, -0.085)
    static let hornRadius = 0.012, halfHorns = 0.058, headRadius = 0.06
    /// How far from the middle of a bar held overhead each hand is: the wide grip of a snatch.
    static let overheadGrip = 0.5

    var kinds: [PropKind] {
        switch self {
        case .back, .front: return [.barbell]
        case .goblet(let kettlebell): return [kettlebell ? .kettlebell : .dumbbell]
        case .sides, .overhead(.dumbbells): return [.dumbbell]
        case .overhead(.one(let kettlebell)): return [kettlebell ? .kettlebell : .dumbbell]
        case .overhead(.bar): return [.barbell]
        case .free, .overhead(.hands): return []
        default: return squatKinds
        }
    }

    /// Both hands closed for what they hold.
    func grips(_ body: Body3D) -> [String: HandGrip]? {
        let radius: Double, square: Double
        switch self {
        case .back: (radius, square) = (LegWeights.barRadius, 1.5)
        // Only the fingers are round a front squat's bar, so it lies at a slant to a hand that points a little out.
        case .front: (radius, square) = (LegWeights.barRadius, 3.2)
        case .overhead(.bar): (radius, square) = (LegWeights.barRadius, 1.6)
        case .goblet(let kettlebell): (radius, square) = (kettlebell ? Self.hornRadius : Self.headRadius, 0)
        case .sides, .free, .overhead: (radius, square) = (LegWeights.dumbbellGrip, 0)
        default: (radius, square) = squatGrip
        }
        guard let r = body.grip("r", radius: radius, square: square), let l = body.grip("l", radius: radius, square: square)
        else { return nil }
        return ["r": r, "l": l]
    }

    /// Sets the shoulder blades for the weight; the arms themselves are fitted to it by `take`.
    /// Empty hands hang, or reach forward by `reach` (0...1) to balance hips that sit back.
    func ready(_ pose: inout JointPose, reach: Double? = nil) {
        switch self {
        case .back: break
        case .front: pose.scapula = Scapula(protraction: 1, elevation: 0.3, upRot: 12)
        case .goblet, .sides: pose.scapula = nil
        // Shoulder blades turned up under arms that reach overhead.
        case .overhead(.bar), .overhead(.dumbbells): pose.scapula = Scapula(protraction: 0, elevation: 0.5, upRot: 30)
        case .overhead(.one):
            // The right arm is fitted overhead by `take`; the left is held out to the side.
            pose.scapula = Scapula(protraction: 0, elevation: 0.3, upRot: 20)
            pose.angles.merge(["shoulderAbdL": 70, "shoulderFlexL": 10 + 0.9 * (pose.angles["trunk"] ?? 0),
                               "shoulderRotL": 0, "elbowFlexL": 10, "forearmL": 0]) { $1 }
        case .overhead(.hands):
            // Empty arms stay straight up as the trunk leans under them, the shoulder blades
            // turned up under them as for a bar overhead.
            pose.scapula = Scapula(protraction: 0, elevation: 0.5, upRot: 30)
            pose.angles["shoulderFlex"] = 172 + 0.9 * (pose.angles["trunk"] ?? 0)
            pose.angles["elbowFlex"] = 0
        case .free:
            guard let reach else { break }
            pose.scapula = nil
            let flex: Double = 8 + 70 * reach + 0.9 * (pose.angles["trunk"] ?? 0)
            pose.angles.merge(["shoulderFlex": flex, "shoulderAbd": 4,
                               "shoulderRot": 0, "elbowFlex": 10 - 4 * reach, "forearm": 0]) { $1 }
        default: squatReady(&pose)
        }
    }

    /// Where the weight is from the pelvis, and how heavy next to the body, for a body whose
    /// heads `rel` were placed with the pelvis at the origin.
    func load(_ g: [String: M], _ rel: [String: V]) -> (at: V, mass: Double)? {
        let thorax = g["thorax"] ?? .identity
        let neck = rel["neck"] ?? V(0, 0, 0.6)
        switch self {
        case .back: return (neck + thorax * Self.onBack, 1.0)
        case .front: return (neck + thorax * Self.onFront, 0.8)
        case .goblet(let kettlebell): return (neck + thorax * (kettlebell ? Self.atChest : Self.headAtChest), 0.3)
        case .sides:
            let shoulders = ((rel["humerus.r"] ?? neck) + (rel["humerus.l"] ?? neck)) * 0.5
            return (shoulders + V(0, 0, -0.58), 0.5)
        case .overhead(let what):
            guard what != .hands else { return nil }
            let shoulders = ((rel["humerus.r"] ?? neck) + (rel["humerus.l"] ?? neck)) * 0.5
            if case .one = what { return (shoulders + V(-0.12, 0.02, 0.5), 0.15) }
            return (shoulders + V(0, 0.02, 0.5), what == .bar ? 0.5 : 0.3)
        case .free: return nil
        default: return squatLoad(g, rel)
        }
    }

    /// Closes the hands on the weight, which is at `at` (the pelvis plus `load`'s point), and
    /// returns where its pieces are: the middle of the bar, the point between the hands of a
    /// goblet hold, or the right and left dumbbell.
    func take(_ body: Body3D, _ grips: [String: HandGrip], at: V?, _ g: inout [String: M], _ h: [String: V]) -> [V] {
        // The squat's own holds; a hold with no weight (a band, hands behind the head) has no `at`.
        if let held = squatTake(body, grips, at: at ?? h["pelvis"] ?? V(0, 0, 0), &g, h) { return held }
        guard let at else { return [] }
        let thorax = g["thorax"] ?? .identity
        var held: [V] = []
        // A bar overhead is level, as high as the shorter reach of the two straight arms
        // leaves it, straight above the shoulders.
        var top = Double.infinity
        if case .overhead = self {
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                guard let grip = grips[s], let shoulder = h["humerus.\(s)"] else { continue }
                if case .overhead(.one) = self, s == "l" { continue }
                let reach = body.reach(s, grip, bend: 4), out = self == .overhead(.bar) ? at.x - m * Self.overheadGrip - shoulder.x : -m * 0.04
                top = min(top, shoulder.z + max(0.04, reach * reach - out * out).squareRoot())
            }
        }
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let grip = grips[s] else { continue }
            switch self {
            case .back:
                // Hands outside the shoulders, elbows under the bar and a little behind it.
                body.hold(s, grip, at: at + V(-m * Self.backGrip, 0, 0), across: V(-m, 0, 0),
                          pole: thorax * V(-m * 0.2, 0.35, -1), &g, h)
                held = [at]
            case .front:
                // The clean grip: the bar rests on the shoulders and lies loosely in the fingers of a wrist bent back,
                // the elbows up in front, as high as the wrist lets them.
                let dip: Double = Self.rackDip * .pi / 180
                body.clasp(s, grip, at: at + V(-m * Self.frontGrip, 0, 0), across: V(-m, 0, 0),
                           fingers: thorax * V(0, cos(dip), -sin(dip)), pole: thorax * V(-m * 0.5, -1, 0.05), &g, h)
                held = [at]
            case .goblet(let kettlebell):
                // A hand on each side, thumbs up, elbows tucked under.
                let point = kettlebell ? at + V(-m * Self.halfHorns, 0, 0) : at
                let pole = body.clearPole(s, at: point, pole: V(-m * 0.45, 0.1, -1), from: -0.004, g, h) {
                    body.clasp(s, grip, at: point, across: V(0, 0, -1), fingers: V(0, -1, 0), pole: $0, &$1, h)
                }
                body.clasp(s, grip, at: point, across: V(0, 0, -1), fingers: V(0, -1, 0), pole: pole, &g, h)
                held = [at]
            case .sides:
                // Each dumbbell hangs under its shoulder, clear of the thigh.
                guard let shoulder = h["humerus.\(s)"], let hip = h["femur.\(s)"] else { continue }
                let mid = h["pelvis"]?.x ?? 0
                let x = mid - m * max(abs(shoulder.x - mid) + 0.12, abs(hip.x - mid) + 0.225)
                let reach = body.reach(s, grip, bend: 10)
                let dx = x - shoulder.x
                let point = V(x, shoulder.y, shoulder.z - max(0.04, reach * reach - dx * dx).squareRoot())
                body.hold(s, grip, at: point, across: V(0, 1, 0), pole: V(-m * 0.3, 1, 0), &g, h)
                held.append(point)
            case .overhead(.bar):
                body.hold(s, grip, at: V(at.x - m * Self.overheadGrip, at.y, top), across: V(-m, 0, 0), pole: V(-m, 0.5, -0.3), &g, h)
                held = [V(at.x, at.y, top)]
            case .overhead(.dumbbells), .overhead(.one):
                guard let shoulder = h["humerus.\(s)"] else { continue }
                if case .overhead(.one) = self, s == "l" { continue }
                let point = V(shoulder.x - m * 0.04, at.y, top)
                body.hold(s, grip, at: point, across: V(-m, 0, 0), pole: V(-m, 0.5, -0.3), &g, h)
                held.append(point)
            case .free, .overhead(.hands): break
            default: break
            }
        }
        return held
    }

    /// The weight itself, where `take` said it is.
    func props(_ held: [V]) -> [PropPiece] {
        switch self {
        case .back, .front, .overhead(.bar): return held.first.map { LegWeights.barbell($0) } ?? []
        case .overhead(.dumbbells): return held.flatMap { LegWeights.dumbbell($0, along: V(1, 0, 0)) }
        case .overhead(.one(let kettlebell)):
            guard let at = held.first else { return [] }
            // A kettlebell overhead lies on the back of the forearm.
            return kettlebell ? PropPlan.kettlebell(handle: at, across: V(1, 0, 0), half: 0.06, toward: V(0, 0.8, -0.6).unit)
                : LegWeights.dumbbell(at, along: V(1, 0, 0))
        case .goblet(let kettlebell):
            guard let at = held.first else { return [] }
            return kettlebell ? LegWeights.kettlebell(handle: at, halfHorns: Self.halfHorns, radius: Self.hornRadius)
                : LegWeights.dumbbell(at - V(0, 0, 0.1), along: V(0, 0, 1))
        case .sides: return held.flatMap { LegWeights.dumbbell($0, along: V(0, 1, 0)) }
        case .free, .overhead(.hands): return []
        default: return squatProps(held)
        }
    }

    /// The words of an exercise's name, for a staging that must know the meaning of every one
    /// before it claims the exercise.
    static func words(_ guide: HowToGuide) -> Set<String> {
        Set(guide.exerciseName.split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }
}

// MARK: - Squat and good morning

/// A squat with both feet flat where they stand, under whatever it is loaded with: a bar on the
/// upper back or on the front of the shoulders, one weight held at the chest, a dumbbell in each
/// hand, or nothing. The hips sit back and down as far as the keyframes bend the knees, keeping
/// the load over the middle of the feet. A good morning is the same lifter under the same bar,
/// with the knees nearly straight and the trunk bowing instead.
struct SquatStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// The body under its load, without the equipment that stands on the floor.
    struct Lifter: Sendable {
        let body: Body3D
        let carry: LegLoad
        let depth: LegDepth
        let feet: [LegFootprint]
        let turnout: Double
        let grips: [String: HandGrip]
        /// How far behind the middle of the feet the hips may go.
        var sitBack = 0.35
        /// Whether the knees are pushed out over the toes as they bend (a squat), or only
        /// point the way the feet do (a good morning, whose knees hardly bend).
        var overToes = false
        /// The bar's mass as a share of the body's, for a squat under a loaded bar.
        var barMass: Double?
        /// How far the heels stand raised on small plates, in degrees of the foot's tilt.
        var raise = 0.0
        /// The floor end of a landmine bar and the bar's length from it to the hands: the hands
        /// keep to that arc, and the hips sit back or come forward as far as it takes them.
        var pivot: (at: V, length: Double)?
        /// The share of the keyframes' trunk lean the lifter keeps.
        var upright = 1.0
        /// How low the weight may go: a trap bar's plates stop on the floor.
        var lowest: Double?
        /// How low the hips may go: on a bench behind, they stop where they touch it.
        var seated: Double?
        /// How far behind the middle of the feet the weight is balanced, for a lifter who leans
        /// back against a cable that pulls forward.
        var leanBack = 0.0
        /// The lean back grows with the depth of the squat, from an eighth of it standing tall: a
        /// lifter hanging back from a towel stands close to it at the top of the row.
        var leanWithDepth = false
        /// How far behind the middle of the feet the weight is balanced once the hips are on a box
        /// or bench, which then carries part of it: the lifter sits back (Swinton et al. 2012).
        var seatLean = 0.0
        /// Hands that hold the end of a band overhead are closed on it.
        var closed = false
        /// The low pulley (or band anchor) in front that a cable runs from to the hands.
        var pulley: V?
        /// Degrees of knee and hip bend added at the bottom, for a squat that goes deeper than
        /// its keyframes (fading in with the depth).
        var deeper = 0.0
        /// The middle between the hands on a fixed support in front, which they keep to.
        var support: V?
        /// A landmine bar end pressed up and forward along its arc as the keyframes' `path` goes to 1.
        var landminePress = false
        /// How far a shin tilts forward over a flat foot, in degrees: strong lifters bend the ankle
        /// 37 (standard deviation 4) degrees at the bottom of a free squat (Swinton et al. 2012).
        /// A pose that needs more leans the trunk a little more, then goes less deep.
        var shinLimit: Double? = 40
        /// The most lean that is added to keep the shins within `shinLimit`, in degrees.
        static let extraLean = 15.0
        /// The least space between the middles of two knees that cave in: a knee is about 10 cm wide.
        static let kneeRoom = 0.12
        /// A low-bar back squat: the bar lower on the back, on the rear deltoids, with a wider grip.
        var lowBar = false
        /// A low bar sits this much lower and further back than a high bar, from the neck in the
        /// rib cage's axes (Glassbrook et al. 2017: on the rear deltoids, about 5 cm under the high bar).
        static let lowBack = V(0, 0.087, -0.055)
        /// Half the distance between the hands on a low bar: wider than a high bar's grip.
        static let lowGrip = 0.4

        /// How far outside the line of its foot (from the ankle through the ball) each knee is,
        /// in metres, on average.
        func kneesOutside(_ h: [String: V], _ feet: [LegFootprint]) -> Double {
            var sum = 0.0
            for f in feet {
                guard let knee = h["shin.\(f.side)"] else { continue }
                let m = f.side == "r" ? 1.0 : -1.0
                let d = (knee - f.ankle).flat
                let across = d - f.toe * d.dot(f.toe)
                sum += -m * across.x
            }
            return sum / Double(max(1, feet.count))
        }

        /// The larger tilt from the vertical of the shins that stand on the floor, in degrees.
        func shinTilt(_ frame: BodyFrame, _ pose: JointPose) -> Double {
            // The long leg of a side shift slopes out to its foot: only the bent one counts.
            let shift = LegMoves.value(pose, "shift")
            return feet.compactMap { f -> Double? in
                if shift > 0 && f.side == "l" || shift < 0 && f.side == "r" { return nil }
                guard LegMoves.value(pose, f.side == "r" ? "liftR" : "liftL") <= 0, let k = frame.heads["shin.\(f.side)"], let a = frame.heads["foot.\(f.side)"] else { return nil }
                let d = V(k[0] - a[0], k[1] - a[1], k[2] - a[2])
                return acos(min(1, max(-1, d.z / max(1e-6, d.length)))) * 180 / .pi
            }.max() ?? 0
        }

        /// How far the heels are raised off the floor in a pose, in degrees of the foot's tilt.
        func heelRise(_ pose: JointPose) -> Double {
            raise + min(30, max(0, -depth.off("ankleDorsi", pose) - 3) * 1.5)
        }

        /// The body for one pose, and where its weights are (see `LegLoad.take`).
        func solve(_ pose: JointPose) -> (frame: BodyFrame, held: [V]) {
            var pose = pose
            // Raised heels add their tilt to what the ankles allow.
            // Knees that cave in tilt the shins inward as well as forward: only the forward part is
            // the ankle's, so a deep squat that caves in stays about as deep.
            let caved = max(0, -(depth.off("hipAbd", pose) + depth.off("hipRot", pose)))
            let limit = LegMoves.lowered(pose) ? nil : shinLimit.map { $0 + heelRise(pose) + min(15, 0.5 * caved) }
            // Too deep for the weight, the seat or the ankles: the squat stops where the weight
            // reaches its lowest, where the hips sit on a bench, or where the ankles bend no more.
            func fits(_ made: (frame: BodyFrame, held: [V])) -> Bool {
                if let lowest, let z = made.held.first?.z, z < lowest { return false }
                if let seated, let z = made.frame.heads["pelvis"]?[2], z < seated { return false }
                if let limit, shinTilt(made.frame, pose) > limit + 0.05 { return false }
                return true
            }
            var made = posed(pose)
            if let limit, shinTilt(made.frame, pose) > limit {
                // More lean takes the hips back and the shins up.
                let trunk = pose.angles["trunk"] ?? 0
                var lo = 0.0, hi = 1.0
                for _ in 0..<7 {
                    let mid = (lo + hi) / 2
                    pose.angles["trunk"] = trunk + mid * Self.extraLean
                    if shinTilt(posed(pose).frame, pose) > limit { lo = mid } else { hi = mid }
                }
                pose.angles["trunk"] = trunk + hi * Self.extraLean
                made = posed(pose)
            }
            guard !fits(made) else { return made }
            var lo = 0.0, hi = 1.0
            var best = posed(Self.shallower(pose, 0))
            for _ in 0..<8 {
                let mid = (lo + hi) / 2, tried = posed(Self.shallower(pose, mid))
                if fits(tried) { (lo, best) = (mid, tried) } else { hi = mid }
            }
            return best
        }

        /// How far behind the middle of the feet the weight may go in a squat that two straps steady.
        static let steadyBack = 0.08

        /// The lifter standing tall with the load, for a hold whose keyframes never stand: the rack
        /// it is taken from is as high as it is carried standing.
        func standing(_ guide: HowToGuide) -> (frame: BodyFrame, held: [V])? {
            guard let key = guide.keyframes.first else { return nil }
            return posed(Self.shallower(key.pose, 0.02))
        }

        /// The pose with its knee bend, trunk lean and ankle bend cut to a `share` of themselves.
        static func shallower(_ pose: JointPose, _ share: Double) -> JointPose {
            var pose = pose
            for key in ["kneeFlex", "trunk", "ankleDorsi", "hipFlex"] { pose.angles[key] = (pose.angles[key] ?? 0) * share }
            return pose
        }

        func posed(_ pose: JointPose) -> (frame: BodyFrame, held: [V]) {
            if LegMoves.lowered(pose) { return kneeling(pose) }
            // Feet the keyframes move: the body is stood over the middle between them, then
            // moved across with them.
            let (stepped, lift) = LegMoves.moved(self.feet, pose)
            let across = stepped.map(\.ankle.x).reduce(0, +) / Double(max(1, stepped.count))
            let feet = stepped.map { $0.moved(by: V(-across, 0, 0)) }
            // Toes the keyframes turn further out take the knees with them.
            let turnout = self.turnout + (LegMoves.value(pose, "turnR") + LegMoves.value(pose, "turnL")) / 2
            var pose = pose
            if upright != 1 { pose.angles["trunk"] = (pose.angles["trunk"] ?? 0) * upright }
            if deeper != 0 {
                let u = depth(pose)
                for (key, share) in [("kneeFlex", 1.0), ("hipFlex", 1.0), ("ankleDorsi", 0.3)] {
                    pose.angles[key] = (pose.angles[key] ?? 0) + deeper * share * u
                }
            }
            carry.ready(&pose, reach: depth(pose))
            // Free arms reach forward past level as the squat goes down. Near 90 degrees of
            // shoulder flexion the arm's turn is badly defined with the arms almost parallel, and
            // the hands flick in during a quick move; arms a little apart pass it smoothly.
            if carry == .free { pose.angles["shoulderAbd"] = 10 }
            var g = body.rotations(pose)
            let rel0 = body.place(g, root: V(0, 0, 0))
            var carried = carry.load(g, rel0)
            // A weight on its way: where the keyframes' `path` value puts it.
            let u = pose.angles["path"] ?? 0
            if case .path(let path) = carry { carried = (path.point(u, body, grips, g, rel0), path.mass) }
            // A loaded bar outweighs the share LegLoad gives it for lighter work, which keeps the
            // bar over the middle of the feet, as a balanced barbell squat has it.
            if let bar = barMass, let c = carried { carried = (c.at, max(c.mass, bar)) }
            if lowBar, carry == .back, let c = carried, let thorax = g["thorax"] {
                carried = (c.at + thorax * (Self.lowBack - LegLoad.onBack), c.mass)
            }
            let knee = pose.angles["kneeFlex"] ?? 0
            let heel = heelRise(pose)
            // Where along the feet the weight is: their middle, unless the hands must keep to a
            // landmine's arc. Higher up the arc the bar end is further from the body, and the
            // lifter leans into the bar from the ankles to keep the hands on it; the bar takes
            // the part of the weight that is then ahead of the feet.
            let down = min(1, max(0, (depth(pose) - 0.55) / 0.45))
            let lean = (leanWithDepth ? leanBack * (0.13 + 0.87 * depth(pose)) : leanBack) + seatLean * down * down * (3 - 2 * down)
            var over: Double? = lean != 0
                ? feet.map { $0.ankle.y - 0.055 * abs($0.toe.y) }.reduce(0, +) / Double(max(1, feet.count)) + lean : nil
            if let pivot, let c = carried {
                let middle = feet.map { $0.ankle.y - 0.055 * abs($0.toe.y) }.reduce(0, +) / Double(max(1, feet.count))
                var shift = 0.0
                for _ in 0..<6 {
                    var t = g
                    let r = body.stand(&t, on: feet, knee: knee, kneeTurn: turnout, heel: heel, load: c,
                                       over: middle + shift, sitBack: sitBack)["pelvis"] ?? V(0, 0, 0)
                    let d = r + c.at - pivot.at
                    let along = max(0.3, abs(d.y) / max(0.01, d.length))
                    shift = min(0.02, max(-SquatGear.landmineLean, shift - (d.length - pivot.length) / along))
                }
                over = middle + shift
            }

            // Hanging from a strap or a towel on long arms: the body sits as far back as the strap and
            // the straight arm let it, so shoulder, hand and anchor are on one line.
            // Two straps only steady a squat: its weight stays over the feet, and the hips go back only
            // the few centimetres that make the arms long.
            let both = carry == .straps(.both)
            let hang = min(1, max(0, LegMoves.value(pose, "taut")))
            func hung(_ turn: Double) -> Double? {
                guard hang > 0, case .straps(let strap) = carry, let grip = grips["r"] else { return nil }
                let middle = feet.map { $0.ankle.y - 0.055 * abs($0.toe.y) }.reduce(0, +) / Double(max(1, feet.count))
                let reach = body.reach("r", grip, bend: 5)
                let (from, far) = strap == .towel ? (SquatGear.towelGrip, reach) : (strap.anchor.at, strap.anchor.length + reach)
                var (shift, most) = (0.0, both ? Self.steadyBack : sitBack)
                for _ in 0..<12 {
                    var t = g
                    let mid = (shift + most) / 2
                    let h = body.stand(&t, on: feet, knee: knee, kneeTurn: turn, heel: heel, over: middle + mid, sitBack: sitBack)
                    guard let rs = h["humerus.r"], let ls = h["humerus.l"] else { break }
                    let d = (strap == .towel || strap == .both ? (rs + ls) * 0.5 : rs) - from
                    if d.length < far { shift = mid } else { most = mid }
                }
                return middle + lean + (shift - lean) * hang
            }
            over = hung(turnout) ?? over

            // Weights on straight arms stay close to the legs, wherever the legs have come to.
            if case .path(let path) = carry, path.followsLegs, u < 1 {
                // On its way up from the legs it goes from there to the end of its way.
                let end = path.point(1, body, grips, g, rel0), share = max(0, u) * max(0, u) * (3 - 2 * max(0, u))
                // (From the body without the weight, so a deep squat finds the place close to the calves.)
                for i in 0..<5 {
                    var t = g
                    let h = body.stand(&t, on: feet, knee: knee, kneeTurn: turnout, heel: heel, load: i == 0 ? nil : carried, over: over, sitBack: sitBack)
                    guard let root = h["pelvis"], let at = path.besideLegs(body, grips, h) else { break }
                    let low = at - root
                    // Between the two it passes in front of the belly.
                    let round = V(0, -LegPath.round * 4 * share * (1 - share), 0)
                    carried = (path == .uprightRow ? low + (end - low) * share + round : low, max(path.mass, barMass ?? 0))
                }
            }

            // Good form keeps each bent knee over its foot, in line with the second toe. With the
            // feet wider than the hips, a knee that only points the way the foot does ends up
            // inside it, so the knee is turned out until it is over the foot line (found from two
            // tries, as the turn moves the knee almost in proportion). Nearly straight legs need
            // none, so the turn fades in over the first degrees of knee bend.
            var good = turnout
            if overToes, knee > 10 {
                func outside(_ turn: Double) -> Double {
                    var t = g
                    return kneesOutside(body.stand(&t, on: feet, knee: knee, kneeTurn: turn, heel: heel,
                                                   load: carried, over: over, sitBack: sitBack), feet)
                }
                let a = outside(turnout), b = outside(turnout + 15)
                if abs(b - a) > 1e-4 {
                    let over = min(turnout + 30, max(turnout, turnout - 15 * a / (b - a)))
                    good = turnout + (over - turnout) * min(1, (knee - 10) / 30)
                }
            }
            // Knees turned out bring the shoulders closer to the anchor: the arms are fitted again.
            if both { over = hung(good) ?? over }
            // Knees that cave in point inside the toes; heels that lift leave the floor.
            let inward = depth.off("hipAbd", pose) + depth.off("hipRot", pose)
            var turn = min(80, max(-25, good + inward))
            if overToes, inward < -1, good > turn {
                // The knees come toward each other, but the legs never go into each other.
                func apart(_ turn: Double) -> Double {
                    var t = g
                    let h = body.stand(&t, on: feet, knee: knee, kneeTurn: turn, heel: heel, load: carried, over: over, sitBack: sitBack)
                    guard let r = h["shin.r"], let l = h["shin.l"] else { return .infinity }
                    return l.x - r.x
                }
                if apart(turn) < Self.kneeRoom {
                    var (low, high) = (turn, good)
                    for _ in 0..<12 {
                        let mid = (low + high) / 2
                        if apart(mid) < Self.kneeRoom { low = mid } else { high = mid }
                    }
                    turn = high
                }
            }
            let shift = LegMoves.value(pose, "shift")
            var h = shift != 0 ? shifted(pose, shift, on: feet, turnout: turnout, load: carried, over: over, heel: heel, &g) : body.stand(&g, on: feet, knee: knee, kneeTurn: turn, heel: heel,
                               load: carried, over: over, sitBack: sitBack)
            if lift.values.contains(where: { $0 > 0 }) {
                lifting(feet, lift, &g, h)
                h = body.place(g, root: h["pelvis"] ?? V(0, 0, 0))
            }
            let root = (h["pelvis"] ?? V(0, 0, 0)) + V(across, 0, 0)
            // Long arms point along the band or cable they hold.
            let taut = min(1, max(0, LegMoves.value(pose, "taut")))
            if across != 0 { h = body.place(g, root: root) }
            var at = carried.map { root + $0.at }
            // A landmine bar is rigid: its end stays on the arc round the pivot. The hands keep to
            // it, a few centimetres along the bar from where they would hold it at the chest.
            // Pressed, the bar end goes up and forward along the arc to where the arms are straight:
            // the point on the arc as far from the shoulders as the arms reach (elbows 5 degrees).
            if landminePress, let a = at, let pivot, let rs = h["humerus.r"], let ls = h["humerus.l"], let grip = grips["r"] {
                let share = min(1, max(0, u))
                if share > 0 {
                    let mid = (rs + ls) * 0.5
                    let reach = (body.reach("r", grip, bend: 5) * body.reach("r", grip, bend: 5) - 0.03 * 0.03).squareRoot()
                    // The bar turns in the plane through the pivot along the body's forward line.
                    let c = V(a.x, pivot.at.y, pivot.at.z), s = V(a.x, mid.y, mid.z)
                    let r2 = max(0.01, reach * reach - (mid.x - a.x) * (mid.x - a.x)).squareRoot()
                    let d = (s - c).length
                    if d > 1e-6, d < pivot.length + r2, d > abs(pivot.length - r2) {
                        let along = (pivot.length * pivot.length - r2 * r2 + d * d) / (2 * d)
                        let off = max(0, pivot.length * pivot.length - along * along).squareRoot()
                        let e = (s - c) * (1 / d), n = V(0, -e.z, e.y)
                        // Of the two crossings, the one above the line from the pivot to the shoulders.
                        let p1 = c + e * along + n * off, p2 = c + e * along - n * off
                        let top = p1.z > p2.z ? p1 : p2
                        at = a + (top - a) * share
                    }
                }
            }
            if let pivot, let a = at { at = pivot.at + (a - pivot.at).unit * pivot.length }
            if let support { at = support }
            // Straps keep their length: the hands are on them where the arms point.
            // The towel's ends stay where the hands hold them, pulled taut from the post; straps
            // held overhead go where the arms take them (taken in as the lifter goes down).
            if case .straps(let strap) = carry, let r = h["hand.r"], let l = h["hand.l"] {
                let anchor = strap.anchor, fk = strap == .single || strap == .pull ? r : (r + l) * 0.5
                if strap == .both, taut > 0, let rs = h["humerus.r"], let ls = h["humerus.l"] {
                    at = anchor.at + (fk + ((rs + ls) * 0.5 - fk) * taut - anchor.at).unit * anchor.length
                } else if strap == .pull, taut > 0, let shoulder = h["humerus.r"] {
                    at = anchor.at + (fk + (shoulder - fk) * taut - anchor.at).unit * anchor.length
                } else { at = strap == .towel ? SquatGear.towelGrip : strap == .overhead ? fk : anchor.at + (fk - anchor.at).unit * anchor.length }
            }
            if taut > 0, let pulley, case .keyframed(let hands) = carry, hands.line {
                LegLoad.alongLine(body, grips, to: pulley, taut: taut, apart: hands == .rope ? 0.05 : 0.12,
                                  sides: hands == .handles(single: true) ? ["r"] : ["r", "l"], &g, h)
                h = body.place(g, root: root)
            }
            let held: [V]
            if case .path(let path) = carry {
                held = path.take(body, grips, at: at ?? root, u: u, &g, h)
            } else if lowBar, carry == .back, let at {
                // Hands wider than for a high bar, wrists straight, elbows down and a little out behind the bar.
                let thorax = g["thorax"] ?? .identity
                for (s, m) in [("r", 1.0), ("l", -1.0)] {
                    guard let grip = grips[s] else { continue }
                    body.hold(s, grip, at: at + V(-m * Self.lowGrip, 0, 0), across: V(-m, 0, 0),
                              pole: thorax * V(-m, 0.4, -1), &g, h)
                }
                held = [at]
            } else {
                held = carry.take(body, grips, at: at, &g, h)
            }
            if closed {
                for s in ["r", "l"] {
                    guard let grip = grips[s], let hand = g["hand.\(s)"] else { continue }
                    for (bone, turn) in grip.turns { g[bone] = hand * turn }
                }
            }
            h = body.place(g, root: root)
            return (body.made(g, h, floor: 0), held)
        }
    }

    let lifter: Lifter
    let setup: SquatSetup
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let hinge = guide.familyID == "back-extension"
        // Subtypes that differ in text, timing or footing are staged as the squat they are.
        let subtype = hinge ? guide.subtypeID : SquatSetup.base(guide.subtypeID)
        guard let setup = hinge ? Self.hinge(for: guide).map({ SquatSetup(carry: $0) }) : SquatSetup(guide),
              let grips = setup.carry.grips(body), let hip = body.head["femur.l"] else { return nil }
        let carry = setup.carry
        self.setup = setup

        // The stance the keyframes spread the hips to: heels under the shoulders for a plain
        // squat, wider with the toes further out for a sumo squat. Dumbbells at the sides need
        // the knees inside them, and a good morning stands with the feet under the hips.
        let name = guide.exerciseName
        let top = (guide.keyframes.first { $0.phase == "Top" } ?? guide.keyframes.first)?.pose.angles ?? [:]
        var half = hip.x + 0.47 * sin((top["hipAbd"] ?? 15) * .pi / 180)
        var out = top["hipRot"] ?? 20
        if name.contains("sumo"), subtype != "sumo" { (half, out) = (hip.x + 0.235, 40) }
        if carry == .sides { (half, out) = (hip.x + 0.05, 12) }
        // The knees stay between the handles of a trap bar, inside the arms.
        if carry == .trapBar { (half, out) = (hip.x + 0.06, 12) }
        if hinge { (half, out) = (hip.x + 0.07, 12) }
        // Both feet on the top of the dome, about hip width.
        if setup.deficit?.support == .bosu { (half, out) = (hip.x + 0.04, 14) }
        if name.contains("narrow") { (half, out) = (hip.x + 0.03, 8) }
        // A side shift needs a stance so wide that the other leg is straight when one knee bends to a
        // level thigh; both feet turn out a little.
        if guide.subtypeID == "clock" { (half, out) = (SquatGear.clockHalf, 20) }
        // A bell that hangs between two supports needs room between them.
        if setup.deficit?.support == .steps, carry == .hang(kettlebell: true) { half = max(half, 0.25) }
        let feet = [("r", -1.0), ("l", 1.0)].compactMap {
            body.footprint($0.0, x: $0.1 * half, y: 0, turnout: out, floor: setup.deficit?.height ?? 0)
        }
        guard feet.count == 2 else { return nil }
        var lifter = Lifter(body: body, carry: carry, depth: LegDepth(subtype == "lateral-step" && guide.subtypeID != subtype
                                ? guide.keyframes + guide.keyframes.prefix(1).map { Keyframe(t: 1, pose: Lifter.shallower($0.pose, 0)) }  // never stands
                                : guide.keyframes), feet: feet, turnout: out,
                            grips: grips, sitBack: hinge ? 0.24 : 0.35, overToes: !hinge,
                            barMass: !hinge && carry.barbell ? 1.5 : nil)
        if setup.heels { lifter.raise = SquatGear.heelTilt(body) }
        // A plain or box squat's keyframes lean the trunk as a back squat does; a weight in
        // front keeps it as upright as a front squat.
        if subtype == nil || (subtype == "box" && carry != .goblet(kettlebell: true) && carry != .cable(zercher: false)), carry.inFront { lifter.upright = LegLoad.uprightTrunk }
        // A weight held out in front or upright before the chest balances hips that sit back under
        // an upright trunk.
        if carry == .plate(reach: true) || carry == .path(.mace) { lifter.upright = LegLoad.uprightTrunk }
        // The hips rest on the box, which takes part of the weight.
        if subtype == "box" { lifter.seatLean = guide.subtypeID == "chair" && carry == .sides ? 0.13 : 0.09 }
        if setup.bandUnder { lifter.closed = true }
        // A bar held behind the legs stops with its plates just off the floor.
        if carry == .path(.behind(bar: true)) { (lifter.lowest, lifter.barMass) = (LegWeights.plateRadius + 0.005, 0.8) }
        if carry == .trapBar { lifter.lowest = LegWeights.plateRadius + 0.005 }
        // The bar held on long arms in front stops with its plates clear of the floor.
        if subtype == "upright-row" { (lifter.lowest, lifter.barMass) = (LegWeights.plateRadius + 0.03, 1.0) }
        // A bottle held by its neck between the legs stops just off the floor.
        if carry == .bottle(hang: true) { lifter.lowest = 0.29 }
        // Raised heels let the knees travel further forward and the trunk stand more upright
        // (Monteiro et al. 2022: less trunk inclination on a 25 mm wedge than barefoot).
        if setup.heels { lifter.upright *= 0.85 }
        // A safety squat bar's weight hangs in front of its pad: the same knee bend as a back
        // squat with less trunk lean (Hecker et al. 2018).
        if carry == .safetyBar { lifter.upright *= 0.85 }
        // Feet raised on two supports let a weight that hangs between them go below the feet:
        // the hips go further down than in a sumo squat on the floor.
        // It stops where the weight would touch the floor between low supports.
        if case .hang(let kettlebell) = carry, setup.deficit != nil {
            lifter.deeper = 15
            lifter.lowest = kettlebell ? 0.31 : 0.245
        }
        // On the floor, a weight that hangs between the legs stops just as it would touch the
        // floor (a rounded back or a deep sumo squat would otherwise put it through).
        if case .hang(let kettlebell) = carry, setup.deficit == nil { lifter.lowest = kettlebell ? 0.31 : 0.245 }
        // A front squat to a bench sits down onto a bench of the usual height.
        if subtype == "front-box", setup.seat == .bench { lifter.seated = SquatGear.benchTop + 0.105 }
        // A low cable in front pulls the weight forward: the lifter sits back against it.
        if setup.cable { lifter.leanBack = 0.04 }
        // Hands on a support in front at about chest height let the hips sit further back.
        if carry == .support {
            var grip = SquatGear.supportGrip
            if subtype == "hold" { grip.z = SquatGear.lowGrip }
            lifter.support = grip
            lifter.leanBack = 0.13
            lifter.leanWithDepth = true
        }
        // On tiptoe: the heels high off the floor all the way down and up.
        if setup.tiptoe { lifter.raise = SquatGear.tiptoe }
        let deepest = guide.keyframes.max { ($0.pose.angles["kneeFlex"] ?? 0) < ($1.pose.angles["kneeFlex"] ?? 0) }
        // A landmine's pivot is on the floor in front, where the hands at the top and at the
        // bottom are both as near the bar's length from it as one point can be.
        if carry == .landmine {
            if let deepest, let low = lifter.solve(deepest.pose).held.first { lifter.pivot = SquatGear.pivot(low) }
        }
        if setup.cable, let first = guide.keyframes.first, let top = lifter.solve(first.pose).held.first {
            lifter.pulley = SquatGear.pulley(in: top)
        }
        // Handles or a rope on a line from an anchor in front at waist height, or at the side.
        if case .keyframed(let hands) = carry, hands.line, let first = guide.keyframes.first,
           let top = lifter.solve(first.pose).held.first {
            lifter.pulley = SquatGear.line(subtype, top: top)
            if subtype != "band-twist" { lifter.leanBack = 0.04 }
        }
        // Straps take a little of the weight: the hips sit further back.
        if case .straps(let strap) = carry, strap != .towel { lifter.leanBack = 0.1 }
        // Both straps only steady the lifter: the weight stays over the feet, as in a free squat.
        if carry == .straps(.both) { lifter.leanBack = 0 }
        // One strap for a pull: the lifter hangs back from it on a long arm at the bottom.
        if carry == .straps(.pull) {
            (lifter.leanBack, lifter.leanWithDepth, lifter.sitBack) = (0.23, true, 0.65)
        }
        // A towel round a post: the lifter hangs back from it on long arms at the bottom, the
        // body leaning back from the ankles at the top, the trunk kept upright.
        if carry == .straps(.towel) {
            lifter.leanBack = 0.22
            lifter.leanWithDepth = true
            lifter.sitBack = 0.65
        }
        if subtype == "landmine-press" { lifter.landminePress = true }
        if subtype == "low-bar", carry == .back { lifter.lowBar = true }
        // Hips that go too low, in a mistake, still stop on the box or the bench.
        if setup.seat != nil, lifter.seated == nil, let deepest, let at = lifter.solve(deepest.pose).frame.heads["pelvis"] {
            lifter.seated = at[2] - 0.004
        }
        self.lifter = lifter

        var kinds = carry.kinds
        var pieces: [PropPiece] = []
        // A box squat goes down until the hips touch the box or bench behind.
        if let seat = setup.seat, let deepest, var at = lifter.solve(deepest.pose).frame.heads["pelvis"] {
            if subtype == "front-box", seat == .bench { at[1] += 0.02 }
            // The skin of a seated squat's buttocks is 17.5 cm under the hip joints: they press 2.5 cm flat.
            let top = at[2] - 0.15
            // Its front edge is behind the heels.
            let heel = (feet.map(\.ankle.y).max() ?? 0) + 0.09
            if seat == .bench {
                kinds.append(.bench)
                let front = max(at[1] - 0.09, heel), back = at[1] + 1.0
                pieces.append(Plan.box(V(0, (front + back) / 2, top - 0.04), (0.3, back - front, 0.08), .pad))
                for y in [front + 0.12, back - 0.12] {
                    pieces.append(Plan.box(V(0, y, (top - 0.08) / 2), (0.24, 0.05, top - 0.08), .metal))
                }
            } else {
                kinds.append(.box)
                pieces.append(Plan.box(V(0, max(at[1] - 0.075, heel) + 0.225, top / 2), (0.5, 0.45, top), .wood))
            }
        }
        // Heels on small plates, feet on a platform or on two supports with a gap between.
        if setup.heels { pieces += SquatGear.heelPlates(body, feet) }
        if let deficit = setup.deficit {
            let (p, k) = SquatGear.platform(feet, deficit)
            pieces += p
            kinds += k
        }
        let frames = guide.keyframes.map { lifter.solve($0.pose) }
        if setup.pins, let bottom = frames.compactMap({ $0.held.first }).min(by: { $0.z < $1.z }) {
            // A power rack with its safety pins just under the bar at the bottom.
            let ys = frames.compactMap { $0.held.first?.y } + frames.compactMap { $0.frame.heads["pelvis"]?[1] }
            pieces += SquatGear.powerRack(front: (ys.min() ?? 0) - 0.3, back: (ys.max() ?? 0) + 0.3,
                                          pins: bottom.z - LegWeights.barRadius - SquatGear.pinRadius)
        } else if !hinge, carry.offRack, let top = subtype == "zercher-hold" ? lifter.standing(guide)?.held.first : frames.first?.held.first {
            // A bar squatted with comes off a rack in front: the lifter has stepped back out of it,
            // two or three short steps, so the bar, its plates and the knees pass clear of the
            // hooks (and the near upright does not hide the lifter from the camera). The
            // hooks are a little under the bar as it rides when the lifter stands tall, and the
            // spotter arms a hand's width under it at the bottom.
            let bars = frames.compactMap { $0.held.first }
            let front = (bars.map(\.y).min() ?? top.y) - 0.8, low = bars.map(\.z).min() ?? top.z
            pieces += LegWeights.rack(y: front, height: top.z - 0.07, spot: low - LegWeights.barRadius - 0.08,
                                      back: (bars.map(\.y).max() ?? top.y) + 0.2)
        }
        if carry == .landmine, let pivot = lifter.pivot { pieces += SquatGear.landmineBase(pivot.at) }
        // A cable tower in front with its pulley low, or the post a band is tied to.
        if let pulley = lifter.pulley { pieces += SquatGear.tower(pulley, band: guide.equipment == "band") }
        if carry == .support { pieces += SquatGear.uprights() }
        if case .straps(let strap) = carry { pieces += SquatGear.strapFrame(strap) }
        if setup.kneeBand || setup.bellBand { kinds.append(.band) }
        // A bench beside the lifter under the foot that stands up on it.
        if subtype == "side-bench", let first = guide.keyframes.first,
           let up = LegMoves.moved(feet, first.pose).prints.first(where: { $0.side == "l" }) {
            kinds.append(.bench)
            let top = SquatGear.benchTop
            pieces.append(Plan.box(V(up.ankle.x + 0.06, up.ankle.y + 0.1, top - 0.04), (0.3, 1.2, 0.08), .pad))
            for y in [up.ankle.y - 0.35, up.ankle.y + 0.55] {
                pieces.append(Plan.box(V(up.ankle.x + 0.06, y, (top - 0.08) / 2), (0.24, 0.05, top - 0.08), .metal))
            }
        }
        if let extra = setup.bar { kinds += extra.kinds }
        self.kinds = kinds
        fixed = pieces
    }

    /// A standing good morning with the bar on the upper back.
    static func hinge(for guide: HowToGuide) -> LegLoad? {
        guard guide.subtypeID == "good-morning", guide.equipment == "barbell" else { return nil }
        return LegLoad.words(guide).isSubset(of: ["barbell", "good", "morning", "stiff", "leg"]) ? .back : nil
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, held) = lifter.solve(pose)
        return (frame, lifter.carry.props(held) + SquatGear.moving(setup, lifter, frame, held))
    }
}

// MARK: - Wall sit

/// A wall sit: the back flat on a wall, the feet flat on the floor in front of it, held still.
/// The body takes the keyframes' angles as they are (thighs level, shins upright); its feet are
/// put on the floor and the wall is drawn just behind the back. Arms hang, or hold a dumbbell
/// at each side.
struct WallSitStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// A wall sit held still, or with one foot at a time lifted; a slide up and down the wall,
    /// or with a stability ball between the back and the wall.
    static let subtypes: Set<String> = ["wall-sit", "wall-march", "wall-slide", "ball-wall"]

    let body: Body3D
    let carry: LegLoad
    let grips: [String: HandGrip]
    let kinds: [PropKind]
    let fixed: [PropPiece]

    /// Where the wall's face is, along the body's forward axis.
    let face: Double
    /// The feet together, the knees pointing straight ahead.
    let narrow: Bool
    /// Feet wide and turned out, for a sumo squat.
    let sumo: Bool
    /// The share of the keyframes' knee and hip bend kept: a quarter squat goes less deep.
    let share: Double
    /// Where the ankles stay, for a squat that slides up and down the wall: the feet stand
    /// where the deepest pose has them. Nil for a hold, whose feet are where the pose puts them.
    let ankles: [String: V]?
    /// How the feet are turned out, when they are.
    let footTurn: [String: M]
    /// How much further out than its hip each foot of a sumo squat stands, and its toe-out.
    static let sumoHalf = 0.235, sumoTurnout = 40.0
    /// The radius of a stability ball between the lower back and the wall.
    let ball: Double?
    /// How high the feet stand on a platform.
    let raised: Double
    /// A loop band round the thighs above the knees.
    let band: Bool

    /// How far the skin of the back is behind the bone heads it is measured from.
    static let backDepth = 0.11
    static let ballRadius = 0.3, deficit = 0.1

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let subtype = SquatSetup.base(guide.subtypeID), Self.subtypes.contains(subtype), let carry = Self.carry(for: guide),
              let grips = carry.grips(body), let deepest = guide.keyframes.max(by: {
                  ($0.pose.angles["kneeFlex"] ?? 0) < ($1.pose.angles["kneeFlex"] ?? 0) }) else { return nil }
        let words = LegLoad.words(guide)
        narrow = words.contains("narrow")
        sumo = words.contains("sumo")
        share = words.contains("quarter") ? 0.6 : 1
        raised = words.contains("deficit") ? Self.deficit : 0
        band = words.contains("banded")
        ball = subtype == "ball-wall" ? Self.ballRadius : nil
        self.body = body
        self.carry = carry
        self.grips = grips
        // The wall's face touches the back of the pelvis and the shoulder blades (or the ball,
        // which touches both).
        var h = Self.placed(body, Self.stance(deepest.pose, narrow: narrow, sumo: sumo, share: share), floor: raised).h
        let back = ["pelvis", "thorax", "scapula.r", "scapula.l"].compactMap { h[$0]?.y }.max() ?? 0
        // The ball presses into the small of the back a little.
        face = back + Self.backDepth + 2 * (ball ?? 0) - (ball == nil ? 0 : 0.025)
        var turns: [String: M] = [:]
        if sumo, subtype != "wall-sit", let hip = h["femur.l"], let knee = h["shin.l"], let rest = body.head["femur.l"] {
            // Wide feet turned out, each ankle under its knee when the thighs are level.
            let half = rest.x + Self.sumoHalf, thigh = (knee - hip).length
            let ahead = hip.y - max(0.01, thigh * thigh - Self.sumoHalf * Self.sumoHalf).squareRoot()
            for (s, m) in [("r", -1.0), ("l", 1.0)] {
                guard let f = body.footprint(s, x: m * half, y: ahead, turnout: Self.sumoTurnout, floor: raised) else { continue }
                h["foot.\(s)"] = f.ankle
                turns[s] = f.turn
            }
        }
        footTurn = turns
        ankles = ["wall-slide", "ball-wall"].contains(subtype)
            ? ["r": h["foot.r"], "l": h["foot.l"]].compactMapValues { $0 } : nil
        var pieces = [PropPlan.box(V(0, face + 0.05, 1.0), (1.6, 0.1, 2.0), .wood)]
        var kinds = carry.kinds
        if raised > 0 { kinds.append(.step) }
        if ball != nil { kinds.append(.stabilityBall) }
        if band { kinds.append(.band) }
        self.kinds = kinds
        fixed = pieces
    }

    static func carry(for guide: HowToGuide) -> LegLoad? {
        let words = LegLoad.words(guide)
        let plain: Set<String> = ["sit", "wall", "squat", "hold", "narrow", "stance", "standing", "slide", "quarter", "half",
                                  "exercise", "ball", "stability", "back", "on", "from", "deficit", "banded", "march", "heels"]
        switch guide.equipment {
        case nil, "stability-ball": return words.isSubset(of: plain.union(["bodyweight"])) ? .free : nil
        case "dumbbell":
            if words.contains("goblet") { return words.isSubset(of: plain.union(["dumbbell", "goblet"])) ? .goblet(kettlebell: false) : nil }
            // A sumo squat holds one dumbbell hanging between the legs.
            if words.contains("sumo") { return words.isSubset(of: plain.union(["dumbbell", "sumo"])) ? .hang(kettlebell: false) : nil }
            return words.isSubset(of: plain.union(["dumbbell"])) ? .sides : nil
        // The weight is not named: a plate held to the chest.
        case "weighted": return words.isSubset(of: plain.union(["weighted"])) ? .plate(reach: false) : nil
        default: return nil
        }
    }

    /// The posed body with its feet on the floor (or on a platform `floor` high).
    static func placed(_ body: Body3D, _ pose: JointPose, floor: Double = 0) -> (g: [String: Body3D.M], h: [String: V]) {
        let g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        // The lowest of the ankles (over the heels) and the balls of the feet stands on the floor.
        let ballHeight = body.head["toes.r"]?.z ?? 0
        let ankle = min(rel["foot.r"]?.z ?? 0, rel["foot.l"]?.z ?? 0)
        let ball = min(rel["toes.r"]?.z ?? 0, rel["toes.l"]?.z ?? 0)
        let root = V(0, 0, floor + max(body.ankleHeight - ankle, ballHeight - ball))
        return (g, body.place(g, root: root))
    }

    /// The pose with the feet together when the stance is narrow, wide and turned out for a
    /// sumo squat, and bent less for a quarter squat.
    static func stance(_ pose: JointPose, narrow: Bool, sumo: Bool = false, share: Double = 1) -> JointPose {
        var pose = pose
        if narrow { pose.angles["hipAbd"] = (pose.angles["hipAbd"] ?? 0) - 8 }
        if sumo {
            pose.angles["hipAbd"] = (pose.angles["hipAbd"] ?? 0) + 15
            pose.angles["hipRot"] = (pose.angles["hipRot"] ?? 0) + 30
        }
        if share != 1 {
            for key in ["hipFlex", "kneeFlex"] { pose.angles[key] = (pose.angles[key] ?? 0) * share }
        }
        return pose
    }

    /// The body with its feet staying where `ankles` has them and its hips against the wall:
    /// as high as the keyframes' knee bend lets the legs reach down to the ankles.
    func slid(_ pose: JointPose, _ ankles: [String: V]) -> (g: [String: M], h: [String: V]) {
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        guard let rHip = body.head["femur.r"], let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"] else {
            return (g, rel)
        }
        let leg = Body3D.span((rKnee - rHip).length, (rAnkle - rKnee).length, bend: max(1, pose.angles["kneeFlex"] ?? 0))
        var z = 0.0, n = 0.0
        for (s, a) in ankles {
            guard let hip = rel["femur.\(s)"] else { continue }
            let dx = hip.x - a.x, dy = hip.y - a.y
            z += a.z + max(0, leg * leg - dx * dx - dy * dy).squareRoot() - hip.z
            n += 1
        }
        let root = V(0, 0, z / max(1, n))
        let h = body.place(g, root: root)
        for (s, a) in ankles {
            let m = s == "r" ? 1.0 : -1.0
            body.plant(s, ankle: a, foot: footTurn[s] ?? .identity, pole: V(-m * (sumo ? 0.84 : 0.15), -1, 0), &g, h)
        }
        return (g, body.place(g, root: root))
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = Self.stance(pose, narrow: narrow, sumo: sumo, share: share)
        carry.ready(&pose)
        var (g, h) = ankles.map { slid(pose, $0) } ?? Self.placed(body, pose, floor: raised)
        let root = h["pelvis"] ?? V(0, 0, 0)
        var held: [V] = []
        if carry == .sides {
            // Each dumbbell hangs beside the hip on a straight arm, its handle pointing forward,
            // far enough in front of the wall (or the ball) for its back end to clear it.
            let clear = face - 2 * (ball ?? 0)
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                guard let grip = grips[s], let shoulder = h["humerus.\(s)"], let hip = h["femur.\(s)"] else { continue }
                let x = root.x - m * max(abs(shoulder.x - root.x) + 0.12, abs(hip.x - root.x) + 0.12)
                let y = min(shoulder.y, clear - 0.13 - 0.06 - 0.02)
                let reach = body.reach(s, grip, bend: 10)
                let dx = x - shoulder.x, dy = y - shoulder.y
                let point = V(x, y, shoulder.z - max(0.04, reach * reach - dx * dx - dy * dy).squareRoot())
                body.hold(s, grip, at: point, across: V(0, 1, 0), pole: V(-m * 0.3, 1, 0), &g, h)
                held.append(point)
            }
        } else if carry != .free {
            // A dumbbell at the chest or hanging between the legs, or a plate at the chest.
            let at = carry.load(g, body.place(g, root: V(0, 0, 0))).map { root + $0.at }
            held = carry.take(body, grips, at: at, &g, h)
        } else {
            // The empty arms hang beside the thighs.
            for s in ["r", "l"] { body.clearArm(s, &g, h) }
        }
        h = body.place(g, root: root)
        var props = carry.props(held)
        if band {
            // The band is round the thighs. The shared equipment ties a band from every dumbbell of
            // the usual 26 cm to the floor when the name says "banded"; this handle is a little longer.
            for i in props.indices where props[i].shape == .cylinder && abs(props[i].size[2] - 0.26) < 0.01 { props[i].size[2] = 0.28 }
        }
        if raised > 0, let r = h["foot.r"], let l = h["foot.l"] {
            // A low platform under both feet, wherever they stand: too close to the wall in a mistake.
            props.append(PropPlan.box(V(0, (r.y + l.y) / 2 - 0.04, raised / 2), (abs(r.x - l.x) + 0.45, 0.4, raised), .wood))
        }
        if let ball, let chest = h["thorax"], let pelvis = h["pelvis"] {
            // The ball against the wall, at the height of the small of the back (between the
            // pelvis and the lower ribs), rolling with it.
            props.append(PropPlan.ball(V(0, face - ball, pelvis.z + 0.45 * (chest.z - pelvis.z)), ball, .accent))
        }
        if band {
            let ring = body.thighLoop(g, h)
            for i in ring.indices { props.append(PropPlan.rod(ring[i], ring[(i + 1) % ring.count], 0.009, .accent)) }
        }
        return (body.made(g, h, floor: 0), props)
    }
}

// MARK: - Standing calf raise

/// A standing calf raise: the balls of the feet on the edge of a low step (or on the floor),
/// the heels dropping below it and rising as far as the keyframes point the ankles. The body
/// stays long and goes straight up and down over the balls of the feet. On one leg it is the
/// right foot that stands, under the middle of the body, with the left held up behind.
struct CalfRaiseStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    static let stepHeight = 0.1

    let body: Body3D
    let carry: LegLoad
    let feet: [LegFootprint]
    let grips: [String: HandGrip]
    /// With no step under the toes the heels stop at the floor.
    let onFloor: Bool
    /// On the right leg alone.
    let single: Bool
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == nil, let carry = Self.carry(for: guide), let grips = carry.grips(body),
              let hip = body.head["femur.l"] else { return nil }
        self.body = body
        self.carry = carry
        self.grips = grips
        onFloor = guide.exerciseName.contains("floor")
        single = !LegLoad.words(guide).isDisjoint(with: ["single", "one"])
        let top = onFloor ? 0 : Self.stepHeight
        feet = single ? [body.footprint("r", x: -0.035, y: 0, turnout: 6, floor: top)].compactMap { $0 }
            : [("r", -1.0), ("l", 1.0)].compactMap { body.footprint($0.0, x: $0.1 * (hip.x + 0.015), y: 0, turnout: 8, floor: top) }
        guard feet.count == (single ? 1 : 2) else { return nil }
        var pieces: [PropPiece] = []
        if !onFloor {
            // The step's edge is just behind the balls of the feet, so the heels hang free.
            let edge = feet.map(\.ball.y).reduce(0, +) / Double(feet.count) + 0.035
            pieces.append(PropPlan.box(V(0, edge - 0.15, top / 2), (0.6, 0.3, top), .wood))
        }
        fixed = pieces
        kinds = carry.kinds + (onFloor ? [] : [.step])
    }

    static func carry(for guide: HowToGuide) -> LegLoad? {
        let words = LegLoad.words(guide)
        var plain: Set<String> = ["standing", "calf", "calves", "raise", "raises", "v", "2", "pulse"]
        func only(_ more: String...) -> Bool { words.isSubset(of: plain.union(more)) }
        // "single leg" or "one leg", off a step or on the floor.
        if words.isSuperset(of: ["single", "leg"]) || words.isSuperset(of: ["one", "leg"]) {
            guard guide.equipment != "barbell" else { return nil }
            plain.formUnion(["single", "one", "leg", "off", "step"])
        }
        switch guide.equipment {
        case nil: return only("bodyweight", "elevated", "on", "a", "staircase", "floor") ? .free : nil
        case "dumbbell": return only("dumbbell") ? .sides : nil
        case "barbell": return only("barbell", "leg", "floor") ? .back : nil
        default: return nil
        }
    }

    /// The body, and where its weights are.
    func solve(_ pose: JointPose) -> (frame: BodyFrame, held: [V]) {
        var pose = pose
        carry.ready(&pose)
        // The leg that does not stand is folded up behind.
        if single { pose.angles.merge(["kneeFlexL": 75, "hipFlexL": 0, "ankleDorsiL": -10]) { $1 } }
        var g = body.rotations(pose)
        let carried = carry.load(g, body.place(g, root: V(0, 0, 0)))
        // The keyframes' ankle angle tips the foot about its ball: heel under the step's level
        // at the stretch, high above it at the top.
        let point = -(pose.angles["ankleDorsi"] ?? 0)
        // The weight stays over the front of the feet, a little further forward as the ankles
        // come up over the toes, so the body rises straight instead of rocking.
        let over = feet.map(\.ball.y).reduce(0, +) / Double(feet.count) + 0.03 - 0.05 * min(1, max(0, (point + 15) / 55))
        var h = body.stand(&g, on: feet, knee: pose.angles["kneeFlex"] ?? 0, kneeTurn: 8,
                           heel: onFloor ? max(0, point) : point, load: carried, over: over)
        let root = h["pelvis"] ?? V(0, 0, 0)
        let held = carry.take(body, grips, at: carried.map { root + $0.at }, &g, h)
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), held)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, held) = solve(pose)
        return (frame, carry.props(held))
    }
}

// MARK: - Two feet at different places

extension Body3D {
    /// The higher of the two points that are `r1` from `a` and `r2` from `b`, all in the plane
    /// the body moves forward in (x is ignored). Two points too far apart for that give the
    /// point between them that keeps the two distances in proportion.
    static func apex(_ a: V, _ r1: Double, _ b: V, _ r2: Double) -> V {
        let d = V(0, b.y - a.y, b.z - a.z)
        let far = d.length
        guard far > 1e-6 else { return V(0, a.y, a.z + r1) }
        let along = d * (1 / far)
        guard far < r1 + r2 else { return V(0, a.y, a.z) + along * (far * r1 / (r1 + r2)) }
        let x = min(r1, max(-r1, (r1 * r1 - r2 * r2 + far * far) / (2 * far)))
        var up = V(0, -along.z, along.y)
        if up.z < 0 { up = up * -1 }
        return V(0, a.y, a.z) + along * x + up * max(0, r1 * r1 - x * x).squareRoot()
    }
}

// MARK: - Step-up

/// A step-up onto a box: the right foot flat on the box the whole time, the left on the floor
/// behind it at the start. The right leg lifts the body until it stands on the box, the left
/// leg hanging beside it, and lowers it until the left foot is back on the floor.
struct StepUpStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    static let boxTop = 0.3, benchTop = 0.4
    /// The box's near face, behind the heel of the foot that stands on it.
    static let boxBack = 0.09

    let body: Body3D
    let carry: LegLoad
    let depth: LegDepth
    let front: LegFootprint, back: LegFootprint
    let grips: [String: HandGrip]
    /// The height of what is stepped onto.
    let top: Double
    /// How far behind the box foot's ankle the hips are with the floor foot down, and at the top.
    let startY: Double, topY = -0.03
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let bench = LegLoad.words(guide).contains("bench")
        let top = bench ? Self.benchTop : Self.boxTop
        guard guide.subtypeID == nil, let carry = Self.carry(for: guide), let grips = carry.grips(body),
              let hip = body.head["femur.l"], let knee = body.head["shin.l"], let ankle = body.head["foot.l"],
              let front = body.footprint("r", x: -(hip.x + 0.015), y: 0, turnout: 6, floor: top),
              let back = body.footprint("l", x: hip.x + 0.015, y: Self.boxBack + 0.25, turnout: 6),
              let deepest = guide.keyframes.max(by: { ($0.pose.angles["kneeFlex"] ?? 0) < ($1.pose.angles["kneeFlex"] ?? 0) })
        else { return nil }
        self.body = body
        self.carry = carry
        self.grips = grips
        self.front = front
        self.back = back
        self.top = top
        depth = LegDepth(guide.keyframes)
        kinds = carry.kinds + [bench ? .bench : .box]
        if bench {
            // A flat bench stepped onto from its side.
            var pieces = [PropPlan.box(V(0, Self.boxBack - 0.15, top - 0.04), (1.1, 0.3, 0.08), .pad)]
            for x in [-0.43, 0.43] {
                pieces.append(PropPlan.box(V(x, Self.boxBack - 0.15, (top - 0.08) / 2), (0.05, 0.24, top - 0.08), .metal))
            }
            fixed = pieces
        } else {
            fixed = [PropPlan.box(V(0, Self.boxBack - 0.225, top / 2), (0.5, 0.45, top), .wood)]
        }
        // At the start both feet are down: the hips are where the box knee has its deepest bend
        // and the floor leg is all but straight.
        let thigh = (knee - hip).length, shin = (ankle - knee).length
        let a = deepest.pose.angles
        let start = Body3D.apex(front.ankle, Body3D.span(thigh, shin, bend: a["kneeFlex"] ?? 90),
                                back.ankle, Body3D.span(thigh, shin, bend: max(4, a["kneeFlexL"] ?? 5)))
        startY = start.y
    }

    static func carry(for guide: HowToGuide) -> LegLoad? {
        let words = LegLoad.words(guide)
        // "single leg" is the same climb, done on one leg at a time.
        let plain: Set<String> = ["step", "up", "on", "box", "stepbox", "bench", "single", "leg", "v", "2"]
        func only(_ more: String...) -> Bool { words.isSubset(of: plain.union(more)) }
        switch guide.equipment {
        case nil: return only("bodyweight") ? .free : nil
        case "dumbbell": return only("dumbbell") ? .sides : nil
        case "barbell": return only("barbell") ? .back : nil
        default: return nil
        }
    }

    /// The body, and where its weights are.
    func solve(_ pose: JointPose) -> (frame: BodyFrame, held: [V]) {
        var pose = pose
        carry.ready(&pose)
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let carried = carry.load(g, rel)
        let u = depth(pose)
        guard let rHip = body.head["femur.r"], let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"],
              let tip = body.tail["toes.r"], let hipF = rel["femur.r"] else { return (body.made(g, rel, floor: 0), []) }

        // The box foot stays flat unless its heel lifts by mistake. The hips are as far above it
        // as its knee's bend leaves them, coming forward over it as the knee straightens.
        let lead = body.lifted(front, heel: min(30, max(0, -depth.off("ankleDorsi", pose) - 3) * 1.5))
        let leg = Body3D.span((rKnee - rHip).length, (rAnkle - rKnee).length, bend: max(1, pose.angles["kneeFlex"] ?? 0))
        let y = topY + (startY - topY) * u
        let dx = hipF.x - lead.ankle.x, dy = y + hipF.y - lead.ankle.y
        var root = V(0, y, lead.ankle.z + max(0, leg * leg - dx * dx - dy * dy).squareRoot() - hipF.z)
        var h = body.place(g, root: root)

        // The other foot stands on the floor at the start, then hangs from the hip as the
        // keyframes swing it (less far back than a stride would), level, and never through the box.
        let off = min(1, (1 - u) / 0.35), swing = off * off * (3 - 2 * off)
        var hung = h["foot.l"] ?? back.ankle
        if let hip = h["femur.l"], hung.y > hip.y { hung.y = hip.y + (hung.y - hip.y) * 0.55 }
        var trail = mix(back.ankle, hung, swing)
        trail.z = max(trail.z, back.ankle.z)
        let over = min(1, max(0, (trail.z - back.ankle.z - top - 0.005) / 0.03))
        let toes = (rAnkle - tip).flat.length + 0.03
        trail.y = max(trail.y, (Self.boxBack + toes) * (1 - over) - over)
        // Onto something high the hips start no higher than the leg on the floor is long,
        // and the knee on top bends the more for it.
        if let hipB = rel["femur.l"] {
            let most = Body3D.span((rKnee - rHip).length, (rAnkle - rKnee).length, bend: 3)
            for _ in 0..<4 {
                let hip = root + hipB, d = (hip - trail).length
                if d > most { root.z -= (d * d - most * most) / (2 * max(0.2, hip.z - trail.z)) }
            }
            h = body.place(g, root: root)
        }
        // Pushing off the floor foot by mistake points it.
        let pushed = min(40, max(0, -(pose.angles["ankleDorsiL"] ?? 0) - 12))
        let turn = (6 + depth.off("hipAbd", pose) + depth.off("hipRot", pose)) * .pi / 180
        body.plant("r", ankle: lead.ankle, foot: lead.foot, pole: V(-sin(turn), -cos(turn), 0), &g, h)
        body.plant("l", ankle: trail, foot: M.axis(V(0, 0, 1).cross(back.toe), pushed) * back.turn, pole: V(0, -1, 0), &g, h)
        g["toes.r"] = front.turn
        g["toes.l"] = back.turn
        h = body.place(g, root: root)
        let held = carry.take(body, grips, at: carried.map { root + $0.at }, &g, h)
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), held)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, held) = solve(pose)
        return (frame, carry.props(held))
    }
}

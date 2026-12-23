import Foundation

// MARK: - Jefferson (straddle) deadlift

/// A Jefferson deadlift: the lifter straddles the bar, so it runs between the legs, one foot on
/// each side of it (barbend-jefferson, garagegym-jefferson: "one of your feet is in front of the
/// bar and the other one is behind it"). The feet are a little wider than the shoulders and
/// staggered, the left foot ahead; the back foot turns out more (masterclass-jefferson: "your
/// back hip and foot rotated outward"). The bar crosses the line between the feet square to it,
/// so it runs mostly front to back under the body. One hand holds it in front of the body and
/// the other behind (usawa-jefferson), close together. The hips stay square and the chest faces
/// forward (barbend-jefferson); the lift is closer to a squat than a hinge.
///
/// The bar leaves the floor under the middle of the feet. The body stands on its flat feet with
/// the knees and the trunk as the keyframes bend them, balanced over the bar; standing up, the
/// hips come over the middle of the ankles and the bar, under them, comes with them. The bar is
/// as high as the arms, long, reach from the shoulders to both hands. On the floor the
/// trunk leans as much further as brings the hands down to the bar.
struct DeadliftStraddleStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// How far the left (front) foot is ahead of the right, and how far out each ankle is past the hip.
    static let stagger = 0.38, wide = 0.14
    /// How far each foot turns out: the back foot more (masterclass-jefferson).
    static let frontTurn = 10.0, backTurn = 40.0
    /// How far each hand is from the middle of the bar, along it.
    static let hand = 0.28
    /// The bar's weight next to the body's, for the balance.
    static let mass = 0.6
    /// The furthest the trunk leans to bring the hands to a bar on the floor.
    static let flat = 70.0
    /// The reach the back hand loses by closing on the bar the other way round.
    static let turned = 0.045
    /// How far below the hip joints the bar stays, under the crotch.
    static let crotch = 0.11

    let body: Body3D
    /// The right foot (back) and the left foot (front).
    let feet: [LegFootprint]
    let turns: [String: Double]
    /// The bar's direction, from the front hand to the back hand, and its line on the floor.
    let along: V
    let line: V
    let grips: [String: HandGrip]
    /// From the shoulder to the middle of the hand on the bar with the arm long.
    let arm: Double
    let hips: FreeWeightRange
    /// The longest each leg reaches with the knee two degrees short of straight.
    let leg: [String: Double]
    private(set) var sink = 0.0
    let kinds: [PropKind] = [.barbell]
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "straddle", guide.equipment == "barbell",
              LegLoad.words(guide).isSubset(of: ["barbell", "jefferson", "deadlift", "squat"]),
              let hip = body.head["femur.l"],
              let back = body.footprint("r", x: -(hip.x + Self.wide), y: Self.stagger / 2, turnout: Self.backTurn),
              let front = body.footprint("l", x: hip.x + Self.wide, y: -Self.stagger / 2, turnout: Self.frontTurn),
              let r = body.grip("r", radius: LegWeights.barRadius, square: 0.5),
              let l = body.grip("l", radius: LegWeights.barRadius, square: 0.5),
              let bottom = guide.keyframes.max(by: { ($0.pose.angles["kneeFlex"] ?? 0) < ($1.pose.angles["kneeFlex"] ?? 0) })?.pose
        else { return nil }
        self.body = body
        feet = [back, front]
        turns = ["r": Self.backTurn, "l": Self.frontTurn]
        // Square to the line from the back ankle to the front ankle, through the middle of the feet.
        let across = front.ankle - back.ankle
        along = V(-across.y, across.x, 0).unit * (across.x > 0 ? 1 : -1)
        let middle = feet.map { $0.ankle + $0.toe * 0.055 }.reduce(V(0, 0, 0), +) * 0.5
        line = V(0, middle.y, 0)
        grips = ["r": r, "l": l]
        // The back hand closes on the bar turned round from the front hand, which costs it some
        // reach: the bar is set for that hand, a little short of a long arm.
        arm = min(body.reach("r", r, bend: 5), body.reach("l", l, bend: 5)) - Self.turned
        hips = FreeWeightRange(guide.keyframes, "kneeFlex")
        var leg: [String: Double] = [:]
        for s in ["r", "l"] {
            guard let hip = body.head["femur.\(s)"], let knee = body.head["shin.\(s)"], let ankle = body.head["foot.\(s)"] else { return nil }
            leg[s] = Body3D.span((knee - hip).length, (ankle - knee).length, bend: 2)
        }
        self.leg = leg
        // The bar on the floor: lean as much further as brings the hands down to it.
        if solve(bottom, lean: 0).reach > LegWeights.plateRadius + 0.005 {
            var little = 0.0, much = max(0, Self.flat - (bottom.angles["trunk"] ?? 0))
            for _ in 0..<10 {
                let between = (little + much) / 2
                if solve(bottom, lean: between).reach > LegWeights.plateRadius { little = between } else { much = between }
            }
            sink = much
        }
    }

    /// The frame and the bar, the trunk leaning as much further as the floor needs: a pose
    /// whose arms would reach below the bar on the floor (a rounded back) leans that much less.
    func solve(_ pose: JointPose) -> (frame: BodyFrame, bar: V) {
        let depth = hips(pose)
        let lean = sink * depth * depth
        let first = solve(pose, lean: lean)
        guard first.reach < LegWeights.plateRadius - 0.003 else { return (first.frame, first.bar) }
        var little = lean - 40, much = lean
        for _ in 0..<10 {
            let between = (little + much) / 2
            if solve(pose, lean: between).reach < LegWeights.plateRadius { much = between } else { little = between }
        }
        let done = solve(pose, lean: little)
        return (done.frame, done.bar)
    }

    /// The frame and the bar with the trunk leaning `lean` degrees past the pose, and how low
    /// long arms would take the bar.
    func solve(_ pose: JointPose, lean: Double) -> (frame: BodyFrame, bar: V, reach: Double) {
        var bowed = pose
        bowed.angles["trunk", default: 0] += lean
        var g = body.rotations(bowed)
        let knee = max(3, pose.angles["kneeFlex"] ?? 0)
        // The knees follow the feet unless the pose turns the hips in (knees caving, a mistake).
        let twist = (pose.angles["hipRot"] ?? 0) - Self.clean
        var bar = line + V(0, 0, 1)
        var h: [String: V] = [:]
        var root = V(0, 0, 0)
        var shift = 0.0
        for _ in 0..<3 {
            h = body.stand(&g, on: feet, knee: knee, kneeTurn: Self.frontTurn, load: (bar - root, Self.mass), over: line.y, sitBack: 0.3)
            root = h["pelvis"] ?? root
            // Standing up, the hips come over the middle of the two ankles, so the front leg
            // straightens as fully as the back one; down in the squat the balance over the bar
            // sets them.
            if let r = h["femur.r"], let l = h["femur.l"] {
                shift = ((feet[0].ankle.y + feet[1].ankle.y) - (r.y + l.y)) / 2 * (1 - hips(pose))
                if abs(shift) > 1e-9 {
                    root.y += shift
                    h = body.place(g, root: root)
                }
            }
            // Body3D.stand sets the hips at the mean height the two legs allow; with the feet
            // staggered one leg may be a few millimetres short of its foot. Lower the hips so
            // both feet stay planted. Near lockout, raise them as far as the legs allow, so
            // both knees straighten.
            var rise = Double.infinity
            for f in feet {
                guard let hip = h["femur.\(f.side)"], let most = leg[f.side] else { continue }
                // Moved up by `rise`, the hip is `most` from the ankle.
                let d = f.ankle - hip, flat = d.x * d.x + d.y * d.y
                guard most * most > flat else { continue }
                rise = min(rise, (most * most - flat).squareRoot() + d.z)
            }
            if rise.isFinite {
                if rise > 0 { rise *= max(0, 1 - (pose.angles["kneeFlex"] ?? 0) / Self.straight) }
                if abs(rise) > 1e-12 {
                    root.z += rise
                    h = body.place(g, root: root)
                }
            }
            for f in feet {
                let m = f.side == "r" ? 1.0 : -1.0, a = ((turns[f.side] ?? 0) + twist) * .pi / 180
                body.plant(f.side, ankle: f.ankle, foot: f.turn, pole: V(-m * sin(a), -cos(a), 0), &g, h)
                g["toes.\(f.side)"] = f.turn
            }
            h = body.place(g, root: root)
            bar = V(line.x, line.y + shift, height(h, shift))
        }
        let reach = bar.z
        // Standing tall the bar comes up under the crotch, never into it: the hands may be a
        // little higher than long arms hang, the elbows a little bent.
        if let r = h["femur.r"], let l = h["femur.l"] { bar.z = min(bar.z, min(r.z, l.z) - Self.crotch) }
        bar.z = max(bar.z, LegWeights.plateRadius)
        // The front (right) hand in front of the body, the back (left) hand behind it, each
        // closing over the bar from its own side; the elbows point back and out.
        for (s, m) in FreeWeightLifter.sides {
            guard let grip = grips[s] else { continue }
            body.hold(s, grip, at: bar + along * (-m * Self.hand), across: along * m, pole: V(-m, m > 0 ? 0.6 : 0.0, 0), &g, h)
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), bar, reach)
    }

    /// The hip rotation the keyframes give: the feet's own turn.
    static let clean = 30.0
    /// Below this knee bend the hips rise until the legs are straight.
    static let straight = 20.0

    /// The highest the bar can be with both arms long from the shoulders to their hands on it.
    func height(_ h: [String: V], _ shift: Double) -> Double {
        var z = Double.infinity
        for (s, m) in FreeWeightLifter.sides {
            guard let shoulder = h["humerus.\(s)"] else { continue }
            let at = line + V(0, shift, 0) + along * (-m * Self.hand)
            let dx = shoulder.x - at.x, dy = shoulder.y - at.y
            z = min(z, shoulder.z - max(0.01, arm * arm - dx * dx - dy * dy).squareRoot())
        }
        return z
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, bar) = solve(pose)
        return (frame, LegWeights.barbell(bar, along: along))
    }
}

import Foundation

// MARK: - Deadlift from the floor

/// A deadlift from the floor, conventional or sumo. The bar is built first: it stands on its
/// plates over the feet, just in front of the shins, and goes straight up that line to where
/// long arms hold it when the lifter stands tall. The body is fitted to the bar: both feet
/// flat where they stand, the arms long, the trunk leaning as the keyframes lean it (and as
/// much further as this body's arms need to reach a bar on the floor), and the hips wherever
/// that leaves the shins and then the thighs just touching the bar on its way up.
struct FreeWeightDeadliftStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// How far in front of the ankles the bar's line is: over the middle of the foot (about
    /// 5.5 cm in front of the ankle on this body), as coaches teach it.
    static let ahead = 0.065
    /// How far the bar may come into the legs' bulk rods. The rods are some 2.5-3 cm fuller
    /// than the skin at the front of the shin and the thigh, so at this depth the bar just
    /// touches the skin, as it does when a lifter drags it up the legs.
    static let skin = -0.02
    /// How far the shoulders are in front of the bar until it is past the knees, as an angle
    /// of the arms in degrees; how far behind it they may be at the top; and the most they are
    /// ever in front of it.
    static let over = 7.0, behind = 33.0, most = 16.0
    /// How many degrees further than the keyframes the knees may bend to keep the trunk as
    /// upright as the keyframes have it.
    static let squat = 22.0
    /// How far below the knee joints the middle of the bar rests on the pins for a rack pull.
    static let belowKnee = 0.03
    /// How high the blocks are for a pull from blocks.
    static let block = 0.1

    /// The body fitted to the bar for one pose.
    struct Pull: Sendable {
        let lifter: FreeWeightLifter
        let course: FreeWeightCourse
        let hips: FreeWeightRange, knees: FreeWeightRange
        /// The bar's line, and its height on the floor and at the top.
        let line: Double, low: Double
        var top: Double

        /// How far the bar has come up: 0 on the floor, 1 standing tall.
        func rise(_ pose: JointPose) -> Double { 1 - (hips(pose) + knees(pose)) / 2 }

        /// The hips that put the shoulders `angle` degrees behind a bar at `want` on long arms.
        /// Legs that cannot let the hips up that high keep them lower, and the bar comes down
        /// with the hands.
        func seat(_ trunk: FreeWeightTrunk, _ angle: Double, _ want: V) -> (root: V, bar: V) {
            let a = angle * .pi / 180
            var root = V(0, want.y + trunk.reach * sin(a) - trunk.mid.y, want.z + trunk.reach * cos(a) - trunk.mid.z)
            var bar = want
            let highest = lifter.ceiling(trunk, y: root.y)
            if root.z > highest {
                root.z = highest
                let dy = root.y + trunk.mid.y - bar.y
                bar.z = max(low, root.z + trunk.mid.z - max(0, trunk.reach * trunk.reach - dy * dy).squareRoot())
            }
            return (root, bar)
        }

        /// How far behind the bar the shoulders are when the hips have come forward from well
        /// behind it until the legs meet it. (Further forward the bar would be through the
        /// legs and out behind them.) Never further in front of it than `most`.
        func meet(_ trunk: FreeWeightTrunk, _ want: V) -> Double {
            func free(_ angle: Double) -> Bool {
                let s = seat(trunk, angle, want)
                return lifter.room(s.bar, trunk, root: s.root) > FreeWeightDeadliftStaging.skin
            }
            var angle = 30.0
            let front = -FreeWeightDeadliftStaging.most
            guard free(angle) else { return angle }
            while angle > front, free(max(front, angle - 3)) { angle -= 3 }
            guard angle > front else { return front }
            var clear = angle, met = max(front, angle - 3)
            for _ in 0..<8 {
                let between = (clear + met) / 2
                if free(between) { clear = between } else { met = between }
            }
            return clear
        }

        /// The frame, where the bar is, and how far the shoulders are behind it (the angle of
        /// the arms from straight down, in degrees).
        func solve(_ pose: JointPose) -> (frame: BodyFrame, bar: V, angle: Double) {
            let body = lifter.body
            let u = rise(pose)
            var want = V(0, line, low + (top - low) * u)
            // Leaning back at the top (a mistake): the legs stay straight and the hips as high
            // as they go, and the bar comes down with the hands as the shoulders fall back
            // behind it, instead of the knees bending to keep it at the top's height.
            if u > 0.9, (pose.angles["trunk"] ?? 0) < -1 { want.z += 0.3 }
            let upright = lifter.trunk(body.rotations(pose))

            // With the trunk as the keyframes lean it, this body's arms may not reach a bar on
            // the floor unless the hips squat under it and the shoulders fall behind it. A
            // lifter keeps the shoulders over the bar until it is past the knees, and the knees
            // not much more bent than the keyframes have them: the trunk leans as far as that takes.
            let past = min(1, max(0, (u - 0.45) / 0.55))
            let limit = -FreeWeightDeadliftStaging.over + (FreeWeightDeadliftStaging.over + FreeWeightDeadliftStaging.behind) * past * past
            let bend = max(0, pose.angles["kneeFlex"] ?? 0) + FreeWeightDeadliftStaging.squat
            func fits(_ lean: Double) -> Double? {
                let trunk = upright.leaning(lean)
                let angle = meet(trunk, want)
                guard angle <= limit, lifter.knee(trunk, root: seat(trunk, angle, want).root) <= bend else { return nil }
                return angle
            }
            // Too much lean fails as well (the legs fold under the hips), so the least lean
            // that fits is found by steps first, then narrowed down between the last step that
            // failed and the first that fits. When none fits, the trunk keeps the keyframes' lean.
            var lean = 0.0
            var angle = fits(0) ?? limit
            if fits(0) == nil {
                var little = 0.0, much: Double?
                for step in stride(from: 5.0, through: 50.0, by: 5.0) {
                    if fits(step) != nil { much = step; break }
                    little = step
                }
                if var much {
                    for _ in 0..<6 {
                        let between = (little + much) / 2
                        if fits(between) != nil { much = between } else { little = between }
                    }
                    lean = much
                    angle = meet(upright.leaning(lean), want)
                }
            }
            var leaning = pose
            leaning.angles["trunk", default: 0] += lean
            var g = body.rotations(leaning)
            let s = seat(upright.leaning(lean), angle, want)
            var h = lifter.legs(&g, root: s.root)

            // A bar that drifts forward swings out on the arms; the body stays where it was.
            var bar = s.bar
            let drift = min(40, max(0, course.off("shoulderFlex", pose)))
            if drift > 0, let r = h["humerus.r"], let l = h["humerus.l"] {
                let shoulders = (r + l) * 0.5
                bar = shoulders + M.x(-drift) * (bar - shoulders)
                bar.z = max(bar.z, low)
            }
            lifter.close(&g, h, on: bar) { m in V(-m * 0.3, 1, 0) }
            h = body.place(g, root: s.root)
            return (body.made(g, h, floor: 0), bar, angle)
        }
    }

    /// What the bar rests on before the pull: the floor on its plates, the pins of a power
    /// rack, or a block under each plate.
    enum Rest: Sendable { case floor, pins, blocks }

    let pull: Pull
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let plan = Self.plan(for: guide, body),
              let lifter = FreeWeightLifter(body, plan.tool, stance: plan.stance, turnout: plan.turnout, grip: plan.grip),
              let lockout = guide.keyframes.min(by: { ($0.pose.angles["hipFlex"] ?? 0) < ($1.pose.angles["hipFlex"] ?? 0) })
        else { return nil }
        kinds = plan.tool.kinds
        // A dumbbell's heads are thicker than a bar, so its handle's line is that much further forward.
        var pull = Pull(lifter: lifter, course: FreeWeightCourse(guide.keyframes, drivers: ["hipFlex", "kneeFlex"]),
                        hips: FreeWeightRange(guide.keyframes, "hipFlex"), knees: FreeWeightRange(guide.keyframes, "kneeFlex"),
                        line: lifter.middle - (Self.ahead - 0.055) - (plan.tool.bulk - LegWeights.barRadius), low: plan.low, top: 3)
        // The top is as high as the legs can take the bar on long arms.
        pull.top = pull.solve(lockout.pose).bar.z
        self.pull = pull
        fixed = Self.rest(plan.rest, line: pull.line, low: plan.low)
    }

    /// The pieces the bar rests on, with its middle on the line `line` at height `low`.
    static func rest(_ rest: Rest, line: Double, low: Double) -> [PropPiece] {
        typealias Plan = PropPlan
        var p: [PropPiece] = []
        switch rest {
        case .floor: break
        case .pins:
            // A power rack round the lifter: an upright at each corner inside the plates, the
            // front pair well in front of the head and the back pair behind the hips, joined at the
            // top, and a pin from front to back on each side for the bar to lie on.
            let front = line - 0.55, back = line + 0.6, high = 2.1, pin = 0.02
            for x in [-0.55, 0.55] {
                for y in [front, back] { p.append(Plan.box(V(x, y, high / 2), (0.075, 0.075, high), .metal)) }
                p.append(Plan.rod(V(x, front, high), V(x, back, high), 0.03, .metal))
                p.append(Plan.rod(V(x, front - 0.05, low - LegWeights.barRadius - pin),
                                  V(x, back + 0.05, low - LegWeights.barRadius - pin), pin, .metal))
            }
            for y in [front, back] { p.append(Plan.rod(V(-0.55, y, high), V(0.55, y, high), 0.03, .metal)) }
        case .blocks:
            // A block under each plate, as high as lifts the bar to `low`.
            let high = low - LegWeights.plateRadius
            for x in [-0.73, 0.73] { p.append(Plan.box(V(x, line, high / 2), (0.3, 0.55, high), .wood)) }
        }
        return p
    }

    /// Which deadlift from the floor this is, or nil for one this staging does not show
    /// honestly: every word of the name must be one it knows the meaning of.
    static func plan(for guide: HowToGuide, _ body: Body3D)
        -> (tool: FreeWeightTool, stance: Double, turnout: Double, grip: Double, low: Double, rest: Rest)? {
        guard let hip = body.head["femur.l"], let knee = body.head["shin.l"] else { return nil }
        let words = LegLoad.words(guide)
        let plain: Set<String> = ["deadlift", "back", "front", "side", "pov", "view", "form", "check", "hips", "pause", "paused"]
        func only(_ more: String...) -> Bool { words.isSubset(of: plain.union(more)) }
        switch (guide.subtypeID, guide.equipment) {
        case (nil, "barbell"):
            guard only("barbell", "hook", "grip", "weighted", "clean", "snatch") else { return nil }
            // Feet under the hips, hands just outside the legs; a snatch grip is much wider.
            return (.barbell, hip.x + 0.015, 10, words.contains("snatch") ? 0.45 : 0.26, LegWeights.plateRadius, .floor)
        case ("sumo", "barbell"):
            guard only("barbell", "sumo") else { return nil }
            // Feet wide with the toes well out, as the keyframes spread the hips; hands inside the knees.
            let top = guide.keyframes.first?.pose.angles ?? [:]
            return (.barbell, hip.x + 0.47 * sin((top["hipAbd"] ?? 30) * .pi / 180), top["hipRot"] ?? 35, 0.15,
                    LegWeights.plateRadius, .floor)
        case (nil, "dumbbell"):
            guard only("dumbbell", "v", "2") else { return nil }
            // Dumbbells go down to the middle of the shins, not to the floor.
            return (.dumbbells, hip.x + 0.015, 10, 0.2, 0.2, .floor)
        case ("rack-pull", "barbell"):
            // The bar starts at rest: on the pins of a rack just below the knees, or with the
            // plates on blocks 10 cm high, the bar at mid-shin (StrengthLog: 10 cm up to the knee).
            // "2 3 deadlift" does not say where the bar starts, so it is not shown.
            let low = knee.z - Self.belowKnee
            if words == ["barbell", "rack", "pull"] { return (.barbell, hip.x + 0.015, 10, 0.26, low, .pins) }
            if words == ["barbell", "deadlift", "from", "blocks"] {
                return (.barbell, hip.x + 0.015, 10, 0.26, LegWeights.plateRadius + Self.block, .blocks)
            }
            return nil
        default: return nil
        }
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, bar, _) = pull.solve(pose)
        return (frame, pull.lifter.tool.props(bar, half: pull.lifter.half))
    }
}

// MARK: - Romanian and stiff-leg deadlift

/// A Romanian or stiff-leg deadlift: the lifter stands balanced on flat feet with the knees
/// soft, as the keyframes bend them, and bows from the hips. The bar hangs from long arms and
/// is kept against the legs, so it slides down the thighs and past the knees as the trunk
/// goes over. A Romanian deadlift stops below the knees; a stiff-leg deadlift, with straighter
/// knees, takes the weight further down the shins. Neither is shown reaching the floor.
struct FreeWeightHingeStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// How far behind straight down the arms may draw the bar in to the legs, in degrees.
    static let drawn = 38.0
    /// How much further in the arms draw the bar once it meets the legs' bulk rods, in degrees.
    /// The rods are some 2.5-3 cm fuller than the skin at the front of the thigh and the shin;
    /// 2° of a long arm (about 2 cm) puts the bar on the skin, as a lifter keeps it.
    static let skin = 2.0
    /// How far behind the middle of the feet the weight of the body and the bar comes down
    /// when the lifter stands tall, in metres. This body's thighs are fuller than a lifter's,
    /// so a bar against them hangs further forward than it should; standing this much back
    /// keeps it near the middle of the feet, as coaches teach. It fades out as the hips go back.
    static let standBack = 0.035
    /// The bar's weight next to the body's, for the balance.
    static let mass = 0.6

    /// How far below the knees the bar goes at the bottom, and the furthest the trunk leans to
    /// take it there, in degrees.
    static let belowKnee = 0.05, flat = 88.0
    /// How far below the knees the bar goes in a stiff-leg deadlift: to the middle of the shins
    /// where the trunk can lean that far.
    static let stiffBelowKnee = 0.18

    let lifter: FreeWeightLifter
    let course: FreeWeightCourse
    let hips: FreeWeightRange
    /// The trunk's extra lean at the bottom, in degrees: what this body's arms need.
    private(set) var sink = 0.0
    let kinds: [PropKind]
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let tool = Self.tool(for: guide), let hip = body.head["femur.l"], let knee = body.head["shin.l"],
              let lifter = FreeWeightLifter(body, tool, stance: hip.x + 0.015, turnout: 10, grip: tool == .barbell ? 0.26 : 0.2),
              let bottom = guide.keyframes.max(by: { ($0.pose.angles["hipFlex"] ?? 0) < ($1.pose.angles["hipFlex"] ?? 0) })?.pose
        else { return nil }
        self.lifter = lifter
        course = FreeWeightCourse(guide.keyframes, drivers: ["hipFlex", "kneeFlex"])
        hips = FreeWeightRange(guide.keyframes, "hipFlex")
        kinds = tool.kinds
        // The keyframes' bow may leave the bar at the knees: the trunk goes over as much
        // further as brings it down the shins, short of level.
        var little = 0.0, much = max(0, Self.flat - (bottom.angles["trunk"] ?? 0))
        // With nearly straight knees the weight goes lower: down the shins, as far as the
        // trunk can go short of level (StrengthLog: to the floor if the back stays flat).
        let want = knee.z - (guide.subtypeID == "stiff-leg" ? Self.stiffBelowKnee : Self.belowKnee)
        if solve(bottom).bar.z > want {
            for _ in 0..<8 {
                sink = (little + much) / 2
                if solve(bottom).bar.z > want { little = sink } else { much = sink }
            }
            sink = much
        }
    }

    static func tool(for guide: HowToGuide) -> FreeWeightTool? {
        guard guide.subtypeID == "romanian" || guide.subtypeID == "stiff-leg" else { return nil }
        let words = LegLoad.words(guide)
        let plain: Set<String> = ["romanian", "rdl", "deadlift", "stiff", "straight", "leg", "legs", "legged"]
        switch guide.equipment {
        case "barbell": return words.isSubset(of: plain.union(["barbell"])) ? .barbell : nil
        case "dumbbell": return words.isSubset(of: plain.union(["dumbbell", "v", "2", "3"])) ? .dumbbells : nil
        default: return nil
        }
    }

    /// The frame, and where the bar is.
    func solve(_ pose: JointPose) -> (frame: BodyFrame, bar: V) {
        let body = lifter.body
        var bowed = pose
        let depth = hips(pose)
        bowed.angles["trunk", default: 0] += sink * depth * depth
        var g = body.rotations(bowed)
        let rel = body.place(g, root: V(0, 0, 0))
        let (mid, reach) = lifter.shoulders(rel)
        let knee = pose.angles["kneeFlex"] ?? 0
        let drift = min(40, max(0, course.off("shoulderFlex", pose)))

        // The body balances with the bar where it hangs, and the bar hangs where the body puts
        // its shoulders and legs: a few rounds settle the two.
        var load = mid + V(0, 0, -reach)
        var h = rel
        var root = V(0, 0, 0)
        var bar = load
        for _ in 0..<3 {
            h = body.stand(&g, on: lifter.feet, knee: knee, kneeTurn: lifter.kneeTurn, load: (load, Self.mass),
                           over: lifter.middle + Self.standBack * (1 - depth) * (1 - depth), sitBack: 0.3)
            root = h["pelvis"] ?? root
            bar = lifter.hang(g, h, back: Self.drawn, swing: -Self.skin)
            load = bar - root
        }
        if drift > 0 { bar = lifter.hang(g, h, back: Self.drawn, swing: drift - Self.skin) }
        bar.z = max(bar.z, lifter.tool.lowest)
        lifter.close(&g, h, on: bar) { m in V(-m * 0.3, 1, 0) }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), bar)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, bar) = solve(pose)
        return (frame, lifter.tool.props(bar, half: lifter.half))
    }
}

// MARK: - Trap bar deadlift

/// A deadlift with a trap (hex) bar: the lifter stands inside the frame with a handle at each
/// side, so no bar crosses in front of the shins. The handles stand on their plates over the
/// middle of the feet and go straight up that line. The arms hang straight down from the
/// shoulders to the handles, so the shoulders are over the middle of the feet too. The trunk
/// leans and the knees bend as the keyframes have them; the handles leave the floor once the
/// legs have pushed that far, and the hips are wherever that leaves them with both feet flat.
struct FreeWeightTrapBarStaging: BodyStaging {
    typealias V = Body3D.V

    /// Half the distance between the handles.
    static let half = CarryStaging.trapHalf
    /// The most a mistake swings the handles forward of the shoulders, in degrees: the frame has
    /// the legs inside it, so it can not swing far.
    static let swing = 10.0

    let lifter: FreeWeightLifter
    let grips: [String: HandGrip]
    /// From the shoulder to the middle of the handle with the arm long.
    let arm: Double
    let course: FreeWeightCourse
    /// The handles' height on the floor.
    let low = LegWeights.plateRadius
    let kinds: [PropKind] = [.trapBar]
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "trap-bar", guide.equipment == "trap-bar",
              LegLoad.words(guide).isSubset(of: ["trap", "bar", "hex", "deadlift"]),
              let hip = body.head["femur.l"],
              let lifter = FreeWeightLifter(body, .barbell, stance: hip.x + 0.015, turnout: 10, grip: Self.half),
              let r = body.grip("r", radius: 0.015), let l = body.grip("l", radius: 0.015)
        else { return nil }
        self.lifter = lifter
        grips = ["r": r, "l": l]
        arm = (body.reach("r", r, bend: 5) + body.reach("l", l, bend: 5)) / 2
        course = FreeWeightCourse(guide.keyframes, drivers: ["hipFlex", "kneeFlex"])
    }

    /// The frame, and the middle of the trap bar.
    func solve(_ pose: JointPose) -> (frame: BodyFrame, mid: V) {
        let body = lifter.body
        var g = body.rotations(pose)
        let trunk = lifter.trunk(g)
        // The arms hang down and out to the handles: the reach that is left in the plane the body bends in.
        let rel = body.place(g, root: V(0, 0, 0))
        let shoulders = (rel["humerus.r"].flatMap { r in rel["humerus.l"].map { (r - $0).length / 2 } }) ?? 0.18
        let aside = Self.half - shoulders
        let down = max(0.2, arm * arm - aside * aside).squareRoot()
        // The shoulders are over the middle of the feet. A trunk that leans back past upright
        // (a mistake) takes them only half as far behind it: the hips go forward the other half.
        let over = lifter.middle + max(0, trunk.mid.y) / 2
        // A mistake that lets the weight drift swings the handles forward of the shoulders; the
        // body stays where it was.
        let a = min(Self.swing, max(-Self.swing / 2, course.off("shoulderFlex", pose))) * .pi / 180
        // The handles are as high as leaves the knees bent as the keyframes bend them: on the
        // floor until the legs have pushed that far, and never higher than the legs can stand.
        func seat(_ z: Double) -> V { V(0, over - trunk.mid.y, z + down * cos(a) - trunk.mid.z) }
        let want = max(0, pose.angles["kneeFlex"] ?? 0)
        let highest = lifter.ceiling(trunk, y: seat(low).y)
        var little = low, much = max(low, highest + trunk.mid.z - down * cos(a))
        if lifter.knee(trunk, root: seat(little)) > want {
            for _ in 0..<20 {
                let between = (little + much) / 2
                if lifter.knee(trunk, root: seat(between)) > want { little = between } else { much = between }
            }
        } else {
            much = little
        }
        let mid = V(0, over - down * sin(a), much)
        let root = seat(much)
        var h = lifter.legs(&g, root: root)
        for (s, m) in FreeWeightLifter.sides {
            guard let grip = grips[s] else { continue }
            body.hold(s, grip, at: mid + V(-m * Self.half, 0, 0), across: V(0, 1, 0), pole: V(-m * 0.3, 1, 0), &g, h)
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), mid)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, mid) = solve(pose)
        return (frame, CarryStaging.trapBar(mid))
    }
}

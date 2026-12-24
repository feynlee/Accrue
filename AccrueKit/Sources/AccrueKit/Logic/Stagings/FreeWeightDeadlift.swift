import Foundation

// MARK: - Subtypes that share a staging

extension HowToGuide {
    /// The deadlift form a subtype is staged as. Some subtypes exist only for their own text
    /// (other equipment words, the same movement): a kettlebell or band deadlift from the floor
    /// is staged as the plain lift, a dumbbell or kettlebell sumo deadlift as the sumo lift, a
    /// one-handed suitcase deadlift as the deadlift with weights at the sides.
    var deadliftForm: String? {
        switch subtypeID {
        case "kettlebell-floor", "band-floor", "paused": return nil
        case "sumo-paused": return "sumo"
        case "deficit-rdl": return "romanian"
        case "staggered-stiff": return "staggered"
        case "sumo-weight", "sumo-pull-through": return "sumo"
        case "suitcase": return "beside"
        case "smith-rack-pull": return "rack-pull"
        default: return subtypeID
        }
    }
}

// MARK: - What a deadlift stands on and carries

/// What a deadlift's weight carries besides its plates, and what the lifter stands on.
/// Chains hang from the sleeves and pile up on the floor; resistance bands run from the
/// sleeves down to anchors on the floor; a deficit is a low platform under the feet with
/// the weight still on the floor (StrengthLog: 2-10 cm).
struct DeadliftDress: Sendable {
    typealias V = Body3D.V
    typealias Plan = PropPlan

    enum Extra: Sendable { case none, chains, bands, assist }

    /// How high the platform is that the lifter stands on, 0 for none.
    var raise = 0.0
    var extra = Extra.none

    /// A deficit platform's height.
    static let deficit = 0.05
    /// How far out from the middle the chains and bands hang, and a chain's length.
    static let sleeve = 0.9, chain = 1.0
    /// The distance between a chain's links as drawn.
    static let link = 0.035

    /// From the name: a deficit, chains, or bands pulling the bar down. Assisted bands (from
    /// above) are not this.
    init(_ words: Set<String>) {
        if words.contains("deficit") { raise = Self.deficit }
        if !words.isDisjoint(with: ["chain", "chains"]) { extra = .chains }
        if words.contains("banded") { extra = .bands }
        // Band-assisted (reverse band): bands from the top of a power rack to the bar, taut at
        // the floor and slack at lockout (powerliftingtechnique-reverse-band, rusin-reverse-band).
        if words.contains("assisted") { extra = .assist }
    }

    /// The words this dress takes out of a name.
    static let words: Set<String> = ["from", "deficit", "against", "chain", "chains", "weighted", "banded", "band", "assisted"]
    /// The power rack the assisting bands hang from: its uprights either side, and its top.
    static let rackSide = 0.55, rackTop = 2.1, rackFront = 0.55, rackBack = 0.6
    /// Where on the bar an assisting band holds it, just inside the plates.
    static let assistAt = 0.61

    /// The platform under feet whose ankles are at `ankle` (y), the bar's plates clear of it.
    func platform(ankle: Double) -> [PropPiece] {
        guard raise > 0 else { return [] }
        return [Plan.box(V(0, ankle - 0.05, raise / 2), (1.0, 0.6, raise), .wood)]
    }

    /// The anchors on the floor that bands pull down to, under the bar's line `y`.
    func anchors(y: Double, out: Double = DeadliftDress.sleeve) -> [PropPiece] {
        if extra == .assist {
            // A power rack round the lifter, as for a rack pull, without its pins.
            var p: [PropPiece] = []
            let front = y - Self.rackFront, back = y + Self.rackBack, high = Self.rackTop
            for x in [-Self.rackSide, Self.rackSide] {
                for at in [front, back] { p.append(Plan.box(V(x, at, high / 2), (0.075, 0.075, high), .metal)) }
                p.append(Plan.rod(V(x, front, high), V(x, back, high), 0.03, .metal))
            }
            for at in [front, back] { p.append(Plan.rod(V(-Self.rackSide, at, high), V(Self.rackSide, at, high), 0.03, .metal)) }
            return p
        }
        guard extra == .bands else { return [] }
        return [-1.0, 1.0].map { Plan.box(V($0 * out, y, 0.03), (0.12, 0.12, 0.06), .metal) }
    }

    /// The chains or bands for a bar whose middle is at `mid` (after any raise), the anchors
    /// on the line `y`.
    func pieces(_ mid: V, y: Double, out: Double = DeadliftDress.sleeve) -> [PropPiece] {
        var p: [PropPiece] = []
        for m in [-1.0, 1.0] {
            let top = mid + V(m * out, 0, 0)
            switch extra {
            case .none: break
            case .chains:
                // Links down to the floor; what is left lies in a heap under the sleeve.
                let links = Int((top.z - 0.03) / Self.link)
                for k in 0...max(0, links) {
                    p.append(Plan.ball(V(top.x, top.y, top.z - Double(k) * Self.link), 0.016, .dark))
                }
                // The rest lies coiled on the floor, link by link, from under the hanging part outward.
                let loose = max(0, Int((Self.chain - top.z) / Self.link))
                var turn = 0.0
                for _ in 0..<loose {
                    let out = 0.035 + 0.045 * turn / (2 * .pi)
                    p.append(Plan.ball(V(top.x + m * 0.05 + out * cos(turn), top.y + out * sin(turn), 0.016), 0.016, .dark))
                    turn += Self.link / out
                }
            case .bands:
                p.append(Plan.rod(top, V(top.x, y, 0.06), 0.008, .accent))
            case .assist:
                // Up from the bar just inside the plates to the rack's top rail above the bar's start.
                p.append(Plan.rod(mid + V(m * Self.assistAt, 0, 0), V(m * Self.rackSide, y, Self.rackTop), 0.008, .accent))
            }
        }
        return p
    }

    /// With chains, the bar is drawn as two halves: the plain chains of the props plan (a straight
    /// rod down to a block) hook on to a whole bar only, and this dress draws its own.
    func bar(_ pieces: [PropPiece], _ mid: V) -> [PropPiece] {
        guard extra == .chains, let whole = pieces.first else { return pieces }
        let half = whole.size[2] / 2, radius = whole.size[0] / 2
        return [Plan.rod(mid - V(half, 0, 0), mid, radius, .metal), Plan.rod(mid, mid + V(half, 0, 0), radius, .metal)] + pieces.dropFirst()
    }

    static func raised(_ f: BodyFrame, by d: Double) -> BodyFrame {
        guard d != 0 else { return f }
        var f = f
        f.root[2] += d
        f.heads = f.heads.mapValues { [$0[0], $0[1], $0[2] + d] }
        return f
    }

    static func raised(_ p: [PropPiece], by d: Double) -> [PropPiece] {
        guard d != 0 else { return p }
        return p.map { var q = $0; q.center[2] += d; return q }
    }
}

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
    /// The elbow bend, in degrees, past which an arm rows its handle instead of hanging long;
    /// and from the wrist to the middle of a closed hand's handle.
    static let rowing = 20.0, palm = 0.075
    /// How much further the elbow bends before the rowing hand is fully where the arm puts it.
    static let rowed = 50.0

    /// The body fitted to the bar for one pose.
    struct Pull: Sendable {
        let lifter: FreeWeightLifter
        let course: FreeWeightCourse
        let hips: FreeWeightRange, knees: FreeWeightRange
        /// The bar's line, and its height on the floor and at the top.
        let line: Double, low: Double
        var top: Double

        /// A pull from pins or blocks: between its start and the top the bar is where the trunk and
        /// the knees of the keyframes take it, so the knees do not bend again under the bar.
        var partial = false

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
        func solve(_ pose: JointPose) -> (frame: BodyFrame, bar: V, angle: Double, rows: [String: V]) {
            let body = lifter.body
            let u = rise(pose)
            var want = V(0, line, low + (top - low) * u)
            // Leaning back at the top (a mistake): the legs stay straight and the hips as high
            // as they go, and the bar comes down with the hands as the shoulders fall back
            // behind it, instead of the knees bending to keep it at the top's height.
            if u > 0.9, (pose.angles["trunk"] ?? 0) < -1 { want.z += 0.3 }
            // A rowing arm is not in the way of the weight, so the body is fitted with the arms long.
            var long = pose
            for (key, side) in [("elbowFlex", ""), ("elbowFlexL", "L")] where (pose.angles[key] ?? 0) > FreeWeightDeadliftStaging.rowing {
                for arm in ["shoulderFlex", "shoulderAbd", "elbowFlex"] { long.angles[arm + side] = 0 }
            }
            let upright = lifter.trunk(body.rotations(long))
            let share = min(1, u / 0.3, (1 - u) / 0.2)
            if partial, share > 0.001 {
                let target = pose.angles["kneeFlex"] ?? 0
                var under = low, above = top
                for _ in 0..<14 {
                    let between = (under + above) / 2, at = V(0, line, between)
                    if lifter.knee(upright, root: seat(upright, meet(upright, at), at).root) > target { under = between } else { above = between }
                }
                want.z += ((under + above) / 2 - want.z) * share
            }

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
            // A bar that starts higher than the floor (on blocks) with the trunk as low as
            // the keyframes lean it would put the hips so high the legs go straight: a pull
            // from blocks keeps the knees bent, a little less than from the floor (about 20°
            // less per 10 cm, strengthlog-rack-pull), so the trunk is that much more upright.
            let raised = low - LegWeights.plateRadius
            if raised > 0.01, u < 0.9, lean == 0 {
                let target = max(0, (pose.angles["kneeFlex"] ?? 0) - 200 * raised * (1 - u))
                func knee(_ l: Double) -> Double {
                    let trunk = upright.leaning(l)
                    return lifter.knee(trunk, root: seat(trunk, meet(trunk, want), want).root)
                }
                if knee(0) < target - 2 {
                    var little = 0.0, much = -40.0
                    for _ in 0..<10 {
                        let between = (little + much) / 2
                        if knee(between) < target { little = between } else { much = between }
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

            // A bar that drifts forward swings out on the arms; the body stays where it was. Less
            // than a degree off the keyframes' course is rounding between them, not a mistake.
            var bar = s.bar
            let drift = min(40, max(0, course.off("shoulderFlex", pose)))
            if drift > 1, let r = h["humerus.r"], let l = h["humerus.l"] {
                let shoulders = (r + l) * 0.5
                bar = shoulders + M.x(-drift) * (bar - shoulders)
                bar.z = max(bar.z, low)
            }
            // A one-arm row at the top (band deadlift with a single-arm row): an arm the pose
            // bends past `rowing` keeps the pose's arm and closes its hand on its handle there,
            // a palm's length past the wrist along the forearm. The other hand stays on its weight.
            // On the way into the row the handle moves from where it hangs to that point as the
            // elbow bends, so it never jumps.
            var rows: [String: V] = [:], tuck: [String: Double] = [:]
            for (side, m) in FreeWeightLifter.sides {
                let bend = pose.angles[side == "r" ? "elbowFlex" : "elbowFlexL"] ?? 0
                guard bend > FreeWeightDeadliftStaging.rowing, let wrist = h["hand.\(side)"], let elbow = h["ulna.\(side)"] else { continue }
                let w = min(1, (bend - FreeWeightDeadliftStaging.rowing) / FreeWeightDeadliftStaging.rowed)
                let hang = bar + V(-m * lifter.half, 0, 0)
                rows[side] = hang + (wrist + (wrist - elbow).unit * FreeWeightDeadliftStaging.palm - hang) * w
                tuck[side] = w
            }
            for (side, m) in FreeWeightLifter.sides {
                guard let grip = lifter.grips[side] else { continue }
                if let at = rows[side] {
                    // The elbow tucks in to the side as the row goes on.
                    body.hold(side, grip, at: at, across: V(-m, 0, 0), pole: V(-m * (0.3 - 0.2 * (tuck[side] ?? 0)), 1, 0), &g, h)
                } else {
                    body.hold(side, grip, at: bar + V(-m * lifter.half, 0, 0), across: V(-m, 0, 0), pole: V(-m * 0.3, 1, 0), &g, h)
                }
            }
            h = body.place(g, root: s.root)
            return (body.made(g, h, floor: 0), bar, angle, rows)
        }
    }

    /// What the bar rests on before the pull: the floor on its plates, the pins of a power
    /// rack, or a block under each plate.
    enum Rest: Sendable { case floor, pins, blocks }

    let pull: Pull
    let dress: DeadliftDress
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let plan = Self.plan(for: guide, body),
              let lifter = FreeWeightLifter(body, plan.tool, stance: plan.stance, turnout: plan.turnout, grip: plan.grip,
                                            square: plan.tool == .dumbbells ? 0.5 : plan.grip > 0.35 ? 1 : nil),
              let lockout = guide.keyframes.min(by: { ($0.pose.angles["hipFlex"] ?? 0) < ($1.pose.angles["hipFlex"] ?? 0) })
        else { return nil }
        kinds = plan.tool.kinds
        // A dumbbell's heads are thicker than a bar, so its handle's line is that much further forward.
        var pull = Pull(lifter: lifter, course: FreeWeightCourse(guide.keyframes, drivers: ["hipFlex", "kneeFlex"]),
                        hips: FreeWeightRange(guide.keyframes, "hipFlex"), knees: FreeWeightRange(guide.keyframes, "kneeFlex"),
                        line: lifter.middle - (Self.ahead - 0.055) - (plan.tool.bulk - LegWeights.barRadius), low: plan.low, top: 3)
        // The top is as high as the legs can take the bar on long arms.
        pull.top = pull.solve(lockout.pose).bar.z
        pull.partial = guide.deadliftForm == "rack-pull"
        self.pull = pull
        dress = plan.dress
        // A deficit stages the lift with the bar that much lower than the feet, then raises the
        // lifter and the bar onto the platform, so the plates are on the floor again.
        fixed = Self.rest(plan.rest, line: pull.line, low: plan.low) + dress.platform(ankle: lifter.feet[0].ankle.y)
            + dress.anchors(y: pull.line)
    }

    /// The pieces the bar rests on, with its middle on the line `line` at height `low`.
    /// `locked` adds a second pair of pins on top of the bar, which then can not rise.
    static func rest(_ rest: Rest, line: Double, low: Double, locked: Bool = false) -> [PropPiece] {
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
                if locked {
                    p.append(Plan.rod(V(x, front - 0.05, low + LegWeights.barRadius + pin),
                                      V(x, back + 0.05, low + LegWeights.barRadius + pin), pin, .metal))
                }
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
        -> (tool: FreeWeightTool, stance: Double, turnout: Double, grip: Double, low: Double, rest: Rest, dress: DeadliftDress)? {
        guard let hip = body.head["femur.l"], let knee = body.head["shin.l"] else { return nil }
        let words = LegLoad.words(guide)
        let plain: Set<String> = ["deadlift", "back", "front", "side", "pov", "view", "form", "check", "hips", "pause", "paused"]
        func only(_ more: String...) -> Bool { words.isSubset(of: plain.union(more)) }
        let dress = DeadliftDress(words)
        // A bar on the floor in front of feet on a deficit platform is that much lower than the feet.
        let floor = LegWeights.plateRadius - dress.raise
        switch (guide.deadliftForm, guide.equipment) {
        case (nil, "barbell"):
            guard words.isSubset(of: plain.union(["barbell", "hook", "grip", "weighted", "clean", "snatch"]).union(DeadliftDress.words))
            else { return nil }
            // Feet under the hips, hands just outside the legs; a snatch grip is much wider.
            return (.barbell, hip.x + 0.015, 10, words.contains("snatch") ? 0.45 : 0.26, floor, .floor, dress)
        case ("sumo", "barbell"):
            guard words.isSubset(of: plain.union(["barbell", "sumo", "blocks"]).union(DeadliftDress.words)) else { return nil }
            // Feet wide with the toes well out, as the keyframes spread the hips; hands inside the knees.
            let top = guide.keyframes.first?.pose.angles ?? [:]
            let stance = hip.x + 0.47 * sin((top["hipAbd"] ?? 30) * .pi / 180), turnout = top["hipRot"] ?? 35
            if words.contains("blocks") {
                return (.barbell, stance, turnout, 0.15, LegWeights.plateRadius + Self.block, .blocks, DeadliftDress([]))
            }
            return (.barbell, stance, turnout, 0.15, floor, .floor, dress)
        case (nil, "dumbbell"):
            guard only("dumbbell", "v", "2") else { return nil }
            // Dumbbells go down to the middle of the shins, not to the floor.
            return (.dumbbells, hip.x + 0.015, 10, 0.2, 0.2, .floor, DeadliftDress([]))
        case ("rack-pull", "barbell"):
            // The bar starts at rest: on the pins of a rack just below the knees, or with the
            // plates on blocks 10 cm high, the bar at mid-shin (StrengthLog: 10 cm up to the knee).
            // "2 3 deadlift" does not say where the bar starts, so it is not shown.
            let low = knee.z - Self.belowKnee
            if words == ["barbell", "rack", "pull"] { return (.barbell, hip.x + 0.015, 10, 0.26, low, .pins, DeadliftDress([])) }
            if words == ["barbell", "deadlift", "from", "blocks"] {
                return (.barbell, hip.x + 0.015, 10, 0.26, LegWeights.plateRadius + Self.block, .blocks, DeadliftDress([]))
            }
            return nil
        default: return nil
        }
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, bar, _, rows) = pull.solve(pose)
        let up = bar + V(0, 0, dress.raise)
        if !rows.isEmpty, pull.lifter.tool == .dumbbells {
            // The rowing hand's handle is where that hand is; the other stays at the hang.
            let props = FreeWeightLifter.sides.flatMap { side, m in
                LegWeights.dumbbell(rows[side] ?? bar + V(-m * pull.lifter.half, 0, 0), along: V(1, 0, 0))
            }
            return (frame, props)
        }
        return (DeadliftDress.raised(frame, by: dress.raise),
                dress.bar(pull.lifter.tool.props(up, half: pull.lifter.half), up) + dress.pieces(up, y: pull.line))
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
    /// How far below the knees the bar goes in a Romanian deadlift from a deficit: the platform
    /// is there to let it go lower than the usual depth, below the middle of the shins.
    static let deficitBelowKnee = 0.17
    /// Two dumbbells in a Romanian deadlift: how much further in the arms draw them, and how far
    /// they are turned, thumbs forward, in degrees. Turned, the inner head goes in front of the
    /// shin and the handle comes closer to it, over the middle of the foot.
    static let closer = 5.5, toed = 30.0
    /// The elbow bend, in degrees, past which the arms row the weights instead of hanging long.
    static let rowing = 20.0
    /// A staggered stance: how high the back heel is lifted, in degrees, and the share of the
    /// weight on the back foot's ball (catalyst-staggered-rdl, nfpt-kickstand-rdl: the back
    /// toes level with the front heel, the heel up, nearly all the weight on the front foot).
    static let backHeel = 60.0, backShare = 0.15
    /// How far behind the ankle the back foot's ball goes: to the front heel (6 cm behind the
    /// ankle on this body) and a little past it, which nfpt-kickstand-rdl allows, so the back
    /// knee is not folded under the hips.
    static let heel = 0.14

    let lifter: FreeWeightLifter
    /// A trap bar's hinge (trap bar split-stance RDL): the handles hang straight down from the
    /// shoulders at the sides, outside the legs, held palms in. Nil for a bar or dumbbells.
    let trap: [String: HandGrip]?
    /// The planted feet: the lifter's, or for a staggered stance the left foot half a step back on its toes.
    let feet: [LegFootprint]
    /// Where along the feet the weight comes down, for a staggered stance.
    let over: Double?
    let course: FreeWeightCourse
    let hips: FreeWeightRange
    /// The trunk's extra lean at the bottom, in degrees: what this body's arms need.
    private(set) var sink = 0.0
    /// How far in the arms draw the weight once it meets the legs' rods, in degrees.
    let press: Double
    /// How far the two dumbbells are turned, in degrees.
    let toed: Double
    let dress: DeadliftDress
    /// The line on the floor that bands are anchored on.
    private(set) var anchor = 0.0
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let words = LegLoad.words(guide)
        // A wide stance: the feet well outside the hips, the toes out, the hands wide. A sumo
        // stance: the feet wider still, the toes further out, the hands inside the legs.
        let wide = words.contains("wide"), sumo = words.contains("sumo")
        guard let hip = body.head["femur.l"] else { return nil }
        let stance = hip.x + (sumo ? 0.25 : wide ? 0.17 : 0.015), turnout = sumo ? 30.0 : wide ? 25 : 10
        let trapBar = guide.equipment == "trap-bar"
        guard let tool = Self.tool(for: guide), let knee = body.head["shin.l"],
              let lifter = FreeWeightLifter(body, tool, stance: stance, turnout: turnout,
                                            grip: trapBar ? CarryStaging.trapHalf : tool == .barbell ? (sumo ? 0.17 : wide ? 0.42 : 0.26) : 0.2,
                                            square: tool == .dumbbells ? 0.5 : wide ? 1 : nil),
              let bottom = guide.keyframes.max(by: { ($0.pose.angles["hipFlex"] ?? 0) < ($1.pose.angles["hipFlex"] ?? 0) })?.pose
        else { return nil }
        self.lifter = lifter
        press = tool == .dumbbells && guide.deadliftForm == "romanian" ? Self.closer : Self.skin
        toed = press == Self.closer ? Self.toed : 0
        if trapBar {
            guard let r = body.grip("r", radius: 0.015, square: 0.8), let l = body.grip("l", radius: 0.015, square: 0.8) else { return nil }
            trap = ["r": r, "l": l]
        } else {
            trap = nil
        }
        if ["staggered", "trap-bar-staggered"].contains(guide.deadliftForm ?? ""), let front = lifter.feet.first(where: { $0.side == "r" }),
           let back = Self.backFoot(body, lifter, stance: stance, turnout: turnout) {
            feet = [front, back]
            let middle = front.ankle.y - 0.055 * abs(front.toe.y)
            over = middle + Self.backShare * (back.ball.y - middle)
        } else {
            feet = lifter.feet
            over = nil
        }
        course = FreeWeightCourse(guide.keyframes, drivers: ["hipFlex", "kneeFlex"])
        hips = FreeWeightRange(guide.keyframes, "hipFlex")
        kinds = trapBar ? [.trapBar] : tool.kinds
        dress = DeadliftDress(words)
        // The keyframes' bow may leave the bar at the knees: the trunk goes over as much
        // further as brings it down the shins, short of level.
        var little = 0.0, much = max(0, Self.flat - (bottom.angles["trunk"] ?? 0))
        // With nearly straight knees the weight goes lower: down the shins, as far as the
        // trunk can go short of level (StrengthLog: to the floor if the back stays flat).
        let want = knee.z - (guide.subtypeID == "stiff-leg" || guide.subtypeID == "staggered-stiff" ? Self.stiffBelowKnee
                              : dress.raise > 0 ? Self.deficitBelowKnee : Self.belowKnee)
        if solve(bottom).bar.z > want {
            for _ in 0..<8 {
                sink = (little + much) / 2
                if solve(bottom).bar.z > want { little = sink } else { much = sink }
            }
            sink = much
        }
        // Bands pull down to anchors under where the bar is at the bottom.
        anchor = solve(bottom).bar.y
        fixed = dress.platform(ankle: lifter.feet[0].ankle.y) + dress.anchors(y: anchor)
    }

    /// A staggered stance's back (left) foot: its ball just behind the right foot's heel, the
    /// heel up on it.
    static func backFoot(_ body: Body3D, _ lifter: FreeWeightLifter, stance: Double, turnout: Double) -> LegFootprint? {
        guard let front = lifter.feet.first(where: { $0.side == "r" }),
              let flat = body.footprint("l", x: stance, y: 0, turnout: turnout) else { return nil }
        let shift = V(0, front.ankle.y + Self.heel - flat.ball.y, 0)
        let back = LegFootprint(side: "l", ankle: flat.ankle + shift, ball: flat.ball + shift, turn: flat.turn, toe: flat.toe)
        let up = body.lifted(back, heel: Self.backHeel)
        return LegFootprint(side: "l", ankle: up.ankle, ball: back.ball, turn: up.foot, toe: back.toe)
    }

    /// Plants the left leg on a staggered stance's back foot, the rest of the body as it is.
    static func plantBack(_ body: Body3D, _ back: LegFootprint, kneeTurn: Double, _ g: inout [String: M], _ h: [String: V], root: V) -> [String: V] {
        let a = kneeTurn * .pi / 180
        body.plant("l", ankle: back.ankle, foot: back.turn, pole: V(sin(a), -cos(a), 0), &g, h)
        // The heel is up and the toes bend at the ball: they lie flat on the floor, not along the lifted foot.
        g["toes.l"] = M.axis(V(0, 0, 1).cross(back.toe), -Self.backHeel) * back.turn
        return body.place(g, root: root)
    }

    static func tool(for guide: HowToGuide) -> FreeWeightTool? {
        guard ["romanian", "stiff-leg", "staggered", "deadlift-row", "trap-bar-staggered"].contains(guide.deadliftForm ?? "") else { return nil }
        let words = LegLoad.words(guide)
        // A trap bar hinged on a staggered stance: the hands hold the handles at the sides.
        if guide.subtypeID == "trap-bar-staggered" {
            return guide.equipment == "trap-bar" && words == ["trap", "bar", "split", "stance", "rdl"] ? .barbell : nil
        }
        var plain: Set<String> = ["romanian", "rdl", "deadlift", "stiff", "straight", "leg", "legs", "legged"]
        if guide.deadliftForm == "staggered" { plain.formUnion(["staggered", "split", "stance"]) }
        if guide.subtypeID == "deadlift-row" { plain.formUnion(["and", "bent", "over", "row"]) }
        switch guide.equipment {
        case "barbell":
            // From a deficit, with bands, or with the feet and hands wide.
            return words.isSubset(of: plain.union(["barbell", "from", "deficit", "banded", "wide", "stance", "sumo"])) ? .barbell : nil
        case "dumbbell": return words.isSubset(of: plain.union(["dumbbell", "v", "2", "3", "stretch"])) ? .dumbbells : nil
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
            // A staggered stance stands on the front leg, as the keyframes bend it; the back leg
            // then reaches its foot, wherever that bends its knee.
            h = body.stand(&g, on: over == nil ? feet : [feet[0]], knee: knee, kneeTurn: lifter.kneeTurn, load: (load, Self.mass),
                           over: (over ?? lifter.middle) + Self.standBack * (1 - depth) * (1 - depth), sitBack: 0.3)
            root = h["pelvis"] ?? root
            if over != nil {
                h = Self.plantBack(body, feet[1], kneeTurn: lifter.kneeTurn, &g, h, root: root)
            }
            bar = trap != nil ? hanging(h, swing: 0) : lifter.hang(g, h, back: Self.drawn, swing: -press)
            load = bar - root
        }
        if drift > 0 { bar = trap != nil ? hanging(h, swing: drift) : lifter.hang(g, h, back: Self.drawn, swing: drift - press) }
        bar.z = max(bar.z, lifter.tool.lowest)
        // A row at the bottom of the hinge: the arms bend as the pose has them and the weights
        // go where the hands are, the body staying in its hinge.
        if (pose.angles["elbowFlex"] ?? 0) > Self.rowing, let r = h["f3a.r"], let l = h["f3a.l"] {
            bar = V(0, (r.y + l.y) / 2, (r.z + l.z) / 2)
        }
        if let trap {
            // Palms in on the trap bar's handles, the elbows back along the sides.
            for (s, m) in FreeWeightLifter.sides {
                guard let grip = trap[s] else { continue }
                body.hold(s, grip, at: bar + V(-m * lifter.half, 0, 0), across: V(0, 1, 0), pole: V(-m * 0.3, 1, 0), &g, h)
            }
        } else if toed > 0 {
            for (s, m) in FreeWeightLifter.sides {
                guard let grip = lifter.grips[s] else { continue }
                body.hold(s, grip, at: bar + V(-m * lifter.half, 0, 0), across: along(m), pole: V(-m * 0.3, 1, 0), &g, h)
            }
        } else {
            lifter.close(&g, h, on: bar) { m in V(-m * 0.3, 1, 0) }
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), bar)
    }

    /// The way a turned dumbbell lies, from its inner head to its outer: `m` is 1 for the right hand.
    func along(_ m: Double) -> V {
        let a = toed * .pi / 180
        return V(-m * cos(a), sin(a), 0)
    }

    /// The middle of a trap bar whose handles go straight down and up at the sides, over the
    /// middle of the (front) foot (strengthlog-trapbar, nfpt-kickstand-rdl): with the trunk bowed
    /// the shoulders are in front of them and the long arms hang back to them. `swing` degrees
    /// forward for a mistake.
    func hanging(_ h: [String: V], swing: Double) -> V {
        let (mid, reach) = lifter.shoulders(h)
        let line = feet[0].ankle.y - 0.055
        let back = max(0, min(reach * 0.6, line - mid.y))
        let a = swing * .pi / 180 - asin(back / reach)
        return V(0, mid.y - reach * sin(a), mid.z - reach * cos(a))
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, bar) = solve(pose)
        let up = bar + V(0, 0, dress.raise)
        if trap != nil { return (DeadliftDress.raised(frame, by: dress.raise), CarryStaging.trapBar(up)) }
        if toed > 0 {
            return (frame, FreeWeightLifter.sides.flatMap { _, m in LegWeights.dumbbell(up + V(-m * lifter.half, 0, 0), along: along(m)) })
        }
        return (DeadliftDress.raised(frame, by: dress.raise), lifter.tool.props(up, half: lifter.half) + dress.pieces(up, y: anchor))
    }
}

// MARK: - Trap bar deadlift

/// A deadlift with a trap (hex) bar: the lifter stands inside the frame with a handle at each
/// side, so no bar crosses in front of the shins. The handles stand on their plates over the
/// middle of the feet and go straight up that line. The arms hang straight down from the
/// shoulders to the handles, so the shoulders are over the middle of the feet too. The trunk
/// leans and the knees bend as the keyframes have them; the handles leave the floor once the
/// legs have pushed that far, and the hips are wherever that leaves them with both feet flat.
///
/// Weights held at the sides take the same path: a dumbbell beside each leg, palms in
/// (masterclass-db-deadlift: the handles over the middle of the feet, down to mid-shin), or one
/// kettlebell beside the right foot, a suitcase deadlift (masterclass-suitcase: beside the
/// foot, in line with its middle; tall, no twist).
struct FreeWeightTrapBarStaging: BodyStaging {
    typealias V = Body3D.V

    enum Look: Sendable { case trapBar, dumbbells, suitcase, suitcaseBar }

    /// Half the distance between the handles.
    static let half = CarryStaging.trapHalf
    /// Half the distance between dumbbells beside the legs, clear of the thighs; a kettlebell's
    /// handle beside the foot, its ball clear of it; the kettlebell handle's height on the floor.
    static let dumbbellHalf = 0.26, bellHalf = 0.3, bellRest = 0.245
    /// The most a mistake swings the handles forward of the shoulders, in degrees: the frame has
    /// the legs inside it, so it can not swing far.
    static let swing = 10.0
    /// How far in front of the handles the shoulders are at the start, as the arms' angle from
    /// straight down, in degrees. sussex-trap-bar has the hips a little higher than the knees,
    /// and swinton2011 has the trunk leaning about as far as in a bar deadlift; with the arms
    /// straight down, this body's hips could not rise that far above the knees.
    static let ahead = 9.0
    /// The same for a trap bar. Its raised handles let this body start where hex-bar lifters were
    /// measured (jo2022hexbar: trunk 57 degrees from vertical, knees bent 82, shins 24 forward).
    static let hexAhead = 19.0
    /// And for heavy dumbbells, whose handles start lower still: the hips drop to reach them
    /// (muscleandstrength-db-deadlift), and stay above the knees with the shoulders this far ahead.
    static let bellsAhead = 16.0
    /// The radius of a heavy dumbbell's heads: its handle's height on the floor.
    static let heavyHead = 0.1
    /// How high the raised handles are above the frame, on a bar with two heights of handle.
    static let raised = 0.1

    let lifter: FreeWeightLifter
    let look: Look
    /// Half the distance between the handles, as held.
    let half: Double
    let grips: [String: HandGrip]
    /// From the shoulder to the middle of the handle with the arm long.
    let arm: Double
    let course: FreeWeightCourse
    /// The handles' height on the floor, from the feet.
    let low: Double
    /// How far in front of the handles the shoulders are with the trunk bowed, in degrees.
    let lead: Double
    let kinds: [PropKind]
    let fixed: [PropPiece]
    /// A deficit platform, or bands from the sleeves to the floor.
    let dress: DeadliftDress
    /// Where the bands hang from: the sleeve's end, just outside the plate.
    static let sleeve = CarryStaging.trapHalf + 0.445
    /// How much further out their floor anchors are, clear of the plate standing on the floor.
    static let anchorOut = 0.06
    /// How many degrees further the knees bend at the bottom per metre of deficit.
    static let deficitBend = 400.0
    /// The keyframes' deepest knee bend.
    let deepest: Double

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let words = LegLoad.words(guide)
        switch (guide.deadliftForm, guide.equipment) {
        case ("trap-bar", "trap-bar"):
            guard words.isSubset(of: ["trap", "bar", "hex", "deadlift", "from", "deficit", "banded"]) else { return nil }
            (look, half, kinds) = (.trapBar, Self.half, [.trapBar])
        case ("beside", "dumbbell"):
            // Dumbbells beside the feet, handles over the middle of the feet, palms in
            // (masterclass-db-deadlift, muscleandstrength-db-deadlift).
            guard [["dumbbell", "deadlift", "neutral", "grip"], ["dumbbell", "deadlift"], ["dumbbell", "deadlift", "v", "2"]].contains(words) else { return nil }
            (look, half, kinds) = (.dumbbells, Self.dumbbellHalf, [.dumbbell])
        case ("beside", "kettlebell"):
            guard words == ["kettlebell", "suitcase", "deadlift"] else { return nil }
            (look, half, kinds) = (.suitcase, Self.bellHalf, [.kettlebell])
        case ("beside", "barbell"):
            // A barbell held at its middle in one hand beside the right foot, the bar running
            // front to back like a briefcase's handle (bodybuilding-one-arm-side-deadlift,
            // breakingmuscle-one-hand-deadlift: the bar at right angles to the lifter's front).
            guard words == ["barbell", "one", "arm", "side", "deadlift"] else { return nil }
            (look, half, kinds) = (.suitcaseBar, Self.dumbbellHalf, [.barbell])
        default: return nil
        }
        guard let hip = body.head["femur.l"],
              let lifter = FreeWeightLifter(body, .barbell, stance: hip.x + 0.015, turnout: 10, grip: half),
              let r = body.grip("r", radius: 0.015, square: 0.8), let l = body.grip("l", radius: 0.015, square: 0.8)
        else { return nil }
        self.lifter = lifter
        grips = ["r": r, "l": l]
        arm = (body.reach("r", r, bend: 5) + body.reach("l", l, bend: 5)) / 2
        course = FreeWeightCourse(guide.keyframes, drivers: ["hipFlex", "kneeFlex"])
        dress = DeadliftDress(words)
        switch look {
        case .trapBar: (low, lead) = (LegWeights.plateRadius + Self.raised - dress.raise, Self.hexAhead)
        case .dumbbells: (low, lead) = (Self.heavyHead, Self.bellsAhead)
        case .suitcase: (low, lead) = (Self.bellRest, Self.ahead)
        case .suitcaseBar: (low, lead) = (LegWeights.plateRadius, Self.ahead)
        }
        deepest = guide.keyframes.map { $0.pose.angles["kneeFlex"] ?? 0 }.max() ?? 90
        fixed = dress.platform(ankle: lifter.feet[0].ankle.y) + dress.anchors(y: lifter.middle, out: Self.sleeve + Self.anchorOut)
    }

    /// A heavy dumbbell beside the foot, its handle front to back.
    static func heavyDumbbell(_ c: V) -> [PropPiece] {
        let along = V(0, 1, 0)
        return [PropPlan.rod(c - along * 0.15, c + along * 0.15, LegWeights.dumbbellGrip, .metal)]
            + [-1.0, 1.0].map { PropPlan.disc(c + along * ($0 * 0.12), axis: along, radius: heavyHead, thickness: 0.09, .dark) }
    }

    /// The raised handles: a grip on two posts on each side of the frame, the grip first.
    static func raisedHandles(_ mid: V) -> [PropPiece] {
        [-1.0, 1.0].flatMap { m -> [PropPiece] in
            let c = mid + V(m * half, 0, 0), ends = [c - V(0, 0.09, 0), c + V(0, 0.09, 0)]
            return [PropPlan.rod(ends[0], ends[1], 0.015, .metal)] + ends.map { PropPlan.rod($0, $0 - V(0, 0, raised), 0.012, .metal) }
        }
    }

    /// Half the distance between the handles. When a mistake leans the trunk back, the heads of the
    /// dumbbells come beside the seat, which is wider than the thighs: the hands go out.
    func apart(_ pose: JointPose) -> Double {
        guard look == .dumbbells else { return half }
        return half + Self.besideSeat * min(1, max(0, -(pose.angles["trunk"] ?? 0) / 10))
    }
    static let besideSeat = 0.03

    /// The frame, and the middle of the trap bar's handles.
    func solve(_ pose: JointPose) -> (frame: BodyFrame, mid: V) {
        let body = lifter.body
        let half = apart(pose)
        var g = body.rotations(pose)
        let trunk = lifter.trunk(g)
        // The arms hang down and out to the handles: the reach that is left in the plane the body bends in.
        let rel = body.place(g, root: V(0, 0, 0))
        let shoulders = (rel["humerus.r"].flatMap { r in rel["humerus.l"].map { (r - $0).length / 2 } }) ?? 0.18
        let aside = half - shoulders
        let down = max(0.2, arm * arm - aside * aside).squareRoot()
        // The handles are over the middle of the feet. With the trunk bowed, the shoulders are a
        // little in front of them (the arms `ahead` degrees from straight down at a 70° lean), so
        // the hips can sit above the knees. A trunk that leans back past upright (a mistake)
        // takes the shoulders only half as far behind it: the hips go forward the other half.
        let leaning: Double = min(1, max(0, (pose.angles["trunk"] ?? 0) / 70))
        let bow: Double = leaning * lead * .pi / 180
        let over = lifter.middle + max(0, trunk.mid.y) / 2 - down * sin(bow)
        // A mistake that lets the weight drift swings the handles forward of the shoulders; the
        // body stays where it was.
        let a = min(Self.swing, max(-Self.swing / 2, course.off("shoulderFlex", pose))) * .pi / 180 - bow
        // The handles are as high as leaves the knees bent as the keyframes bend them: on the
        // floor until the legs have pushed that far, and never higher than the legs can stand.
        func seat(_ z: Double) -> V { V(0, over - trunk.mid.y, z + down * cos(a) - trunk.mid.z) }
        // On a deficit the knees bend that much further at the bottom to reach handles lower than the feet.
        let bend = max(0, pose.angles["kneeFlex"] ?? 0)
        let want = bend * (1 + Self.deficitBend * dress.raise / max(1, deepest))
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
            // The suitcase's free arm is out to the side, a fist, as the keyframes put it
            // (masterclass-suitcase): only the right hand holds.
            if look == .suitcase || look == .suitcaseBar, s == "l" { continue }
            body.hold(s, grip, at: mid + V(-m * half, 0, 0), across: V(0, 1, 0), pole: V(-m * 0.3, 1, 0), &g, h)
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), mid)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, mid) = solve(pose)
        let up = mid + V(0, 0, dress.raise)
        switch look {
        case .trapBar:
            let rail = up - V(0, 0, Self.raised)
            return (DeadliftDress.raised(frame, by: dress.raise),
                    Self.raisedHandles(up) + CarryStaging.trapBar(rail) + dress.pieces(rail, y: lifter.middle, out: Self.sleeve))
        case .dumbbells:
            return (frame, [-1.0, 1.0].flatMap { Self.heavyDumbbell(mid + V($0 * apart(pose), 0, 0)) })
        case .suitcase:
            return (frame, PropPlan.kettlebell(handle: mid - V(half, 0, 0), across: V(0, 1, 0), half: 0.06, toward: V(0, 0, -1)))
        case .suitcaseBar:
            return (frame, LegWeights.barbell(mid - V(half, 0, 0), along: V(0, 1, 0)))
        }
    }
}

// MARK: - Deadlifts with a band, a cable or a jug

/// A deadlift done with something else than free weights in the hands, staged as the
/// free-weight lift with the same hold and path, and drawn with its own equipment:
/// - a band stood on under the middle of each foot, a handle in each hand where a
///   dumbbell's handle would be;
/// - a cable from a low pulley on the floor in front of the feet to a short straight bar
///   held where a barbell would be;
/// - a filled water jug in each hand, held by its handle where a dumbbell's would be.
struct DeadliftStandInStaging: BodyStaging {
    typealias V = Body3D.V
    typealias Plan = PropPlan

    enum Look: Sendable { case band, cable, jugs, sandbag }

    /// How far in front of the bar's line the low pulley is, and how high; the station's height.
    static let ahead = 0.75, low = 0.12, top = 2.2
    /// Half the length of the cable's straight bar.
    static let shortBar = 0.3
    /// The sandbag: half its length, its radius, and how far its middle is under the handles.
    static let bagHalf = 0.3, bagRadius = 0.1, bagDrop = 0.08

    let inner: any BodyStaging
    let body: Body3D
    let look: Look
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []
    /// Under the middle of each foot, where the band goes under it.
    private(set) var feet: [V] = []
    private(set) var pulley = V(0, 0, 0)
    private(set) var column = 0.0
    private(set) var slack = 0.0

    /// The free-weight lift that is the same movement, and how it is drawn.
    static func freeLift(_ guide: HowToGuide) -> (name: String, equipment: String, look: Look)? {
        let words = LegLoad.words(guide)
        switch (guide.equipment, guide.deadliftForm) {
        case ("band", "stiff-leg"):
            guard words.isSubset(of: ["band", "stiff", "straight", "leg", "legs", "legged", "back", "deadlift"]) else { return nil }
            return ("dumbbell stiff leg deadlift", "dumbbell", .band)
        case ("band", nil):
            return words == ["band", "deadlift"] ? ("dumbbell deadlift", "dumbbell", .band) : nil
        case ("band", "deadlift-arm-row"):
            // A handle in each hand, the band under the feet; at the top one arm rows its handle
            // to the side of the waist while the other holds (loadmuscle-band-deadlift-row,
            // fitwill-band-deadlift-row).
            let row: Set<String> = ["band", "deadlift", "with", "single", "arm", "row"]
            return words == row || words == row.union(["resistance"]) ? ("dumbbell deadlift", "dumbbell", .band) : nil
        case ("cable-stack", nil):
            return words == ["cable", "deadlift"] ? ("barbell deadlift", "barbell", .cable) : nil
        case ("cable-stack", "romanian"):
            return words == ["cable", "romanian", "deadlift"] ? ("barbell romanian deadlift", "barbell", .cable) : nil
        case ("sandbag", nil):
            return words == ["weighted", "sandbag", "deadlift"] ? ("dumbbell deadlift", "dumbbell", .sandbag) : nil
        case ("sandbag", "romanian"):
            return words == ["weighted", "sandbag", "romanian", "deadlift"] ? ("dumbbell romanian deadlift", "dumbbell", .sandbag) : nil
        case ("weighted", let sub):
            guard words.contains("bottle"), words.isSubset(of: ["bottle", "weighted", "deadlift", "romanian", "straight", "legs"]) else { return nil }
            switch sub {
            case nil: return ("dumbbell deadlift", "dumbbell", .jugs)
            case "romanian": return ("dumbbell romanian deadlift", "dumbbell", .jugs)
            case "stiff-leg": return ("dumbbell straight legs deadlift", "dumbbell", .jugs)
            default: return nil
            }
        default: return nil
        }
    }

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let (name, equipment, look) = Self.freeLift(guide) else { return nil }
        var free = guide
        free.equipment = equipment
        free.exerciseName = name
        // The row's own keyframes are the deadlift's with a row at the top.
        if free.subtypeID == "deadlift-arm-row" || free.deadliftForm == nil { free.subtypeID = nil }
        guard let inner = FreeWeightDeadliftStaging(free, body).map({ $0 as any BodyStaging })
                ?? FreeWeightHingeStaging(free, body).map({ $0 as any BodyStaging }) else { return nil }
        self.inner = inner
        self.body = body
        self.look = look
        switch look {
        case .band: kinds = [.band]
        case .cable: kinds = [.cable]
        case .jugs: kinds = []
        case .sandbag: kinds = [.sandbag]
        }
        let loop = (0...24).map { Figure.smooth(guide.keyframes, at: Double($0) / 24) }
        let first = inner.frame(loop[0])
        for s in ["r", "l"] {
            guard let ankle = first.body.heads["foot.\(s)"] else { continue }
            feet.append(V(ankle[0], ankle[1] - 0.055, 0.005))
        }
        if look == .cable {
            // The pulley on the floor in front of where the bar is at its lowest.
            let bars = loop.compactMap { Self.bar(inner.frame($0).props) }
            guard let lowest = bars.min(by: { $0.z < $1.z }) else { return nil }
            pulley = V(0, lowest.y - Self.ahead, Self.low)
            let station = CableKit.mastStation(pulley: pulley, top: Self.top)
            fixed = station.pieces
            column = station.column
            slack = bars.map { ($0 - pulley).length }.min() ?? 0
        }
    }

    /// The middle of the barbell among the pieces: the long thin rod.
    static func bar(_ props: [PropPiece]) -> V? {
        props.first { $0.shape == .cylinder && $0.size[2] > 1.2 && $0.size[0] < 0.06 }.map { V($0.center) }
    }

    /// The middle of each dumbbell's handle among the pieces.
    static func handles(_ props: [PropPiece]) -> [V] {
        props.filter { $0.shape == .cylinder && abs($0.size[0] - 2 * LegWeights.dumbbellGrip) < 1e-6 && $0.size[2] < 0.3 }
            .map { V($0.center) }
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let made = inner.frame(pose)
        var p: [PropPiece] = []
        switch look {
        case .band:
            let g = made.body.rotations.mapValues { Body3D.M($0) }, h = made.body.heads.mapValues { V($0) }
            // A handle in each fist; the band runs from each end of it down under the foot.
            for c in Self.handles(made.props) {
                p.append(Plan.rod(c - V(0.065, 0, 0), c + V(0.065, 0, 0), LegWeights.dumbbellGrip, .dark))
                guard let foot = feet.min(by: { abs($0.x - c.x) < abs($1.x - c.x) }) else { continue }
                // Round the outside of a knee or a shin that is in its way.
                let s = c.x < 0 ? "r" : "l", out = V(c.x < 0 ? -1 : 1, 0, 0)
                for e in [-0.055, 0.055] {
                    let path = body.roundLeg(s, from: foot + V(e * 0.4, 0, 0), to: c + V(e, 0, 0), out: out, g, h)
                    for (a, b) in zip(path, path.dropFirst()) { p.append(Plan.rod(a, b, 0.007, .accent)) }
                }
            }
        case .jugs:
            // A jug under each fist: its handle is what the hand closes on.
            for c in Self.handles(made.props) {
                p.append(Plan.rod(c - V(0.05, 0, 0), c + V(0.05, 0, 0), LegWeights.dumbbellGrip, .accent))
                p.append(Plan.box(c - V(0, 0, 0.03 + 0.075), (0.13, 0.13, 0.15), .accent))
            }
        case .sandbag:
            // One bag across the front of the shins, a handle on top of it in each fist.
            let hands = Self.handles(made.props)
            guard hands.count == 2 else { return made }
            let mid = (hands[0] + hands[1]) * 0.5
            for c in hands { p.append(Plan.rod(c - V(0.05, 0, 0), c + V(0.05, 0, 0), LegWeights.dumbbellGrip, .dark)) }
            let centre = mid - V(0, 0, Self.bagDrop)
            p.append(Plan.rod(centre - V(Self.bagHalf, 0, 0), centre + V(Self.bagHalf, 0, 0), Self.bagRadius, .dark))
        case .cable:
            guard let mid = Self.bar(made.props) else { return made }
            p.append(Plan.rod(mid - V(Self.shortBar, 0, 0), mid + V(Self.shortBar, 0, 0), LegWeights.barRadius, .metal))
            // From the middle of the bar down to the low wheel in front.
            let rim = pulley + (mid - pulley).unit * CableKit.wheel
            p.append(Plan.rod(mid, rim, CableKit.cable, .cable))
            p += liftedPlates(y: column, height: Self.top, travel: max(0, (mid - pulley).length - slack))
        }
        return (made.body, p)
    }
}

// MARK: - One weight held between the legs

/// A deadlift with one weight held in both hands between the legs: a kettlebell standing on
/// the floor between the feet (kettlebell deadlift, kettlebell sumo deadlift), or a dumbbell
/// held across by its handle (dumbbell sumo deadlift, dumbbell sumo pull-through: "holding a
/// dumbbell with both hands between your legs", lowered by a hip hinge). The body stands
/// balanced on flat feet, set wide enough for the weight to pass between them, and bends as
/// the keyframes bend it; the arms hang straight down from the shoulders, so the weight goes
/// straight up and down between the feet. A pull-through lets the arms swing back between
/// the thighs as the hips go back. The trunk goes over as much further at the bottom as
/// brings a kettlebell down onto the floor.
struct DeadliftBellStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    enum Weight: Sendable { case kettlebell, dumbbell }

    /// Half the distance between the middles of the hands on the handle.
    static let hands = 0.047
    /// The weight's share in the balance.
    static let mass = 0.25
    /// How far back the arms swing at the bottom of a pull-through, in degrees.
    static let drawn = 25.0
    /// The most the arms hang back from straight down to keep the weight over the middle of the feet, in degrees.
    static let drawBack = 30.0
    /// The furthest the trunk leans to bring the bell to the floor.
    static let flat = 80.0
    /// The same for the landmine's sleeve, which is thin: thigh half-depth plus the sleeve.
    static let sleeveClear = 0.11

    let lifter: FreeWeightLifter
    let weight: Weight
    let through: Bool
    /// Two kettlebells, one in each hand, side by side between the feet with the handles front
    /// to back, palms in (kettlebells sumo deadlift: the reading Li is asked to confirm).
    private(set) var pair = false
    /// Half the distance between the two bells' handles.
    static let pairHalf = 0.12
    /// A Romanian or straight-leg hinge: the bell is not taken down to the floor.
    private(set) var hinge = false
    /// A landmine Romanian deadlift: the hands cup the end of a bar whose other end turns in a
    /// pivot on the floor in front (fitnessvolt-landmine-rdl, yourhouse-landmine: stand at the
    /// end, facing the pivot, hands just behind the plates, arms straight). The end goes round
    /// the pivot, so the hands are wherever on that circle the hinge takes them down to.
    private(set) var landmine = false
    /// A staggered stance's back foot, and where the weight comes down along the feet.
    private(set) var back: LegFootprint?
    private(set) var over: Double?
    private(set) var pivot = V(0, 0, 0)
    private(set) var length = 0.0
    /// The bar from the pivot to the end the hands hold, the pivot's height, the plate's radius
    /// and how far the plate is from the hands.
    static let landmineBar = 2.1, pivotHeight = 0.1, landminePlate = 0.17, plateIn = 0.2
    let hips: FreeWeightRange
    /// The handle's height with the weight on the floor (kettlebell), or the lowest it goes.
    let rest: Double
    private(set) var sink = 0.0
    let kinds: [PropKind]
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let hip = body.head["femur.l"] else { return nil }
        let words = LegLoad.words(guide)
        let top = guide.keyframes.first?.pose.angles ?? [:]
        let sumoStance = hip.x + 0.47 * sin((top["hipAbd"] ?? 30) * .pi / 180), sumoTurn = top["hipRot"] ?? 35
        var stance = hip.x + 0.11, turnout = 15.0
        switch (guide.deadliftForm, guide.equipment) {
        case (nil, "kettlebell"):
            guard words == ["kettlebell", "deadlift"] else { return nil }
            weight = .kettlebell
            through = false
        case ("sumo", "kettlebell"):
            guard words == ["kettlebell", "sumo", "deadlift"] || words == ["kettlebells", "sumo", "deadlift"] else { return nil }
            weight = .kettlebell
            through = false
            pair = words.contains("kettlebells")
            (stance, turnout) = (sumoStance, sumoTurn)
        case ("romanian", "kettlebell"), ("stiff-leg", "kettlebell"):
            // One bell in both hands, the arms hanging straight down in front of the legs as the
            // hips go back; it stops where the keyframes' hinge takes it, short of the floor.
            guard words == ["kettlebell", "romanian", "deadlift"] || words == ["kettlebell", "straight", "leg", "deadlift"] else { return nil }
            weight = .kettlebell
            through = false
            hinge = true
        case ("staggered", "kettlebell"):
            // One bell in both hands in front of the thighs, as in the kettlebell Romanian
            // deadlift, on a staggered stance (nfpt-kickstand-rdl).
            guard words == ["kettlebell", "staggered", "stance", "deadlift"] else { return nil }
            weight = .kettlebell; through = false; hinge = true
        case ("landmine-rdl", "landmine"):
            guard words == ["landmine", "romanian", "deadlift"] else { return nil }
            weight = .kettlebell; through = false; hinge = true; landmine = true
        case ("landmine", "landmine"):
            // From the floor: the plate comes down onto it (yourhouse-landmine).
            guard words == ["landmine", "deadlift"] else { return nil }
            weight = .kettlebell; through = false; landmine = true
        case ("sumo", "dumbbell"):
            guard words == ["dumbbell", "sumo", "deadlift"] || words == ["dumbbell", "sumo", "pull", "through"] else { return nil }
            weight = .dumbbell
            through = words.contains("through")
            (stance, turnout) = (sumoStance, sumoTurn)
        default: return nil
        }
        guard let lifter = FreeWeightLifter(body, .dumbbells, stance: stance, turnout: turnout, grip: pair ? Self.pairHalf : Self.hands,
                                           square: pair ? 0.6 : nil),
              let bottom = guide.keyframes.max(by: { ($0.pose.angles["hipFlex"] ?? 0) < ($1.pose.angles["hipFlex"] ?? 0) })?.pose
        else { return nil }
        self.lifter = lifter
        if guide.subtypeID == "staggered", let foot = FreeWeightHingeStaging.backFoot(body, lifter, stance: stance, turnout: turnout) {
            back = foot
            let middle = lifter.feet[0].ankle.y - 0.055 * abs(lifter.feet[0].toe.y)
            over = middle + FreeWeightHingeStaging.backShare * (foot.ball.y - middle)
        }
        hips = FreeWeightRange(guide.keyframes, "hipFlex")
        kinds = landmine ? [.landmine] : weight == .kettlebell ? [.kettlebell] : [.dumbbell]
        // A kettlebell rests on its ball; a dumbbell across goes as low as the arms take it, as in
        // the dumbbell deadlift (mid-shin), never through the floor.
        // A landmine's end, with the plate just in front of the hands, rests where the plate is on the floor.
        rest = landmine ? Self.landminePlate + 0.03 : weight == .kettlebell ? 0.145 + 0.1 : Self.span - Self.underHead + 0.035
        if landmine {
            // The pivot is where the bar reaches from the hands standing tall, the end just in
            // front of the thighs. Lower down the end comes back toward the shins, on its circle.
            let tall = guide.keyframes.min(by: { ($0.pose.angles["hipFlex"] ?? 0) < ($1.pose.angles["hipFlex"] ?? 0) })?.pose ?? bottom
            let high = solve(tall).handle, rise = high.z - Self.pivotHeight
            pivot = V(0, high.y - (Self.landmineBar * Self.landmineBar - rise * rise).squareRoot(), Self.pivotHeight)
            length = Self.landmineBar
        }
        // A bell, or a dumbbell in a sumo deadlift, goes down to the floor (fitwill-db-sumo-deadlift: until the plates touch).
        // In a pull-through the dumbbell hangs close to the floor and does not touch it (fitwill-db-sumo-pullthrough).
        guard !hinge else { return }
        let rest = rest + (through ? Self.hover : 0)
        var little = 0.0, much = max(0, Self.flat - (bottom.angles["trunk"] ?? 0))
        if solve(bottom).handle.z > rest + 0.005 {
            for _ in 0..<10 {
                sink = (little + much) / 2
                if solve(bottom).handle.z > rest { little = sink } else { much = sink }
            }
            sink = much
        }
        // A dumbbell, longer than a bell is high, still short of the floor: the knees bend further.
        if solve(bottom).handle.z > rest + 0.005 {
            var little = 0.0, much = Self.deeper
            for _ in 0..<10 {
                bend = (little + much) / 2
                if solve(bottom).handle.z > rest { little = bend } else { much = bend }
            }
            bend = much
        }
    }

    /// The most the knees bend further than the keyframes to bring the weight to the floor, in degrees.
    static let deeper = 30.0
    /// How far above the floor a pull-through's dumbbell stops.
    static let hover = 0.05
    private(set) var bend = 0.0

    func solve(_ pose: JointPose) -> (frame: BodyFrame, handle: V) {
        let body = lifter.body
        var bowed = pose
        let depth = hips(pose)
        bowed.angles["trunk", default: 0] += sink * depth * depth
        bowed.angles["kneeFlex", default: 0] += bend * depth * depth
        var g = body.rotations(bowed)
        let rel = body.place(g, root: V(0, 0, 0))
        let a = (through ? Self.drawn * depth : 0) * .pi / 180
        let (mid, reach) = lifter.shoulders(rel)
        let down = V(0, sin(a), -cos(a))
        var h = body.stand(&g, on: back == nil ? lifter.feet : [lifter.feet[0]], knee: max(3, bowed.angles["kneeFlex"] ?? 0),
                           kneeTurn: lifter.kneeTurn, load: (mid + down * reach, Self.mass), over: over ?? lifter.middle, sitBack: 0.3)
        let root = h["pelvis"] ?? V(0, 0, 0)
        if let back { h = FreeWeightHingeStaging.plantBack(body, back, kneeTurn: lifter.kneeTurn, &g, h, root: root) }
        var handle = lifter.shoulders(h).mid + down * reach
        if !landmine, !through {
            // The weight stays over the middle of the feet, under the hips: with the trunk bowed the
            // shoulders are in front of that, and the arms hang back to it between the knees.
            let shoulders = lifter.shoulders(h).mid, behind = (over ?? lifter.middle) - shoulders.y
            if behind > 0 {
                let a = asin(min(sin(Self.drawBack * .pi / 180), behind / reach))
                handle = shoulders + V(0, sin(a), -cos(a)) * reach
            }
        }
        handle.x = 0
        handle.z = max(handle.z, rest)
        if landmine, let hip = h["femur.l"], let knee = h["shin.l"] {
            // The sleeve is in front of the thighs: near the top the arms angle forward a little to carry it clear.
            handle.y = min(handle.y, min(hip.y, knee.y) - Self.sleeveClear)
        } else {
            // The weight hangs between the legs, under the hips (nasm-kb-deadlift, fitwill-db-sumo-deadlift).
            // Only where the legs are too close together for it (near the top, between the thighs) do the
            // arms angle forward, just enough to carry it in front of them.
            let hung = handle.y
            handle.y = min(handle.y, clearOfLegs(handle, h))
            if hinge || !pair && handle.y < hung - 1e-9 { handle.z = max(rest, straight(handle.y, h)) }
            if hinge { handle.y = min(handle.y, clearOfLegs(handle, h)) }
        }
        if length > 0 { handle = onArc(handle.z) }
        // Near the top the forearms lie on the front of the hips, not in it: the hands carry the weight as
        // far forward as that takes, the elbows a little bent and pointing out to the sides.
        if !pair {
            let first = handle
            func carried(_ out: Double, arc: Bool = true) -> V {
                // A landmine's end goes round its pivot: further forward is further up.
                if length > 0, arc { return onArc(first.z + out) }
                let y = first.y - out
                return V(0, y, max(rest, min(first.z + out, straight(y, h, bend: Self.soft))))
            }
            func needed(arc: Bool) -> Double {
                LimbSkin.least(Self.mostOut, limit: -Self.onSkin, from: 0.003) { out in
                    var t = g
                    lifter.close(&t, h, on: carried(out, arc: arc)) { m in V(-m, 0.3, 0) }
                    return body.forearmInTrunk("r", t, h)
                }
            }
            let out = needed(arc: true)
            if out > 0 { handle = carried(out) }
            if length > 0, out > 0, (handle - lifter.shoulders(h).mid).length < lifter.shoulders(h).reach - 0.03 {
                // A lean back brings the shoulders behind the arc: long arms do not reach the skin's
                // front on it. That lifter stands a little further from the pivot.
                handle = carried(needed(arc: false), arc: false)
            }
        }
        if pair {
            for (s, m) in FreeWeightLifter.sides {
                guard let grip = lifter.grips[s] else { continue }
                body.hold(s, grip, at: handle + V(-m * Self.pairHalf, 0, 0), across: V(0, 1, 0), pole: V(-m, 0.3, 0), &g, h)
            }
        } else {
            // Bent arms between the knees (a mistake) keep their elbows in front of the thighs.
            let (mid, full) = lifter.shoulders(h), ahead = 0.7 * min(1, max(0, (full - (handle - mid).length - 0.01) / 0.03))
            lifter.close(&g, h, on: handle) { m in V(-m, 0.3 - ahead, 0) }
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), handle)
    }

    /// How high the hands are on arms bent `bend` degrees with the weight at `y`.
    func straight(_ y: Double, _ h: [String: V], bend: Double = 5) -> Double {
        let (mid, full) = lifter.shoulders(h)
        let reach = full - (lifter.body.reach("r", lifter.grips["r"]!, bend: 5) - lifter.body.reach("r", lifter.grips["r"]!, bend: bend))
        let out = min(reach * 0.9, abs(y - mid.y))
        return mid.z - (reach * reach - out * out).squareRoot()
    }

    /// The end of the landmine's bar at height `z`: higher up, the end is further from the body.
    func onArc(_ z: Double) -> V {
        let rise = z - pivot.z
        return V(0, pivot.y + max(0, length * length - rise * rise).squareRoot(), z)
    }

    /// The bend of the arms that carry the weight in front of the hips, how far outside the skin the middle line
    /// of each forearm stays (less than 0: the soft tissue gives way, and the forearm lies on the front of the
    /// hips), and the furthest the hands go forward for it (degrees, metres).
    static let soft = 12.0, onSkin = -0.035, mostOut = 0.16

    /// The parts of the weight, as balls (offset from the handle, radius) that must not go into the legs.
    var parts: [(V, Double)] {
        switch weight {
        case .kettlebell:
            // The handle's bar and the ball under it; two bells side by side for a pair.
            let one: [(V, Double)] = [(V(0, 0, 0), pair ? 0.06 : 0.11), (V(0, 0, -Self.ball), 0.1)]
            return pair ? [-1.0, 1.0].flatMap { m in one.map { (V(m * Self.pairHalf, 0, 0) + $0.0, $0.1) } } : one
        case .dumbbell:
            // Upright under the hands: the top head, the bar and the bottom head.
            return [(V(0, 0, Self.underHead), Self.head), (V(0, 0, Self.underHead - 0.1), 0.02), (V(0, 0, Self.underHead - Self.span), Self.head)]
        }
    }
    /// From a kettlebell's handle down to its ball's middle; a dumbbell's head radius, from one head's
    /// middle to the other's, and from the hands up to the top head's middle.
    static let ball = 0.145, head = 0.06, span = 0.2, underHead = 0.045

    /// The furthest back (largest y) the handle can be with every part of the weight clear of
    /// both legs: each leg as a rod from hip to knee to ankle, thick at the thigh and thin at the shin.
    func clearOfLegs(_ handle: V, _ h: [String: V]) -> Double {
        var y = Double.infinity
        for side in ["r", "l"] {
            guard let hip = h["femur.\(side)"], let knee = h["shin.\(side)"], let ankle = h["foot.\(side)"] else { continue }
            for (off, r) in parts {
                let p = handle + off
                // The leg's middle and thickness at this height.
                let (a, b, ra, rb): (V, V, Double, Double) = p.z >= knee.z ? (knee, hip, 0.06, 0.085) : (ankle, knee, 0.045, 0.06)
                guard b.z > a.z else { continue }
                let w = min(1, max(0, (p.z - a.z) / (b.z - a.z)))
                if p.z > b.z + r || p.z < a.z - r { continue }
                let leg = a + (b - a) * w, reach = r + ra + (rb - ra) * w
                let dx = abs(leg.x - p.x)
                guard dx < reach else { continue }
                y = min(y, leg.y - (reach * reach - dx * dx).squareRoot() - off.y)
            }
        }
        // The front of the pelvis, between the hip joints: a weight hanging in front of the hips
        // at the top stays in front of it.
        if let r = h["femur.r"], let l = h["femur.l"] {
            let joints = (r + l) * 0.5
            for (off, rad) in parts {
                let p = handle + off
                guard p.z > joints.z - Self.pelvisBelow - rad, p.z < joints.z + Self.pelvisAbove + rad else { continue }
                y = min(y, joints.y - Self.pelvisFront - rad - off.y)
            }
        }
        return y
    }
    /// The front of the pelvis in front of the hip joints, and how far below and above them it reaches.
    static let pelvisFront = 0.1, pelvisBelow = 0.08, pelvisAbove = 0.12

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, handle) = solve(pose)
        if landmine {
            let rise = handle.z - Self.pivotHeight
            let pivot = V(0, handle.y - max(0, length * length - rise * rise).squareRoot(), Self.pivotHeight)
            // The bar from the pivot to the hands, a thicker sleeve with a plate on it just in front of them.
            let along = (handle - pivot).unit, sleeve = handle - along * (Self.plateIn + 0.15)
            return (frame, [PropPlan.box(pivot - V(0, 0, Self.pivotHeight / 2), (0.25, 0.25, Self.pivotHeight), .metal),
                            PropPlan.ball(pivot, 0.04, .metal),
                            PropPlan.rod(pivot, sleeve, LegWeights.barRadius, .metal),
                            PropPlan.rod(sleeve, handle + along * 0.03, 0.025, .metal),
                            PropPlan.disc(handle - along * Self.plateIn, axis: along, radius: Self.landminePlate, thickness: 0.05, .plate)])
        }
        switch weight {
        case .kettlebell:
            if pair {
                return (frame, [-1.0, 1.0].flatMap {
                    PropPlan.kettlebell(handle: handle + V($0 * Self.pairHalf, 0, 0), across: V(0, 1, 0), half: 0.06, toward: V(0, 0, -1))
                })
            }
            return (frame, PropPlan.kettlebell(handle: handle, across: V(1, 0, 0), half: 0.11, toward: V(0, 0, -1)))
        case .dumbbell:
            // Upright, the hands just under its top head.
            return (frame, LegWeights.dumbbell(handle + V(0, 0, Self.underHead - Self.span / 2), along: V(0, 0, 1)))
        }
    }
}

// MARK: - Isometric mid-thigh pull

/// An isometric mid-thigh pull: the bar is fixed in a rack at mid-thigh, halfway between the
/// kneecap and the top of the hip bone (miller2021imtp), and the lifter pulls on it without
/// moving. The body stands on flat feet with the knees as the keyframes bend them; the trunk
/// leans as much as puts the hands, on long arms against the thighs, at the bar's height.
struct DeadliftIsometricStaging: BodyStaging {
    typealias V = Body3D.V

    /// The top of the hip bone above the hip joint, and the kneecap's middle above the knee joint, on this body.
    static let crest = 0.09, patella = 0.03
    static let mass = 0.6

    let lifter: FreeWeightLifter
    /// Where the bar is fixed.
    private(set) var bar = V(0, 0, 0)
    /// How far the bar is in front of the middle of the thighs in the first posture.
    private(set) var ahead = 0.0
    let kinds: [PropKind] = [.barbell]
    private(set) var fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "isometric-pull", guide.equipment == "barbell",
              LegLoad.words(guide).isSubset(of: ["barbell", "isometric", "mid", "thigh", "thighs", "pull"]),
              let hip = body.head["femur.l"],
              let lifter = FreeWeightLifter(body, .barbell, stance: hip.x + 0.015, turnout: 10, grip: 0.26),
              let set = guide.keyframes.first?.pose else { return nil }
        self.lifter = lifter
        // The bar goes at mid-thigh of the first posture.
        let lean = settle(set) { $0.bar.z - $0.target }
        bar = solve(set, lean: lean).bar
        ahead = room(solve(set, lean: lean).frame.heads.mapValues { V($0) })
        // Pins under the bar and pins on top of it: however hard the pull, it can not move
        // (miller2021imtp: a bar fixed in a rack).
        fixed = FreeWeightDeadliftStaging.rest(.pins, line: bar.y, low: bar.z, locked: true)
    }

    /// The trunk's lean, added to the pose's, that makes `miss` zero: more lean takes the hands lower.
    func settle(_ pose: JointPose, _ miss: ((frame: BodyFrame, bar: V, target: Double)) -> Double) -> Double {
        var little = -30.0, much = 50.0
        for _ in 0..<12 {
            let lean = (little + much) / 2
            if miss(solve(pose, lean: lean)) > 0 { little = lean } else { much = lean }
        }
        return (little + much) / 2
    }

    /// How far the thighs are behind the bar, at its height.
    func room(_ h: [String: V]) -> Double {
        guard let hip = h["femur.l"], let knee = h["shin.l"] else { return 0 }
        let t = min(1, max(0, (hip.z - bar.z) / max(0.01, hip.z - knee.z)))
        return mix(hip, knee, t).y - bar.y
    }

    /// The frame with the hands where long arms hang, where they hang, and the mid-thigh height.
    func solve(_ pose: JointPose, lean: Double, hold: Bool = false) -> (frame: BodyFrame, bar: V, target: Double) {
        let body = lifter.body
        var leaning = pose
        leaning.angles["trunk", default: 0] += lean
        var g = body.rotations(leaning)
        let rel = body.place(g, root: V(0, 0, 0))
        let (mid, reach) = lifter.shoulders(rel)
        var load = mid + V(0, 0, -reach)
        var h = rel, root = V(0, 0, 0), at = load
        for _ in 0..<3 {
            h = body.stand(&g, on: lifter.feet, knee: pose.angles["kneeFlex"] ?? 0, kneeTurn: lifter.kneeTurn,
                           load: (load, Self.mass), sitBack: 0.3)
            root = h["pelvis"] ?? root
            at = lifter.hang(g, h, back: FreeWeightHingeStaging.drawn, swing: -FreeWeightHingeStaging.skin)
            load = at - root
        }
        let hip = h["femur.l"]?.z ?? 0.9, knee = h["shin.l"]?.z ?? 0.45
        if hold {
            // Knees that bend too far can not go through the fixed bar: the lifter stands further back.
            let back = V(0, max(0, ahead - room(h)), 0)
            h = h.mapValues { $0 + back }
            root = root + back
        }
        lifter.close(&g, h, on: hold ? bar : at) { m in V(-m * 0.3, 1, 0) }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), at, ((hip + Self.crest) + (knee + Self.patella)) / 2)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        // The bar does not move: the trunk leans as far as puts the hands at its height, and they hold it.
        let lean = settle(pose) { $0.bar.z - bar.z }
        return (solve(pose, lean: lean, hold: true).frame, lifter.tool.props(bar, half: lifter.half))
    }
}

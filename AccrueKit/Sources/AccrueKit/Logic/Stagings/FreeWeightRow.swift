import Foundation

// MARK: - Bent-over row

/// A bent-over barbell row. The lifter stands balanced on flat feet, knees soft, bowed over
/// from the hips as the keyframes bow the trunk, and holds that still: only the arms and the
/// shoulder blades move. The bar hangs from long arms under the shoulders and is pulled in a
/// straight line to the lower ribs, as far as the keyframes bend the elbows, with the elbows
/// going up past the back.
struct FreeWeightRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// The bar's weight next to the body's, for the balance.
    static let mass = 0.5
    /// How far the straight arms slant back from the shoulders to the bar at the reach, in
    /// degrees. The shoulders of a lifter bent over are in front of the toes; the lats hold the
    /// bar in over the middle of the feet, as in the deadlift.
    static let drawnIn = 16.0
    /// How far behind the shared balance point (in front of the ankles) the lifter keeps the
    /// weight: the hips go back until the shins are upright and the bar is over the mid-foot.
    static let hipsBack = 0.03

    /// Where the hanging weight is from the point between the shoulders, for the balance.
    static func hanging(_ mid: V, _ reach: Double, _ back: Double = drawnIn) -> V {
        let a = back * .pi / 180
        return mid + V(0, reach * sin(a), -reach * cos(a))
    }

    let lifter: FreeWeightLifter
    let progress: PullProgress
    /// An underhand grip keeps the elbows in by the ribs.
    let palmsUp: Bool
    let kinds: [PropKind]
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == nil, guide.equipment == "barbell", let hip = body.head["femur.l"] else { return nil }
        // Every word of the name must be one this staging knows the meaning of.
        let words = LegLoad.words(guide)
        guard words.contains("row"),
              words.isSubset(of: ["barbell", "bent", "over", "row", "wide", "narrow", "grip", "reverse", "back", "form", "check"])
        else { return nil }
        palmsUp = words.contains("reverse")
        let grip = words.contains("wide") ? 0.42 : words.contains("narrow") ? 0.16 : palmsUp ? 0.22 : 0.3
        guard let lifter = FreeWeightLifter(body, .barbell, stance: hip.x + 0.03, turnout: 12, grip: grip) else { return nil }
        self.lifter = lifter
        progress = PullProgress(guide.keyframes)
        kinds = [.barbell]
    }

    /// Where the bar touches the front of the body at the squeeze, at the bottom of the rib
    /// cage: a point at rest, carried by the rib cage.
    static let atRibs = V(0, -0.155, 1.13)

    /// The frame, and where the bar is.
    func solve(_ pose: JointPose) -> (frame: BodyFrame, bar: V) {
        let body = lifter.body
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let (mid, reach) = lifter.shoulders(rel)
        // The body balances with the bar where it hangs, over the middle of the feet, and does
        // not shift as the bar comes up.
        var h = body.stand(&g, on: lifter.feet, knee: pose.angles["kneeFlex"] ?? 0, kneeTurn: lifter.kneeTurn,
                           load: (Self.hanging(mid, reach), Self.mass), over: lifter.middle + Self.hipsBack, sitBack: 0.5)
        let root = h["pelvis"] ?? V(0, 0, 0)
        let thorax = g["thorax"] ?? .identity
        let rods = lifter.rods(g, h)

        // From long arms drawn in over the feet, clear of the shins, to the lower ribs.
        let low = lifter.hang(g, h, back: Self.drawnIn)
        var high = low
        if let ribs = h["thorax"], let rest = body.head["thorax"] { high = ribs + thorax * (Self.atRibs - rest) }
        high.x = 0
        var bar = mix(low, high, progress(pose))
        bar.z = max(bar.z, lifter.tool.lowest)
        // It stops at the skin wherever it would go in, moving out the way the chest faces.
        var front = thorax * Body3D.forward
        front = V(0, front.y, front.z).unit
        if lifter.room(bar, rods) < FreeWeightLifter.touch {
            var inside = 0.0, out = 0.25
            for _ in 0..<9 {
                let between = (inside + out) / 2
                if lifter.room(bar + front * between, rods) < FreeWeightLifter.touch { inside = between } else { out = between }
            }
            bar = bar + front * out
        }
        // Overhand the elbows flare out to the sides as they come up; underhand they stay in.
        let flare = palmsUp ? 0.25 : 0.8
        lifter.close(&g, h, on: bar, palmsUp: palmsUp) { m in thorax * V(-m * flare, 1, 0) }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), bar)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, bar) = solve(pose)
        return (frame, lifter.tool.props(bar, half: lifter.half))
    }
}

// MARK: - One-arm dumbbell row on a bench

/// A one-arm dumbbell row with the free side on a flat bench, as coaches teach it: the left knee
/// on the bench under the hip, the left hand flat on it under the shoulder, the right foot on
/// the floor. The back stays flat and still; the right arm hangs the dumbbell under the shoulder
/// and rows it along the side to the lower ribs, the handle along the body.
struct OneArmRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// The knee on the bench is as high above the pad as a kneeling knee above the floor.
    static let kneePad = PostureStaging.kneePad + 0.002, padThick = 0.07
    /// Where the dumbbell's handle ends at the squeeze, from the joint at the bottom of the rib
    /// cage in the rib cage's axes: beside the ribs, so that the forearm stands near upright (NFPT).
    static let besideRibs = V(-0.2, -0.11, 0.05)
    /// The handle lies at a slant in the palm.
    static let square = 0.5

    let body: Body3D
    let grip: HandGrip
    let hand: HandPress
    let progress: PullProgress
    /// Added to the keyframes' trunk lean so the free arm reaches the bench nearly straight.
    let lean: Double
    let thigh: Double, shin: Double
    /// The bench pad's top, set so the right leg reaches the floor with a soft knee.
    let benchTop: Double
    /// The middle of the left knee on the bench, the right ankle on the floor, the left hand's
    /// middle knuckle on the bench.
    let knee: V
    let ankle: V
    let palm: V
    let kneelFoot: M
    let footTurn: M
    let kinds: [PropKind] = [.dumbbell, .bench]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.equipment == "dumbbell", [nil, "one-arm"].contains(guide.subtypeID) else { return nil }
        let words = LegLoad.words(guide)
        guard words.contains("row"), !words.isDisjoint(with: ["one", "single"]),
              words.isSubset(of: ["dumbbell", "one", "single", "arm", "bent", "over", "row"]),
              let first = guide.keyframes.first?.pose,
              let grip = body.grip("r", radius: LegWeights.dumbbellGrip, square: Self.square), let hand = body.flatHand("l", spread: 1.2),
              let rHip = body.head["femur.l"], let rKnee = body.head["shin.l"], let rAnkle = body.head["foot.l"],
              let rToe = body.tail["toes.l"], let footprint = body.footprint("r", x: 0, y: 0, turnout: 10) else { return nil }
        self.body = body
        self.grip = grip
        self.hand = hand
        progress = PullProgress(guide.keyframes)
        let thigh = (rKnee - rHip).length, shin = (rAnkle - rKnee).length
        self.thigh = thigh
        self.shin = shin
        footTurn = footprint.turn
        // The kneeling foot hangs over the end of the bench, toes down and back.
        kneelFoot = Body3D.frameMap(rToe - rAnkle, V(0, 0, 1), to: V(0, 0.8, -0.6), V(0, -0.6, -0.8))

        // The right foot out to the side and a little back with the knee soft sets the hip
        // height; the bench top is then the height that puts the left thigh vertical on it.
        let rest = body.place(body.rotations(first), root: V(0, 0, 0))
        let relHip = rest["femur.l"] ?? rHip
        let relHipR = rest["femur.r"] ?? V(-0.09, 0, relHip.z)
        let leg = Body3D.span(thigh, shin, bend: 12)
        let dx = 0.1, dy = 0.12
        let hipZ = body.ankleHeight + max(0, leg * leg - dx * dx - dy * dy).squareRoot()
        let rootZ = hipZ - relHipR.z
        let benchTop = min(0.48, max(0.36, rootZ + relHip.z - thigh - Self.kneePad))
        self.benchTop = benchTop
        ankle = V(relHipR.x - dx, relHipR.y - relHip.y + dy, body.ankleHeight)

        // The knee under the left hip; the trunk leaned until the left hand reaches the bench.
        let knee = V(relHip.x, 0, benchTop + Self.kneePad)
        self.knee = knee
        let want = benchTop + hand.wristLift + body.armSpan("l", bend: 35)
        func shoulder(_ extra: Double) -> V {
            var pose = first
            pose.angles["trunk"] = (pose.angles["trunk"] ?? 0) + extra
            let g = body.rotations(pose)
            let rel = body.place(g, root: V(0, 0, 0))
            let root = knee + V(0, 0, thigh) - (rel["femur.l"] ?? relHip)
            return root + (rel["humerus.l"] ?? V(0, 0, 0))
        }
        var less = -40.0, more = 40.0
        for _ in 0..<30 {
            let mid = (less + more) / 2
            if shoulder(mid).z > want { less = mid } else { more = mid }
        }
        lean = (less + more) / 2
        let top = shoulder(lean)
        palm = V(top.x + 0.02, top.y - 0.04, benchTop)

        // A flat bench under the left knee and hand: the shin lies along it and the foot hangs
        // off its back end.
        let cx = (knee.x + palm.x) / 2 + 0.02
        let back = knee.y + shin * 0.9, front = palm.y - 0.17
        var p: [PropPiece] = [Plan.box(V(cx, (back + front) / 2, benchTop - Self.padThick / 2),
                                       (0.32, back - front, Self.padThick), .pad),
                              Plan.box(V(cx, (back + front) / 2, benchTop - Self.padThick - 0.02),
                                       (0.07, back - front - 0.1, 0.04), .metal)]
        let legTop = benchTop - Self.padThick - 0.04
        for y in [front + 0.12, back - 0.12] {
            p.append(Plan.box(V(cx, y, legTop / 2), (0.06, 0.06, legTop), .metal))
            p.append(Plan.box(V(cx, y, 0.02), (0.38, 0.06, 0.04), .metal))
        }
        p.append(Plan.box(V(cx, (front + back) / 2, 0.025), (0.06, back - front - 0.24, 0.05), .metal))
        fixed = p
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = pose
        pose.angles["trunk"] = (pose.angles["trunk"] ?? 0) + lean
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        var root = knee + V(0, 0, thigh) - (rel["femur.l"] ?? V(0, 0, 0))
        var h = body.place(g, root: root)
        // A trunk that turns lifts the left shoulder: it leans a little further, so that the hand stays on the bench.
        let wrist = palm + V(0, 0, hand.wristLift), most = body.armSpan("l", bend: 6)
        for _ in 0..<8 {
            guard let shoulder = h["humerus.l"], (shoulder - wrist).length > most else { break }
            pose.angles["trunk"] = (pose.angles["trunk"] ?? 0) + 1
            g = body.rotations(pose)
            root = knee + V(0, 0, thigh) - (body.place(g, root: V(0, 0, 0))["femur.l"] ?? V(0, 0, 0))
            h = body.place(g, root: root)
        }
        // The left shin along the bench, the right foot flat on the floor.
        body.plant("l", ankle: knee + V(0, shin * 0.995, -0.007), foot: kneelFoot, pole: V(0, -1, -1), &g, h)
        body.plant("r", ankle: ankle, foot: footTurn, pole: V(-0.3, -1, 0.2), &g, h)
        h = body.place(g, root: root)
        let thorax = g["thorax"] ?? .identity
        // The free hand flat on the bench, fingers forward, the elbow a little soft so the hand
        // stays put as the shoulder moves.
        body.press("l", hand, at: palm, fingers: Body3D.forward, pole: V(0.5, 1, 0), &g, h)
        // The dumbbell from hanging under the shoulder to beside the lower ribs.
        let shoulder = h["humerus.r"] ?? root
        let low = V(shoulder.x - 0.01, shoulder.y, shoulder.z - body.reach("r", grip, bend: 4))
        var high = low
        if let ribs = h["thorax"] { high = ribs + thorax * Self.besideRibs }
        let at = mix(low, high, progress(pose))
        body.hold("r", grip, at: at, across: V(0, 1, 0), pole: thorax * V(-0.15, 1, -0.25), &g, h)
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), LegWeights.dumbbell(at, along: V(0, 1, 0)))
    }
}

// MARK: - Renegade row

/// A renegade row: a high plank on two dumbbells (or kettlebells) on the
/// floor under the shoulders (or flat on the floor with a loop band round both wrists), feet wide, the body in a line from heels to head. One arm stays
/// straight on its weight; the other rows its weight from the floor to beside the lower ribs,
/// elbow close to the side. The alternating rows take turns, as each elbow's keyframes bend it;
/// the push-up row bends both arms together first and lowers the chest. A bear plank holds the
/// knees bent under the hips just off the floor; on a stability ball the shins rest on the ball.
struct RenegadeRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Load: Sendable { case dumbbells, kettlebells, band }

    /// The dumbbell handle's height when its heads stand on the floor.
    static let handle = 0.06
    /// The kettlebell handle's grip height when the bell stands on the floor.
    static let bellHandle = 0.24
    /// Where the rowed dumbbell's handle ends, from the joint at the bottom of the rib cage in
    /// the rib cage's axes: beside the lower ribs.
    static let besideRibs = V(-0.22, -0.1, 0.04), bellBesideRibs = V(-0.2, -0.06, -0.06)
    /// The ball under the shins, how far they press into it, and how far in front of the balls of
    /// the feet its middle is.
    static let ballRadius = 0.28, ballSink = 0.095, ballAhead = 0.3

    let body: Body3D
    let line: ProneLine
    let onBall: Bool
    let grips: [String: HandGrip]
    /// The open hands of the band row: flat on the floor, the band round both wrists.
    let palms: [String: HandPress]
    let progress: [String: FreeWeightRange]
    let load: Load
    let under: Bool
    let push: Bool
    let lift: Double
    /// The shoulders' height over the floor with straight arms.
    let height: Double
    /// The middle of each handle as it stands on the floor.
    let spots: [String: V]
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let sub = guide.subtypeID
        guard sub?.hasPrefix("renegade") == true || sub == "bear-plank" else { return nil }
        let words = LegLoad.words(guide)
        guard words.isSubset(of: ["dumbbell", "renegade", "row", "kettlebell", "alternating", "underhand", "on",
                                  "stability", "ball", "resistance", "band", "walk", "bear", "plank", "push", "up"]),
              let first = guide.keyframes.first?.pose else { return nil }
        switch guide.equipment {
        case "dumbbell": load = .dumbbells
        case "kettlebell": load = .kettlebells
        case "band": load = .band
        default: return nil
        }
        let radius = load == .dumbbells ? LegWeights.dumbbellGrip : 0.014
        let square = load == .dumbbells ? OneArmRowStaging.square : 0
        guard let r = body.grip("r", radius: radius, square: square), let l = body.grip("l", radius: radius, square: square) else { return nil }
        self.body = body
        grips = ["r": r, "l": l]
        guard let pr = body.flatHand("r"), let pl = body.flatHand("l") else { return nil }
        palms = ["r": pr, "l": pl]
        progress = ["r": FreeWeightRange(guide.keyframes, "elbowFlex"), "l": FreeWeightRange(guide.keyframes, "elbowFlexL")]
        under = words.contains("underhand")
        push = sub == "renegade-push"
        let bear = words.contains("bear"), ball = words.contains("ball")
        // A bear plank keeps the knees under the hips: the trunk level, thighs down, shins back.
        lift = bear ? 1 : 0
        onBall = ball
        line = ProneLine(body: body, onKnees: false, feetHeight: ball ? 2 * Self.ballRadius - Self.ballSink : 0)
        let grip = load == .kettlebells ? Self.bellHandle : load == .band ? 0 : Self.handle
        height = load == .band ? pr.wristLift + body.armSpan("r", bend: 3) - 0.004 : grip + body.reach("r", r, bend: 2)
        let h = line.place(Self.bent(first, bear: bear, ball: ball), shoulders: height).h
        var spots: [String: V] = [:]
        for s in ["r", "l"] {
            guard let shoulder = h["humerus.\(s)"] else { return nil }
            // The band row's flat hands are a little wider than the shoulders.
            spots[s] = load == .band ? V(shoulder.x * 1.15, shoulder.y - 0.05, 0) : V(shoulder.x, shoulder.y, grip)
        }
        self.spots = spots
        var k: [PropKind]
        switch load {
        case .dumbbells: k = [.dumbbell]
        case .kettlebells: k = [.kettlebell]
        case .band: k = [.band]
        }
        var p: [PropPiece] = []
        if ball {
            k.append(.stabilityBall)
            p.append(Plan.ball(V(0, -Self.ballAhead, Self.ballRadius), Self.ballRadius, .accent))
        }
        kinds = k
        fixed = p
    }

    static func bent(_ pose: JointPose, bear: Bool, ball: Bool) -> JointPose {
        var pose = pose
        if ball {
            // The legs together on the ball.
            for s in ["", "L"] { pose.angles["hipAbd" + s] = 0 }
        }
        guard bear else { return pose }
        for s in ["", "L"] {
            pose.angles["hipFlex" + s] = 85
            pose.angles["kneeFlex" + s] = 95
        }
        pose.angles["trunk"] = 82
        return pose
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let pose = Self.bent(pose, bear: lift > 0, ball: onBall)
        let right = pose.angles["elbowFlex"] ?? 0, left = pose.angles["elbowFlexL"] ?? right
        // Both elbows bent together: the push-up, hands staying on the weights.
        let both = push && min(right, left) > 5
        var shoulders = height
        if both, let grip = grips["r"] {
            shoulders -= body.reach("r", grip, bend: 2) - body.reach("r", grip, bend: min(right, left))
        }
        var (g, h) = line.place(pose, shoulders: shoulders)
        let thorax = g["thorax"] ?? .identity
        var hands = spots
        var rowing: [String: Double] = [:]
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            let u = both ? 0 : progress[s]?(pose) ?? 0
            rowing[s] = u
            guard u > 0, let ribs = h["thorax"], let floor = spots[s] else { continue }
            var beside = load == .dumbbells ? Self.besideRibs : Self.bellBesideRibs
            beside.x *= m
            // The hand of the band row stays in front of the ribs, so the band passes under the chest.
            if load == .band { beside.y = -0.17 }
            // A dumbbell turned across the body finishes further out, clear of the ribs.
            if under && load == .dumbbells { beside.x = -m * 0.26 }
            hands[s] = mix(floor, ribs + thorax * beside, load == .band ? pow(u, 1.4) : u)
        }
        var across: [String: V] = [:]
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            let u = rowing[s] ?? 0
            // Dumbbells along the body; kettlebell and band handles across it. Underhand, the
            // rowing hand turns its palm forward as it comes up.
            var hold = load == .dumbbells ? V(0, 1, 0) : V(-m, 0, 0)
            if under && u > 0 { hold = (V(0, 1, 0) + V(m, 0, 0) * u).unit }
            across[s] = hold
            guard let grip = grips[s], let at = hands[s] else { continue }
            // The support arm's elbow points back toward the feet; the rowing elbow up past the
            // back; in the push-up both elbows go back and a little out.
            let pole = both ? thorax * V(-m * 0.5, 1, -0.4)
                : u > 0.01 ? thorax * V(-m * 0.15, 1, -0.3) : V(-m * 0.2, 1, 0.2)
            if load == .band, let palm = palms[s] {
                // The open hand comes off the floor with the palm turning in toward the ribs, the
                // fingers down in line with the forearm.
                let lifted = min(1, u * 1.6)
                body.press(s, palm, at: at, fingers: mix(V(0, -1, 0), V(0, -0.45, -1).unit, lifted).unit,
                           normal: mix(V(0, 0, 1), V(-m, 0, 0), lifted).unit, pole: pole, &g, h)
                continue
            }
            body.hold(s, grip, at: at, across: hold, pole: pole, &g, h)
        }
        h = line.settle(g)
        var props: [PropPiece] = []
        for s in ["r", "l"] {
            guard let at = hands[s] else { continue }
            let a = across[s] ?? V(0, 1, 0)
            switch load {
            case .dumbbells: props += LegWeights.dumbbell(at, along: a)
            case .kettlebells: props += LegWeights.kettlebell(handle: at, halfHorns: 0.065, radius: 0.012)
            case .band: break
            }
        }
        if load == .band { props += loop(h) }
        return (body.made(g, h, floor: 0), props)
    }

    /// The loop band: once round both wrists, with a strand in front of them and one behind.
    func loop(_ h: [String: V]) -> [PropPiece] {
        guard let r = h["hand.r"], let l = h["hand.l"], let er = h["ulna.r"], let el = h["ulna.l"] else { return [] }
        let skin = 0.036
        var ends: [[V]] = []
        for (wrist, elbow, far) in [(r, er, l), (l, el, r)] {
            // Just above the wrist, on the side away from the other hand and on both flanks.
            let up = (elbow - wrist).unit, at = wrist + up * 0.03
            let away = ((wrist - far) - up * (wrist - far).dot(up)).unit
            let front = up.cross(away).unit * (up.cross(away).y < 0 ? 1 : -1)
            ends.append((0...6).map { k in
                let a = Double(k) * .pi / 6
                return at + (front * cos(a) + away * sin(a)) * skin
            })
        }
        var p: [PropPiece] = []
        for ring in ends { for (a, b) in zip(ring, ring.dropFirst()) { p.append(Plan.rod(a, b, 0.006, .accent)) } }
        p.append(Plan.rod(ends[0][0], ends[1][0], 0.006, .accent))
        p.append(Plan.rod(ends[0][6], ends[1][6], 0.006, .accent))
        return p
    }
}

// MARK: - Lying (seal) row

/// A seal row: face down on a high flat bench, the chin at its front end and the legs straight
/// along it; the arms hang straight down from the shoulders and pull the barbell or dumbbells
/// up to the underside of the pad. The bench is as high as the weight needs to hang clear of the
/// floor with straight arms.
struct LyingRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    static let padThick = 0.07, padWidth = 0.26
    /// Where the chest rests on the pad: down the trunk from the base of the neck, and out in front.
    static let chestDown = 0.55, chestFront = 0.16

    let body: Body3D
    let barbell: Bool
    let palmsUp: Bool
    let neutral: Bool
    let half: Double
    let grips: [String: HandGrip]
    let progress: PullProgress
    let padTop: Double
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "lying", guide.equipment == "barbell" || guide.equipment == "dumbbell" else { return nil }
        let words = LegLoad.words(guide)
        guard words.isSubset(of: ["barbell", "dumbbell", "lying", "seal", "row", "on", "rack", "close", "grip", "underhand",
                                  "overhand", "parallel", "wide", "cambered", "bar"]),
              let first = guide.keyframes.first?.pose else { return nil }
        barbell = guide.equipment == "barbell"
        palmsUp = words.contains("underhand")
        neutral = !barbell && !words.contains("wide")
        half = barbell ? (words.contains("close") ? 0.17 : words.contains("wide") ? 0.36 : 0.25)
            : (words.contains("close") ? 0.16 : words.contains("wide") ? 0.3 : 0.2)
        let camber = words.contains("cambered") ? Self.cambered : 0
        let radius = barbell ? LegWeights.barRadius : LegWeights.dumbbellGrip
        guard let r = body.grip("r", radius: radius, square: palmsUp ? 1 : 0.5),
              let l = body.grip("l", radius: radius, square: palmsUp ? 1 : 0.5) else { return nil }
        self.body = body
        grips = ["r": r, "l": l]
        progress = PullProgress(guide.keyframes)
        kinds = [barbell ? .barbell : .dumbbell, .bench]
        // High enough that the plates (or the dumbbell heads) clear the floor at straight arms.
        let low = barbell ? LegWeights.plateRadius : 0.06
        let rel = Self.pieces(body, first)
        let need = Self.need(body, r, half: half)
        padTop = (low + 0.04) + need + (rel.contact.z - rel.shoulders.z)
        let (g, h) = Self.lie(body, first, padTop: padTop)
        let neck = h["neck"] ?? V(0, 0, 0)
        // The pad runs from under the chin to just past the ankles; the feet hang over its end.
        let ankles = ["r", "l"].compactMap { h["foot.\($0)"]?.y }
        let front = neck.y - 0.12, back = (ankles.max() ?? neck.y + 1.4) + 0.04
        let chest = Self.contact(g, h)
        var p: [PropPiece] = []
        p.append(Plan.box(V(0, (front + back) / 2, padTop - Self.padThick / 2), (Self.padWidth, back - front, Self.padThick), .pad))
        let under = padTop - Self.padThick
        p.append(Plan.box(V(0, (front + back) / 2, under - 0.02), (0.08, back - front - 0.05, 0.04), .metal))
        // The legs stand behind where the weight comes up and near the far end.
        for y in [chest.y + 0.22, back - 0.12] {
            for x in [-0.1, 0.1] {
                p.append(Plan.box(V(x, y, (under - 0.04) / 2), (0.05, 0.05, under - 0.04), .metal))
            }
            p.append(Plan.box(V(0, y, 0.02), (0.45, 0.07, 0.04), .metal))
        }
        fixed = p
        self.camber = camber
    }

    /// A cambered bar bows down in the middle, away from the chest, so the hands can finish higher
    /// than the underside of the bench.
    let camber: Double
    static let cambered = 0.09, camberHalf = 0.2

    /// The straight-arm reach from the shoulder down to the hand, in the side view.
    static func need(_ body: Body3D, _ grip: HandGrip, half: Double) -> Double {
        let lateral = half - abs(body.head["humerus.r"]?.x ?? 0.18)
        let arm = body.reach("r", grip, bend: 3)
        return max(0.05, arm * arm - lateral * lateral).squareRoot()
    }

    static func contact(_ g: [String: M], _ h: [String: V]) -> V {
        let neck = h["neck"] ?? V(0, 0, 0), ribs = h["thorax"] ?? neck
        return neck + (ribs - neck) * chestDown + (g["thorax"] ?? .identity) * Body3D.forward * chestFront
    }

    static func pieces(_ body: Body3D, _ pose: JointPose) -> (contact: V, shoulders: V) {
        let g = body.rotations(pose)
        let h = body.place(g, root: V(0, 0, 0))
        let mid = ((h["humerus.r"] ?? V(0, 0, 0)) + (h["humerus.l"] ?? V(0, 0, 0))) * 0.5
        return (contact(g, h), mid)
    }

    /// The body face down with the chest on the pad. The hips and legs rest where a straight
    /// lower back would put them, so a mistake that arches the back lifts the chest off the pad.
    static func lie(_ body: Body3D, _ pose: JointPose, padTop: Double) -> (g: [String: M], h: [String: V]) {
        // The flat body keeps the pelvis's turn (trunk minus half the lumbar bend) and
        // straightens the lower back.
        var flat = pose
        let lumbar = pose.angles["lumbar"] ?? 0
        flat.angles["lumbar"] = 0
        flat.angles["trunk"] = (pose.angles["trunk"] ?? 0) - lumbar / 2
        let fg = body.rotations(flat)
        let c = contact(fg, body.place(fg, root: V(0, 0, 0)))
        let g = body.rotations(pose)
        return (g, body.place(g, root: V(0, -c.y, padTop - c.z)))
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var (g, h) = Self.lie(body, pose, padTop: padTop)
        let root = h["pelvis"] ?? V(0, 0, 0)
        let thorax = g["thorax"] ?? .identity
        guard let grip = grips["r"] else { return (body.made(g, h, floor: 0), fixed) }
        let mid = ((h["humerus.r"] ?? V(0, 0, 0)) + (h["humerus.l"] ?? V(0, 0, 0))) * 0.5
        // From hanging straight under the shoulders up to the pad's underside below the chest.
        let low = V(0, mid.y, mid.z - Self.need(body, grip, half: half))
        let chest = Self.contact(g, h)
        let high = V(0, chest.y, padTop - Self.padThick - 0.045 - (barbell ? 0 : 0.02) + camber)
        let centre = mix(low, high, progress(pose))
        var props: [PropPiece] = []
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let grip = grips[s] else { continue }
            let at = centre + V(-m * half, 0, 0)
            let across = neutral ? V(0, 1, 0) : V(palmsUp ? m : -m, 0, 0)
            body.hold(s, grip, at: at, across: across, pole: thorax * V(-m * (palmsUp ? 0.25 : 0.8), 1, 0), &g, h)
            if !barbell { props += LegWeights.dumbbell(at, along: neutral ? V(0, 1, 0) : V(1, 0, 0)) }
        }
        if barbell {
            var bar = LegWeights.barbell(centre)
            if camber > 0 {
                // The shaft's middle is replaced by the bow under the bench.
                let low = centre - V(0, 0, camber), shaft = bar.firstIndex { $0.size[2] > 1 }
                if let shaft {
                    let end = bar[shaft].size[2] / 2, finish = bar[shaft].finish, thick = LegWeights.barRadius
                    bar.remove(at: shaft)
                    let inner = Self.camberHalf - 0.05
                    bar.append(Plan.rod(low - V(inner, 0, 0), low + V(inner, 0, 0), thick, finish))
                    for m in [-1.0, 1.0] {
                        let bend = low + V(m * inner, 0, 0), top = centre + V(m * Self.camberHalf, 0, 0)
                        bar.append(Plan.rod(bend, top, thick, finish))
                        bar.append(Plan.rod(top, centre + V(m * end, 0, 0), thick, finish))
                        for at in [bend, top] { bar.append(Plan.ball(at, thick, finish)) }
                    }
                }
            }
            props += bar
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), props)
    }
}

// MARK: - Inverted row

/// An inverted row with the hands on a fixed hold and the body straight from heels to head,
/// face up, turning about the heels. The hold is what the name says: a bar in a squat rack, a
/// broomstick across the backs of two chairs (a third chair under the heels when elevated),
/// the edge of a table, two parallel bars, straps or a rope from a high bar, the jambs of a
/// doorway, a post, a towel round a post, or a bed sheet over the top of a door.
///
/// Under a bar the body lies almost flat: at the hang the arms are straight and vertical, the
/// chest right under the bar, and the pull brings the chest up to the hands. Standing at a post,
/// a doorway or a sheet the body leans back from the heels with the feet flat, and the pull
/// brings it up toward upright until the chest meets the hands. With bent knees the shins stand
/// vertical on flat feet and the body turns about the knees.
struct InvertedRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Support: Sendable { case rack, chairs, table, bars, straps, doorway, post, towel, sheet, suspension, rings, bands }

    static let barRadius = 0.014

    let body: Body3D
    let support: Support
    let grips: [String: HandGrip]
    /// Where each hand holds, and the line of the hold through the fist.
    let hands: [String: V]
    let across: [String: V]
    let palmsUp: Bool
    /// The middle of the hold, and how far each hand is out from it.
    let bar: V
    let half: Double
    /// The body's tilt above the floor at the hang and at the top, in degrees.
    let hangTilt: Double, topTilt: Double
    /// Two grips in one set: half the narrow grip and the hang's tilt with it. The hands are wide
    /// when the keyframes hold the upper arms far out, and walk in as they bring them in.
    let narrow: (half: Double, hangTilt: Double)?
    static let gripAbd = (narrow: 20.0, wide: 60.0)
    let pose: Lie
    let progress: PullProgress
    let oneArm: Bool
    /// The power pull's free arm reaches as its keyframes say: back toward the floor at the
    /// bottom, up toward the anchor at the top.
    let freeArmMoves: Bool
    let weighted: Bool
    /// A rope, not straps, hangs from the bar.
    let rope: Bool
    /// Where the bar meets the chest at the top: down the trunk from the joint at the base of
    /// the neck toward the bottom of the rib cage, and out in front of that line.
    static let chestDown = 0.85, chestFront = 0.185
    /// A hold that swings: each hand is on the end of a strap (or a rope, a band, a sheet) that
    /// hangs from an anchor above. The strap keeps its length, so the hands move on an arc about
    /// the anchor; at the hang the strap and the straight arms are one line.
    struct Swing: Sendable {
        /// Where the straps are tied, in the middle plane, and their length seen from the side.
        let anchor: V, length: Double
        /// The straps' slant at the hang and at the top: the angle from straight down toward the head.
        let hang: Double, top: Double
        func hand(_ u: Double) -> V {
            let a = hang + (top - hang) * u
            return anchor + V(0, sin(a), -cos(a)) * length
        }
        static func slant(_ anchor: V, _ to: V) -> Double { atan2(to.y - anchor.y, anchor.z - to.z) }
    }
    let swing: Swing?
    /// The anchor of straps that hang still.
    let still: V?
    /// The anchors' distance apart, as a part of the hands' distance.
    let gather: Double
    /// How far in front of the ankles the anchor of a suspension trainer is, and how high.
    static let strapAnchor = (ahead: 0.3, z: 2.35)
    /// One arm alone: how far to the side of the working arm the anchor is, so that the strap comes
    /// down in front of that shoulder and the forearm passes beside the chest.
    static let strapAside = 0.12
    /// How far in front of the chest a post is at the top of the pull, with one hand and with two,
    /// and how far to the side the post of a one-arm row is.
    static let towelFront = 0.03
    static let postFront = (one: 0.08, two: 0.14), postAside = 0.2
    /// How high the shoulder joints of someone hanging low are above the floor, at the least.
    static let hangLowest = 0.17
    let kinds: [PropKind]
    let fixed: [PropPiece]

    /// How the legs lie: straight on the heels, bent with the feet flat, straight with the feet
    /// flat when standing, and how high the heels are.
    struct Lie: Sendable {
        var knees = false, flat = false, heel = 0.0
        var down = InvertedRowStaging.chestDown
    }

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID?.hasPrefix("inverted") == true || guide.subtypeID == "power-pull",
              [nil, "weighted", "battle-rope", "suspension", "band"].contains(guide.equipment) else { return nil }
        let words = LegLoad.words(guide)
        let known: Set<String> = ["inverted", "row", "underhand", "supinated", "grip", "back", "wide", "high", "bar",
                                  "bent", "knee", "knees", "between", "chairs", "3", "elevated", "under", "table",
                                  "parallel", "bars", "bodyweight", "in", "doorway", "standing", "close", "one", "arm",
                                  "with", "towel", "bed", "sheet", "straps", "rope", "weighted", "pulse", "on", "bench",
                                  "suspended", "suspender", "suspension", "power", "pull", "middle", "to", "narrow",
                                  "ring", "rings", "slide", "floor", "push", "aways", "resistance", "band"]
        guard words.isSubset(of: known) else { return nil }
        let strapped = guide.equipment == "suspension" || !words.isDisjoint(with: ["suspended", "suspender", "suspension"])
        // Wide to narrow: the hands move in on one fixed bar.
        let support: Support = guide.subtypeID == "inverted-two-grips" ? .rack : strapped ? (words.contains("ring") ? .rings : .suspension)
            : guide.equipment == "band" ? .bands : words.contains("chairs") ? .chairs : words.contains("table") ? .table
            : words.contains("parallel") ? .bars : words.contains("doorway") ? .doorway
            : words.contains("sheet") ? .sheet : words.contains("towel") ? .towel
            : words.contains("standing") ? .post : !words.isDisjoint(with: ["straps", "rope"]) ? .straps : .rack
        self.support = support
        // Suspension straps without "inverted" in the name: the usual lean back from the feet.
        let standing = [.doorway, .post, .towel, .sheet].contains(support)
            || ([.suspension, .rings].contains(support) && words.isDisjoint(with: ["inverted", "elevated"]))
        // The power pull is a one-arm suspension row.
        oneArm = words.contains("one") || (words.contains("power") && words.contains("pull"))
        freeArmMoves = guide.subtypeID == "power-pull"
        progress = PullProgress(guide.keyframes)
        weighted = guide.equipment == "weighted" || (strapped && words.contains("weighted"))
        palmsUp = !words.isDisjoint(with: ["underhand", "supinated"])
        var lie = Lie()
        if [.suspension, .rings, .straps, .bands, .bars, .sheet].contains(support) { lie.down = support == .bars ? 0.4 : 0.6 }
        lie.knees = !words.isDisjoint(with: ["bent", "knee", "knees"])
        // Under a high bar the body is steep enough for the feet to stand flat.
        lie.flat = standing || guide.subtypeID == "inverted-high-bar"
        if words.contains("elevated") || words.contains("bench") { lie.heel = 0.45 }
        pose = lie
        let half: Double
        switch support {
        case .doorway: half = 0.4
        case .bars: half = 0.3
        case .post: half = 0
        case .towel: half = 0.1
        case .straps, .sheet, .bands: half = 0.17
        case .suspension, .rings: half = oneArm ? 0.08 : words.contains("wide") ? 0.3 : 0.15
        default: half = words.contains("wide") ? 0.36 : palmsUp ? 0.2 : 0.25
        }
        self.half = half
        let radius = support == .doorway ? 0.022 : support == .towel || support == .sheet ? 0.018 : Self.barRadius
        let square = palmsUp ? 0.3 : support == .bars ? 1 : 0.5
        guard let r = body.grip("r", radius: radius, square: square),
              let l = body.grip("l", radius: radius, square: square),
              let first = guide.keyframes.first?.pose else { return nil }
        self.body = body
        grips = ["r": r, "l": l]
        let top = guide.keyframes.max { ($0.pose.angles["elbowFlex"] ?? 0) < ($1.pose.angles["elbowFlex"] ?? 0) }?.pose ?? first
        let need = Self.need(body, grip: r, half: half, bend: 4)

        var bar: V, hang: Double, high: Double
        if standing {
            // Standing: the hands meet the chest a little short of upright, and the hang is
            // where the straight arms reach them.
            high = [.sheet, .suspension, .rings].contains(support) ? 68 : 78
            bar = Self.chest(body, top, tilt: high, lie: lie)
            if support == .post {
                // The chest stops short of the post, so that the forearms have room beside it. One
                // arm pulls to a post in front of its own shoulder.
                bar = bar + Self.front(body, top, tilt: high, lie: lie) * (oneArm ? Self.postFront.one : Self.postFront.two)
                if oneArm { bar.x = -Self.postAside }
            } else if support == .towel {
                bar = bar + Self.front(body, top, tilt: high, lie: lie) * Self.towelFront
            }
            hang = Self.tilt(body, first, bar: bar, need: need, from: 5, upTo: high, lie: lie)
            if oneArm {
                // One hand on the hold: the right arm is straight from its own shoulder.
                let hand = bar + V(-half - (support == .suspension || support == .rings ? Self.strapAside : 0), 0, 0), arm = body.reach("r", r, bend: 4)
                var low = 5.0, up = high
                for _ in 0..<30 {
                    let mid = (low + up) / 2
                    let s = Self.lie(body, first, tilt: mid, lie: lie).h["humerus.r"] ?? hand
                    if (s - hand).length > arm { low = mid } else { up = mid }
                }
                hang = (low + up) / 2
            }
        } else {
            // Under a hold at its own height. The top is where the middle of the chest meets the
            // hold (Snarr and Esco); the hang is where the arms are straight from it. The body
            // turns about the heels, so at the hang the arms slant a little toward the feet.
            let height: Double
            switch support {
            case .chairs: height = 0.88
            case .table: height = 0.76
            // Low bars, so that the long arms hang near upright even with bent knees.
            case .bars: height = 0.95
            // With bent knees, or the heels on a bench, the body starts higher under the bar.
            default: height = lie.knees || lie.heel > 0 ? 1.05 : words.contains("floor") ? 0.8 : words.contains("high") ? 1.1 : 0.95
            }
            // With bent knees or raised heels the shoulders may hang lower than the knees or the
            // heels, down to just over the floor.
            var least = 0.0
            if lie.knees || lie.heel > 0 {
                while least > -30, Self.shoulders(body, first, tilt: least - 1, lie: lie).z > Self.hangLowest { least -= 1 }
            }
            var low = 0.0, up = 85.0
            for _ in 0..<40 {
                let mid = (low + up) / 2
                if Self.chest(body, top, tilt: mid, lie: lie).z < height { low = mid } else { up = mid }
            }
            high = (low + up) / 2
            bar = Self.chest(body, top, tilt: high, lie: lie)
            bar.x = 0
            hang = Self.tilt(body, first, bar: bar, need: need, from: least, upTo: high, lie: lie)
        }
        // Straps, a rope, bands or a sheet from an anchor above swing with the hands.
        var tied: V?
        switch support {
        case .suspension, .rings: if standing { tied = V(oneArm ? -Self.strapAside : 0, -Self.strapAnchor.ahead, Self.strapAnchor.z) }
        case .sheet: tied = V(0, -0.42 + 0.03, 1.95)
        case .straps, .bands: tied = V(0, bar.y, 2.25)
        default: break
        }
        if let tied {
            // The hang is where the shoulders are a strap and a straight arm from the anchor.
            let length = V(0, bar.y - tied.y, bar.z - tied.z).length
            let arm = body.reach("r", r, bend: 4)
            let one = oneArm
            func shoulder(_ tilt: Double) -> V {
                one ? Self.lie(body, first, tilt: tilt, lie: lie).h["humerus.r"] ?? bar
                    : Self.shoulders(body, first, tilt: tilt, lie: lie)
            }
            func gap(_ tilt: Double) -> Double {
                let at = shoulder(tilt)
                let lateral = one ? at.x - tied.x + half : half - abs(body.head["humerus.r"]?.x ?? 0.18)
                return V(0, at.y - tied.y, at.z - tied.z).length - length - max(0.01, arm * arm - lateral * lateral).squareRoot()
            }
            var low = 2.0, up = high
            for _ in 0..<30 {
                let mid = (low + up) / 2
                if gap(mid) > 0 { low = mid } else { up = mid }
            }
            hang = (low + up) / 2
            swing = Swing(anchor: tied, length: length, hang: Swing.slant(tied, shoulder(hang)), top: Swing.slant(tied, bar))
        } else {
            swing = nil
        }
        gather = support == .straps ? 0.6 : support == .bands ? 1 : support == .sheet ? 0.3 : 0
        self.bar = bar
        hangTilt = hang
        topTilt = high
        if guide.subtypeID == "inverted-two-grips" {
            let half = 0.17
            narrow = (half, Self.tilt(body, first, bar: bar, need: Self.need(body, grip: r, half: half, bend: 4),
                                      from: 0, upTo: high, lie: lie))
        } else {
            narrow = nil
        }

        var hands: [String: V] = [:], across: [String: V] = [:]
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            switch support {
            case .post:
                hands[s] = bar + V(0, 0, m * 0.055)
                across[s] = V(0, 0, -1)
            case .doorway, .towel:
                hands[s] = bar + V(-m * half, 0, 0)
                across[s] = V(0, 0, -1)
            case .bars, .straps, .bands, .sheet:
                hands[s] = bar + V(-m * half, 0, 0)
                across[s] = V(0, -1, 0)
            case .suspension, .rings:
                // Handles or rings: palms facing unless the name says under- or overhand.
                hands[s] = bar + V(-m * half, 0, 0)
                across[s] = palmsUp ? V(m, 0, 0) : words.contains("wide") ? V(-m, 0, 0) : V(0, -1, 0)
            default:
                hands[s] = bar + V(-m * half, 0, 0)
                across[s] = V(palmsUp ? m : -m, 0, 0)
            }
        }
        self.hands = hands
        self.across = across
        switch support {
        case .rack: kinds = [.barbell]
        case .bars: kinds = [.dipBars]
        case .suspension: kinds = [.suspension]
        case .rings: kinds = [.rings]
        case .bands: kinds = [.band, .pullUpBar]
        default: kinds = []
        }

        // The hold itself, standing on the floor.
        var p: [PropPiece] = []
        var hung: V?
        let toes = -0.3
        switch support {
        case .rack:
            // A squat rack's two uprights with hooks, and an empty bar on them.
            let height = bar.z
            for x in [-0.6, 0.6] {
                p.append(Plan.box(V(x, bar.y, (height + 0.35) / 2), (0.05, 0.05, height + 0.35), .metal))
                p.append(Plan.box(V(x, bar.y, 0.02), (0.07, 0.9, 0.04), .metal))
                p.append(Plan.box(V(x, bar.y + 0.06, height - Self.barRadius - 0.008), (0.05, 0.07, 0.016), .metal))
                p.append(Plan.box(V(x, bar.y + 0.09, height), (0.05, 0.012, 0.04), .metal))
            }
            p.append(Plan.rod(bar - V(1, 0, 0), bar + V(1, 0, 0), Self.barRadius, .metal))
            for m in [-1.0, 1.0] {
                p.append(Plan.disc(bar + V(m * 0.7, 0, 0), axis: V(1, 0, 0), radius: 0.03, thickness: 0.03, .metal))
                p.append(Plan.rod(bar + V(m * 0.715, 0, 0), bar + V(m * 1.0, 0, 0), 0.025, .metal))
            }
        case .chairs:
            // A broomstick across the tops of two chair backs, the chairs either side of the body.
            for x in [-0.72, 0.72] { p += Self.chair(V(x, bar.y, 0), facing: 1, backTop: bar.z - Self.barRadius) }
            p.append(Plan.rod(bar - V(0.85, 0, 0), bar + V(0.85, 0, 0), Self.barRadius, .wood))
        case .table:
            // A table over the legs; the hands hold its near edge.
            let depth = 0.85, top = bar.z + Self.barRadius
            p.append(Plan.box(V(0, bar.y - depth / 2, top - 0.015), (1.3, depth, 0.03), .wood))
            for x in [-0.6, 0.6] {
                for y in [bar.y - 0.05, bar.y - depth + 0.05] {
                    p.append(Plan.box(V(x, y, (top - 0.03) / 2), (0.05, 0.05, top - 0.03), .wood))
                }
            }
        case .bars:
            // Two low parallel bars on posts, one under each hand, running along the body.
            for x in [-half, half] {
                p.append(Plan.rod(V(x, bar.y - 0.9, bar.z), V(x, bar.y + 0.9, bar.z), 0.02, .metal))
                for y in [bar.y - 0.85, bar.y + 0.85] {
                    p.append(Plan.rod(V(x, y, 0), V(x, y, bar.z), 0.03, .metal))
                    p.append(Plan.box(V(x, y, 0.01), (0.12, 0.3, 0.02), .metal))
                }
            }
        case .straps:
            // A bar high overhead on two posts; straps (or the ends of a rope) hang to the hands.
            let anchor = V(0, bar.y, 2.25)
            p.append(Plan.rod(anchor - V(0.75, 0, 0), anchor + V(0.75, 0, 0), 0.016, .metal))
            for x in [-0.72, 0.72] {
                p.append(Plan.box(V(x, bar.y, (anchor.z + 0.04) / 2), (0.05, 0.05, anchor.z + 0.04), .metal))
                p.append(Plan.box(V(x, bar.y, 0.02), (0.07, 0.9, 0.04), .metal))
            }
        case .bands:
            // Two bands looped over a pull-up bar high on two posts; the hands hold their low ends.
            let anchor = V(0, bar.y, 2.25)
            p.append(Plan.rod(anchor - V(0.75, 0, 0), anchor + V(0.75, 0, 0), 0.016, .metal))
            for x in [-0.72, 0.72] {
                p.append(Plan.box(V(x, bar.y, (anchor.z + 0.04) / 2), (0.05, 0.05, anchor.z + 0.04), .metal))
                p.append(Plan.box(V(x, bar.y, 0.02), (0.07, 0.9, 0.04), .metal))
            }
        case .suspension, .rings:
            // Two straps from one anchor high overhead, on the line of the pull, with a handle
            // (or a ring) at each lower end.
            let anchor: V
            if let swing {
                anchor = swing.anchor
            } else {
                let chestAt = Self.chest(body, first, tilt: hang, lie: lie)
                var dir = (bar - chestAt).unit
                if dir.z < 0.5 { dir = (dir + V(0, 0, 1)).unit }
                anchor = bar + dir * ((2.4 - bar.z) / dir.z)
                hung = anchor
            }
            p.append(Plan.box(anchor + V(0, 0, 0.03), (0.08, 0.08, 0.06), .metal))
            p.append(Plan.rod(anchor + V(0, 0, 0.06), V(anchor.x, anchor.y, 2.9), 0.012, .dark))
        case .doorway:
            // A door frame: two jambs and the head; the hands hold the jambs' edges.
            for m in [-1.0, 1.0] {
                p.append(Plan.box(V(m * (half + 0.045), bar.y, 1.03), (0.09, 0.14, 2.06), .wood))
            }
            p.append(Plan.box(V(0, bar.y, 2.1), (2 * half + 0.18, 0.14, 0.09), .wood))
        case .post:
            // A post bolted to the floor: between the feet, or beside the right foot for one arm.
            p.append(Plan.rod(V(bar.x, bar.y, 0), V(bar.x, bar.y, 2.1), 0.03, .metal))
            p.append(Plan.rod(V(bar.x, bar.y, 0), V(bar.x, bar.y, 0.01), 0.045, .metal))
        case .towel:
            // A towel looped round a post in front of the toes; one hand on each end.
            let post = V(0, min(bar.y - 0.35, toes - 0.05), bar.z)
            p.append(Plan.rod(V(0, post.y, 0), V(0, post.y, 2.1), 0.04, .metal))
            p.append(Plan.box(V(0, post.y - 0.2, 0.015), (0.5, 0.5, 0.03), .metal))
            for s in oneArm ? ["r"] : ["r", "l"] {
                guard let hand = hands[s] else { continue }
                let end = oneArm ? V(0, post.y + 0.04, post.z) : V(hand.x * 0.35, post.y + 0.04, post.z)
                p.append(Plan.rod(end, hand + V(0, 0, 0.04), 0.02, .accent))
            }
        case .sheet:
            // A bed sheet knotted over the top of a closed door; its two ends come to the hands.
            let door = V(0, toes - 0.12, 2.0)
            p.append(Plan.box(V(0, door.y - 0.02, 1.0), (0.85, 0.04, 2.0), .wood))
            p.append(Plan.ball(V(0, door.y + 0.05, door.z - 0.03), 0.06, .pad))
        }
        // Raised heels rest on a third chair's seat, or on a flat bench across the feet.
        if lie.heel > 0 {
            if support == .chairs {
                p += Self.chair(V(0, -0.3, 0), facing: 1, backTop: 0.88)
            } else {
                p.append(Plan.box(V(0, 0, lie.heel - 0.04), (1.2, 0.3, 0.08), .pad))
                for x in [-0.5, 0.5] { p.append(Plan.box(V(x, 0, (lie.heel - 0.08) / 2), (0.06, 0.26, lie.heel - 0.08), .metal)) }
            }
        }
        fixed = p
        still = hung
        self.rope = words.contains("rope")
    }

    /// One hand's end of a strap, a rope, a band or a sheet, and the length up to its anchor. It
    /// ends in the palm: a handle or a wooden ring on the strap, or the end closed in the fist.
    static func strand(_ support: Support, rope: Bool = false, _ hand: V, across: V, to anchor: V) -> [PropPiece] {
        let up = (anchor - hand).unit
        var p: [PropPiece] = []
        switch support {
        case .rings:
            // The fist closes on the ring's low side; the strap holds its high side.
            let radius = 0.1, side = (across - up * across.dot(up)).unit
            let centre = hand + up * radius
            let rim = (0..<14).map { k -> V in
                let a = Double(k) / 14 * 2 * .pi
                return centre + (up * cos(a) + side * sin(a)) * radius
            }
            for k in rim.indices { p.append(Plan.rod(rim[k], rim[(k + 1) % rim.count], 0.014, .wood)) }
            for at in rim { p.append(Plan.ball(at, 0.014, .wood)) }
            p.append(Plan.rod(centre + up * radius, anchor, 0.012, .dark))
        case .sheet, .straps where rope:
            // The end runs into the fist and hangs out under the little finger.
            let thick = rope ? 0.017 : 0.02, finish: PropPiece.Finish = rope ? .rubber : .pad
            p.append(Plan.rod(anchor, hand, thick, finish))
            p.append(Plan.rod(hand, hand + across * 0.06, thick * 0.9, finish))
            p.append(Plan.rod(hand + across * 0.06, hand + across * 0.08 + V(0, 0, -0.14), thick * 0.9, finish))
        case .bands:
            // The band's low loop is closed in the fist.
            for e in [-0.035, 0.035] { p.append(Plan.rod(hand + across * e, anchor + V(e * 0.6, 0, 0), 0.008, .accent)) }
            p.append(Plan.rod(hand - across * 0.05, hand + across * 0.05, 0.012, .accent))
        default:
            // A handle on two short straps, or a loop of webbing.
            let eye = CableKit.ring(hand, across: across, line: up, 0.13)
            p.append(Plan.rod(hand - across * 0.065, hand + across * 0.065, support == .straps ? 0.012 : 0.017,
                              support == .straps ? .dark : .rubber))
            for e in [-0.065, 0.065] { p.append(Plan.rod(hand + across * e, eye, support == .straps ? 0.009 : 0.006, .dark)) }
            p.append(Plan.rod(eye, anchor, 0.012, .dark))
        }
        return p
    }

    /// A kitchen chair standing at `at`, its seat toward +y times `facing`, its back's top rail at `backTop`.
    static func chair(_ at: V, facing: Double, backTop: Double) -> [PropPiece] {
        let seat = 0.45, w = 0.42
        var p: [PropPiece] = []
        let centre = at + V(0, facing * w / 2, 0)
        p.append(Plan.box(centre + V(0, 0, seat - 0.02), (w, w, 0.04), .wood))
        for dx in [-w / 2 + 0.025, w / 2 - 0.025] {
            for dy in [-w / 2 + 0.025, w / 2 - 0.025] {
                p.append(Plan.box(centre + V(dx, dy, (seat - 0.04) / 2), (0.035, 0.035, seat - 0.04), .wood))
            }
            // The back posts, at the side away from the seat's front edge.
            p.append(Plan.box(at + V(dx, facing * 0.02, (seat + backTop) / 2), (0.035, 0.035, backTop - seat), .wood))
        }
        p.append(Plan.box(at + V(0, facing * 0.02, backTop - 0.05), (w, 0.03, 0.1), .wood))
        return p
    }

    /// The pose with the trunk and legs set for `tilt`.
    static func posed(_ pose: JointPose, tilt: Double, lie: Lie) -> JointPose {
        var pose = pose
        pose.angles["trunk"] = -(90 - tilt)
        for s in ["", "L"] {
            if lie.knees {
                let hip = pose.angles["hipFlex" + s] ?? pose.angles["hipFlex"] ?? 0
                pose.angles["hipFlex" + s] = hip
                pose.angles["kneeFlex" + s] = 90 - tilt + hip
                pose.angles["ankleDorsi" + s] = 0
            } else if lie.flat {
                pose.angles["ankleDorsi" + s] = tilt - 90
            }
        }
        return pose
    }

    /// The straight body tilted `tilt` degrees up from the floor about its heels, face up.
    static func lie(_ body: Body3D, _ pose: JointPose, tilt: Double, lie: Lie = Lie())
        -> (g: [String: Body3D.M], h: [String: Body3D.V]) {
        let g = body.rotations(posed(pose, tilt: tilt, lie: lie))
        let rel = body.place(g, root: V(0, 0, 0))
        // The back of each heel rests on the floor (or on the chair seat).
        let heelRest = V(0, 0.05, -(body.ankleHeight + (lie.flat || lie.knees ? 0 : 0.004)))
        let heels = ["r", "l"].compactMap { s in rel["foot.\(s)"].map { $0 + (g["foot.\(s)"] ?? .identity) * heelRest } }
        let mid = heels.reduce(V(0, 0, 0), +) * (1 / Double(max(1, heels.count)))
        let h = body.place(g, root: V(0, 0, lie.heel) - mid)
        return (g, h)
    }

    static func shoulders(_ body: Body3D, _ pose: JointPose, tilt: Double, lie l: Lie) -> V {
        let h = lie(body, pose, tilt: tilt, lie: l).h
        return ((h["humerus.r"] ?? V(0, 0, 0)) + (h["humerus.l"] ?? V(0, 0, 0))) * 0.5
    }

    static func front(_ body: Body3D, _ pose: JointPose, tilt: Double, lie l: Lie) -> V {
        (lie(body, pose, tilt: tilt, lie: l).g["thorax"] ?? .identity) * Body3D.forward
    }

    /// The point of the chest the bar touches at the top, for the body tilted `tilt` degrees.
    static func chest(_ body: Body3D, _ pose: JointPose, tilt: Double, lie l: Lie = Lie()) -> V {
        let (g, h) = lie(body, pose, tilt: tilt, lie: l)
        let neck = h["neck"] ?? V(0, 0, 0), ribs = h["thorax"] ?? neck
        return neck + (ribs - neck) * l.down + (g["thorax"] ?? .identity) * Body3D.forward * chestFront
    }

    /// How far the bar is out in front of the line down the middle of the trunk.
    static func depth(_ body: Body3D, _ pose: JointPose, tilt: Double, lie l: Lie, bar: V) -> Double {
        let (g, h) = lie(body, pose, tilt: tilt, lie: l)
        let neck = h["neck"] ?? V(0, 0, 0)
        return (bar - V(0, neck.y, neck.z)).dot((g["thorax"] ?? .identity) * Body3D.forward)
    }

    /// The straight-line distance from the shoulder to the hand, in the body's side view.
    static func need(_ body: Body3D, grip: HandGrip, half: Double, bend: Double) -> Double {
        let lateral = half - abs(body.head["humerus.r"]?.x ?? 0.18)
        let arm = body.reach("r", grip, bend: bend)
        return max(0.05, arm * arm - lateral * lateral).squareRoot()
    }

    /// The tilt, from `from` up to `upTo`, at which the shoulders are `need` from the bar: the
    /// body comes up about the heels as the elbows bend.
    static func tilt(_ body: Body3D, _ pose: JointPose, bar: V, need: Double, from: Double, upTo: Double,
                     lie l: Lie) -> Double {
        func gap(_ tilt: Double) -> Double {
            let mid = shoulders(body, pose, tilt: tilt, lie: l)
            return (V(0, mid.y, mid.z) - V(0, bar.y, bar.z)).length - need
        }
        if gap(upTo) >= 0 { return upTo }
        if gap(from) <= 0 { return from }
        var low = from, high = upTo
        for _ in 0..<30 {
            let mid = (low + high) / 2
            if gap(mid) > 0 { low = mid } else { high = mid }
        }
        return (low + high) / 2
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        // The body comes up from the hang to the top, where the chest meets the hold, as far
        // as the elbows have bent through the pull.
        var hang = hangTilt, held = hands
        if let narrow {
            let abd = pose.angles["shoulderAbd"] ?? 0
            let k = min(1, max(0, (Self.gripAbd.wide - abd) / (Self.gripAbd.wide - Self.gripAbd.narrow)))
            hang += (narrow.hangTilt - hang) * k
            for (s, m) in FreeWeightLifter.sides { held[s]?.x = -m * (half + (narrow.half - half) * k) }
        }
        let u = progress(pose)
        var tilt = hang + (topTilt - hang) * u
        if let swing {
            for (s, m) in FreeWeightLifter.sides { held[s] = swing.hand(u) + V(-m * half, 0, 0) }
            // The body comes up as the elbows bend: the shoulders' distance from the hands
            // shrinks evenly from the straight arm to the top.
            func far(_ tilt: Double, _ hand: V) -> Double {
                let at = oneArm ? Self.lie(body, pose, tilt: tilt, lie: self.pose).h["humerus.r"] ?? hand
                    : Self.shoulders(body, pose, tilt: tilt, lie: self.pose)
                return V(0, at.y - hand.y, at.z - hand.z).length
            }
            let need = mix(V(far(hangTilt, swing.hand(0)), 0, 0), V(far(topTilt, swing.hand(1)), 0, 0), u).x
            var low = hangTilt - 5, up = topTilt
            for _ in 0..<30 {
                let mid = (low + up) / 2
                if far(mid, swing.hand(u)) > need { low = mid } else { up = mid }
            }
            tilt = u > 0.001 && u < 0.999 ? (low + up) / 2 : tilt
        }
        var posed = pose
        if abs(pose.angles["hipFlex"] ?? 0) > 1 {
            // Hips that sag: the hands still hold the shoulders where they were, and the body
            // bends between them and the heels.
            var straight = pose
            for k in ["hipFlex", "hipFlexL"] { straight.angles[k] = 0 }
            let hold = V(0, held["r"]?.y ?? bar.y, held["r"]?.z ?? bar.z)
            let at = Self.shoulders(body, straight, tilt: tilt, lie: self.pose)
            tilt = Self.tilt(body, pose, bar: hold, need: V(0, at.y - hold.y, at.z - hold.z).length, from: tilt - 30,
                             upTo: min(88, tilt + 30), lie: self.pose)
        }
        if oneArm && !freeArmMoves {
            // The free arm lies along the side.
            posed.angles["shoulderFlexL"] = 5
            posed.angles["shoulderAbdL"] = 12
            posed.angles["elbowFlexL"] = 12
            posed.angles["forearmL"] = 0
        }
        var (g, h) = Self.lie(body, posed, tilt: tilt, lie: self.pose)
        let thorax = g["thorax"] ?? .identity
        var props: [PropPiece] = []
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            if oneArm && s == "l" { continue }
            guard let grip = grips[s], let at = held[s], var line = across[s] else { continue }
            let pole: V
            switch support {
            case .rack, .chairs, .table:
                pole = palmsUp ? thorax * V(-m * 0.3, 1, -0.7) : thorax * V(-m * 0.75, 1, -0.5)
            case .post where !oneArm:
                // Both hands on the middle line: the elbows go out to the sides, past the ribs.
                pole = thorax * V(-m, 0.6, -0.4)
            case .suspension where palmsUp:
                // The straps leave the hands close together: the elbows go a little further out, past the ribs.
                pole = thorax * V(-m * 0.8, 1, -0.6)
            default:
                pole = thorax * V(-m * 0.45, 1, -0.6)
            }
            if let tied = swing?.anchor ?? still {
                // The handle lies square across its strap, as near as the wrist lets it.
                let anchor = tied + V(at.x * gather, 0, 0), pull = (anchor - at).unit
                line = (line - pull * line.dot(pull)).unit
                line = body.holdFree(s, grip, at: at, across: line, pole: pole, most: 20, &g, h)
                props += Self.strand(support, rope: rope, at, across: line, to: anchor)
            } else {
                body.hold(s, grip, at: at, across: line, pole: pole, &g, h)
            }
        }
        h = body.place(g, root: h["pelvis"] ?? V(0, 0, 0))
        if weighted, let pelvis = h["pelvis"] {
            // A plate resting on the hips.
            let up = (g["pelvis"] ?? .identity) * Body3D.forward
            props.append(Plan.disc(pelvis + up * 0.14, axis: up, radius: 0.16, thickness: 0.03, .plate))
        }
        return (body.made(g, h, floor: 0), props)
    }
}

// MARK: - Standing band and one-arm cable row

/// Standing tall and rowing toward a band tied to a post in front at chest height (lower for a
/// low row), or toward a cable pulley set at hand height on a mast: one arm on a stirrup, or both
/// hands on a V-bar from one pulley. In the high and low scapular rows the straight arm points up
/// or down along the cable to its pulley. Both hands on handles, or the right hand alone while
/// the left arm hangs. In a split stance the left foot is forward; in the one-arm twisting row
/// the foot of the working side is, the other heel up. The hands go where the keyframes carry
/// them, and the band or cable runs straight from each handle to its anchor.
struct StandingRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    static let gripRadius = 0.015, halfHandle = 0.065
    /// How far in front of the hands at full reach the anchor is.
    static let ahead = 0.9
    /// How far a high (or low) scapular row turns the straight arm up (or down) to point
    /// along the cable at its pulley, in degrees: about 20 degrees above or below level.
    static let scapularSwing = (high: 35.0, low: -25.0)
    /// The same for a high or low row: only the long arm turns, and less so as the elbow bends.
    static let rowSwing = (high: 49.0, low: -16.0)
    /// Half the width between the hands on a V-bar.
    static let vHalf = 0.05
    /// How far further from the belly the V-bar of the square row ends than the arm's keyframes put it.
    static let vFront = 0.03
    /// A split stance: how far forward the left foot and back the right foot stand.
    static let split = (front: 0.32, back: 0.22)
    /// The one-arm twisting row: how far forward the foot of the working side and back the other
    /// foot stand, and how far the back heel is up, in degrees.
    static let stagger = (front: 0.26, back: 0.2, heel: 25.0)

    let body: Body3D
    let cable: Bool
    let grips: [String: HandGrip]
    let sides: [(String, Double)]
    let ankles: [String: V]
    /// The back foot of the one-arm twisting row, on its ball with the heel up.
    let back: LegFootprint?
    /// The body on both knees, for a kneeling band row.
    let knelt: PostureStaging?
    /// Where the band is tied, or where the cable leaves the pulley's centre, for each hand.
    let ties: [String: V]
    /// Both hands on one V-bar from a single pulley (a two-hand cable row).
    let vBar: Bool
    /// The turn added to the working arm's flexion for a high or low row, and whether the whole
    /// row is done with a straight arm.
    let swing: Double
    let scapular: Bool
    let progress: PullProgress
    private(set) var stack: RowStack?
    /// The left arm copies the right.
    let mirror: Bool
    /// The rear-delt row: the elbow comes up and out to the side at shoulder height.
    let delt: Bool
    /// Where the rear-delt row's hand ends, from the shoulder in the rib cage's axes, for the
    /// right hand: level with the shoulder, the upper arm out to the side, the forearm forward.
    static let deltTop = V(-0.16, -0.24, -0.02)
    /// The two-hand band row from a high anchor: how far above level the long arms point, half the
    /// distance between the band's two ends at the anchor, and where the hands end, from the joint at
    /// the bottom of the rib cage: in front of the upper ribs, close together.
    static let highBandRise = 40.0, highBandHalf = 0.03, highBandTop = V(-0.12, -0.245, 0.16)
    let highBand: Bool
    /// The twisting rows. The long arm points straight at the anchor in front while the chest is
    /// turned the other way (one arm) or square (both hands on a V-bar). The hand then comes back
    /// in a straight line to the side of the waist, and the chest turns toward the working arm.
    /// How far above level the anchor is from the shoulder, in degrees, and where the hand ends,
    /// from the joint at the bottom of the rib cage in the waist's axes.
    static let twistRise = (level: -6.0, high: 23.0, waist: -13.0), twistSide = V(-0.215, -0.1, 0.04), twistBoth = V(-0.05, -0.295, -0.03)
    let twist: Bool
    let kinds: [PropKind]
    let fixed: [PropPiece]

    /// The pose with the working arm turned up or down toward the pulley.
    func swung(_ pose: JointPose) -> JointPose {
        var pose = pose
        if swing != 0, scapular {
            pose.angles["shoulderFlex"] = (pose.angles["shoulderFlex"] ?? 0) + swing
        } else if swing != 0 {
            pose.angles["shoulderFlex"] = (pose.angles["shoulderFlex"] ?? 0) + swing * (1 - progress(pose))
        }
        if mirror {
            for k in ["shoulderFlex", "shoulderAbd", "elbowFlex", "forearm"] { pose.angles[k + "L"] = pose.angles[k] }
        }
        return pose
    }

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let words = LegLoad.words(guide)
        let scapular = guide.subtypeID == "scapular-cable"
        // A band row on both knees comes under the seated (or seated one-arm) keyframes, which sit tall too.
        let kneeling = (guide.subtypeID == "seated" || guide.subtypeID == "seated-one-arm") && guide.equipment == "band" && words.contains("kneeling")
        let twist = guide.subtypeID == "standing-twist" || guide.subtypeID == "standing-twist-both"
        let one = guide.subtypeID == "standing-one-arm" || guide.subtypeID == "standing-one-arm-low" || guide.subtypeID == "rear-delt-one-arm" || scapular || (kneeling && !words.isDisjoint(with: ["one", "single"]))
            || (twist && !words.contains("v"))
        let cable = guide.equipment == "cable-stack"
        // Two hands on a cable: one V-bar handle from a single pulley at chest height.
        let vBar = cable && !one && ((guide.subtypeID == "standing" && !words.contains("twist")) || twist)
        // A band tied high in front, one end in each hand, close together.
        let highBand = guide.subtypeID == "standing-high-band"
        self.highBand = highBand
        self.twist = twist
        guard guide.subtypeID == "standing" || one || kneeling || vBar || highBand,
              guide.equipment == "band" || (cable && (one || vBar)) else { return nil }
        guard words.contains("row"), scapular || kneeling || highBand || !words.isDisjoint(with: ["standing", "stance"]),
              words.isSubset(of: ["band", "resistance", "cable", "standing", "split", "stance", "row", "one", "single",
                                  "arm", "low", "high", "wide", "grip", "twist", "close", "neutral", "delt", "scapular",
                                  "kneeling", "horizontal", "v", "bar", "twisting", "narrow", "2"]),
              let first = guide.keyframes.first?.pose,
              let r = body.grip("r", radius: Self.gripRadius, square: OneArmRowStaging.square),
              let l = body.grip("l", radius: Self.gripRadius, square: OneArmRowStaging.square),
              let ar = body.head["foot.r"], let al = body.head["foot.l"] else { return nil }
        self.body = body
        self.cable = cable
        self.vBar = vBar
        // The twisting V-bar row: both arms row together, as the right arm's keyframes do.
        mirror = vBar && twist
        delt = words.contains("delt")
        let turns = scapular ? Self.scapularSwing : Self.rowSwing
        let swing = words.contains("high") ? turns.high : words.contains("low") ? turns.low : 0
        self.swing = swing
        self.scapular = scapular
        progress = PullProgress(guide.keyframes)
        kinds = [cable ? .cable : .band]
        grips = ["r": r, "l": l]
        sides = one ? [("r", 1.0)] : [("r", 1.0), ("l", -1.0)]
        let split = words.contains("split")
        let stagger = twist && !vBar
        let ankles = ["r": V(ar.x, split ? Self.split.back : stagger ? -Self.stagger.front : 0, body.ankleHeight),
                      "l": V(al.x, split ? -Self.split.front : stagger ? Self.stagger.back : 0, body.ankleHeight)]
        self.ankles = ankles
        let back = stagger ? Self.backFoot(body, at: V(al.x, Self.stagger.back, 0)) : nil
        self.back = back
        if kneeling {
            guard let knelt = PostureStaging(guide, body, .kneel(half: false)) else { return nil }
            self.knelt = knelt
        } else {
            knelt = nil
        }
        // The anchor in front of the hands at full reach, in line with each hand.
        var turned = first
        turned.angles["shoulderFlex"] = (first.angles["shoulderFlex"] ?? 0) + swing
        if vBar && twist {
            for k in ["shoulderFlex", "shoulderAbd", "elbowFlex", "forearm"] { turned.angles[k + "L"] = turned.angles[k] }
        }
        let stood = Self.place(turned, body: body, ankles: ankles, back: back, knelt: knelt)
        var reach: [String: V] = [:]
        for (s, _) in sides { reach[s] = CardioSkiErgStaging.carried(s, stood.g, stood.h, grips) }
        guard let front = reach.values.map(\.y).min() else { return nil }
        // A high or low row, and a scapular row, from an anchor straight along the long arm.
        let along = scapular || swing != 0
        var post = front - Self.ahead
        var t: [String: V] = [:]
        for (s, _) in sides {
            guard let at = reach[s] else { continue }
            if highBand, let shoulder = stood.h["humerus.\(s)"] {
                let rise = Self.highBandRise * .pi / 180, far = 0.55 + Self.ahead
                t[s] = V((at.x < 0 ? -1 : 1) * Self.highBandHalf, shoulder.y - far, shoulder.z + far * tan(rise))
                post = shoulder.y - far
            } else if twist, let r = stood.h["humerus.r"], let l = stood.h["humerus.l"] {
                // In front of the reaching arm; in front of the body for both hands.
                let from = vBar ? (r + l) * 0.5 : r, far = 0.55 + Self.ahead
                let rise = (swing > 0 ? Self.twistRise.high : vBar ? Self.twistRise.waist : Self.twistRise.level) * .pi / 180
                t[s] = V(vBar ? 0 : from.x * 0.7, from.y - far, from.z + far * tan(rise))
                post = from.y - far
            } else if along, let shoulder = stood.h["humerus.\(s)"] {
                let line = (at - shoulder).unit
                t[s] = at + line * (Self.ahead / max(0.3, -line.y))
                post = t[s]?.y ?? post
            } else {
                t[s] = V(one ? at.x : vBar ? 0 : at.x * 0.4, post, at.z)
            }
        }
        ties = t
        var p: [PropPiece] = []
        var column = 0.0
        if cable, let pulley = t["r"] {
            let station = CableKit.mastStation(pulley: V(0, pulley.y, pulley.z), top: max(2.2, pulley.z + 0.2))
            p = CableKit.moved(station.pieces, turn: .identity, by: V(pulley.x, 0, 0))
            column = station.column
        } else {
            let top = (t.values.map(\.z).max() ?? 1.2) + 0.5
            // The post stands behind the anchors: straight in front of the hand in a one-arm row.
            let x = t.values.map(\.x).reduce(0, +) / Double(max(1, t.count))
            p = [Plan.box(V(x, post - 0.05, top / 2), (0.1, 0.1, top), .metal),
                 Plan.box(V(x, post - 0.05, 0.02), (0.5, 0.5, 0.04), .metal)]
            for tie in t.values { p.append(Plan.ball(tie, 0.02, .accent)) }
        }
        fixed = p + (knelt?.fixed ?? [])
        if cable, let pulley = t["r"] { stack = RowStack(x: pulley.x, y: column, guide.keyframes) { frame($0).props } }
    }

    /// The posed body standing on its fixed feet, as on the ski ergometer, but with the hips
    /// low enough for both legs to reach feet set one in front of the other.
    static func stand(_ pose: JointPose, body: Body3D, ankles: [String: V], back: LegFootprint? = nil) -> (g: [String: M], h: [String: V], root: V) {
        var g = body.rotations(pose)
        guard let rHip = body.head["femur.r"], let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"],
              let pelvis = body.head["pelvis"] else { return (g, body.heads(g), V(0, 0, 0)) }
        let knee = min(140, max(2, (CardioStagings.angle(pose, "kneeFlex") + CardioStagings.angle(pose, "kneeFlexL")) / 2))
        let leg = Body3D.span((rKnee - rHip).length, (rAnkle - rKnee).length, bend: knee)
        let out = abs(rHip.x - pelvis.x) - abs(ankles["r"]?.x ?? rAnkle.x)
        let mid = ankles.values.map(\.y).reduce(0, +) / Double(max(1, ankles.count))
        var root = V(0, mid, body.ankleHeight + leg)
        var h = body.place(g, root: root)
        for _ in 0..<3 {
            root.y += mid - 0.06 - body.balance(g, h).y
            let far = ankles.values.map { abs($0.y - root.y) }.max() ?? 0
            root.z = body.ankleHeight + max(0.01, leg * leg - far * far - out * out).squareRoot()
            if let back, let front = ankles["r"] {
                // As high as both legs reach: the back ankle is up and further forward than a flat one.
                root.z = [front, back.ankle].map { $0.z + max(0.01, leg * leg - ($0.y - root.y) * ($0.y - root.y) - out * out).squareRoot() }.min() ?? root.z
            }
            h = body.place(g, root: root)
            for s in ["r", "l"] {
                guard let ankle = ankles[s] else { continue }
                if let back, back.side == s {
                    body.plant(s, ankle: back.ankle, foot: back.turn, pole: V(0, -1, 0.3), &g, h)
                    // The toes stay flat on the floor and bend at the ball.
                    g["toes.\(s)"] = M.axis(V(0, 0, 1).cross(back.toe), -Self.stagger.heel) * back.turn
                } else {
                    body.plant(s, ankle: ankle, foot: .identity, pole: V(0, -1, 0.3), &g, h)
                }
            }
            h = body.place(g, root: root)
        }
        return (g, h, root)
    }

    /// The left foot standing at `at` on its ball, the heel up.
    static func backFoot(_ body: Body3D, at: V) -> LegFootprint? {
        guard let ankle = body.head["foot.l"], let ball = body.head["toes.l"], let toe = body.tail["toes.l"] else { return nil }
        let stood = V(at.x, at.y, body.ankleHeight)
        let flat = LegFootprint(side: "l", ankle: stood, ball: stood + ball - ankle, turn: .identity, toe: (toe - ankle).flat.unit)
        let up = body.lifted(flat, heel: Self.stagger.heel)
        return LegFootprint(side: "l", ankle: up.ankle, ball: flat.ball, turn: up.foot, toe: flat.toe)
    }

    /// The posed body standing on its fixed feet, or on both knees.
    static func place(_ pose: JointPose, body: Body3D, ankles: [String: V], back: LegFootprint? = nil, knelt: PostureStaging?)
        -> (g: [String: M], h: [String: V], root: V) {
        if let knelt { return knelt.settle(pose) }
        return stand(pose, body: body, ankles: ankles, back: back)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let pose = swung(pose)
        var (g, h, root) = Self.place(pose, body: body, ankles: ankles, back: back, knelt: knelt)
        let thorax = g["thorax"] ?? .identity
        var p: [PropPiece] = []
        // The hand along the line the keyframes' arm points, as far out as their elbow bend
        // reaches: turning the hand to the handle must not bend or straighten the arm.
        var ats: [String: V] = [:]
        for (s, _) in sides {
            guard let grip = grips[s], let shoulder = h["humerus.\(s)"],
                  let carried = CardioSkiErgStaging.carried(s, g, h, grips) else { continue }
            let bend = pose.angles[s == "r" ? "elbowFlex" : "elbowFlexL"] ?? pose.angles["elbowFlex"] ?? 0
            ats[s] = shoulder + (carried - shoulder).unit * body.reach(s, grip, bend: bend)
            if scapular, bend > 20, let tie = ties[s] {
                // The mistake that bends the arm: the hand comes back along the cable.
                ats[s] = shoulder + (tie - shoulder).unit * body.reach(s, grip, bend: bend)
            }
            if delt {
                // The hand comes straight back level with the shoulder, the elbow out wide.
                let at = shoulder + ((ties[s] ?? carried) - shoulder).unit * body.reach(s, grip, bend: 5)
                var top = Self.deltTop
                top.x *= s == "r" ? 1 : -1
                let u = min(1, max(0, (bend - 5) / 100))
                ats[s] = mix(at, shoulder + thorax * top, u)
            }
            if highBand, let tie = ties[s], let ribs = h["thorax"] {
                // From the long arm along the band to the upper ribs.
                var top = Self.highBandTop
                top.x *= s == "r" ? 1 : -1
                let long = shoulder + (tie - shoulder).unit * body.reach(s, grip, bend: 4)
                ats[s] = mix(long, ribs + thorax * top, progress(pose))
            }
        }
        if twist, let ribs = h["thorax"], let tie = ties["r"], let r = h["humerus.r"], let l = h["humerus.l"], let grip = grips["r"] {
            let from = vBar ? (r + l) * 0.5 : r
            let aside = vBar ? (r - l).length / 2 - Self.vHalf : 0, arm = body.reach("r", grip, bend: 4)
            // From a high anchor the straight way passes near the shoulder, so the hand leaves that part soon.
            let long = from + (tie - from).unit * (arm * arm - aside * aside).squareRoot()
            let at = mix(long, ribs + (g["lumbar"] ?? .identity) * (vBar ? Self.twistBoth : Self.twistSide),
                         pow(progress(pose), swing > 0 ? 0.7 : 1)) + V(0, 0, swing > 0 ? 0.05 * pow(progress(pose), 4) : 0)
            for (s, _) in sides { ats[s] = at }
        }
        if !delt, !highBand, !twist, !scapular {
            // The hand ends at the elbow's height, so that the forearm lies along the cable (ACE seated row).
            for (s, _) in sides { ats[s] = ats[s].map { $0 + V(0, 0, 0.09 * progress(pose)) } }
        }
        if vBar, !twist {
            // The bar stops a little in front of the belly, so that the forearms pass beside it.
            for (s, _) in sides { ats[s] = ats[s].map { $0 + thorax * V(0, -Self.vFront * progress(pose), 0) } }
        }
        if vBar, let r = ats["r"], let l = ats["l"] {
            // Both hands close together on the V-bar's two grips, in front of the body's middle.
            let mid = (r + l) * 0.5
            ats = ["r": mid - V(Self.vHalf, 0, 0), "l": mid + V(Self.vHalf, 0, 0)]
            if let tie = ties["r"] {
                // The eye straight out from the grips' middle, square to the grips' line, so the
                // V-bar's two arms keep their length.
                var toward = tie - mid
                toward.x = 0
                let eye = mid + toward.unit * 0.16
                p.append(Plan.ball(eye, 0.016, .metal))
                p.append(Plan.rod(eye, CableKit.rim(tie, from: eye, side: V(0, 0, 1)), CableKit.cable, .cable))
                for at in [ats["r"], ats["l"]].compactMap({ $0 }) { p.append(Plan.rod(at, eye, 0.008, .dark)) }
            }
        }
        for (s, m) in sides {
            guard let grip = grips[s], let tie = ties[s], let at = ats[s] else { continue }
            // Palms facing, thumbs up: the handle stands upright across the band's or cable's line.
            let line = (tie - at).unit
            var across = (V(0, 0, -1) + line * line.z).unit
            let pole = delt ? thorax * V(-m, 0.3, -0.05) : twist && vBar && s == "l" ? thorax * V(0.9, -0.2, -1)
                : twist && vBar ? thorax * V(-m * 0.85, 0.6, -1)
                : highBand ? thorax * V(-m * 0.4, 0.6, -1) : twist ? thorax * V(-m * 0.15, 0.6, -1)
                : vBar ? thorax * V(-m * 0.75, 1, -0.6) : thorax * V(-m * 0.3, 1, -0.6)
            if vBar {
                body.hold(s, grip, at: at, across: across, pole: pole, &g, h)
            } else {
                across = body.holdFree(s, grip, at: at, across: across, pole: pole, most: 15, &g, h)
            }
            let a = at - across * Self.halfHandle, b = at + across * Self.halfHandle
            p.append(Plan.rod(a, b, Self.gripRadius, .dark))
            if vBar { continue }
            let eye = CableKit.ring(at, across: across, line: line, 0.1)
            for end in [a, b] { p.append(Plan.rod(end, eye, 0.005, cable ? .metal : .accent)) }
            if cable {
                p.append(Plan.ball(eye, 0.014, .metal))
                p.append(Plan.rod(eye, CableKit.rim(tie, from: eye, side: V(0, 0, 1)), CableKit.cable, .cable))
            } else {
                p.append(Plan.rod(eye, tie, 0.008, .accent))
            }
        }
        p += stack?.plates(p) ?? []
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), p)
    }
}

// MARK: - One-arm row standing bent over

/// Standing bent over in a staggered stance, the left foot forward, and rowing with the right
/// arm: the free hand braced on the front thigh (cable, band, kettlebell), or holding a rack's
/// safety arm (the kroc row and the rack-supported dumbbell row). The weight hangs under the
/// right shoulder and comes up beside the lower ribs. A cable runs to a low pulley in front of
/// the hand; a band runs to the ball of the front foot, which stands on it.
struct OneArmBentRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Load: Sendable { case cable, band, kettlebell, dumbbell, barbell, landmine, smith, lever }
    /// The staggered stance: how far forward the left foot and back the right foot stand, and
    /// the back knee's bend; the hips sit over the middle of the stance.
    static let stance = (front: 0.24, back: 0.16, backKnee: 32.0)
    /// How far down the thigh, from hip to knee, the free hand rests, and the thigh's half
    /// thickness there.
    static let onThigh = 0.75, thighSkin = 0.085
    /// The landmine's plate: its radius, and how far in front of the hand it sits on the sleeve.
    static let plate = 0.13, plateOn = 0.1
    /// Half the distance between a side-on Smith machine's rails, along the bar.
    static let smithRail = 0.75
    /// How far behind the shoulder a side-on Smith bar's line is: near enough under it for the
    /// straight arm to hang almost upright, and far enough back to finish beside the ribs.
    static let smithBehind = 0.16
    /// How far a landmine's pivot is from the hand at the base of the far sleeve: a 2.2 m bar
    /// less one sleeve.
    static let mine = 1.73
    /// How far out past the hand the landmine's pivot is, so the bar passes outside the knee.
    static let mineOut = 0.12
    /// The low pulley's height, and how far in front of the shoulder it is.
    static let pulley = (z: 0.2, ahead: 1.05)
    /// How far the straight arm slants back with a barbell, in degrees, so that the bar hangs over
    /// the front foot.
    static let drawnIn = 10.0
    /// Where the hand ends, from the joint at the bottom of the rib cage: the forearm then stands near upright under
    /// the elbow (NFPT one-arm row), or points along the cable at its low pulley.
    static let beside = V(-0.2, -0.1, 0.03)
    static let besideCable = V(-0.2, -0.15, 0.12), cablePole = V(-0.15, 0.6, -1)

    let body: Body3D
    let load: Load
    let grip: HandGrip
    let free: HandGrip
    let hand: HandPress
    let progress: PullProgress
    let ankles: [String: V]
    /// The middle of the rack's safety arm under the free hand, or nil for a hand on the thigh.
    let rail: V?
    /// Where the free hand rests flat on a bench in front, for the bench row.
    let benchPalm: V?
    let pulleyAt: V?
    /// From the landmine's (or the lever's) pivot to the hand.
    let mineLength: Double
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "one-arm" else { return nil }
        let words = LegLoad.words(guide)
        let bent: Set<String> = ["one", "single", "arm", "bent", "over", "row"]
        let load: Load
        var racked = false
        switch guide.equipment {
        case "cable-stack" where words.isSubset(of: bent.union(["cable"])): load = .cable
        case "band" where words.isSubset(of: bent.union(["band", "resistance"])): load = .band
        case "kettlebell" where words.isSubset(of: bent.union(["kettlebell"])): load = .kettlebell
        case "landmine" where words.isSubset(of: bent.union(["landmine", "bench"])): load = .landmine
        case "barbell" where words.isSubset(of: bent.union(["barbell"])): load = .barbell
        case "machine" where words.contains("lever") && words.isSubset(of: bent.union(["lever", "lats", "focused"])):
            load = .lever
        case "smith-machine" where words.isSubset(of: bent.union(["smith"])): load = .smith
        case "dumbbell" where words.contains("kroc") || words.contains("rack"):
            guard words.isSubset(of: bent.union(["dumbbell", "kroc", "rack", "support"])) else { return nil }
            load = .dumbbell
            racked = true
        default: return nil
        }
        let radius = load == .kettlebell ? 0.012 : load == .dumbbell ? LegWeights.dumbbellGrip
            : load == .landmine || load == .smith || load == .barbell ? 0.014 : load == .lever ? 0.017 : 0.015
        guard words.contains("row"), let first = guide.keyframes.first?.pose,
              let grip = body.grip("r", radius: radius, square: OneArmRowStaging.square), let free = body.grip("l", radius: 0.02),
              let hand = body.flatHand("l", spread: 1.0),
              let ar = body.head["foot.r"], let al = body.head["foot.l"] else { return nil }
        self.body = body
        self.load = load
        self.grip = grip
        self.free = free
        self.hand = hand
        progress = PullProgress(guide.keyframes)
        switch load {
        case .cable: kinds = [.cable]
        case .band: kinds = [.band]
        case .kettlebell: kinds = [.kettlebell]
        case .dumbbell: kinds = [.dumbbell]
        case .barbell: kinds = [.barbell]
        case .landmine: kinds = [.landmine]
        case .smith: kinds = [.smith]
        case .lever: kinds = [.machine]
        }
        let ankles = ["r": V(ar.x, Self.stance.back, body.ankleHeight), "l": V(al.x, -Self.stance.front, body.ankleHeight)]
        self.ankles = ankles

        let stood = Self.stand(first, body: body, ankles: ankles)
        var p: [PropPiece] = []
        var column = 0.0
        if racked, let shoulder = stood.h["humerus.l"] {
            // A rack's safety arm, running front to back under the free hand (the elbow a little
            // soft), on a post in front.
            let r = shoulder + V(0.01, -0.04, -body.reach("l", free, bend: 30))
            rail = r
            let post = V(r.x + 0.02, r.y - 0.4, 0)
            p.append(Plan.box(V(post.x, post.y, (r.z + 0.4) / 2), (0.08, 0.08, r.z + 0.4), .metal))
            p.append(Plan.box(V(post.x, post.y, 0.02), (0.5, 0.5, 0.04), .metal))
            p.append(Plan.rod(V(r.x, post.y, r.z), V(r.x, r.y + 0.15, r.z), 0.022, .metal))
        } else {
            rail = nil
        }
        if words.contains("bench"), let shoulder = stood.h["humerus.l"] {
            // A flat bench in front of the left foot; the free hand flat on it under the shoulder,
            // the elbow a little soft so the hand stays put.
            let top = shoulder.z - hand.wristLift - body.armSpan("l", bend: 30)
            let palm = V(shoulder.x + 0.02, shoulder.y - 0.03, top)
            benchPalm = palm
            let cy = palm.y - 0.05, length = 0.9
            p.append(Plan.box(V(palm.x + 0.02, cy, top - 0.035), (0.3, length, 0.07), .pad))
            for y in [cy - length / 2 + 0.1, cy + length / 2 - 0.1] {
                p.append(Plan.box(V(palm.x + 0.02, y, (top - 0.07) / 2), (0.06, 0.06, top - 0.07), .metal))
                p.append(Plan.box(V(palm.x + 0.02, y, 0.02), (0.36, 0.06, 0.04), .metal))
            }
        } else {
            benchPalm = nil
        }
        if load == .landmine, let shoulder = stood.h["humerus.r"] {
            // Facing away from the landmine: the pivot is on the floor behind, a little out to
            // the side, and the hand holds the bar at the base of its far sleeve. The bar is
            // rigid, so the hand rises on an arc about the pivot, up and back toward the ribs.
            let low = V(shoulder.x - 0.01, shoulder.y, shoulder.z - body.reach("r", grip, bend: 4))
            let z = 0.05
            let flat = max(0.5, Self.mine * Self.mine - (low.z - z) * (low.z - z) - Self.mineOut * Self.mineOut).squareRoot()
            let at = V(low.x - Self.mineOut, low.y + flat, z)
            pulleyAt = at
            mineLength = Self.mine
            p.append(Plan.box(V(at.x, at.y, 0.025), (0.25, 0.25, 0.05), .metal))
            p.append(Plan.ball(at, 0.04, .dark))
        } else if load == .lever, let shoulder = stood.h["humerus.r"],
                  let top = guide.keyframes.max(by: { ($0.pose.angles["elbowFlex"] ?? 0) < ($1.pose.angles["elbowFlex"] ?? 0) }) {
            // A plate-loaded lever with its axle low behind, as far from the hanging hand as
            // from the hand beside the ribs; the hand moves on the arc about it.
            let low = V(shoulder.x - 0.01, shoulder.y, shoulder.z - body.reach("r", grip, bend: 4))
            let up = Self.stand(top.pose, body: body, ankles: ankles)
            let high = (up.h["thorax"] ?? low) + (up.g["thorax"] ?? .identity) * Self.beside
            let z = InclineRowStaging.axleHeight
            let dy = high.y - low.y
            let y = abs(dy) < 1e-6 ? high.y + 0.8
                : ((high.y * high.y - low.y * low.y) + (high.z - z) * (high.z - z) - (low.z - z) * (low.z - z)) / (2 * dy)
            let at = V(low.x - 0.06, y, z)
            pulleyAt = at
            mineLength = (V(at.x, low.y, low.z) - at).length
            for dx in [-0.1, 0.1] { p.append(Plan.box(V(at.x + dx, y, (z + 0.04) / 2), (0.05, 0.08, z + 0.04), .metal)) }
            p.append(Plan.rod(at - V(0.12, 0, 0), at + V(0.12, 0, 0), 0.025, .metal))
            p.append(Plan.box(V(at.x, y, 0.02), (0.35, 0.12, 0.04), .metal))
        } else if load == .cable, let shoulder = stood.h["humerus.r"] {
            let at = V(shoulder.x, shoulder.y - Self.pulley.ahead, Self.pulley.z)
            pulleyAt = at
            mineLength = 0
            let station = CableKit.mastStation(pulley: V(0, at.y, at.z), top: 2.2)
            p += CableKit.moved(station.pieces, turn: .identity, by: V(at.x, 0, 0))
            column = station.column
        } else if load == .smith, let ribs = stood.h["thorax"], let shoulder = stood.h["humerus.r"] {
            // Standing side-on in the Smith machine, so the bar runs front to back under the
            // right hand. The rails stand on the line just behind the shoulder: the hand goes
            // straight up that line to beside the ribs.
            var top = ribs + (stood.g["thorax"] ?? .identity) * Self.beside
            top.y = shoulder.y + Self.smithBehind
            pulleyAt = top
            mineLength = 0
            p += CableKit.moved(MachineSmithStaging.rails(x: Self.smithRail, y: 0), turn: M.z(90), by: V(top.x, top.y, 0))
        } else {
            pulleyAt = nil
            mineLength = 0
        }
        fixed = p
        if load == .cable, let x = pulleyAt?.x { stack = RowStack(x: x, y: column, guide.keyframes) { frame($0).props } }
    }

    private(set) var stack: RowStack?

    /// How far behind the middle of the stance the hips are, so that the bowed body and its weight
    /// balance over the feet.
    static let hipsBack = 0.045
    /// The highest that the shoulder blade of the braced arm goes.
    static let braced = 0.1
    /// How far a band's handle swings out on its way up from the other foot, clear of the belly.
    static let bandOut = 0.05

    /// The posed body over the middle of the stance, its hips as high as the back leg reaches
    /// with the knee just soft; the front knee bends as far as it must to reach its foot.
    static func stand(_ pose: JointPose, body: Body3D, ankles: [String: V]) -> (g: [String: M], h: [String: V], root: V) {
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        guard let back = ankles["r"], let front = ankles["l"], let hip = rel["femur.r"], let rHip = body.head["femur.r"],
              let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"] else { return (g, rel, V(0, 0, 0)) }
        let leg = Body3D.span((rKnee - rHip).length, (rAnkle - rKnee).length, bend: Self.stance.backKnee)
        let y = (back.y + front.y) / 2 + Self.hipsBack
        let dx = back.x - hip.x, dy = back.y - (y + hip.y)
        let root = V(0, y, back.z + max(0.01, leg * leg - dx * dx - dy * dy).squareRoot() - hip.z)
        var h = body.place(g, root: root)
        for s in ["r", "l"] {
            guard let ankle = ankles[s] else { continue }
            body.plant(s, ankle: ankle, foot: .identity, pole: V(0, -1, 0.3), &g, h)
        }
        h = body.place(g, root: root)
        return (g, h, root)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = pose
        // The shoulder of the arm that braces does not ride up with the working one: its hand is down.
        if let up = pose.scapula?.elevation, up > Self.braced { pose.angles["scapElevationL"] = Self.braced }
        var (g, h, root) = Self.stand(pose, body: body, ankles: ankles)
        let thorax = g["thorax"] ?? .identity
        // The free hand: on the front of the left thigh near the knee, fingers down the thigh,
        // or closed on the rack's safety arm.
        if let rail {
            body.hold("l", free, at: rail, across: V(0, 1, 0), pole: V(1, 0.2, 0), &g, h)
        } else if let benchPalm {
            body.press("l", hand, at: benchPalm, fingers: Body3D.forward, pole: V(0.5, 1, 0), &g, h)
        } else if let hip = h["femur.l"], let knee = h["shin.l"] {
            let axis = (knee - hip).unit
            let ahead = Body3D.forward
            let out = (ahead - axis * ahead.dot(axis)).unit
            let at = hip + (knee - hip) * Self.onThigh + out * Self.thighSkin
            body.press("l", hand, at: at, fingers: axis, normal: out, pole: V(1, 0.3, 0), &g, h)
        }
        h = body.place(g, root: root)
        // The weight from hanging under the shoulder to beside the lower ribs.
        let shoulder = h["humerus.r"] ?? root
        // A barbell along the body hangs a little out to the side, its back plate clear of the leg.
        let out = load == .barbell ? 0.08 : 0.01
        let arm = body.reach("r", grip, bend: 4)
        var low = V(shoulder.x - out, shoulder.y, shoulder.z - (arm * arm - out * out).squareRoot())
        // On a cable or a band the long arm points along it: forward and down at the low pulley,
        // or down at the front foot that stands on the band.
        if load == .cable, let pulleyAt { low = shoulder + (pulleyAt - shoulder).unit * arm }
        if load == .band, let ball = h["toes.l"] { low = shoulder + (V(ball.x, ball.y, 0.01) - shoulder).unit * arm }
        if load == .barbell {
            let back = Self.drawnIn * .pi / 180, drop = (arm * arm - out * out).squareRoot()
            low = V(shoulder.x - out, shoulder.y + drop * sin(back), shoulder.z - drop * cos(back))
        }
        var high = low
        if let ribs = h["thorax"] { high = ribs + thorax * (load == .cable ? Self.besideCable : Self.beside) }
        if load == .barbell { high.x -= 0.03 }
        // On a cable the hand passes near the shoulder: the elbow bends most in the first part.
        var at = mix(low, high, pow(progress(pose), load == .cable ? 1.2 : 1))
        if load == .band {
            let u = progress(pose)
            at.x -= Self.bandOut * 4 * u * (1 - u)
        }
        if load == .smith, let line = pulleyAt {
            // On the rails' line: from the straight arm's reach up to the ribs.
            let dx = line.x - shoulder.x, dy = line.y - shoulder.y
            let arm = body.reach("r", grip, bend: 4)
            let bottom = shoulder.z - max(0.01, arm * arm - dx * dx - dy * dy).squareRoot()
            at = V(line.x, line.y, bottom + (high.z - 0.05 - bottom) * progress(pose))
        }
        if load == .landmine || load == .lever, let pivot = pulleyAt {
            // A rigid bar: the hand goes to the point of its arc about the pivot behind that is
            // nearest to where the keyframes carry it, so it comes up and back to the ribs.
            let x = load == .lever ? pivot.x + 0.06 : pivot.x + Self.mineOut
            let flat = max(0.0025, mineLength * mineLength - (x - pivot.x) * (x - pivot.x)).squareRoot()
            let toward = V(0, at.y - pivot.y, at.z - pivot.z).unit
            at = V(x, pivot.y + toward.y * flat, pivot.z + toward.z * flat)
        }
        var across = V(0, 1, 0)
        var p: [PropPiece] = []
        var anchor: V?
        switch load {
        case .cable: if let pulleyAt { anchor = CableKit.rim(pulleyAt, from: at, side: V(0, 0, 1)) }
        case .band: if let ball = h["toes.l"] { anchor = V(ball.x, ball.y, 0.01) }
        default: break
        }
        if load == .landmine, let pivot = pulleyAt {
            // The hand closes round the bar at the base of the far sleeve; the bar runs back and
            // down to the pivot behind. One small plate sits on the sleeve just past the hand,
            // held by a collar, small enough to pass under the chest at the top.
            let along = (at - pivot).unit
            across = along * -1
            p.append(Plan.rod(pivot, at + along * 0.03, 0.014, .metal))
            p.append(Plan.disc(at + along * 0.045, axis: along, radius: 0.025, thickness: 0.02, .metal))
            p.append(Plan.rod(at + along * 0.055, at + along * 0.42, 0.025, .metal))
            p.append(Plan.disc(at + along * (0.055 + Self.plateOn), axis: along, radius: Self.plate, thickness: 0.035, .plate))
            p.append(Plan.disc(at + along * (0.09 + Self.plateOn), axis: along, radius: 0.04, thickness: 0.025, .metal))
        } else if load == .lever, let pivot = pulleyAt {
            // A neutral handle on a stem down to the lever's beam, which runs back to the axle;
            // a plate on a peg out to the side.
            across = V(0, 1, 0)
            let hub = V(pivot.x, at.y, at.z)
            let dir = (hub - pivot).unit
            var away = V(0, -dir.z, dir.y)
            if away.z > 0 { away = away * -1 }
            let foot = hub + away * InclineRowStaging.stem
            p.append(Plan.rod(at - across * 0.07, at + across * 0.07, 0.017, .dark))
            p.append(Plan.rod(at, hub, 0.016, .metal))
            p.append(Plan.rod(hub, foot, 0.02, .metal))
            p.append(Plan.rod(pivot, foot, 0.028, .metal))
            let peg = foot - dir * 0.3
            p.append(Plan.rod(peg, peg + V(-0.16, 0, 0), 0.02, .metal))
            p.append(Plan.disc(peg + V(-0.11, 0, 0), axis: V(1, 0, 0), radius: 0.15, thickness: 0.05, .plate))
        } else if load == .smith, let line = pulleyAt {
            // The bar front to back through the fist, between the rails, a plate past each.
            across = V(0, 1, 0)
            let bar = V(line.x, line.y, at.z)
            p.append(Plan.rod(bar - V(0, 1.0, 0), bar + V(0, 1.0, 0), LegWeights.barRadius, .metal))
            for m in [-1.0, 1.0] {
                p.append(Plan.box(bar + V(0, m * Self.smithRail, 0), (0.06, 0.08, 0.1), .metal))
                p.append(Plan.disc(bar + V(0, m * (Self.smithRail + 0.15), 0), axis: V(0, 1, 0), radius: 0.2, thickness: 0.05, .plate))
            }
        } else if load == .barbell {
            // The bar at its middle, along the body outside the right leg, a small plate on each end.
            across = V(0, 1, 0)
            p.append(Plan.rod(at - V(0, 0.85, 0), at + V(0, 0.85, 0), LegWeights.barRadius, .metal))
            for m in [-1.0, 1.0] {
                p.append(Plan.rod(at + V(0, m * 0.6, 0), at + V(0, m * 0.85, 0), 0.025, .metal))
                p.append(Plan.disc(at + V(0, m * 0.66, 0), axis: V(0, 1, 0), radius: 0.16, thickness: 0.04, .plate))
            }
        } else if let anchor {
            // The handle square across its line, front to back.
            let line = (anchor - at).unit
            across = (V(0, 1, 0) - line * line.dot(V(0, 1, 0))).unit
            let pole = load == .cable ? Self.cablePole : V(-0.15, 1, -0.25)
            across = body.holdFree("r", grip, at: at, across: across, pole: thorax * pole, most: 18, &g, h)
            let a = at - across * 0.065, b = at + across * 0.065, eye = CableKit.ring(at, across: across, line: line, 0.1)
            p.append(Plan.rod(a, b, 0.015, .dark))
            for end in [a, b] { p.append(Plan.rod(end, eye, 0.005, load == .cable ? .metal : .accent)) }
            p.append(Plan.rod(eye, anchor, load == .cable ? CableKit.cable : 0.008, load == .cable ? .cable : .accent))
            p += stack?.plates(p) ?? []
        }
        // The elbow goes up past the back; with a landmine, whose bar keeps the hand forward,
        // it also points toward the hip so it stays close to the side.
        // On a cable the hand passes near the shoulder, so the elbow points down toward the hip.
        let pole = load == .cable ? Self.cablePole : V(-0.15, 1, -0.25)
        body.hold("r", grip, at: at, across: across, pole: thorax * pole, &g, h)
        h = body.place(g, root: root)
        switch load {
        case .dumbbell: p += LegWeights.dumbbell(at, along: across)
        case .kettlebell: p += Plan.kettlebell(handle: at, across: across, half: 0.06, toward: V(0, 0, -1))
        default: break
        }
        return (body.made(g, h, floor: 0), p)
    }
}

// MARK: - Scapular squeeze, seated, no equipment

/// Sitting tall on the end of a flat bench with nothing in the hands, thighs level and shins
/// upright, and squeezing the shoulder blades together: the arms and blades do what the
/// keyframes say. A bench without a back pad leaves the blades free to move.
struct ScapularSqueezeStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    let body: Body3D
    let hip: V
    let ankles: [String: V]
    let kinds: [PropKind] = [.bench]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "scapular" || guide.subtypeID == "scapular-raise", guide.equipment == nil,
              LegLoad.words(guide).isSubset(of: ["seated", "sitting", "back", "mid", "elbow", "squeeze", "scapular", "adduction",
                                                 "pulse", "behind", "raise"]),
              let rHip = body.head["femur.r"], let lHip = body.head["femur.l"], let rKnee = body.head["shin.r"],
              let rAnkle = body.head["foot.r"] else { return nil }
        self.body = body
        let thigh = (rKnee - rHip).length, shin = (rAnkle - rKnee).length
        // Thighs level and shins upright: the hips sit as high as the knees.
        let hip = V(0, 0, body.ankleHeight + shin)
        self.hip = hip
        let out = abs(lHip.x - rHip.x) / 2 + 0.04
        ankles = ["r": V(-out, -thigh + 0.01, body.ankleHeight), "l": V(out, -thigh + 0.01, body.ankleHeight)]
        let near = -(thigh - 0.14), far = 0.85
        fixed = PostureStaging.flatBench(from: near, to: far, top: hip.z - MachineFit.seat, posts: [near + 0.14, far - 0.14])
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let joints = ["r", "l"].compactMap { rel["femur.\($0)"] }
        let mid = joints.reduce(V(0, 0, 0), +) * (1 / Double(max(1, joints.count)))
        let root = hip - mid
        var h = body.place(g, root: root)
        for s in ["r", "l"] {
            guard let ankle = ankles[s] else { continue }
            body.plant(s, ankle: ankle, foot: .identity, pole: V(0, -0.3, 1), &g, h)
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), [])
    }
}

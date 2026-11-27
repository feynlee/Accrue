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
        // The body balances with the bar somewhere under the shoulders, and does not shift as
        // the bar comes up.
        var h = body.stand(&g, on: lifter.feet, knee: pose.angles["kneeFlex"] ?? 0, kneeTurn: lifter.kneeTurn,
                           load: (mid + V(0, 0, -0.7 * reach), Self.mass), sitBack: 0.3)
        let root = h["pelvis"] ?? V(0, 0, 0)
        let thorax = g["thorax"] ?? .identity
        let rods = lifter.rods(g, h)

        // From hanging under the shoulders, clear of the knees, to the lower ribs.
        let low = lifter.hang(g, h, back: 0)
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

    static let kneePad = 0.055, padThick = 0.07
    /// Where the dumbbell's handle ends at the squeeze, from the joint at the bottom of the rib
    /// cage in the rib cage's axes: beside the lower ribs, a little toward the hip.
    static let besideRibs = V(-0.2, -0.04, -0.08)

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
              let grip = body.grip("r", radius: LegWeights.dumbbellGrip), let hand = body.flatHand("l", spread: 1.2),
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
        let want = benchTop + hand.wristLift + body.armSpan("l", bend: 6)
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
        let root = knee + V(0, 0, thigh) - (rel["femur.l"] ?? V(0, 0, 0))
        var h = body.place(g, root: root)
        // The left shin along the bench, the right foot flat on the floor.
        body.plant("l", ankle: knee + V(0, shin * 0.995, 0.01), foot: kneelFoot, pole: V(0, -1, -1), &g, h)
        body.plant("r", ankle: ankle, foot: footTurn, pole: V(-0.3, -1, 0.2), &g, h)
        h = body.place(g, root: root)
        let thorax = g["thorax"] ?? .identity
        // The free hand flat on the bench, fingers forward, elbow all but straight.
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

/// A renegade row: a high plank on two dumbbells set on the floor under the shoulders, feet
/// wide, the body in a line from heels to head. The left arm stays straight on its dumbbell;
/// the right rows its dumbbell from the floor to beside the lower ribs, elbow close to the side.
struct RenegadeRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// The dumbbell handle's height when its heads stand on the floor.
    static let handle = 0.06
    /// Where the rowed dumbbell's handle ends, from the joint at the bottom of the rib cage in
    /// the rib cage's axes: beside the lower ribs.
    static let besideRibs = V(-0.2, -0.06, -0.06)

    let body: Body3D
    let line: ProneLine
    let grips: [String: HandGrip]
    let progress: PullProgress
    let height: Double
    /// The middle of each dumbbell's handle as it stands on the floor.
    let spots: [String: V]
    let kinds: [PropKind] = [.dumbbell]
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "renegade", guide.equipment == "dumbbell",
              LegLoad.words(guide).isSubset(of: ["dumbbell", "renegade", "row"]),
              let first = guide.keyframes.first?.pose,
              let r = body.grip("r", radius: LegWeights.dumbbellGrip), let l = body.grip("l", radius: LegWeights.dumbbellGrip)
        else { return nil }
        self.body = body
        grips = ["r": r, "l": l]
        progress = PullProgress(guide.keyframes)
        let line = ProneLine(body: body, onKnees: false)
        self.line = line
        // Arms straight down from the shoulders onto the handles.
        height = Self.handle + body.reach("r", r, bend: 2)
        let h = line.place(first, shoulders: height).h
        var spots: [String: V] = [:]
        for s in ["r", "l"] {
            guard let shoulder = h["humerus.\(s)"] else { return nil }
            spots[s] = V(shoulder.x, shoulder.y, Self.handle)
        }
        self.spots = spots
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var (g, h) = line.place(pose, shoulders: height)
        let thorax = g["thorax"] ?? .identity
        var hands = spots
        if let ribs = h["thorax"], let floor = spots["r"] {
            hands["r"] = mix(floor, ribs + thorax * Self.besideRibs, progress(pose))
        }
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let grip = grips[s], let at = hands[s] else { continue }
            // The support arm's elbow points back toward the feet; the rowing elbow up past the back.
            let pole = s == "r" && progress(pose) > 0.01 ? thorax * V(-0.15, 1, -0.3) : V(-m * 0.2, 1, 0.2)
            body.hold(s, grip, at: at, across: V(0, 1, 0), pole: pole, &g, h)
        }
        h = line.settle(g)
        var props: [PropPiece] = []
        for s in ["r", "l"] {
            if let at = hands[s] { props += LegWeights.dumbbell(at, along: V(0, 1, 0)) }
        }
        return (body.made(g, h, floor: 0), props)
    }
}

// MARK: - Inverted row

/// An inverted row under a bar set in a rack at about waist height: heels on the floor, the
/// body straight from heels to head and turning about the heels. At the hang the arms are
/// straight and the chest is right under the bar; the pull brings the middle of the chest up
/// to the hands.
struct InvertedRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    static let barRadius = 0.014

    let body: Body3D
    let grips: [String: HandGrip]
    let half: Double
    let palmsUp: Bool
    /// The middle of the bar.
    let bar: V
    /// The body's tilt above the floor at the hang and at the top, in degrees.
    let hangTilt: Double, topTilt: Double
    /// Where the bar meets the chest at the top: down the trunk from the joint at the base of
    /// the neck toward the bottom of the rib cage, and out in front of that line.
    static let chestDown = 0.55, chestFront = 0.145
    let kinds: [PropKind] = [.barbell]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "inverted", guide.equipment == nil else { return nil }
        let words = LegLoad.words(guide)
        guard words.contains("inverted"),
              words.isSubset(of: ["inverted", "row", "underhand", "supinated", "grip", "back", "wide", "high", "bar"]) else { return nil }
        palmsUp = !words.isDisjoint(with: ["underhand", "supinated"])
        half = words.contains("wide") ? 0.36 : palmsUp ? 0.2 : 0.25
        let square = palmsUp ? 0.3 : 0.5
        guard let r = body.grip("r", radius: Self.barRadius, square: square),
              let l = body.grip("l", radius: Self.barRadius, square: square),
              let first = guide.keyframes.first?.pose else { return nil }
        self.body = body
        grips = ["r": r, "l": l]
        // About waist height; a high bar leaves the body more upright.
        let height = words.contains("high") ? 1.2 : 0.95
        // The bar sits where the middle of the chest meets it at the top: at the squeeze's
        // body line, the tilt at which that point of the chest is at the bar's height.
        let top = guide.keyframes.max { ($0.pose.angles["elbowFlex"] ?? 0) < ($1.pose.angles["elbowFlex"] ?? 0) }?.pose ?? first
        var low = 2.0, high = 85.0
        for _ in 0..<30 {
            let mid = (low + high) / 2
            if Self.chest(body, top, tilt: mid).z < height { low = mid } else { high = mid }
        }
        topTilt = (low + high) / 2
        bar = Self.chest(body, top, tilt: topTilt)
        // At the hang the arms are straight and lean from the shoulders toward the feet.
        hangTilt = Self.tilt(body, first, bar: bar, half: half, grip: r, bend: 4, upTo: topTilt)

        // A squat rack's two uprights with hooks, and an empty bar on them.
        var p: [PropPiece] = []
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
        fixed = p
    }

    /// The straight body tilted `tilt` degrees up from the floor about its heels, face up.
    static func lie(_ body: Body3D, _ pose: JointPose, tilt: Double) -> (g: [String: Body3D.M], h: [String: Body3D.V]) {
        var pose = pose
        pose.angles["trunk"] = -(90 - tilt)
        let g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        // The back of each heel rests on the floor.
        let heelRest = V(0, 0.05, -(body.ankleHeight - 0.012))
        let heels = ["r", "l"].compactMap { s in rel["foot.\(s)"].map { $0 + (g["foot.\(s)"] ?? .identity) * heelRest } }
        let mid = heels.reduce(V(0, 0, 0), +) * (1 / Double(max(1, heels.count)))
        let h = body.place(g, root: V(0, 0, 0) - mid)
        return (g, h)
    }

    /// The point of the chest the bar touches at the top, for the body tilted `tilt` degrees.
    static func chest(_ body: Body3D, _ pose: JointPose, tilt: Double) -> V {
        let (g, h) = lie(body, pose, tilt: tilt)
        let neck = h["neck"] ?? V(0, 0, 0), ribs = h["thorax"] ?? neck
        return neck + (ribs - neck) * chestDown + (g["thorax"] ?? .identity) * Body3D.forward * chestFront
    }

    /// The tilt, at most `upTo`, at which the shoulders are the arms' length at `bend` from the
    /// bar: the body comes up about the heels as the elbows bend.
    static func tilt(_ body: Body3D, _ pose: JointPose, bar: V, half: Double, grip: HandGrip, bend: Double,
                     upTo: Double) -> Double {
        let lateral = half - abs(body.head["humerus.r"]?.x ?? 0.18)
        let arm = body.reach("r", grip, bend: bend)
        let need = max(0.05, arm * arm - lateral * lateral).squareRoot()
        func gap(_ tilt: Double) -> Double {
            let h = lie(body, pose, tilt: tilt).h
            let mid = ((h["humerus.r"] ?? V(0, 0, 0)) + (h["humerus.l"] ?? V(0, 0, 0))) * 0.5
            return (V(0, mid.y, mid.z) - bar).length - need
        }
        if gap(upTo) >= 0 { return upTo }
        var low = 2.0, high = upTo
        for _ in 0..<30 {
            let mid = (low + high) / 2
            if gap(mid) > 0 { low = mid } else { high = mid }
        }
        return (low + high) / 2
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let bend = max(4, pose.angles["elbowFlex"] ?? 4)
        guard let grip = grips["r"] else { return (body.made(body.rotations(pose), body.heads(body.rotations(pose)), floor: 0), []) }
        // Tilt up from the hang until the shoulders are the arms' bent length from the bar,
        // never past the top, where the chest meets the bar.
        let tilt = Self.tilt(body, pose, bar: bar, half: half, grip: grip, bend: bend, upTo: topTilt)
        var (g, h) = Self.lie(body, pose, tilt: tilt)
        let thorax = g["thorax"] ?? .identity
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let grip = grips[s] else { continue }
            let pole = palmsUp ? thorax * V(-m * 0.3, 1, -0.7) : thorax * V(-m * 0.9, 1, -0.5)
            body.hold(s, grip, at: bar + V(-m * half, 0, 0), across: V(palmsUp ? m : -m, 0, 0), pole: pole, &g, h)
        }
        h = body.place(g, root: h["pelvis"] ?? V(0, 0, 0))
        return (body.made(g, h, floor: 0), [])
    }
}

// MARK: - Standing band and one-arm cable row

/// Standing tall and rowing toward a band tied to a post in front at chest height (lower for a
/// low row), or one arm toward a cable pulley set at hand height on a mast (higher or lower for
/// the scapular rows, where the arm stays straight). Both hands on
/// handles, or the right hand alone while the left arm hangs. In a split stance the left foot
/// is forward. The feet stay flat, the hands go where the keyframes carry them, and the band or
/// cable runs straight from each handle to its anchor.
struct StandingRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    static let gripRadius = 0.015, halfHandle = 0.065
    /// How far in front of the hands at full reach the anchor is, and how far below the hands
    /// the band is tied for a low row.
    static let ahead = 0.9, lowDrop = 0.35
    /// How far above the hands the pulley is for a high scapular row.
    static let highRise = 0.5
    /// A split stance: how far forward the left foot and back the right foot stand.
    static let split = (front: 0.32, back: 0.22)

    let body: Body3D
    let cable: Bool
    let grips: [String: HandGrip]
    let sides: [(String, Double)]
    let ankles: [String: V]
    /// The body on both knees, for a kneeling band row.
    let knelt: PostureStaging?
    /// Where the band is tied, or where the cable leaves the pulley's centre, for each hand.
    let ties: [String: V]
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let words = LegLoad.words(guide)
        let scapular = guide.subtypeID == "scapular-cable"
        // A band row on both knees comes under the seated keyframes, which sit tall too.
        let kneeling = guide.subtypeID == "seated" && guide.equipment == "band" && words.contains("kneeling")
        let one = guide.subtypeID == "standing-one-arm" || scapular || (kneeling && !words.isDisjoint(with: ["one", "single"]))
        let cable = guide.equipment == "cable-stack"
        guard guide.subtypeID == "standing" || one || kneeling, guide.equipment == "band" || (cable && one) else { return nil }
        guard words.contains("row"), scapular || kneeling || !words.isDisjoint(with: ["standing", "stance"]),
              words.isSubset(of: ["band", "resistance", "cable", "standing", "split", "stance", "row", "one", "single",
                                  "arm", "low", "high", "wide", "grip", "twist", "close", "neutral", "delt", "scapular",
                                  "kneeling", "horizontal"]),
              let first = guide.keyframes.first?.pose,
              let r = body.grip("r", radius: Self.gripRadius), let l = body.grip("l", radius: Self.gripRadius),
              let ar = body.head["foot.r"], let al = body.head["foot.l"] else { return nil }
        self.body = body
        self.cable = cable
        kinds = [cable ? .cable : .band]
        grips = ["r": r, "l": l]
        sides = one ? [("r", 1.0)] : [("r", 1.0), ("l", -1.0)]
        let split = words.contains("split")
        let ankles = ["r": V(ar.x, split ? Self.split.back : 0, body.ankleHeight),
                      "l": V(al.x, split ? -Self.split.front : 0, body.ankleHeight)]
        self.ankles = ankles
        if kneeling {
            guard let knelt = PostureStaging(guide, body, .kneel(half: false)) else { return nil }
            self.knelt = knelt
        } else {
            knelt = nil
        }
        // The anchor in front of the hands at full reach, in line with each hand.
        let stood = Self.place(first, body: body, ankles: ankles, knelt: knelt)
        var reach: [String: V] = [:]
        for (s, _) in sides { reach[s] = CardioSkiErgStaging.carried(s, stood.g, stood.h, grips) }
        guard let front = reach.values.map(\.y).min() else { return nil }
        // A low row from a lower anchor; a scapular row from a pulley set high or low.
        let drop = words.contains("low") ? Self.lowDrop : scapular && words.contains("high") ? -Self.highRise : 0
        let post = front - Self.ahead
        var t: [String: V] = [:]
        for (s, _) in sides {
            guard let at = reach[s] else { continue }
            t[s] = V(one ? at.x : at.x * 0.4, post, at.z - drop)
        }
        ties = t
        var p: [PropPiece] = []
        if cable, let pulley = t["r"] {
            let station = CableKit.mastStation(pulley: V(0, pulley.y, pulley.z), top: 2.2)
            p = CableKit.moved(station.pieces, turn: .identity, by: V(pulley.x, 0, 0))
        } else {
            let top = (t.values.map(\.z).max() ?? 1.2) + 0.5
            p = [Plan.box(V(0, post - 0.05, top / 2), (0.1, 0.1, top), .metal),
                 Plan.box(V(0, post - 0.05, 0.02), (0.5, 0.5, 0.04), .metal)]
            for tie in t.values { p.append(Plan.ball(tie, 0.02, .accent)) }
        }
        fixed = p + (knelt?.fixed ?? [])
    }

    /// The posed body standing on its fixed feet, as on the ski ergometer, but with the hips
    /// low enough for both legs to reach feet set one in front of the other.
    static func stand(_ pose: JointPose, body: Body3D, ankles: [String: V]) -> (g: [String: M], h: [String: V], root: V) {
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
            h = body.place(g, root: root)
            for s in ["r", "l"] {
                guard let ankle = ankles[s] else { continue }
                body.plant(s, ankle: ankle, foot: .identity, pole: V(0, -1, 0.3), &g, h)
            }
            h = body.place(g, root: root)
        }
        return (g, h, root)
    }

    /// The posed body standing on its fixed feet, or on both knees.
    static func place(_ pose: JointPose, body: Body3D, ankles: [String: V], knelt: PostureStaging?)
        -> (g: [String: M], h: [String: V], root: V) {
        if let knelt { return knelt.settle(pose) }
        return stand(pose, body: body, ankles: ankles)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var (g, h, root) = Self.place(pose, body: body, ankles: ankles, knelt: knelt)
        let thorax = g["thorax"] ?? .identity
        var p: [PropPiece] = []
        for (s, m) in sides {
            guard let grip = grips[s], let tie = ties[s], let shoulder = h["humerus.\(s)"],
                  let carried = CardioSkiErgStaging.carried(s, g, h, grips) else { continue }
            // The hand along the line the keyframes' arm points, as far out as their elbow bend
            // reaches: turning the hand to the handle must not bend or straighten the arm.
            let bend = pose.angles[s == "r" ? "elbowFlex" : "elbowFlexL"] ?? pose.angles["elbowFlex"] ?? 0
            let at = shoulder + (carried - shoulder).unit * body.reach(s, grip, bend: bend)
            // Palms facing: the handle stands upright across the band's or cable's line.
            let line = (tie - at).unit
            let across = (V(0, 0, 1) - line * line.z).unit
            body.hold(s, grip, at: at, across: across, pole: thorax * V(-m * 0.3, 1, -0.6), &g, h)
            let a = at - across * Self.halfHandle, b = at + across * Self.halfHandle
            p.append(Plan.rod(a, b, Self.gripRadius, .dark))
            let eye = at + line * 0.1
            for end in [a, b] { p.append(Plan.rod(end, eye, 0.005, cable ? .metal : .accent)) }
            if cable {
                p.append(Plan.ball(eye, 0.014, .metal))
                p.append(Plan.rod(eye, CableKit.rim(tie, from: eye, side: V(0, 0, 1)), CableKit.cable, .cable))
            } else {
                p.append(Plan.rod(eye, tie, 0.008, .accent))
            }
        }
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

    enum Load: Sendable { case cable, band, kettlebell, dumbbell, landmine }
    /// The staggered stance: how far forward the left foot and back the right foot stand, and
    /// the back knee's bend; the hips sit over the middle of the stance.
    static let stance = (front: 0.22, back: 0.16, backKnee: 10.0)
    /// How far down the thigh, from hip to knee, the free hand rests, and the thigh's half
    /// thickness there.
    static let onThigh = 0.75, thighSkin = 0.065
    /// How far a landmine's pivot is from the hand: most of a 2.2 m bar.
    static let mine = 1.9
    /// The low pulley's height, and how far in front of the hanging hand it is.
    static let pulley = (z: 0.25, ahead: 0.8)

    let body: Body3D
    let load: Load
    let grip: HandGrip
    let free: HandGrip
    let hand: HandPress
    let progress: PullProgress
    let ankles: [String: V]
    /// The middle of the rack's safety arm under the free hand, or nil for a hand on the thigh.
    let rail: V?
    let pulleyAt: V?
    /// From the landmine's pivot to the hand.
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
        case "landmine" where words.isSubset(of: bent.union(["landmine"])): load = .landmine
        case "dumbbell" where words.contains("kroc") || words.contains("rack"):
            guard words.isSubset(of: bent.union(["dumbbell", "kroc", "rack", "support"])) else { return nil }
            load = .dumbbell
            racked = true
        default: return nil
        }
        let radius = load == .kettlebell ? 0.012 : load == .dumbbell ? LegWeights.dumbbellGrip : load == .landmine ? 0.014 : 0.015
        guard words.contains("row"), let first = guide.keyframes.first?.pose,
              let grip = body.grip("r", radius: radius), let free = body.grip("l", radius: 0.02),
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
        case .landmine: kinds = [.landmine]
        }
        let ankles = ["r": V(ar.x, Self.stance.back, body.ankleHeight), "l": V(al.x, -Self.stance.front, body.ankleHeight)]
        self.ankles = ankles

        let stood = Self.stand(first, body: body, ankles: ankles)
        var p: [PropPiece] = []
        if racked, let shoulder = stood.h["humerus.l"] {
            // A rack's safety arm, running front to back under the free hand, on a post in front.
            let r = shoulder + V(0.01, -0.04, -body.reach("l", free, bend: 10))
            rail = r
            let post = V(r.x + 0.02, r.y - 0.4, 0)
            p.append(Plan.box(V(post.x, post.y, (r.z + 0.4) / 2), (0.08, 0.08, r.z + 0.4), .metal))
            p.append(Plan.box(V(post.x, post.y, 0.02), (0.5, 0.5, 0.04), .metal))
            p.append(Plan.rod(V(r.x, post.y, r.z), V(r.x, r.y + 0.15, r.z), 0.022, .metal))
        } else {
            rail = nil
        }
        if load == .landmine, let shoulder = stood.h["humerus.r"] {
            // The pivot on the floor in front, in line with the hand hanging under the shoulder,
            // a bar's length away. The bar is rigid, so the hand rises on an arc about the
            // pivot: toward the ribs, ending a little in front of them.
            let low = V(shoulder.x - 0.01, shoulder.y, shoulder.z - body.reach("r", grip, bend: 4))
            let z = 0.05
            let at = V(low.x, low.y - max(0.5, Self.mine * Self.mine - (low.z - z) * (low.z - z)).squareRoot(), z)
            pulleyAt = at
            mineLength = Self.mine
            p.append(Plan.box(V(at.x, at.y, 0.025), (0.25, 0.25, 0.05), .metal))
            p.append(Plan.ball(at, 0.04, .dark))
        } else if load == .cable, let shoulder = stood.h["humerus.r"] {
            let at = V(shoulder.x, shoulder.y - Self.pulley.ahead, Self.pulley.z)
            pulleyAt = at
            mineLength = 0
            let station = CableKit.mastStation(pulley: V(0, at.y, at.z), top: 2.2)
            p += CableKit.moved(station.pieces, turn: .identity, by: V(at.x, 0, 0))
        } else {
            pulleyAt = nil
            mineLength = 0
        }
        fixed = p
    }

    /// The posed body over the middle of the stance, its hips as high as the back leg reaches
    /// with the knee just soft; the front knee bends as far as it must to reach its foot.
    static func stand(_ pose: JointPose, body: Body3D, ankles: [String: V]) -> (g: [String: M], h: [String: V], root: V) {
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        guard let back = ankles["r"], let front = ankles["l"], let hip = rel["femur.r"], let rHip = body.head["femur.r"],
              let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"] else { return (g, rel, V(0, 0, 0)) }
        let leg = Body3D.span((rKnee - rHip).length, (rAnkle - rKnee).length, bend: Self.stance.backKnee)
        let y = (back.y + front.y) / 2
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
        var (g, h, root) = Self.stand(pose, body: body, ankles: ankles)
        let thorax = g["thorax"] ?? .identity
        // The free hand: on the front of the left thigh near the knee, fingers down the thigh,
        // or closed on the rack's safety arm.
        if let rail {
            body.hold("l", free, at: rail, across: V(0, 1, 0), pole: V(1, 0.2, 0), &g, h)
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
        let low = V(shoulder.x - 0.01, shoulder.y, shoulder.z - body.reach("r", grip, bend: 4))
        var high = low
        if let ribs = h["thorax"] { high = ribs + thorax * OneArmRowStaging.besideRibs }
        var at = mix(low, high, progress(pose))
        if load == .landmine, let pivot = pulleyAt {
            // A rigid bar: the hand rises as the keyframes carry it, on the arc about the pivot.
            let rise = min(at.z - pivot.z, mineLength * 0.9)
            let reach = (mineLength * mineLength - rise * rise - (at.x - pivot.x) * (at.x - pivot.x)).squareRoot()
            at = V(at.x, pivot.y + reach, pivot.z + rise)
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
            // The hand closes round the end of the bar, which runs forward and down to the
            // pivot. No plates are drawn: on a bar held at the end they would pass through the
            // trunk at the top, where the hand comes up under the chest.
            let along = (at - pivot).unit
            across = along
            p.append(Plan.rod(pivot, at + along * 0.05, 0.014, .metal))
            p.append(Plan.ball(at + along * 0.05, 0.02, .metal))
        } else if let anchor {
            // The handle square across its line, front to back.
            let line = (anchor - at).unit
            across = (V(0, 1, 0) - line * line.dot(V(0, 1, 0))).unit
            let a = at - across * 0.065, b = at + across * 0.065, eye = at + line * 0.1
            p.append(Plan.rod(a, b, 0.015, .dark))
            for end in [a, b] { p.append(Plan.rod(end, eye, 0.005, load == .cable ? .metal : .accent)) }
            p.append(Plan.rod(eye, anchor, load == .cable ? CableKit.cable : 0.008, load == .cable ? .cable : .accent))
        }
        // The elbow goes up past the back; with a landmine, whose bar keeps the hand forward,
        // it also points toward the hip so it stays close to the side.
        let pole = load == .landmine ? V(-0.05, 1, -0.9) : V(-0.15, 1, -0.25)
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
        guard guide.subtypeID == "scapular", guide.equipment == nil,
              LegLoad.words(guide).isSubset(of: ["seated", "sitting", "back", "mid", "elbow", "squeeze", "scapular", "adduction"]),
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

import Foundation

// MARK: - Hanging from a bar

/// The body hanging from a fixed bar by both hands, as PullUpStaging hangs it, for the other
/// grips: palms toward the face (a chin-up), palms facing each other on two handles, wide or
/// close hands, one hand each way (mixed). It pulls up until the chin is over the bar when the
/// keyframes bend the elbows, and just hangs with long arms when they do not (a dead hang, a
/// hanging leg raise). Keyframes that hold one bent-arm posture (a top hold) stay at the top.
/// It can also hang from two gymnastic rings, and add a band from the bar under the feet or a knee.
struct BarHangStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// Palms away from the face, toward it, or facing each other.
    enum Grip: Sendable { case over, under, neutral }
    /// What the hands hold: the fixed bar, or two rings on straps.
    enum Gear: Sendable { case bar, rings }
    /// Where an assistance band looped over the bar carries the body.
    enum Band: Sendable { case feet, knee }

    static let barRadius = PullUpStaging.barRadius
    /// How far the toes of the hanging body stay off the floor, at the least.
    static let toesClear = 0.1
    /// How far in front of the bar a hand holds a handle of the neutral grip.
    static let handleOut = 0.21
    /// How far the top of the chin comes over the top of the bar.
    static let chinOver = 0.03
    /// A pull whose lowest keyframe bends the elbows this far (degrees) or more is a top-half rep.
    static let halfStart = 45.0
    /// The rings: inner radius of the round, and how far above the hands the straps tie on.
    static let ringRadius = 0.09, strapTop = 0.75
    /// How far back of the rings the body may hang at the top, metres.
    static let ringLean = 0.16
    /// How much of a hold's bent arms count as the top of the pull.
    static let topBend = 90.0
    /// Less change of elbow bend than this (degrees) through the loop is no pull.
    static let stillBend = 30.0
    /// The elbow bend of a full pull's top, for drills that never bend the arms, in degrees.
    static let fullBend = 135.0
    /// The elbow bend of arms that hang long, in degrees.
    static let longArms = 5.0
    /// The bands from the floor to the belt: their anchors this far each side of the body.
    static let anchorOut = 0.4

    let body: Body3D
    let progress: PullProgress
    let grips: [String: HandGrip]
    let grip: Grip
    /// The left hand's grip: the same as the right, except in a mixed grip.
    let leftGrip: Grip
    let halfGrip: Double
    let loaded: Bool
    let gear: Gear
    let band: Band?
    /// Bands from the floor each side to a belt: they add load as the body rises.
    let resisted: Bool
    /// The pull's progress for keyframes that keep one elbow bend: 1 bent, 0 straight, else nil.
    let held: Double?
    /// The elbow bend (degrees) where the pull starts: the keyframes' least, or long arms.
    let bottom: Double
    let kinds: [PropKind]
    /// The pull-up's bar, or higher when this body would otherwise hang with its toes on the floor.
    private(set) var barHeight = PullUpStaging.barHeight
    private(set) var fixed: [PropPiece] = []

    /// How much farther behind the bar a close chin-up ends, metres.
    static let closeBack = 0.08

    init?(_ guide: HowToGuide, _ body: Body3D, grip: Grip, halfGrip: Double, left: Grip? = nil,
          gear: Gear = .bar, band: Band? = nil, resisted: Bool = false) {
        // A wide hand lies squarer across a straight bar than a narrow one. A handle or a ring
        // (neutral) and the bar of a close chin-up lie square across the palm: the forearm is
        // near upright below them, so any slant is a side bend of the wrist.
        func square(_ grip: Grip) -> Double {
            switch grip {
            case .neutral: return 1
            case .under: return halfGrip < 0.15 ? 1 : 0.3
            // Hands far out hold the bar at a slant in the palm, as in a wide press: the forearms lean out.
            case .over: return halfGrip > 0.33 ? body.slant(FreeWeightPressStaging.wideSlant, from: 0.6) : halfGrip > 0.15 ? 0.6 : 0.3
            }
        }
        let leftGrip = left ?? grip
        guard let r = body.grip("r", radius: Self.barRadius, square: square(grip)),
              let l = body.grip("l", radius: Self.barRadius, square: square(leftGrip)) else { return nil }
        self.body = body
        self.grip = grip
        self.leftGrip = leftGrip
        self.halfGrip = halfGrip
        self.gear = gear
        self.band = band
        self.resisted = resisted
        kinds = gear == .rings ? [.rings] : band != nil || resisted ? [.pullUpBar, .band] : [.pullUpBar]
        progress = PullProgress(guide.keyframes)
        let bends = guide.keyframes.map { $0.pose.angles["elbowFlex"] ?? 0 }
        // Keyframes whose elbows hardly bend hold one height: at the top when the arms are
        // bent (a top hold), hanging on long arms when they are straight (a hang, a scapular pull).
        if let low = bends.min(), let high = bends.max(), high - low < Self.stillBend {
            held = low >= Self.topBend ? 1 : 0
        } else {
            held = nil
        }
        // A pull that never straightens the arms (a top-half rep) is measured from long arms.
        // Shoulder blades that pull down with long arms ("Set") are not a part of the pull: the elbows stay straight.
        bottom = Self.longArms
        grips = ["r": r, "l": l]
        loaded = guide.equipment == "weighted" || guide.exerciseName.contains("weighted")
        // Hang the body from the pull-up's bar first; if its toes reach the floor at the lowest
        // posture (the longest arms), the bar goes up.
        if let first = guide.keyframes.min(by: { ($0.pose.angles["elbowFlex"] ?? 0) < ($1.pose.angles["elbowFlex"] ?? 0) })?.pose {
            let hung = frame(first).body
            let toes = ["r", "l"].compactMap { s -> Double? in
                guard let root = hung.heads["toes.\(s)"], let turn = hung.rotations["toes.\(s)"],
                      let a = body.head["toes.\(s)"], let b = body.tail["toes.\(s)"] else { return nil }
                return root[2] + (M(turn) * (b - a)).z
            }
            if let low = toes.min(), low < Self.toesClear { barHeight += Self.toesClear - low }
        }
        fixed = pieces()
    }

    /// The same bar and uprights as the pull-up's, with handles for the neutral grip; or, for
    /// rings, a higher beam with two straps down to the rings.
    func pieces() -> [PropPiece] {
        let z = barHeight
        if gear == .rings {
            let top = z + Self.strapTop
            var pieces = [Plan.rod(V(-0.66, 0, top), V(0.66, 0, top), 0.03, .metal)]
            for x in [-0.62, 0.62] {
                pieces.append(Plan.rod(V(x, 0, 0), V(x, 0, top + 0.04), 0.03, .metal))
                pieces.append(Plan.box(V(x, 0, 0.02), (0.09, 1.0, 0.04), .metal))
            }
            for x in [-halfGrip, halfGrip] {
                // The hand holds the bottom of the ring; the round stands square to the body's side.
                let centre = V(x, 0, z + Self.ringRadius)
                pieces += Plan.ring(centre, axis: V(1, 0, 0), radius: Self.ringRadius, .wood)
                pieces.append(Plan.rod(V(x, 0, z + 2 * Self.ringRadius), V(x, 0, top), 0.012, .dark))
            }
            return pieces
        }
        // With handles the bar stops at each handle: nothing crosses behind the head.
        var pieces = grip == .neutral
            ? [Plan.rod(V(-0.66, 0, z), V(-halfGrip, 0, z), Self.barRadius, .metal),
               Plan.rod(V(halfGrip, 0, z), V(0.66, 0, z), Self.barRadius, .metal)]
            : [Plan.rod(V(-0.66, 0, z), V(0.66, 0, z), Self.barRadius, .metal)]
        for x in [-0.62, 0.62] {
            pieces.append(Plan.rod(V(x, 0, 0), V(x, 0, z + 0.04), 0.03, .metal))
            pieces.append(Plan.box(V(x, 0, 0.02), (0.09, 1.0, 0.04), .metal))
        }
        if grip == .neutral {
            // Two handles out from the bar toward the front, with rubber where the hands go.
            for x in [-halfGrip, halfGrip] {
                let tip = V(x, -Self.handleOut - 0.1, z)
                pieces.append(Plan.rod(V(x, 0, z), tip, Self.barRadius - 0.003, .metal))
                pieces.append(Plan.rod(V(x, -Self.handleOut + 0.08, z), tip, Self.barRadius, .dark))
                pieces.append(Plan.ball(tip, Self.barRadius, .dark))
            }
        }
        return pieces
    }

    /// Where the hand of side `s` holds: the bar's (or the handle's) centre under the palm.
    func hold(_ s: String) -> V {
        V(s == "r" ? -halfGrip : halfGrip, grip == .neutral && gear == .bar ? -Self.handleOut : 0, barHeight)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = pose
        if band == .knee {
            // The right knee kneels in the band, the shin back and level; the left leg hangs.
            pose.angles["kneeFlex"] = max(pose.angles["kneeFlex"] ?? 0, 90)
            pose.angles["kneeFlexL"] = pose.angles["kneeFlexL"] ?? 0
            pose.angles["hipFlex"] = max(pose.angles["hipFlex"] ?? 0, 15)
        }
        var g = body.rotations(pose)
        let bend = pose.angles["elbowFlex"] ?? 0
        // A straight-arm drill still shows bent elbows (a mistake) as part of a pull.
        let top = held == 0 ? Self.fullBend : progress.high
        let u = held == 1 ? 1 : min(1, max(0, (bend - bottom) / max(1, top - bottom)))
        let rel = body.place(g, root: V(0, 0, 0))
        let thorax = g["thorax"] ?? .identity
        let z0 = barHeight, y0 = hold("r").y
        let shoulders = ["r", "l"].compactMap { rel["humerus.\($0)"] }
        let mid = shoulders.reduce(V(0, 0, 0), +) * (1 / Double(max(1, shoulders.count)))
        let neck = rel["neck"] ?? mid

        // The body's weight hangs under the hands (the arms are a tenth of it, halfway up).
        let weight = body.balance(g, rel)
        var y = y0 - (0.9 * weight.y + 0.05 * mid.y) / 0.95

        /// The height of the hips that leaves each elbow bent by `bend`.
        func hips(bend: Double, y: Double) -> Double {
            var sum = 0.0, n = 0.0
            for s in ["r", "l"] {
                guard let shoulder = rel["humerus.\(s)"], let grip = grips[s] else { continue }
                let reach = body.reach(s, grip, bend: bend)
                let dx = hold(s).x - shoulder.x, dy = y0 - (shoulder.y + y)
                sum += z0 - max(0, reach * reach - dx * dx - dy * dy).squareRoot() - shoulder.z
                n += 1
            }
            return n > 0 ? sum / n : 0
        }
        // At the top the chin is over the bar, as far as the arms can fold.
        let headTurn = g["head"] ?? thorax
        let chin = neck + headTurn * V(0, -0.114, 0.03)
        let want = z0 + Self.barRadius + Self.chinOver - chin.z
        let deepest = PullUpStaging.deepest
        let hang = hips(bend: 6, y: y)
        var z = hang + (min(want, hips(bend: deepest, y: y)) - hang) * u

        if grip != .neutral && gear == .bar {
            // The face passes behind the bar on the way up.
            let clear = Self.barRadius + 0.012
            for (forward, up) in PullUpStaging.face {
                let p = neck + headTurn * V(0, -forward, up)
                let dz = p.z + z - z0
                guard abs(dz) < clear else { continue }
                y = max(y, -p.y + (clear * clear - dz * dz).squareRoot())
            }
            // Arms that cannot fold far enough let the body lean back a touch instead.
            var lean = 0.0
            while lean < 0.05, hips(bend: deepest, y: y + lean) < want { lean += 0.005 }
            y += lean * u * u
            z = hang + (min(want, hips(bend: deepest, y: y)) - hang) * u
        } else if gear == .bar {
            // Handles: nothing passes in front of the face. The body moves forward or back
            // under the handles, as little as lets the arms bring the chin over them.
            var best = 0.0
            for k in 1...30 {
                for lean in [0.005 * Double(k), -0.005 * Double(k)] where hips(bend: deepest, y: y + best) < want {
                    if hips(bend: deepest, y: y + lean) > hips(bend: deepest, y: y + best) { best = lean }
                }
            }
            y += best * u * u
            z = hang + (min(want, hips(bend: deepest, y: y)) - hang) * u
        } else if gear == .rings {
            // Nothing passes in front of the face: the rings come down beside it, in front of
            // the shoulders, and the body hangs back behind them as far as the chin needs.
            var lean = 0.0
            while lean < Self.ringLean, hips(bend: deepest, y: y + lean) < want { lean += 0.005 }
            y += lean * u * u
            z = hang + (min(want, hips(bend: deepest, y: y)) - hang) * u
        }

        let closeChin = gear == .bar && grip == .under && leftGrip == .under && halfGrip < 0.15
        if closeChin {
            // The elbows pass in front of the ribs and come down beside them, so the body stays a
            // hand's breadth farther behind the bar.
            y += Self.closeBack * u * u
            z = hang + (min(want, hips(bend: deepest, y: y)) - hang) * u
        }

        if held == nil, progress.low >= Self.halfStart {
            // A pull that never straightens the arms (a top-half rep): each posture keeps its
            // own elbow bend, and the top still brings the chin over the bar.
            let top = progress.high
            let w = min(1, max(0, (bend - progress.low) / max(1, top - progress.low)))
            let high = min(want, hips(bend: deepest, y: y))
            z = hips(bend: bend, y: y) + (high - hips(bend: top, y: y)) * w
        }
        // Shrugged shoulders stay under the two handles: the chin comes down instead.
        if grip == .neutral, gear == .bar, let r = rel["humerus.r"], let l = rel["humerus.l"] { z = min(z, z0 - 0.065 - max(r.z, l.z)) }
        let root = V(0, y, z)
        var h = body.place(g, root: root)
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let hand = grips[s] else { continue }
            // Which way the bar runs under the hand from thumb to little finger, and where the
            // elbow goes: out to the side for palms away, in front for palms toward the face.
            let across: V, pole: V
            switch s == "r" ? grip : leftGrip {
            // Wide hands take the elbows out to the sides, under the hands.
            case .over: (across, pole) = (V(-m, 0, 0), thorax * (halfGrip > 0.33 ? V(-m * 1.6, -0.15, -1) : V(-m * 0.5, -0.15, -1)))
            case .under: (across, pole) = (V(m, 0, 0), thorax * V(closeChin ? 0 : -m * 0.12, -0.7, -1))
            case .neutral: (across, pole) = (V(0, -1, 0), thorax * V(-m * 0.2, -0.5, -1))
            }
            let clear = body.clearPole(s, at: hold(s), pole: pole, from: -0.003, g, h) { body.hold(s, hand, at: hold(s), across: across, pole: $0, &$1, h) }
            body.hold(s, hand, at: hold(s), across: across, pole: clear, &g, h)
        }
        h = body.place(g, root: root)
        var props = loaded ? BarHoldKit.beltPlate(body, g, h) : []
        if let band { props += bandPieces(band, g, h) }
        if resisted { props += floorBands(g, h) }
        return (body.made(g, h, floor: 0), props)
    }

    // MARK: The band

    /// Two bands, each from a kettlebell on the floor beside the body up to a belt at the hips:
    /// they stretch, and pull harder, as the body rises.
    func floorBands(_ g: [String: M], _ h: [String: V]) -> [PropPiece] {
        guard let pelvis = h["pelvis"] else { return [] }
        let turn = g["pelvis"] ?? .identity
        var p = BarHoldKit.belt(pelvis, turn)
        let rods = body.bulk(g, h, walls: false)
        for m in [-1.0, 1.0] {
            let bell = V(m * Self.anchorOut, 0.08, 0.11)
            p.append(Plan.ball(bell, 0.11, .dark))
            p += Plan.ring(bell + V(0, 0, 0.14), axis: V(0, 1, 0), radius: 0.05, .dark)
            let hip = pelvis + turn * V(m * 0.17, -0.02, 0.05)
            for dy in [-0.015, 0.015] {
                let path = Self.wrap(from: bell + V(0, dy, 0.19), to: hip + V(0, dy, 0), over: rods, clear: 0.016)
                for (a, b) in zip(path, path.dropFirst()) { p.append(Plan.rod(a, b, 0.009, .accent)) }
            }
        }
        return p
    }

    /// A band girth-hitched round the middle of the bar, its two strands down the front of the
    /// body to a loop under both feet (or the right knee). Each strand lies on the body where
    /// the straight line would go through it.
    func bandPieces(_ band: Band, _ g: [String: M], _ h: [String: V]) -> [PropPiece] {
        Self.bandPieces(band, body: body, barHeight: barHeight, g, h)
    }

    /// The band of `bandPieces` for any body hanging from (or over) a bar at `barHeight`.
    /// `at` is where the band hitches round the bar (the middle of the bar by default), and
    /// `axis` the way the bar runs there.
    static func bandPieces(_ band: Band, body: Body3D, barHeight: Double, _ g: [String: M], _ h: [String: V],
                           at: V? = nil, axis: V = V(1, 0, 0)) -> [PropPiece] {
        let z = barHeight, width = 0.012
        let hitch = at ?? V(0, 0, z)
        var pieces = Plan.ring(hitch, axis: axis, radius: Self.barRadius + 0.012, .accent)
        // Where the loop carries the body, on the outside of each side of it.
        var ends: [V] = []
        switch band {
        case .feet:
            for (s, m) in [("r", -1.0), ("l", 1.0)] {
                guard let ankle = h["foot.\(s)"], let toes = h["toes.\(s)"] else { return pieces }
                // Under the arch, below the sole.
                let arch = mix(ankle, toes, 0.5)
                ends.append(V(arch.x + m * 0.05, arch.y, min(ankle.z, toes.z) - 0.045))
            }
        case .knee:
            guard let knee = h["shin.r"], let ankle = h["foot.r"] else { return pieces }
            // Just below the knee, under the shin.
            let under = mix(knee, ankle, 0.2) - V(0, 0, 0.055)
            ends = [under + V(-0.06, 0, 0), under + V(0.06, 0, 0)]
        }
        let rods = body.bulk(g, h, walls: false)
        for (i, end) in ends.enumerated() {
            let side = axis.cross(V(0, 0, 1)).unit
            let top = hitch + axis.unit * (i == 0 ? -0.015 : 0.015) + side * (Self.barRadius + width) * (side.y > 0 ? -1 : 1)
            let path = wrap(from: top, to: end, over: rods, clear: width + 0.004)
            for (a, b) in zip(path, path.dropFirst()) { pieces.append(Plan.rod(a, b, width, .accent)) }
        }
        pieces.append(Plan.rod(ends[0], ends[1], width, .accent))
        return pieces
    }

    /// A straight strand from `a` to `b`, pushed forward (to -y) out of the body's rods where it
    /// would go through them, as points along it.
    static func wrap(from a: V, to b: V, over rods: [BulkRod], clear: Double) -> [V] {
        let n = 24
        var points = (0...n).map { mix(a, b, Double($0) / Double(n)) }
        for i in 1..<n {
            var p = points[i]
            for _ in 0..<3 {
                for rod in rods {
                    let (_, t) = Body3D.nearest(p, p, rod.a, rod.b)
                    let c = rod.a + (rod.b - rod.a) * t
                    let room = rod.ra + (rod.rb - rod.ra) * t + clear
                    let dx = p.x - c.x, dz = p.z - c.z
                    let side = room * room - dx * dx - dz * dz
                    guard side > 0 else { continue }
                    p.y = min(p.y, c.y - side.squareRoot())
                }
            }
            points[i] = p
        }
        // A stretched band runs straight between the places it touches: keep only the points
        // on the front hull, along the strand (t) against depth (y).
        var hull: [Int] = []
        for i in points.indices {
            while hull.count >= 2 {
                let a = points[hull[hull.count - 2]], b = points[hull[hull.count - 1]], c = points[i]
                let ia = Double(hull[hull.count - 2]), ib = Double(hull[hull.count - 1]), ic = Double(i)
                // Drop b when it lies behind (larger y than) the line from a to c.
                if b.y >= a.y + (c.y - a.y) * (ib - ia) / (ic - ia) - 1e-9 { hull.removeLast() } else { break }
            }
            hull.append(i)
        }
        return hull.map { points[$0] }
    }
}

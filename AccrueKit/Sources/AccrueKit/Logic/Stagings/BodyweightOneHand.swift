import Foundation

// MARK: - Hangs and pulls on uneven holds

/// The pull-ups and hangs whose two hands do not do the same: one arm (the free hand at the
/// side, on the working wrist, or on a towel lower down), an archer or a side-to-side pull
/// (one arm bends more), a commando pull (the bar runs front to back over the head), and
/// hangs that change hands or hang from a finger board. The keyframes give the body's shape and
/// each arm's bend; HoldFit puts the body under the hands that hold, with its weight under them.
struct HangHoldStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan
    typealias Grip = BarHangStaging.Grip

    /// What the hands hold.
    enum Gear: Sendable, Equatable {
        /// The fixed bar.
        case bar
        /// Two rings on straps.
        case rings
        /// A finger board's rail, round as `radius`: a thin edge, or a broad sloper.
        case board(radius: Double)
        /// The fixed bar, running front to back over the head.
        case lengthwise
        /// A suspension trainer: two handles on straps from one anchor overhead, arms in a V.
        case handles
        /// A rope hanging straight down; the right hand above the left on it.
        case rope
    }

    /// Where the head passes the bar at the top.
    enum Neck: Sendable, Equatable {
        /// The face behind the bar: the chin or the chest comes to it.
        case front
        /// The head in front of the bar: the bar comes behind the neck.
        case behind
        /// Each posture by its neck: a head bent forward goes in front of the bar.
        case either
    }

    /// Which hands hold, and where the other one goes.
    enum Hands: Sendable {
        /// Both hands, at `halfGrip` each side.
        case both
        /// The right hand alone, over the middle of the body; the left hangs as its keyframe
        /// puts it.
        case right
        /// The right hand on the bar; the left holds the right forearm just below the wrist.
        case wrist
        /// The right hand on the bar; the left on a towel over the bar, lower down.
        case towel
        /// Each hand holds when its keyframe raises the arm, and hangs free when it does not.
        case either
    }

    static let barRadius = PullUpStaging.barRadius
    /// How far the body turns toward the pulling arm at the top of a one-arm pull (palm away, palm
    /// toward the face) and of a pull with the other hand on a towel, degrees.
    static let overTurn = 60.0, underTurn = 75.0, towelTurn = 30.0
    /// How far under the hand the elbow of the towel arm is, metres.
    static let elbowDrop = 0.15
    /// How far below the bar the hand holds the towel: eye level of the hanging body, or lower.
    static let towelDrop = 0.4
    /// The towel hangs over the bar this far to the left of the bar hand, clear of the arm.
    static let towelOut = 0.42
    /// A raised arm holds: keyframe shoulder flexion at least this, degrees.
    static let raised = 110.0
    /// In a hang that changes hands, an arm raised less than this (degrees) is on its way down.
    static let hanging = 160.0
    /// A free arm raised more than this (degrees) is on its way to the bar.
    static let leaving = 30.0
    /// An arm bent less than this (degrees) while the other bends far more only helps.
    static let helpBend = 25.0
    /// A neck bent forward this far (degrees) takes the head in front of the bar.
    static let headForward = 15.0
    /// In a side-to-side pull the body goes this far toward the pulling hand, metres.
    static let sideShift = 0.13
    /// The band of a one-arm pull hitches round the bar this far beside the middle of the hand, metres.
    static let bandBeside = 0.09
    /// The arms' bends differ by this much (degrees) when it is all the way there.
    static let sideBend = 60.0
    /// The bottom of the breastbone on the skin, at rest: what a sternum pull brings to the bar.
    static let sternum = V(0, -0.133, 1.2)
    /// On a rope, the left hand holds this far under the right.
    static let ropeGap = 0.17
    static let ropeRadius = 0.019
    /// The straps of a suspension trainer meet this far over the handles.
    static let strapRise = 1.0

    let body: Body3D
    let gear: Gear
    let hands: Hands
    let grip: Grip
    let halfGrip: Double
    let band: BarHangStaging.Band?
    let neck: Neck
    /// The body goes over to the hand of the arm that bends more; the other arm bends as it must.
    let sideways: Bool
    /// The top brings the bottom of the breastbone to the bar, not the chin over it.
    let chest: Bool
    let loaded: Bool
    let kinds: [PropKind]
    let grips: [String: HandGrip]
    /// The hand round a towel or a forearm.
    let soft: HandGrip?
    /// The most the working elbows bend in the keyframes: the top of the pull.
    let end: Double
    private(set) var barHeight = PullUpStaging.barHeight
    private(set) var fixed: [PropPiece] = []
    /// The extra lean back at the top, degrees.
    private(set) var topLean = 0.0

    init?(_ guide: HowToGuide, _ body: Body3D, gear: Gear = .bar, hands: Hands, grip: Grip = .over,
          halfGrip: Double = 0.3, band: BarHangStaging.Band? = nil, neck: Neck = .front,
          sideways: Bool = false, chest: Bool = false) {
        let radius: Double
        switch gear {
        case .board(let r): radius = r
        case .rope: radius = Self.ropeRadius
        default: radius = Self.barRadius
        }
        // How square the bar lies across the palm (1), or slanted from the first finger to the
        // heel of the hand (less). The value keeps the wrist near straight on its forearm.
        let square: Double
        switch (gear, hands, grip) {
        case (.rope, _, _): square = -1.45  // the top hand; the lower one below
        case (.rings, _, _): square = 0.9
        case (.bar, .towel, .under): square = 1
        case (.bar, .towel, _): square = -0.3
        case (.bar, .right, .under), (.bar, .wrist, .under), (_, _, .neutral): square = 1
        case (_, _, .under): square = chest ? 0.9 : 0.3
        default: square = sideways ? body.slant(3, from: 0.6)
            : neck != .front && halfGrip > 0.35 ? body.slant(FreeWeightPressStaging.wideSlant, from: 0.6) : halfGrip > 0.15 ? 0.6 : 0.3
        }
        guard let r = body.grip("r", radius: radius, square: square),
              let l = body.grip("l", radius: radius, square: gear == .rope ? -1 : square) else { return nil }
        self.body = body
        self.gear = gear
        self.hands = hands
        self.grip = grip
        self.halfGrip = halfGrip
        self.band = band
        self.neck = neck
        self.sideways = sideways
        self.chest = chest
        grips = ["r": r, "l": l]
        soft = body.grip("l", radius: hands == .towel ? 0.022 : 0.032, square: hands == .towel ? 0.85 : 0.3)
        end = guide.keyframes.map { key in
            let bends = BarHoldKit.bends(key.pose)
            return hands == .both || hands == .either ? max(bends["r"] ?? 0, bends["l"] ?? 0) : bends["r"] ?? 0
        }.max() ?? 0
        loaded = guide.equipment == "weighted" || guide.exerciseName.contains("weighted")
        switch gear {
        case .rings: kinds = band != nil ? [.rings, .band] : [.rings]
        case .handles: kinds = [.suspension]
        default: kinds = band != nil ? [.pullUpBar, .band] : [.pullUpBar]
        }
        var low = Double.infinity
        for key in guide.keyframes { low = min(low, BarHoldKit.toes(body, frame(key.pose).body)) }
        if low < BarHangStaging.toesClear { barHeight += BarHangStaging.toesClear - low }
        // When the arms alone cannot bring the chin over the bar, the body leans back a little
        // more at the top (up to 18 degrees), which lifts the chin.
        // The lean that every top posture (each keyframe with the whole chin target) needs.
        for key in guide.keyframes {
            let made = frame(key.pose, lean: 0)
            guard let want = made.want, made.share > 0.99, made.chin < want else { continue }
            var lean = 0.0
            while lean < 18 {
                lean += 3
                if frame(key.pose, lean: lean).chin >= want { break }
            }
            topLean = max(topLean, lean)
        }
        fixed = pieces()
    }

    // MARK: Equipment

    func pieces() -> [PropPiece] {
        let z = barHeight
        switch gear {
        case .bar:
            var p = BarHoldKit.bar(z: z, post: post)
            if hands == .towel { p += towel() }
            return p
        case .lengthwise:
            var p = [Plan.rod(V(0, -0.66, z), V(0, 0.66, z), Self.barRadius, .metal)]
            for y in [-0.62, 0.62] {
                p.append(Plan.rod(V(0, y, 0), V(0, y, z + 0.04), 0.03, .metal))
                p.append(Plan.box(V(0, y, 0.02), (1.0, 0.09, 0.04), .metal))
            }
            return p
        case .rings:
            let top = z + BarHangStaging.strapTop, rr = BarHangStaging.ringRadius
            var p = [Plan.rod(V(-post - 0.04, 0, top), V(post + 0.04, 0, top), 0.03, .metal)]
            for x in [-post, post] {
                p.append(Plan.rod(V(x, 0, 0), V(x, 0, top + 0.04), 0.03, .metal))
                p.append(Plan.box(V(x, 0, 0.02), (0.09, 1.0, 0.04), .metal))
            }
            for x in ringXs() {
                p += Plan.ring(V(x, 0, z + rr), axis: V(1, 0, 0), radius: rr, .wood)
                p.append(Plan.rod(V(x, 0, z + 2 * rr), V(x, 0, top), 0.012, .dark))
            }
            return p
        case .handles:
            // One anchor on a beam overhead; a strap from it down to each end of each handle.
            let top = z + Self.strapRise
            var p = [Plan.rod(V(-0.66, 0, top), V(0.66, 0, top), 0.03, .metal)]
            for x in [-0.62, 0.62] {
                p.append(Plan.rod(V(x, 0, 0), V(x, 0, top + 0.04), 0.03, .metal))
                p.append(Plan.box(V(x, 0, 0.02), (0.09, 1.0, 0.04), .metal))
            }
            let anchor = V(0, 0, top - 0.03)
            p.append(Plan.ball(anchor, 0.025, .dark))
            for s in ["r", "l"] {
                let c = barHold(s), half = 0.065
                let a = c + V(-half, 0, 0), b = c + V(half, 0, 0)
                p.append(Plan.rod(a, b, 0.017, .rubber))
                let apex = mix(c, anchor, 0.12)
                p.append(Plan.rod(a - V(0.01, 0, 0), apex, 0.006, .dark))
                p.append(Plan.rod(b + V(0.01, 0, 0), apex, 0.006, .dark))
                p.append(Plan.rod(apex, anchor, 0.012, .dark))
            }
            return p
        case .rope:
            // A rope from a beam overhead straight down to the floor.
            let top = z + 0.9
            var p = [Plan.rod(V(-0.66, 0, top), V(0.66, 0, top), 0.04, .metal)]
            for x in [-0.62, 0.62] {
                p.append(Plan.rod(V(x, 0, 0), V(x, 0, top + 0.04), 0.03, .metal))
                p.append(Plan.box(V(x, 0, 0.02), (0.09, 1.0, 0.04), .metal))
            }
            p.append(Plan.rod(V(0, 0, top), V(0, 0, 0.01), Self.ropeRadius, .wood))
            return p
        case .board(let radius):
            // A wooden rail along the front of a board, the board on a frame above it.
            var p = [Plan.rod(V(-0.32, 0, z), V(0.32, 0, z), radius, .wood)]
            let back = -radius - 0.03
            p.append(Plan.box(V(0, back - 0.02, z + 0.12), (0.7, 0.04, 0.3), .wood))
            p.append(Plan.box(V(0, (back - 0.02) / 2, z - radius * 0.3), (0.64, abs(back) + 0.02, radius * 1.2), .wood))
            for x in [-0.45, 0.45] {
                p.append(Plan.rod(V(x, back - 0.02, 0), V(x, back - 0.02, z + 0.3), 0.03, .metal))
                p.append(Plan.box(V(x, back - 0.02, 0.02), (0.09, 1.0, 0.04), .metal))
                p.append(Plan.rod(V(x, back - 0.02, z + 0.12), V(x * 0.75, back - 0.02, z + 0.12), 0.015, .metal))
            }
            return p
        }
    }

    /// The uprights are this far each side: farther out for very wide hands, so that the elbow of
    /// the pulling arm stays inside them.
    var post: Double { halfGrip > 0.42 ? 0.8 : 0.62 }

    /// The rings' places: one each side; with one hand, one ring over the body.
    func ringXs() -> [Double] {
        switch hands {
        case .right, .wrist, .towel: return [0]
        default: return [-halfGrip, halfGrip]
        }
    }

    /// A towel over the bar, both ends down to the left hand and a little past it.
    func towel() -> [PropPiece] {
        let z = barHeight, x = towelHold().x
        var p: [PropPiece] = []
        for y in [-0.022, 0.022] {
            let top = V(x, y, z), end = V(x, y * 0.4, z - Self.towelDrop - 0.16)
            p.append(Plan.box(mix(top, end, 0.5), (0.07, 0.008, (end - top).length), z: end - top, .pad))
        }
        p.append(Plan.rod(V(x - 0.035, 0, z), V(x + 0.035, 0, z), Self.barRadius + 0.006, .pad))
        return p
    }

    func towelHold() -> V { V(barHold("r").x + Self.towelOut, 0, barHeight - Self.towelDrop) }

    /// Where the hand of side `s` holds the gear (the centre under the palm).
    func barHold(_ s: String) -> V {
        let z = barHeight
        switch (gear, hands) {
        case (.lengthwise, _): return V(0, s == "r" ? -0.05 : 0.05, z)
        case (.rope, _): return V(0, 0, s == "r" ? z : z - Self.ropeGap)
        case (.rings, .right), (.rings, .wrist), (.rings, .towel): return V(0, 0, z)
        case (_, .right), (_, .wrist): return V(0, 0, z)
        case (_, .towel): return V(-Self.towelOut / 2, 0, z)
        default: return V(s == "r" ? -halfGrip : halfGrip, 0, z)
        }
    }

    /// The line the gear runs along under the hand, thumb side to little finger.
    func across(_ s: String) -> V {
        let m = s == "r" ? 1.0 : -1.0
        switch gear {
        case .rings: return V(0, -1, 0)
        case .lengthwise: return V(0, 1, 0)
        case .rope: return V(0, 0, -1)
        default: return grip == .under ? V(m, 0, 0) : grip == .neutral ? V(0, -1, 0) : V(-m, 0, 0)
        }
    }

    /// The holds of one posture: the hands that hold and where.
    func holds(_ pose: JointPose) -> [HoldFit.Hold] {
        func hold(_ s: String) -> HoldFit.Hold { HoldFit.Hold(side: s, at: barHold(s), across: across(s)) }
        switch hands {
        case .both: return [hold("r"), hold("l")]
        case .right, .wrist: return [hold("r")]
        case .towel: return [hold("r"), HoldFit.Hold(side: "l", at: towelHold(), across: V(0, 0, -1))]
        case .either:
            let flex = pose.angles["shoulderFlex"] ?? 0
            let up = ["r": flex, "l": pose.angles["shoulderFlexL"] ?? flex]
            let held = ["r", "l"].filter { (up[$0] ?? 0) >= Self.raised }.map(hold)
            return held.isEmpty ? [hold("r"), hold("l")] : held
        }
    }

    // MARK: The body

    /// The elbow's way for the towel arm: out behind the hand and at most a little under it, so that
    /// the forearm comes to the upright towel near level, as in a row, and the wrist stays straight.
    func towelElbow(_ grip: HandGrip, from shoulder: V, to hold: V) -> V {
        guard let top = body.head["humerus.l"], let joint = body.head["ulna.l"] else { return V(1, 0, -1) }
        let line = (hold - shoulder).unit, d = (hold - shoulder).length
        let upper = (joint - top).length, fore = body.reach("l", grip, bend: 0) - upper
        // The elbow goes round a circle of radius `r`, `along` from the shoulder toward the hand.
        let along = (upper * upper - fore * fore + d * d) / (2 * d)
        let r = max(0.01, upper * upper - along * along).squareRoot()
        let up = (V(0, 0, 1) - line * line.z).unit, back = up.cross(line).unit
        let want = hold.z - Self.elbowDrop - shoulder.z - line.z * along
        let rise = min(1, max(-1, want / max(0.01, r * up.z)))
        return up * rise + back * (1 - rise * rise).squareRoot()
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let lean = topLean > 0 ? frame(pose, lean: 0).share * topLean : 0
        let made = frame(pose, lean: lean)
        return (made.body, made.props)
    }

    func frame(_ pose: JointPose, lean: Double)
        -> (body: BodyFrame, props: [PropPiece], chin: Double, want: Double?, share: Double) {
        var pose = pose
        pose.angles["trunk"] = (pose.angles["trunk"] ?? 0) - lean
        var g = body.rotations(pose)
        let holds = holds(pose)
        let bends = BarHoldKit.bends(pose)
        if gear == .bar, holds.count == 1 || hands == .towel {
            // The body turns to the arm that pulls as that arm bends. The elbow then comes down in
            // front of the ribs with the forearm near upright, not across the chest.
            let most = hands == .towel ? Self.towelTurn : grip == .under ? Self.underTurn : Self.overTurn
            let turn = M.z(most * min(1, max(0, ((bends["r"] ?? 0) - 10) / 110)))
            for (bone, m) in g { g[bone] = turn * m }
        }
        var grips = self.grips
        if hands == .towel, let soft { grips["l"] = soft }
        // The weight hangs straight under one hand; under two, it lies under the line between them.
        let balance: [V]
        if holds.count == 1 {
            balance = [V(1, 0, 0), V(0, 1, 0)]
        } else {
            var line = holds[1].at - holds[0].at
            line.z = 0
            // Hands close together (a commando grip) hold the weight under them both ways.
            balance = line.length < 0.3 ? [V(1, 0, 0), V(0, 1, 0)] : [V(0, 0, 1).cross(line).unit]
        }
        // The face passes behind the bar or the rail; on a bar overhead from front to back,
        // the head goes to the side it leans to.
        var rods: [HoldFit.Rod] = []
        var away = V(0, 1, 0)
        let z = barHeight
        switch gear {
        case .bar:
            rods = [HoldFit.Rod(a: V(-0.66, 0, z), b: V(0.66, 0, z), radius: Self.barRadius)]
        case .board(let radius):
            rods = [HoldFit.Rod(a: V(-0.32, 0, z), b: V(0.32, 0, z), radius: radius)]
        case .lengthwise:
            rods = [HoldFit.Rod(a: V(0, -0.66, z), b: V(0, 0.66, z), radius: Self.barRadius)]
            let tilt = (pose.angles["trunkSide"] ?? 0) + (pose.angles["neckSide"] ?? 0)
            away = V(tilt < 0 ? 1 : -1, 0, 0)
        case .rope:
            rods = [HoldFit.Rod(a: V(0, 0, z + 0.9), b: V(0, 0, 0), radius: Self.ropeRadius)]
        case .rings, .handles:
            break
        }
        // A behind-the-neck pull keeps the body in front of the bar.
        let forward = (pose.angles["neck"] ?? 0) >= Self.headForward
        if neck == .behind || neck == .either && forward { away = V(0, -1, 0) }
        // An arm much straighter than the other only helps: the bent arm sets the height.
        var loose: Set<String> = []
        if holds.count == 2, let r = bends["r"], let l = bends["l"] {
            if r < Self.helpBend && l > r + 30 { loose.insert("r") }
            if l < Self.helpBend && r > l + 30 { loose.insert("l") }
        }
        // With a towel, the bar hand carries the weight, as in a one-arm pull; the towel hand
        // only goes to its place.
        let carrying = hands == .towel ? holds.filter { $0.side == "r" } : holds
        var centre: V?
        var ways = hands == .towel ? [V(1, 0, 0), V(0, 1, 0)] : balance
        if sideways, let r = bends["r"], let l = bends["l"], abs(r - l) > 1 {
            // The weight goes over toward the hand that pulls (the right hand is at -x).
            loose = [r > l ? "l" : "r"]
            centre = V((r > l ? -1 : 1) * Self.sideShift * min(1, abs(r - l) / Self.sideBend), 0, z)
            ways = [V(1, 0, 0), V(0, 1, 0)]
        }
        if case .either = hands, holds.count == 2 {
            // On the way to one hand the weight goes over to the hand that stays while the other arm comes down.
            let flex = pose.angles["shoulderFlex"] ?? 0
            let up = ["r": flex, "l": pose.angles["shoulderFlexL"] ?? flex]
            if let free = up.min(by: { $0.value < $1.value }), free.value < Self.hanging, let stay = holds.first(where: { $0.side != free.key }) {
                loose = [free.key]
                centre = V(stay.at.x * min(1, (Self.hanging - free.value) / (Self.hanging - Self.raised)), 0, z)
                ways = [V(1, 0, 0), V(0, 1, 0)]
            }
        }
        // The chin comes over the bar (or up to the hands on rings) at the top of the pull;
        // the face stays behind the bar and clear of the working fist. Not for a pull behind
        // the neck, a hang from a board, or a rope.
        var chin: HoldFit.Chin?
        var face = rods
        let behind = neck == .behind || neck == .either && forward
        switch gear {
        case .bar, .lengthwise, .rings, .handles:
            guard !behind, !chest else { break }
            let working = holds.filter { !loose.contains($0.side) && $0.at.z >= z - 0.01 }
            let bend = working.map { bends[$0.side] ?? 0 }.max() ?? 0
            let top = gear == .rings || gear == .handles ? z : z + Self.barRadius
            // On one ring the head is beside the strap and the chin comes level with the fist: higher, the
            // shoulder would jump up past the ring and the wrist would bend to the thumb.
            chin = HoldFit.Chin(top: top, over: gear == .rings && working.count == 1 ? -0.03 : 0.03, bend: bend, end: end)
            face += working.map(HoldFit.fist)
            if gear == .handles {
                // The strap above each handle.
                face += working.map { HoldFit.Rod(a: $0.at + V(0, 0, 0.05), b: $0.at + V(0, 0, 1), radius: 0.03) }
            }
            if gear == .rings {
                // The whole ring above the hand, and its strap.
                let r = BarHangStaging.ringRadius
                face += working.map { HoldFit.Rod(a: $0.at + V(0, -r, r), b: $0.at + V(0, r, r), radius: r + 0.02) }
                face += working.map { HoldFit.Rod(a: $0.at + V(0, 0, 2 * r), b: $0.at + V(0, 0, 1), radius: 0.03) }
            }
        default:
            break
        }
        // Near the top of a one-arm pull the head goes behind the bar and the working hand. On a
        // ring, whose strap is in the way, it goes beside the hand (to the free side).
        let top = (chin?.share ?? 0) > 0
        if top, carrying.count == 1, gear != .lengthwise, !behind {
            away = gear == .bar ? V(0, 1, 0) : V(0.95, 0.3, 0)
        }
        // Under a rope the whole body is behind it.
        var root = HoldFit.place(body, g, holds: carrying, grips: grips, bends: bends, balance: ways,
                                 rods: rods, away: away, loose: loose, centre: centre, hanging: true,
                                 face: top ? face : [], chin: chin, give: gear == .rope ? 0.3 : 0.12)
        if chest, let turn = g["thorax"], let rest = body.head["thorax"], let at = body.place(g, root: V(0, 0, 0))["thorax"] {
            // Over the last 40 degrees of bend the breastbone comes to the bar.
            let share = HoldFit.Chin(top: z, bend: bends.values.max() ?? 0, end: end).share
            let touch = V(0, 0, z) - (at + turn * (Self.sternum + V(0, -Self.barRadius, 0) - rest))
            root = mix(root, V(root.x, touch.y, touch.z), share)
        }
        var h = body.place(g, root: root)
        let thorax = g["thorax"] ?? .identity
        for hold in holds {
            guard let hand = grips[hold.side] else { continue }
            let m = hold.side == "r" ? 1.0 : -1.0
            let fallback: V
            switch gear {
            case .lengthwise: fallback = thorax * V(-m, -0.3, -0.7)
            case .rings, .handles: fallback = thorax * V(-m * 0.3, -0.5, -1)
            case .rope: fallback = thorax * V(-m * 0.6, -0.4, -1)
            default: fallback = grip == .under ? thorax * V(holds.count == 1 ? m * 0.4 : -m * 0.12, -0.7, -1) : thorax * V(-m * 0.5, -0.15, -1)
            }
            var pole = HoldFit.pole(hold.side, h, hold: hold.at, fallback: fallback)
            if hands == .towel, hold.side == "l", let shoulder = h["humerus.l"] {
                pole = towelElbow(hand, from: shoulder, to: hold.at)
            }
            // (On a bar from front to back the head and the arms pass it on opposite sides: the keyframe says where.)
            let clear = gear == .lengthwise ? pole : body.clearPole(hold.side, at: hold.at, pole: pole, g, h) {
                body.hold(hold.side, hand, at: hold.at, across: hold.across, pole: $0, &$1, h)
            }
            body.hold(hold.side, hand, at: hold.at, across: hold.across, pole: clear, &g, h)
        }
        if case .either = hands, holds.count == 1, let stay = holds.first {
            // The free hand goes to the bar and comes from it on a smooth way: more and more as the keyframes'
            // arm it follows comes up.
            let s = stay.side == "r" ? "l" : "r"
            let flex = pose.angles["shoulderFlex"] ?? 0, up = s == "r" ? flex : pose.angles["shoulderFlexL"] ?? flex
            let k = min(1, max(0, (up - Self.leaving) / (Self.raised - Self.leaving))), share = k * k * (3 - 2 * k)
            if share > 0, let hand = grips[s], let shoulder = h["humerus.\(s)"] {
                let to = HoldFit.Hold(side: s, at: barHold(s), across: across(s)), m = s == "r" ? 1.0 : -1.0
                let way = to.at - shoulder, reach = min(way.length, body.reach(s, hand, bend: 3))
                var t = g
                body.hold(s, hand, at: shoulder + way.unit * reach, across: to.across, pole: thorax * V(-m * 0.5, -0.15, -1), &t, h)
                for bone in g.keys where Body3D.isArm(bone, s) {
                    g[bone] = body.part(from: g[bone] ?? .identity, to: t[bone] ?? .identity, share: share)
                }
            }
        }
        h = body.place(g, root: root)
        if hands == .wrist, let soft, let wrist = h["hand.r"], let elbow = h["ulna.r"] {
            // The free hand round the working wrist, thumb up. Lower, its forearm would go through the chest.
            let along = (elbow - wrist).unit
            let at = wrist + along * 0.04
            body.hold("l", soft, at: at, across: along, pole: thorax * V(0.8, -1, -0.7), &g, h)
            h = body.place(g, root: root)
        }
        var props = loaded ? BarHoldKit.beltPlate(body, g, h) : []
        if let band {
            // Beside the one hand on a bar, on the side of the free arm.
            let at: V? = gear == .rings ? barHold("r") + V(0, 0, 2 * BarHangStaging.ringRadius + 0.05)
                : hands == .right ? barHold("r") + V(Self.bandBeside, 0, 0) : nil
            props += BarHangStaging.bandPieces(band, body: body, barHeight: barHeight, g, h, at: at,
                                               axis: gear == .rings ? V(0, 1, 0) : V(1, 0, 0))
        }
        return (body.made(g, h, floor: 0), props, HoldFit.chin(g, h)?.z ?? 0,
                chin.flatMap { $0.share > 0 ? $0.want : nil }, chin?.share ?? 0)
    }
}

import Foundation

// MARK: - Pulls with the feet down

/// The pull-ups that keep the feet on something: sitting on the floor under a low bar (heels
/// on the floor, or up on a box), squatting under a chest-high bar, toes on a box under the
/// bar (both feet, or one), and the jumping pull-up (standing under the bar, feet off the floor
/// at the top). The feet stay where they are; the hands stay on the bar; the body turns about
/// the feet as the arms bend as far as each keyframe asks.
struct FeetDownStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan
    typealias Grip = BarHangStaging.Grip

    enum Feet: Sendable, Equatable {
        /// Sitting on the floor, legs out in front, heels on the floor.
        case seated
        /// Sitting on the floor, heels up on a box in front.
        case raised
        /// Squatting under a chest-high bar, feet flat a little in front of it.
        case squat
        /// The toes of both feet on a box under the bar.
        case box
        /// The right toes on a box under the bar; the left leg hangs.
        case boxOneLeg
        /// Sitting on the floor, knees bent, feet flat in front of the hips.
        case bent
        /// Standing on the floor under the bar; the feet leave the floor in the top half.
        case jump
    }

    /// What the hands hold.
    enum Rig: Sendable, Equatable {
        /// A low bar across, on two uprights.
        case bar
        /// A low bar front to back over the head.
        case lengthwise
        /// The handles of a suspension trainer, on straps from one anchor overhead.
        case handles
        /// Two rings on straps.
        case rings
        /// A wooden bar laid across the tops of two chair backs.
        case chairs
    }

    static let barRadius = PullUpStaging.barRadius
    /// In a jumping pull, the feet are off the floor once the elbows bend this far, degrees.
    static let airborne = 60.0
    /// Seated on the floor, how far in front of the shoulders the bar is, metres.
    static let seatedAhead = 0.35, raisedAhead = 0.15
    /// At the top the hips may straighten by this part of their bend, before the elbows bend more.
    static let openHips = 0.3
    /// A leg that is as good as straight: the hip to ankle distance as a part of the leg's length.
    static let longLeg = 0.98
    /// Feet flat under a bar: how far the ankles are in front of the hands, metres, in a squat
    /// and seated with bent knees; and how far each foot is out from the middle.
    static let squatAhead = 0.28, bentAhead = 0.42, footOut = 0.12
    /// On a box: the balls of the feet are this far in front of the hands, metres; the feet are
    /// flat with the knees bent, and the heels come up this far with the legs long, degrees.
    static let boxAhead = 0.36, heelUp = (low: 2.0, top: 50.0)
    /// The skin of a sole that stands flat is this far under the floor's level, metres.
    static let soleSink = 0.008
    /// The box is a plyo box on its middle side (24 inches); the bar is at the height that fits it.
    static let boxHeight = 0.61

    let body: Body3D
    let feet: Feet
    let grip: Grip
    let halfGrip: Double
    let rig: Rig
    var lengthwise: Bool { rig == .lengthwise }
    let grips: [String: HandGrip]
    let kinds: [PropKind]
    /// The middle of the bar, and where the feet touch their support.
    private(set) var bar = V(0, 0, PullUpStaging.barHeight)
    private(set) var contact = V(0, 0, 0)
    private(set) var support = 0.0
    /// Where the pelvis is in the lowest posture: where the fit starts.
    private(set) var start = V(0, 0, 0)
    private(set) var fixed: [PropPiece] = []
    /// The most the elbows bend in the keyframes: the top of the pull.
    private(set) var end = 0.0
    /// The feet stay on the box or the floor, and the legs fold as the pull asks: the body hangs
    /// from the hands as in any pull-up, and the legs are fitted to the feet.
    var fitted: Bool { feet == .box || feet == .boxOneLeg || feet == .squat || feet == .bent }

    init?(_ guide: HowToGuide, _ body: Body3D, feet: Feet, grip: Grip = .over, halfGrip: Double = 0.3,
          lengthwise: Bool = false, rig: Rig = .bar) {
        // A close grip with the palms to the face lies square across the palm, as in a close chin-up,
        // and so does a ring: the forearm leans out from the hand.
        let square = grip == .neutral ? (rig == .rings ? 0.6 : 0.0) : grip == .under ? (halfGrip < 0.15 ? body.slant(FreeWeightPressStaging.wideSlant, from: 1) : 0.3)
            : halfGrip > 0.33 ? body.slant(FreeWeightPressStaging.wideSlant, from: 0.6) : halfGrip > 0.15 ? 0.6 : 0.3
        guard let r = body.grip("r", radius: Self.barRadius, square: square),
              let l = body.grip("l", radius: Self.barRadius, square: square),
              let first = guide.keyframes.min(by: { ($0.pose.angles["elbowFlex"] ?? 0) < ($1.pose.angles["elbowFlex"] ?? 0) })
        else { return nil }
        self.body = body
        self.feet = feet
        self.grip = grip
        self.halfGrip = halfGrip
        self.rig = lengthwise ? .lengthwise : rig
        grips = ["r": r, "l": l]
        let gear: PropKind = rig == .handles ? .suspension : rig == .rings ? .rings : rig == .chairs ? .dowel : .pullUpBar
        switch feet {
        case .raised, .box, .boxOneLeg: kinds = [gear, .box]
        default: kinds = [gear]
        }
        end = guide.keyframes.map { BarHoldKit.bends($0.pose).values.max() ?? 0 }.max() ?? 0
        // The lowest posture (the longest arms) sets the bar and the support.
        let pose = first.pose
        let g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let bend = BarHoldKit.bends(pose)
        let shoulders = ["r", "l"].compactMap { rel["humerus.\($0)"] }
        let mid = shoulders.reduce(V(0, 0, 0), +) * 0.5
        // How far the right hand is out from the right shoulder, sideways.
        let dx = abs((lengthwise ? 0 : -halfGrip) - (rel["humerus.r"]?.x ?? -0.18))
        var root = V(0, 0, 0)
        switch feet {
        case .seated, .jump:
            // On the floor: heels (or soles) at floor level.
            root.z = -feetPoint(g, rel).z
            support = 0
        case .raised:
            // Buttocks on the floor; the box comes up to the heels.
            root.z = Self.seat - buttocks(g, rel)
            support = feetPoint(g, rel).z + root.z
        case .box, .boxOneLeg, .squat, .bent:
            fitFeet(low: pose, keys: guide.keyframes)
            fixed = pieces()
            return
        }
        contact = feetPoint(g, rel) + root
        start = root
        let shoulder = mid + root
        // The bar over the shoulders at the arms' reach; seated on the floor, in front of them
        // (the arms slope forward), so that the chin can come over it with the heels down.
        let reach = body.reach("r", r, bend: bend["r"] ?? 0)
        let ahead = rig == .lengthwise ? 0 : feet == .seated ? Self.seatedAhead : feet == .raised ? Self.raisedAhead : 0
        bar = V(0, shoulder.y - 0.02 - ahead, shoulder.z + max(0.01, reach * reach - dx * dx - ahead * ahead).squareRoot())
        fixed = pieces()
    }

    /// Sets the bar and the feet for a pull whose feet stay down. The top posture has the legs
    /// long (box, squat); the lowest one has the seat on the floor (seated with bent knees).
    private mutating func fitFeet(low: JointPose, keys: [Keyframe]) {
        guard let top = keys.max(by: { (BarHoldKit.bends($0.pose).values.max() ?? 0) < (BarHoldKit.bends($1.pose).values.max() ?? 0) })?.pose,
              let hip = body.head["femur.r"], let knee = body.head["shin.r"], let ankle = body.head["foot.r"],
              let toes = body.head["toes.r"] else { return }
        let leg = ((knee - hip).length + (ankle - knee).length) * Self.longLeg
        if feet == .bent {
            let (g, root) = hung(low)
            bar.z -= buttocks(g, body.place(g, root: root)) - Self.seat
            contact = V(0, bar.y - Self.bentAhead, 0)
            return
        }
        let (g, root) = hung(top)
        guard let h = body.place(g, root: root)["femur.r"] else { return }
        if feet == .squat {
            // The ankle in front of the bar on the floor, the leg long: the hip's height there
            // sets the bar's.
            contact = V(0, bar.y - Self.squatAhead, 0)
            let dy = h.y - contact.y, dx = abs(h.x) - Self.footOut
            let want = body.ankleHeight + max(0.01, leg * leg - dy * dy - dx * dx).squareRoot()
            bar.z -= h.z - want
        } else {
            // The balls of the feet under the bar, the heels up; the box comes up to them.
            let ankleOver = M.x(Self.heelUp.top) * (ankle - toes)
            contact = V(feet == .boxOneLeg ? h.x : 0, bar.y - Self.boxAhead, 0)
            let dy = h.y - (contact.y + ankleOver.y)
            let rise = h.z - max(0.01, leg * leg - dy * dy).squareRoot() - ankleOver.z - Self.ball
            bar.z -= rise - Self.boxHeight
            support = Self.boxHeight
            contact.z = support
        }
    }

    /// The round of the heel on the skin, from the ankle joint: from under it to the back of it.
    static let heel = [V(0, 0.047, -0.073), V(0, 0.067, -0.067), V(0, 0.072, -0.06), V(0, 0.074, -0.051)]
    /// The joint at the base of the toes is this far over the ground with the toes flat, metres.
    static let ball = 0.024
    /// With the thighs up, the seat is this much lower than `buttocks` tells, metres.
    static let seat = 0.045

    /// The body hanging from the hands, as in a pull-up with nothing under the feet.
    private func hung(_ pose: JointPose) -> (g: [String: M], root: V) {
        let g = body.rotations(pose), bends = BarHoldKit.bends(pose)
        let holds = ["r", "l"].map { HoldFit.Hold(side: $0, at: hold($0), across: across($0)) }
        let chin = chinTarget(bends)
        var face = barRods()
        if chin != nil { face += holds.map(HoldFit.fist) }
        let root = HoldFit.place(body, g, holds: holds, grips: grips, bends: bends, balance: [V(0, 1, 0)],
                                 rods: barRods(), away: V(0, 1, 0), hanging: true, face: chin == nil ? [] : face, chin: chin)
        return (g, root)
    }

    /// The legs folded or stretched so each foot is where it stands: flat on the floor, or the
    /// ball of the foot on the box with the heel up. On one leg the left leg stays as posed.
    private func fitLegs(_ g: inout [String: M], _ root: V, _ bends: [String: Double]) {
        let h = body.place(g, root: root)
        let u = min(1, (bends.values.max() ?? 0) / max(1, end))
        for (s, m) in [("r", -1.0), ("l", 1.0)] {
            if feet == .boxOneLeg, s == "l" { continue }
            guard let ankle = body.head["foot.\(s)"], let toes = body.head["toes.\(s)"], let hip = h["femur.\(s)"] else { continue }
            if feet == .squat || feet == .bent {
                let at = V(m * Self.footOut, contact.y, body.ankleHeight)
                body.plant(s, ankle: at, foot: .identity, pole: V(m * 0.2, -1, 0.4), &g, h)
            } else {
                let turn = M.x(Self.heelUp.low + (Self.heelUp.top - Self.heelUp.low) * u)
                let toe = V(hip.x, contact.y, support + Self.ball)
                body.plant(s, ankle: toe + turn * (ankle - toes) - V((turn * (ankle - toes)).x, 0, 0), foot: turn,
                           pole: V(m * 0.1, -1, 0.2), &g, h)
                g["toes.\(s)"] = .identity
            }
        }
    }

    /// The bar on two uprights at its height (or front to back), and the box under the feet.
    func pieces() -> [PropPiece] {
        var p: [PropPiece] = []
        let z = bar.z, y = bar.y
        switch rig {
        case .handles:
            let top = z + HangHoldStaging.strapRise
            p.append(Plan.rod(V(-0.66, y, top), V(0.66, y, top), 0.03, .metal))
            for x in [-0.62, 0.62] {
                p.append(Plan.rod(V(x, y, 0), V(x, y, top + 0.04), 0.03, .metal))
                p.append(Plan.box(V(x, y, 0.02), (0.09, 1.0, 0.04), .metal))
            }
            let anchor = V(0, y, top - 0.03)
            p.append(Plan.ball(anchor, 0.025, .dark))
            for s in ["r", "l"] {
                let c = hold(s), half = 0.065
                let a = c + V(-half, 0, 0), b = c + V(half, 0, 0)
                p.append(Plan.rod(a, b, 0.017, .rubber))
                let apex = mix(c, anchor, 0.12)
                p.append(Plan.rod(a - V(0.01, 0, 0), apex, 0.006, .dark))
                p.append(Plan.rod(b + V(0.01, 0, 0), apex, 0.006, .dark))
                p.append(Plan.rod(apex, anchor, 0.012, .dark))
            }
        case .rings:
            let top = z + BarHangStaging.strapTop, rr = BarHangStaging.ringRadius
            p.append(Plan.rod(V(-0.66, y, top), V(0.66, y, top), 0.03, .metal))
            for x in [-0.62, 0.62] {
                p.append(Plan.rod(V(x, y, 0), V(x, y, top + 0.04), 0.03, .metal))
                p.append(Plan.box(V(x, y, 0.02), (0.09, 1.0, 0.04), .metal))
            }
            for s in ["r", "l"] {
                let x = hold(s).x
                p += Plan.ring(V(x, y, z + rr), axis: V(1, 0, 0), radius: rr, .wood)
                p.append(Plan.rod(V(x, y, z + 2 * rr), V(x, y, top), 0.012, .dark))
            }
        case .chairs:
            // Each chair faces out, its back under one end of the bar.
            let rail = z - Self.barRadius - 0.015
            p.append(Plan.rod(V(-0.78, y, z), V(0.78, y, z), Self.barRadius, .wood))
            for m in [-1.0, 1.0] {
                let back = m * (halfGrip + 0.25), front = back + m * 0.42
                for dy in [-0.19, 0.19] {
                    p.append(Plan.rod(V(back, y + dy, 0), V(back, y + dy, rail), 0.018, .wood))
                    p.append(Plan.rod(V(front, y + dy, 0), V(front, y + dy, 0.45), 0.018, .wood))
                }
                p.append(Plan.box(V(back, y, rail), (0.04, 0.44, 0.03), .wood))
                p.append(Plan.box(V(back, y, rail - 0.25), (0.03, 0.4, 0.02), .wood))
                p.append(Plan.box(V((back + front) / 2, y, 0.46), (0.46, 0.44, 0.035), .wood))
            }
        case .lengthwise:
            p.append(Plan.rod(V(0, y - 0.66, z), V(0, y + 0.66, z), Self.barRadius, .metal))
            for dy in [-0.62, 0.62] {
                p.append(Plan.rod(V(0, y + dy, 0), V(0, y + dy, z + 0.04), 0.03, .metal))
                p.append(Plan.box(V(0, y + dy, 0.02), (1.0, 0.09, 0.04), .metal))
            }
        case .bar:
            p.append(Plan.rod(V(-0.66, y, z), V(0.66, y, z), Self.barRadius, .metal))
            for x in [-0.62, 0.62] {
                p.append(Plan.rod(V(x, y, 0), V(x, y, z + 0.04), 0.03, .metal))
                p.append(Plan.box(V(x, y, 0.02), (0.09, 1.0, 0.04), .metal))
            }
        }
        switch feet {
        case .raised, .box, .boxOneLeg:
            // The box starts just behind the heels (legs up), or just behind the soles, so that the
            // calves and a free leg stay clear of it.
            let depth = 0.4, back = feet == .raised ? 0.05 : 0.2
            p.append(Plan.box(V(feet == .boxOneLeg ? contact.x : 0, contact.y + back - depth / 2, support / 2),
                              (feet == .boxOneLeg ? 0.3 : 0.5, depth, support), .wood))
        default:
            break
        }
        return p
    }

    /// The point of the feet that bears on the support, between the two feet: the heels for a
    /// seated pull, the middle of the sole otherwise.
    func feetPoint(_ g: [String: M], _ h: [String: V]) -> V {
        let sides = ["r", "l"]
        var sum = V(0, 0, 0)
        for s in sides {
            guard let ankle = h["foot.\(s)"] else { continue }
            let turn = g["foot.\(s)"] ?? .identity
            let drop = body.ankleHeight
            switch feet {
            case .seated, .raised:
                // The heel is round: its lowest point goes to its back as the toes turn up.
                var heel = ankle + turn * V(0, 0.06, -drop)
                heel.z = Self.heel.map { (ankle + turn * $0).z }.min() ?? heel.z
                sum = sum + heel
            default: sum = sum + ankle + turn * V(0, -0.04, -drop)
            }
        }
        return sum * (1 / Double(sides.count))
    }

    /// The height of the bottom of the buttocks.
    func buttocks(_ g: [String: M], _ h: [String: V]) -> Double {
        guard let p = h["pelvis"], let r = body.head["pelvis"] else { return 0 }
        let c = p + (g["pelvis"] ?? .identity) * (V(0, 0.027, 0.885) - r)
        return c.z - 0.128
    }

    func hold(_ s: String) -> V {
        lengthwise ? bar + V(0, s == "r" ? -0.05 : 0.05, 0) : bar + V(s == "r" ? -halfGrip : halfGrip, 0, 0)
    }

    func across(_ s: String) -> V {
        let m = s == "r" ? 1.0 : -1.0
        if lengthwise { return V(0, 1, 0) }
        if rig == .rings { return V(0, -1, 0) }
        return grip == .under ? V(m, 0, 0) : grip == .neutral ? V(0, -1, 0) : V(-m, 0, 0)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let bends = BarHoldKit.bends(pose)
        let free = feet == .jump && (bends.values.max() ?? 0) >= Self.airborne
        var g: [String: M]
        var root: V
        if fitted {
            (g, root) = hung(pose)
            fitLegs(&g, root, bends)
        } else if free {
            // In the air: hanging from the bar like any pull-up.
            g = body.rotations(pose)
            let holds = ["r", "l"].map { HoldFit.Hold(side: $0, at: hold($0), across: across($0)) }
            root = HoldFit.place(body, g, holds: holds, grips: grips, bends: bends, balance: [V(0, 1, 0)],
                                 rods: barRods(), away: V(0, 1, 0), hanging: true, chin: chinTarget(bends))
        } else {
            (g, root) = turn(pose, bends)
            if let chin = chinTarget(bends) {
                // At the top the chin comes over the bar: first the hips rise, then the elbows bend further.
                func at(_ k: Double) -> ([String: M], V) {
                    let (p, b) = opened(pose, bends, k)
                    return turn(p, b)
                }
                func height(_ r: ([String: M], V)) -> Double { HoldFit.chin(r.0, body.place(r.0, root: r.1))?.z ?? 0 }
                let natural = height((g, root))
                if natural < chin.want {
                    let target = natural + (chin.want - natural) * chin.share
                    var best = at(2)
                    if height(best) > target {
                        var lo = 0.0, hi = 2.0
                        for _ in 0..<12 {
                            let k = (lo + hi) / 2
                            let r = at(k)
                            if height(r) >= target { hi = k; best = r } else { lo = k }
                        }
                    }
                    (g, root) = best
                }
            }
        }
        var h = body.place(g, root: root)
        if feet == .jump { clearFloor(&g, h) }
        let thorax = g["thorax"] ?? .identity
        for s in ["r", "l"] {
            guard let hand = grips[s] else { continue }
            let m = s == "r" ? 1.0 : -1.0
            let fallback = lengthwise ? thorax * V(-m, -0.3, -0.7)
                : rig == .rings || rig == .handles ? thorax * V(-m * 0.3, -0.5, -1)
                : grip == .under ? thorax * V(-m * 0.12, -0.7, -1) : thorax * V(-m * 0.5, -0.15, -1)
            let pole = HoldFit.pole(s, h, hold: hold(s), fallback: fallback)
            body.hold(s, hand, at: hold(s), across: across(s), pole: pole, &g, h)
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), [])
    }

    /// Near the ground of a jump the knees bend as far as keeps the pointed toes out of the floor.
    private func clearFloor(_ g: inout [String: M], _ h: [String: V]) {
        for s in ["r", "l"] {
            let low = body.floorLow(["foot.\(s)", "toes.\(s)"], g, h)
            guard low < -Self.soleSink, let ankle = h["foot.\(s)"], let foot = g["foot.\(s)"], let toes = g["toes.\(s)"],
                  let hip = h["femur.\(s)"], let knee = h["shin.\(s)"] else { continue }
            let up = ankle + V(0, 0, -Self.soleSink - low)
            let ahead = knee - (hip + ankle) * 0.5
            body.plant(s, ankle: up, foot: foot, pole: ahead + V(0, -0.05, 0), &g, h)
            g["toes.\(s)"] = toes
        }
    }

    /// The chin target of a posture.
    func chinTarget(_ bends: [String: Double]) -> HoldFit.Chin? {
        // Over a bar, the chin clears its top; on handles or rings, it comes over the hands.
        let top = rig == .handles || rig == .rings ? bar.z : bar.z + Self.barRadius
        let c = HoldFit.Chin(top: top, bend: bends.values.max() ?? 0, end: end)
        return c.share > 0 ? c : nil
    }

    /// The pose opened by `k`: from 0 to 1 the hips straighten a little; from 1 to 2 the
    /// elbows bend further, up to the deepest.
    func opened(_ pose: JointPose, _ bends: [String: Double], _ k: Double) -> (JointPose, [String: Double]) {
        var p = pose, b = bends
        let open = min(1, k) * Self.openHips
        for j in ["hipFlex", "hipFlexL"] { if let v = p.angles[j], v > 0 { p.angles[j] = v * (1 - open) } }
        let more = max(0, k - 1)
        for (s, v) in bends { b[s] = v + max(0, PullUpStaging.deepest - v) * more }
        return (p, b)
    }

    /// The body turned about the feet (an extra lean, degrees) and moved so the feet stay on
    /// their support and each hand reaches the bar with its keyframe's elbow bend; the face
    /// stays behind the bar.
    func turn(_ pose: JointPose, _ bends: [String: Double]) -> ([String: M], V) {
        func posed(_ a: Double) -> (g: [String: M], rel: [String: V]) {
            var p = pose
            p.angles["trunk"] = (p.angles["trunk"] ?? 0) + a
            let g = body.rotations(p)
            return (g, body.place(g, root: V(0, 0, 0)))
        }
        let rods = barRods()
        // Under a bar from front to back the head goes to the side it leans to.
        let tilt = (pose.angles["trunkSide"] ?? 0) + (pose.angles["neckSide"] ?? 0)
        let x = lengthwise ? -min(1, max(-1, tilt / 8)) * 0.12 : 0
        func residuals(_ u: V) -> [Double] {
            let (g, rel) = posed(u.x)
            let root = V(x, u.y, u.z)
            var r: [Double] = []
            let foot = feetPoint(g, rel) + root
            r.append((foot.y - contact.y) * 2)
            r.append((foot.z - contact.z) * 2)
            for s in ["r", "l"] {
                guard let shoulder = rel["humerus.\(s)"], let grip = grips[s] else { continue }
                let d = body.reach(s, grip, bend: bends[s] ?? 0)
                r.append((shoulder + root - hold(s)).length - d)
            }
            let h = body.place(g, root: root)
            r.append(rods.isEmpty ? 0 : max(0, HoldFit.depth(rods, in: body.bulk(g, h, walls: false), clear: 0.004),
                                            HoldFit.faceDepth(rods, g, h, clear: 0.012)) * 4)
            return r
        }
        let u = HoldFit.solve(V(0, start.y, start.z), count: 5, residuals)
        let (g, _) = posed(u.x)
        return (g, V(x, u.y, u.z))
    }

    /// The bar the face must pass behind; none for handles and rings, which hang on straps.
    func barRods() -> [HoldFit.Rod] {
        switch rig {
        case .lengthwise: return [HoldFit.Rod(a: bar - V(0, 0.66, 0), b: bar + V(0, 0.66, 0), radius: Self.barRadius)]
        case .bar, .chairs: return [HoldFit.Rod(a: bar - V(0.66, 0, 0), b: bar + V(0.66, 0, 0), radius: Self.barRadius)]
        case .handles, .rings: return []
        }
    }
}

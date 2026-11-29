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
    /// The box under the heels of a seated pull with the legs up, metres.
    static let heelBox = 0.3
    /// In a jumping pull, the feet are off the floor once the elbows bend this far, degrees.
    static let airborne = 60.0
    /// Seated on the floor, how far in front of the shoulders the bar is, metres.
    static let seatedAhead = 0.35
    /// How far in front of the chin the brow reaches, and a little room, metres.
    static let faceAhead = 0.065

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
    /// The knee bend of the lowest posture, degrees.
    private(set) var hangKnee = 0.0

    init?(_ guide: HowToGuide, _ body: Body3D, feet: Feet, grip: Grip = .over, halfGrip: Double = 0.3,
          lengthwise: Bool = false, rig: Rig = .bar) {
        let square = grip == .neutral ? 0.0 : grip == .under ? 0.3 : halfGrip > 0.15 ? 0.6 : 0.3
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
        hangKnee = pose.angles["kneeFlex"] ?? 0
        let g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let bend = BarHoldKit.bends(pose)
        let shoulders = ["r", "l"].compactMap { rel["humerus.\($0)"] }
        let mid = shoulders.reduce(V(0, 0, 0), +) * 0.5
        // How far the right hand is out from the right shoulder, sideways.
        let dx = abs((lengthwise ? 0 : -halfGrip) - (rel["humerus.r"]?.x ?? -0.18))
        var root = V(0, 0, 0)
        switch feet {
        case .seated, .squat, .jump:
            // On the floor: heels (or soles) at floor level.
            root.z = -feetPoint(g, rel).z
            support = 0
        case .raised:
            // Buttocks on the floor; the box comes up to the heels.
            root.z = -buttocks(g, rel)
            support = feetPoint(g, rel).z + root.z
        case .box, .boxOneLeg:
            // Hanging from the pull-up bar with the knees bent; the box comes up to the toes.
            let z0 = PullUpStaging.barHeight
            let reach = body.reach("r", r, bend: bend["r"] ?? 0)
            root = V(0, -mid.y, z0 - (reach * reach - dx * dx).squareRoot() - mid.z)
            support = feetPoint(g, rel).z + root.z
        }
        contact = feetPoint(g, rel) + root
        start = root
        let shoulder = mid + root
        // The bar over the shoulders at the arms' reach; seated on the floor, in front of them
        // (the arms slope forward), so that the chin can come over it with the heels down.
        let reach = body.reach("r", r, bend: bend["r"] ?? 0)
        let ahead = feet == .seated && rig != .lengthwise ? Self.seatedAhead : 0
        bar = V(0, shoulder.y - 0.02 - ahead, shoulder.z + max(0.01, reach * reach - dx * dx - ahead * ahead).squareRoot())
        if let top = guide.keyframes.max(by: { (BarHoldKit.bends($0.pose).values.max() ?? 0) < (BarHoldKit.bends($1.pose).values.max() ?? 0) }) {
            let tg = body.rotations(top.pose)
            let bends = BarHoldKit.bends(top.pose)
            let chin = HoldFit.Chin(top: bar.z + Self.barRadius, bend: end, end: end)
            switch feet {
            case .box, .boxOneLeg:
                // The box comes up to the toes at the top, where the legs are long and the
                // chin is over the bar; lower down the knees bend.
                let holds = ["r", "l"].map { HoldFit.Hold(side: $0, at: hold($0), across: across($0)) }
                let at = HoldFit.place(body, tg, holds: holds, grips: grips, bends: bends, balance: [V(0, 1, 0)],
                                       rods: barRods(), away: V(0, 1, 0), hanging: true, chin: chin)
                contact = feetPoint(tg, body.place(tg, root: at))
                support = contact.z
            case .squat:
                // The bar where the top posture, standing up from the squat, has the chin over it.
                let rel = body.place(tg, root: V(0, 0, 0))
                let foot = feetPoint(tg, rel)
                let h = body.place(tg, root: V(0, contact.y - foot.y, -foot.z))
                if let c = HoldFit.chin(tg, h), let sh = h["humerus.r"] {
                    let z = c.z - 0.03 - Self.barRadius
                    let reach = body.reach("r", r, bend: bends["r"] ?? 0)
                    let ax = abs(-halfGrip - sh.x), az = z - sh.z
                    let y = min(sh.y - max(0.0004, reach * reach - ax * ax - az * az).squareRoot(),
                                c.y - Self.faceAhead - Self.barRadius)
                    bar = V(0, y, z)
                }
            default:
                break
            }
        }
        fixed = pieces()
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
            let depth = 0.4
            p.append(Plan.box(V(feet == .boxOneLeg ? contact.x : 0, contact.y, support / 2), (0.5, depth, support), .wood))
        default:
            break
        }
        return p
    }

    /// The point of the feet that bears on the support, between the two feet (the right foot
    /// alone for one leg): the heels for a seated pull, the balls of the feet on a box, the
    /// middle of the sole otherwise.
    func feetPoint(_ g: [String: M], _ h: [String: V]) -> V {
        let sides = feet == .boxOneLeg ? ["r"] : ["r", "l"]
        var sum = V(0, 0, 0)
        for s in sides {
            guard let ankle = h["foot.\(s)"], let toes = h["toes.\(s)"] else { continue }
            let turn = g["foot.\(s)"] ?? .identity
            let drop = body.ankleHeight
            switch feet {
            case .seated, .raised: sum = sum + ankle + turn * V(0, 0.045, -drop)
            case .box, .boxOneLeg: sum = sum + toes + (g["toes.\(s)"] ?? turn) * V(0, 0, -0.022)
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
        if free {
            // In the air: hanging from the bar like any pull-up.
            g = body.rotations(pose)
            let holds = ["r", "l"].map { HoldFit.Hold(side: $0, at: hold($0), across: across($0)) }
            root = HoldFit.place(body, g, holds: holds, grips: grips, bends: bends, balance: [V(0, 1, 0)],
                                 rods: barRods(), away: V(0, 1, 0), hanging: true, chin: chinTarget(bends))
        } else {
            (g, root) = turn(pose, bends)
            if let chin = chinTarget(bends) {
                // At the top the chin comes over the bar: first the hips rise (and the knees
                // straighten, on a box or in a squat), then the elbows bend further.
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

    /// The chin target of a posture.
    func chinTarget(_ bends: [String: Double]) -> HoldFit.Chin? {
        // Over a bar, the chin clears its top; on handles or rings, it comes over the hands.
        let top = rig == .handles || rig == .rings ? bar.z : bar.z + Self.barRadius
        let c = HoldFit.Chin(top: top, bend: bends.values.max() ?? 0, end: end)
        return c.share > 0 ? c : nil
    }

    /// The pose opened by `k`: from 0 to 1 the hips (and on a box or in a squat, the knees)
    /// straighten by up to 80 percent; from 1 to 2 the elbows bend further, up to the deepest.
    func opened(_ pose: JointPose, _ bends: [String: Double], _ k: Double) -> (JointPose, [String: Double]) {
        var p = pose, b = bends
        let open = min(1, k) * 0.8
        var joints = ["hipFlex", "hipFlexL"]
        if feet == .squat || feet == .box || feet == .boxOneLeg { joints += ["kneeFlex", "kneeFlexL"] }
        for j in joints { if let v = p.angles[j], v > 0 { p.angles[j] = v * (1 - open) } }
        let more = max(0, k - 1)
        for (s, v) in bends { b[s] = v + max(0, PullUpStaging.deepest - v) * more }
        return (p, b)
    }

    /// The body turned about the feet (an extra lean, degrees) and moved so the feet stay on
    /// their support and each hand reaches the bar with its keyframe's elbow bend; the face
    /// stays behind the bar.
    func turn(_ pose: JointPose, _ bends: [String: Double]) -> ([String: M], V) {
        // On a box or in a squat the legs give: the knees bend more or less than the keyframe
        // (by `a` degrees) and the hips by six tenths of that; seated, the body turns about the heels.
        let legs = feet == .box || feet == .boxOneLeg || feet == .squat
        func posed(_ a: Double) -> (g: [String: M], rel: [String: V]) {
            var p = pose
            if legs {
                for (j, share) in [("kneeFlex", 1.0), ("kneeFlexL", 1.0), ("hipFlex", 0.6), ("hipFlexL", 0.6)] {
                    if let v = p.angles[j] { p.angles[j] = min(135, max(0, v + a * share)) }
                }
            } else {
                p.angles["trunk"] = (p.angles["trunk"] ?? 0) + a
            }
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
        var u = HoldFit.solve(V(0, start.y, start.z), count: 5, residuals)
        if legs, let knee = pose.angles["kneeFlex"], hangKnee > knee + 10 {
            // From the hang's knee bend too, so a low posture with straight keyframe legs
            // does not fold them the wrong way; the better fit wins.
            func cost(_ u: V) -> Double { residuals(u).reduce(0) { $0 + $1 * $1 } }
            let other = HoldFit.solve(V(hangKnee - knee, start.y, start.z), count: 5, residuals)
            if cost(other) < cost(u) { u = other }
        }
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

import Foundation

/// A hand closed around a bar or handle of one thickness, worked out once from the rig: where
/// the bar lies in the palm and how every finger bone turns to wrap it. All in the hand's rest
/// axes, so a posed hand is `hand rotation × turn`.
struct HandGrip: Sendable {
    /// The bar's centre line under the palm, from the wrist.
    var centre: Body3D.V
    /// Along the bar from the thumb side to the little finger, along the hand, and out of the palm.
    var across, along, palm: Body3D.V
    /// How far the wrist bends back (degrees) so the forearm's pull runs through the bar.
    var wristBack: Double
    /// Each finger and thumb bone's turn from rest.
    var turns: [String: Body3D.M]
}

extension Body3D {
    // MARK: Small tools

    /// The rotation taking direction `a0` exactly onto `a1`, with `b0` turned as near to `b1` as
    /// that leaves room for.
    static func frameMap(_ a0: V, _ b0: V, to a1: V, _ b1: V) -> M {
        func basis(_ a: V, _ b: V) -> M {
            let a = a.unit
            var c = a.cross(b)
            if c.length < 1e-9 { c = a.cross(abs(a.x) < 0.9 ? V(1, 0, 0) : V(0, 1, 0)) }
            c = c.unit
            let d = c.cross(a)
            return M(r0: V(a.x, d.x, c.x), r1: V(a.y, d.y, c.y), r2: V(a.z, d.z, c.z))
        }
        return basis(a1, b1) * basis(a0, b0).t
    }

    /// The middle joint of a two-bone limb reaching from `root` to `target`, bent toward `pole`.
    /// A target out of reach is pulled in along the same line, and returned as `end`.
    static func bend(root: V, target: V, upper: Double, lower: Double, pole: V) -> (joint: V, end: V) {
        let d = target - root
        let dir = d.length > 1e-9 ? d.unit : V(0, 0, -1)
        let reach = min(max(d.length, abs(upper - lower) + 1e-4), upper + lower - 1e-4)
        let a = (upper * upper - lower * lower + reach * reach) / (2 * reach)
        let h = max(0, upper * upper - a * a).squareRoot()
        var p = pole - dir * pole.dot(dir)
        if p.length < 1e-6 { p = dir.cross(abs(dir.x) < 0.9 ? V(1, 0, 0) : V(0, 1, 0)) }
        return (root + dir * a + p.unit * h, root + dir * reach)
    }

    /// The straight-line distance from shoulder to wrist (or hip to ankle) at a joint bend in degrees.
    static func span(_ upper: Double, _ lower: Double, bend degrees: Double) -> Double {
        (upper * upper + lower * lower + 2 * upper * lower * cos(degrees * .pi / 180)).squareRoot()
    }

    /// Bone heads with the pelvis at `root`.
    func place(_ g: [String: M], root: V) -> [String: V] {
        var h = heads(g)
        guard let p = h["pelvis"] else { return h }
        let d = root - p
        for (k, v) in h { h[k] = v + d }
        return h
    }

    /// The body's centre of mass without the arms (Winter's segment masses), which a hanging
    /// body keeps under the bar.
    func balance(_ g: [String: M], _ h: [String: V]) -> V {
        var sum = V(0, 0, 0), mass = 0.0
        func add(_ a: String, _ b: String?, _ share: Double, _ m: Double) {
            guard let p = h[a] else { return }
            let q = b.flatMap { h[$0] } ?? tip(a, g, h) ?? p
            sum = sum + (p + (q - p) * share) * m
            mass += m
        }
        add("pelvis", "lumbar", 0.2, 0.142)
        add("lumbar", "thorax", 0.5, 0.139)
        add("thorax", "neck", 0.45, 0.216)
        add("head", nil, 0.6, 0.081)
        for s in ["r", "l"] {
            add("femur.\(s)", "shin.\(s)", 0.433, 0.1)
            add("shin.\(s)", "foot.\(s)", 0.433, 0.0465)
            add("foot.\(s)", "toes.\(s)", 0.5, 0.0145)
        }
        return mass > 0 ? sum * (1 / mass) : V(0, 0, 0)
    }

    // MARK: The closed hand

    /// The hand of side `s` closed around a bar of `radius`. `square` turns the bar from lying
    /// along the knuckles (0) to lying square across the hand (1); a wide grip on a straight bar
    /// sits in between, and less than 0 slants it toward the heel of the hand on the little
    /// finger's side. `setBack` is how far behind the knuckles it lies.
    func grip(_ s: String, radius: Double, square: Double = 0, setBack: Double = 0.018) -> HandGrip? {
        guard let wrist = head["hand.\(s)"], let k2 = head["f2a.\(s)"], let k3 = head["f3a.\(s)"],
              let k4 = head["f4a.\(s)"], let k5 = head["f5a.\(s)"] else { return nil }
        let reach = (k3 - wrist).unit
        let knuckles = (k5 - k2).unit
        let squared = (knuckles - reach * knuckles.dot(reach)).unit
        let across = (knuckles * (1 - square) + squared * square).unit
        let along = (reach - across * reach.dot(across)).unit
        var palm = across.cross(along).unit
        if palm.dot(Self.forward) < 0 { palm = palm * -1 }

        // The bar presses into the palm just behind the knuckles.
        let palmPad = 0.020
        let mid = (k2 + k3 + k4 + k5) * 0.25
        let centre = mid + palm * (radius + palmPad) - along * setBack
        func flat(_ p: V) -> (Double, Double) { ((p - centre).dot(along), (p - centre).dot(palm)) }
        func dir(_ a: Double) -> V { along * cos(a) + palm * sin(a) }
        func turn(_ a: Double) -> Double {
            var a = a
            while a > .pi { a -= 2 * .pi }
            while a < -.pi { a += 2 * .pi }
            return a
        }
        let deg = Double.pi / 180
        var turns: [String: M] = [:]

        // Fingers: each bone lies against the bar, so the finger goes round it as a chain of
        // tangents. `pads` is how far each bone's middle line sits from the skin of its pad.
        let pads = [0.013, 0.010, 0.007]
        let limits = [(-10.0, 95.0), (0.0, 110.0), (12.0, 75.0)]
        for f in 2...5 {
            let names = ["a", "b", "c"].map { "f\(f)\($0).\(s)" }
            guard let p0 = head[names[0]], let p1 = head[names[1]], let p2 = head[names[2]],
                  let p3 = tail[names[2]] else { continue }
            let pts = [p0, p1, p2, p3]
            var (x, y) = flat(p0)
            var before = 0.0
            for i in 0..<3 {
                let rest = pts[i + 1] - pts[i]
                let r = radius + pads[i]
                let d = hypot(x, y), toCentre = atan2(-y, -x)
                let tangent = d > r ? toCentre - asin(r / d) : toCentre - .pi / 2
                let flex = min(max(turn(tangent - before), limits[i].0 * deg), limits[i].1 * deg)
                let a = before + flex
                turns[names[i]] = Self.frameMap(rest, palm, to: dir(a), dir(a + .pi / 2))
                x += rest.length * cos(a)
                y += rest.length * sin(a)
                before = a
            }
        }

        // Thumb: round the other way, beside the first finger.
        let thumb = ["a", "b", "c"].map { "f1\($0).\(s)" }
        if let c0 = head[thumb[0]], let c1 = head[thumb[1]], let c2 = head[thumb[2]], let c3 = tail[thumb[2]] {
            let pts = [c0, c1, c2, c3]
            let splay = 14 * deg
            let r = radius + 0.010
            let pad = (across * 0.8 + palm * 0.6).unit
            let limits = [(0.0, 0.0), (0.0, 55.0), (0.0, 75.0)]
            var (x, y) = flat(c0)
            var before = 0.0
            for i in 0..<3 {
                let rest = pts[i + 1] - pts[i]
                let d = hypot(x, y), toCentre = atan2(-y, -x)
                let tangent = d > r ? toCentre + asin(r / d) : toCentre + .pi / 2
                var a = tangent
                if i == 0 {
                    a = min(max(turn(a), 15 * deg), 80 * deg)
                } else {
                    let flex = min(max(turn(before - tangent), limits[i].0 * deg), limits[i].1 * deg)
                    a = before - flex
                }
                let to = dir(a) * cos(splay) - across * sin(splay)
                turns[thumb[i]] = Self.frameMap(rest, pad, to: to, dir(a - .pi / 2))
                x += rest.length * cos(splay) * cos(a)
                y += rest.length * cos(splay) * sin(a)
                before = a
            }
        }

        let (wx, wy) = flat(wrist)
        let back = atan2(-wy, -wx) / deg
        return HandGrip(centre: centre - wrist, across: across, along: along, palm: palm,
                        wristBack: back * 0.8, turns: turns)
    }

    /// The hand's rotation when it holds a bar that runs along `across` (thumb side to little
    /// finger) with the forearm arriving along `forearm` (elbow to wrist).
    func handTurn(_ grip: HandGrip, across: V, forearm: V) -> M {
        let a = across.unit
        var f = forearm - a * forearm.dot(a)
        if f.length < 1e-6 { f = a.cross(abs(a.z) < 0.9 ? V(0, 0, 1) : V(0, 1, 0)) }
        let flat = Self.frameMap(grip.across, grip.along, to: a, f)
        // Turning about the bar by +angle takes the fingers toward across × along.
        let sign = grip.across.cross(grip.along).dot(grip.palm) > 0 ? -1.0 : 1.0
        return M.axis(a, sign * grip.wristBack) * flat
    }

    // MARK: Limbs that reach a target

    /// Poses the arm of side `s` so its hand holds a bar at `point` (the bar's centre under the
    /// palm) running along `across`, with the elbow toward `pole`. The shoulder stays where the
    /// shoulder blade put it; the forearm turns as far as the grip needs.
    /// Returns the elbow bend in degrees.
    @discardableResult
    func hold(_ s: String, _ grip: HandGrip, at point: V, across: V, pole: V,
              _ g: inout [String: M], _ h: [String: V]) -> Double {
        let m = s == "r" ? 1.0 : -1.0
        guard let shoulder = h["humerus.\(s)"], let rShoulder = head["humerus.\(s)"], let rElbow = head["ulna.\(s)"],
              let rRadius = head["radius.\(s)"], let rWrist = head["hand.\(s)"] else { return 0 }
        let upper = rElbow - rShoulder
        let hinge = hingeAxis(s), axis = pronationAxis(s)
        let toRadius = rRadius - rElbow, toWrist = rWrist - rRadius
        func forearm(_ pronation: Double) -> V { toRadius + M.axis(axis, -m * pronation) * toWrist }

        var pronation = 120.0
        var along = (point - shoulder).unit
        var elbow = shoulder, wrist = point
        var ulna = M.identity, hand = M.identity
        var k = pole.cross(point - shoulder).unit
        for _ in 0..<6 {
            hand = handTurn(grip, across: across, forearm: along)
            wrist = point - hand * grip.centre
            let v = forearm(pronation)
            let solved = Self.bend(root: shoulder, target: wrist, upper: upper.length, lower: v.length, pole: pole)
            elbow = solved.joint
            wrist = solved.end
            along = (wrist - elbow).unit
            let n = pole.cross(wrist - shoulder)
            if n.length > 1e-9 { k = n.unit }
            ulna = Self.frameMap(v, hinge, to: wrist - elbow, k)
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
        let a = (elbow - shoulder).unit, b = (wrist - elbow).unit
        return acos(min(1, max(-1, a.dot(b)))) * 180 / .pi
    }

    /// The side bend that a loaded hand has without a kink, in degrees: to the thumb (more than 0) and to the
    /// little finger (less than 0). A hand that holds a handle square to its forearm has about 20.
    static let easySide: ClosedRange<Double> = -14...14

    /// How far the wrist of side `s` bends to the thumb (more than 0) or to the little finger (less than 0), in
    /// degrees, for a hand that `hold` has closed on a handle at `point`.
    func sideBend(_ s: String, _ grip: HandGrip, at point: V, _ g: [String: M], _ h: [String: V]) -> (degrees: Double, forearm: V) {
        guard let shoulder = h["humerus.\(s)"], let a = head["humerus.\(s)"], let b = head["ulna.\(s)"], let w = head["hand.\(s)"],
              let k2 = head["f2a.\(s)"], let k3 = head["f3a.\(s)"], let k5 = head["f5a.\(s)"],
              let arm = g["humerus.\(s)"], let hand = g["hand.\(s)"] else { return (0, Self.down) }
        let elbow: V = shoulder + arm * (b - a), wrist: V = point - hand * grip.centre
        let forearm: V = (wrist - elbow).unit
        let along: V = (k3 - w).unit, across: V = k2 - k5
        let thumb: V = hand * (across - along * across.dot(along)).unit
        return (-asin(min(1, max(-1, forearm.dot(thumb)))) * 180 / .pi, forearm)
    }

    /// As `hold`, for a handle that is free to turn: a dumbbell, a stirrup, a ring, a strap or the end of a rope.
    /// `hold` keeps the handle on `across`, and the wrist takes up all of the difference with the forearm. Here
    /// the handle turns with the hand, up to `most` degrees from `across`, until the side bend is in `side`.
    /// Returns the way the handle then lies: draw the handle on it. Correct the elbow and the hand target first;
    /// a stirrup or a strap that pulls hard stays near square to its cable (`most` 20 or less). Not for a bar or
    /// a machine handle: see `slant`.
    @discardableResult
    func holdFree(_ s: String, _ grip: HandGrip, at point: V, across: V, pole: V, most: Double = 20,
                  side: ClosedRange<Double> = Body3D.easySide, _ g: inout [String: M], _ h: [String: V]) -> V {
        var line = across.unit, turned = 0.0
        hold(s, grip, at: point, across: line, pole: pole, &g, h)
        let first = sideBend(s, grip, at: point, g, h)
        let axis = first.forearm.cross(line)
        guard axis.length > 1e-3 else { return line }
        var bend = first.degrees
        for _ in 0..<5 {
            let off = bend - min(side.upperBound, max(side.lowerBound, bend))
            let next = min(most, max(-most, turned + off))
            guard abs(next - turned) > 0.05 else { break }
            turned = next
            line = M.axis(axis.unit, turned) * across.unit
            hold(s, grip, at: point, across: line, pole: pole, &g, h)
            bend = sideBend(s, grip, at: point, g, h).degrees
        }
        return line
    }

    /// The `square` of a `grip` on a fixed bar that takes `degrees` of side bend away from the thumb side (less than 0:
    /// from the little finger's side). `square` 1 is a bar straight across the hand. A real hand lets the bar lie at
    /// a slant in the palm, 15 to 20 degrees at most. Use one value for the whole exercise: the hand does not
    /// turn on the bar.
    func slant(_ degrees: Double, from square: Double) -> Double {
        guard let w = head["hand.r"], let k2 = head["f2a.r"], let k3 = head["f3a.r"], let k5 = head["f5a.r"] else { return square }
        let reach: V = (k3 - w).unit, knuckles: V = (k5 - k2).unit
        // How far the line of the knuckles is from square, in degrees.
        let whole = asin(min(1, max(-1, abs(knuckles.dot(reach))))) * 180 / .pi
        guard whole > 1 else { return square }
        return min(1 + 20 / whole, max(1 - 20 / whole, square + degrees / whole))
    }

    /// The straight-line distance from the shoulder to the bar when the elbow is bent `degrees`,
    /// for an arm that hangs from or pulls on the bar.
    func reach(_ s: String, _ grip: HandGrip, bend degrees: Double) -> Double {
        guard let rShoulder = head["humerus.\(s)"], let rElbow = head["ulna.\(s)"], let rWrist = head["hand.\(s)"] else { return 0.6 }
        let arm = Self.span((rElbow - rShoulder).length, (rWrist - rElbow).length, bend: degrees)
        // The wrist sits in line between the shoulder and the bar, a palm's depth short of it.
        let c = grip.centre
        let depth = (c - grip.across * c.dot(grip.across)).length
        return arm + depth
    }

    /// Poses the leg of side `s` so its ankle is at `ankle` with the knee toward `pole`, and the
    /// foot turned by `foot`.
    func plant(_ s: String, ankle: V, foot: M, pole: V, _ g: inout [String: M], _ h: [String: V]) {
        guard let hip = h["femur.\(s)"], let rHip = head["femur.\(s)"], let rKnee = head["shin.\(s)"],
              let rAnkle = head["foot.\(s)"] else { return }
        let thigh = rKnee - rHip, shin = rAnkle - rKnee
        let hinge = V(1, 0, 0)
        let solved = Self.bend(root: hip, target: ankle, upper: thigh.length, lower: shin.length, pole: pole)
        let n = pole.cross(solved.end - hip)
        let k = n.length > 1e-9 ? n.unit : hinge
        g["femur.\(s)"] = Self.frameMap(thigh, hinge, to: solved.joint - hip, k)
        g["shin.\(s)"] = Self.frameMap(shin, hinge, to: solved.end - solved.joint, k)
        g["foot.\(s)"] = foot
        g["toes.\(s)"] = foot
    }

    /// How high the ankle joint is above the floor when the foot stands flat.
    var ankleHeight: Double {
        guard let ankle = head["foot.r"], let toe = tail["toes.r"] else { return 0.075 }
        return ankle.z - (toe.z - 0.01)
    }
}

// MARK: - Holding equipment that has no staging

/// A round-ended rod of the body's bulk, as thick as `ra` at `a` and `rb` at `b`.
struct BulkRod: Sendable {
    var a, b: Body3D.V
    var ra, rb: Double
}

extension Body3D {
    /// The legs, hips, trunk and head as a handful of rods, for keeping a bar out of them. The
    /// sizes are measured on the model's skin at rest; each rod is carried by its bone.
    /// A bar held in front of the body cannot get round behind it, so the trunk and head also
    /// reach a long way back (or forward, for a bar held `behind`): the bar can then only leave
    /// them to its own side, or over the top. `walls` false leaves that out, for something that
    /// hangs from one hand and may be anywhere round the body.
    func bulk(_ g: [String: M], _ h: [String: V], behind: Bool = false, walls: Bool = true) -> [BulkRod] {
        var rods: [BulkRod] = []
        func at(_ bone: String, _ rest: V) -> V? {
            guard let p = h[bone], let r = head[bone] else { return nil }
            return p + (g[bone] ?? .identity) * (rest - r)
        }
        let away = behind ? -0.5 : 0.5
        func shadow(_ bone: String, _ rest: V, _ radius: Double) {
            guard walls, let a = at(bone, rest), let b = at(bone, rest + V(0, away, 0)) else { return }
            rods.append(BulkRod(a: a, b: b, ra: radius, rb: radius))
        }
        /// A rod lying across the body at depth `y` and height `z`.
        func across(_ bone: String, y: Double, z: Double, half: Double, _ radius: Double) {
            guard let a = at(bone, V(-half, y, z)), let b = at(bone, V(half, y, z)) else { return }
            rods.append(BulkRod(a: a, b: b, ra: radius, rb: radius))
            shadow(bone, V(0, y, z), radius)
        }
        across("pelvis", y: 0.027, z: 0.885, half: 0.09, 0.128)   // hips and buttocks
        across("pelvis", y: -0.012, z: 0.955, half: 0.08, 0.108)  // lower belly
        across("lumbar", y: -0.008, z: 1.04, half: 0.08, 0.118)   // waist
        across("thorax", y: 0.0, z: 1.16, half: 0.09, 0.134)      // ribs
        across("thorax", y: 0.002, z: 1.27, half: 0.1, 0.138)     // chest
        if let r = h["humerus.r"], let l = h["humerus.l"] { rods.append(BulkRod(a: r, b: l, ra: 0.07, rb: 0.07)) }
        shadow("thorax", V(0, 0.027, 1.381), 0.07)
        if let a = at("neck", V(0, 0.03, 1.445)), let b = at("neck", V(0, 0.012, 1.53)) {
            rods.append(BulkRod(a: a, b: b, ra: 0.062, rb: 0.062))
        }
        shadow("neck", V(0, 0.02, 1.49), 0.062)
        shadow("head", V(0, -0.03, 1.5), 0.078)   // jaw
        shadow("head", V(0, -0.005, 1.59), 0.117) // skull
        if !walls {
            // The head is all wall above; without walls it is still there.
            for (rest, radius) in [(V(0, -0.03, 1.5), 0.078), (V(0, -0.005, 1.59), 0.117)] {
                if let p = at("head", rest) { rods.append(BulkRod(a: p, b: p, ra: radius, rb: radius)) }
            }
        }
        for s in ["r", "l"] {
            guard let hip = head["femur.\(s)"], let knee = head["shin.\(s)"], let ankle = head["foot.\(s)"] else { continue }
            // The thigh's bulk lies in front of the bone.
            let lead = V(0, -0.012, 0)
            if let a = at("femur.\(s)", hip + lead), let b = at("femur.\(s)", knee + lead) {
                rods.append(BulkRod(a: a, b: b, ra: 0.097, rb: 0.088))
            }
            if let a = at("shin.\(s)", knee), let b = at("shin.\(s)", ankle) {
                rods.append(BulkRod(a: a, b: b, ra: 0.07, rb: 0.042))
            }
            // Nor does a bar get round behind the legs, or under the thighs of someone sitting.
            for share in [0.0, 0.5, 1.0] { shadow("femur.\(s)", mix(hip, knee, share) + lead, 0.097 - 0.009 * share) }
            for share in [0.0, 0.5] { shadow("shin.\(s)", mix(knee, ankle, share), 0.07 - 0.028 * share) }
        }
        return rods
    }

    /// How far along each of two segments their closest points are (0 at `p`, 1 at `q`).
    static func nearest(_ p1: V, _ q1: V, _ p2: V, _ q2: V) -> (Double, Double) {
        func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
        let d1 = q1 - p1, d2 = q2 - p2, r = p1 - p2
        let a = d1.dot(d1), e = d2.dot(d2), f = d2.dot(r)
        if a < 1e-12 && e < 1e-12 { return (0, 0) }
        if a < 1e-12 { return (0, clamp(f / e)) }
        let c = d1.dot(r)
        if e < 1e-12 { return (clamp(-c / a), 0) }
        let b = d1.dot(d2), denom = a * e - b * b
        var s = denom > 1e-12 ? clamp((b * f - c * e) / denom) : 0.5
        var t = (b * s + f) / e
        if t < 0 {
            t = 0
            s = clamp(-c / a)
        } else if t > 1 {
            t = 1
            s = clamp((b - c) / a)
        }
        return (s, t)
    }

    /// A move, square to the bar, that takes a bar centred at `centre` along `axis` out of the
    /// rods it is in by the nearest way, or nil when it is clear of them all. Where it is in
    /// several, the deepest counts most, and each counts for less as the bar leaves it, so the
    /// move never changes suddenly. A bar that runs right through the middle of a rod has no
    /// nearest way out, so it leaves toward `front`.
    static func wayOut(_ centre: V, axis: V, half: Double, radius: Double, of rods: [BulkRod], front: V) -> V? {
        var sum = V(0, 0, 0), weight = 0.0
        let p = centre - axis * half, q = centre + axis * half
        for rod in rods {
            let (s, t) = nearest(p, q, rod.a, rod.b)
            let gap = (p + (q - p) * s) - (rod.a + (rod.b - rod.a) * t)
            let room = rod.ra + (rod.rb - rod.ra) * t + radius
            guard gap.length < room else { continue }
            let along = gap.dot(axis)
            let square = gap - axis * along
            let need = max(0, room * room - along * along).squareRoot() - square.length
            guard need > 1e-5 else { continue }
            sum = sum + (square.length > 0.004 ? square.unit : front) * (need * need)
            weight += need
        }
        return weight > 0 ? sum * (1 / weight) : nil
    }
}

/// What the hands hold in one frame: the grip line in each hand, and the bar they share.
struct Held {
    var grips: [String: PropPlan.Grip] = [:]
    var bar: (mid: Body3D.V, axis: Body3D.V)?
    /// Which way the ball lies from the handle of a kettlebell held as KettlebellHold holds it.
    var bells: [String: Body3D.V] = [:]
}

/// How the hands hold an exercise's equipment when nothing stages it. A bar in both hands is
/// worked out from where the keyframes put the hands, kept out of the body and off the floor,
/// and both arms are then fitted to it; a thing in each hand has the fingers closed round it
/// where the keyframes put the hand.
struct Handhold: Sendable {
    typealias V = Body3D.V
    typealias M = Body3D.M

    enum Rest: Sendable { case hips, floor }

    /// Which way the handles of a two-handed thing run.
    enum Handles: Sendable {
        /// Along the bar itself.
        case along
        /// Front to back at each end (a trap bar).
        case forward
        /// Up and down at each side (the rim of a plate).
        case upright
    }

    struct Bar: Sendable {
        /// What the fingers close round.
        var radius: Double
        /// Half of the length that has to stay out of the body.
        var length: Double
        /// How near the floor its centre may come: the plates' radius.
        var lowest: Double = 0
        /// A loaded bar stays level across the body; a stick may tilt with the hands.
        var level = true
        var handles = Handles.along
        /// The least and most the hands can be apart on it, as half distances.
        var narrow = 0.07
        var wide: Double
        /// Kept out of the body. A frame the body stands inside is not.
        var clear = true
        /// A bar with a place of its own, which the hands go to: across the hips, or rolling on
        /// the floor.
        var rest: Rest?
        /// Passed behind the body rather than in front when it has to give way.
        var behind = false
        /// Half the hands' distance apart, and which way round each hand is, for the whole loop.
        var half = 0.2
        var turn: [String: Double] = [:]
        /// How far the bar is moved off the hands' own line at each moment of the loop.
        var track: [V] = []
    }

    /// Where a bar that rides on the body sits, rather than in the hands' own line: on the
    /// upper back (high bar on the upper trapezius, low bar a few centimetres lower on the
    /// rear deltoids), racked on the front deltoids against the throat with the elbows high, in
    /// the crooks of the elbows (Zercher), or locked out overhead.
    enum Seat: Sendable, Equatable {
        case back(low: Bool), front, zercher, overhead
        /// A safety squat bar: its yoke where a high bar sits, its handles forward over the
        /// shoulders to the hands in front of the chest.
        case safety
    }

    /// A safety squat bar in the rib cage's axes from the base of the neck: the yoke either side
    /// of the middle, the cambered ends dropping forward and down to the sleeves, and each
    /// handle from beside the pad forward over the shoulder to the hand.
    static let ssbYoke = 0.27, ssbDrop = V(0, -0.07, -0.2), ssbSleeve = 0.45
    static func ssbHandle(_ m: Double) -> (start: V, end: V) {
        (LegLoad.onBack + V(-m * 0.1, 0, 0.03), V(-m * 0.15, -0.32, -0.14))
    }

    /// The pieces of a safety squat bar seated at `neck` in the rib cage's axes `thorax`.
    static func safetyBar(neck: V, thorax: M) -> [PropPiece] {
        func at(_ p: V) -> V { neck + thorax * p }
        let mid = LegLoad.onBack, x = thorax * V(1, 0, 0)
        var p = [PropPlan.rod(at(mid - V(ssbYoke, 0, 0)), at(mid + V(ssbYoke, 0, 0)), 0.017, .metal),
                 PropPlan.rod(at(mid + V(-0.13, 0.01, 0.02)), at(mid + V(0.13, 0.01, 0.02)), 0.05, .pad)]
        for m in [1.0, -1.0] {
            let corner = mid + V(-m * ssbYoke, 0, 0), sleeve = corner + ssbDrop + V(-m * 0.05, 0, 0)
            p.append(PropPlan.rod(at(corner), at(sleeve), 0.017, .metal))
            p.append(PropPlan.rod(at(sleeve), at(sleeve + V(-m * ssbSleeve, 0, 0)), 0.025, .metal))
            p.append(PropPlan.disc(at(sleeve + V(-m * 0.3, 0, 0)), axis: x, radius: 0.225, thickness: 0.07, .plate))
            let handle = ssbHandle(m)
            p.append(PropPlan.rod(at(handle.start), at(handle.end), 0.017, .dark))
        }
        return p
    }

    /// The families whose bar can ride on the body.
    static let seatFamilies: Set<String> = ["squat", "lunge-split-squat", "step-up", "calf-raise", "back-extension",
                                            "jump-squat-tuck", "single-leg-rdl", "jerk-push-press", "loaded-carry",
                                            "strongman-event"]
    /// A low bar sits this much lower and further back than a high bar, from the neck in the rib
    /// cage's axes (Glassbrook 2017: on the rear deltoids, about 5 cm under the high bar).
    static let lowBack = V(0, 0.087, -0.055)
    /// Which way the elbows point in a front rack, in the rib cage's axes: forward, a little
    /// out and up, so the upper arms are about level.
    static func highElbow(_ m: Double) -> V { V(-m * 0.3, -1, 0.05) }

    let body: Body3D
    let guide: HowToGuide
    let lift: Double
    /// How the body is laid, stood and given a free arm beyond its contacts.
    let stance: PlainStance
    /// Where a bar that rides on the body sits, and the hands that hold it there.
    var seat: Seat?
    var seatGrips: [String: HandGrip] = [:]
    /// The leg a cable is strapped to, for cable work that leaves the hands empty.
    var ankle: String?
    var bar: Bar?
    /// Every hand closes on a handle of its own.
    var each = false
    /// How each hand holds a kettlebell that comes up on the fist.
    var kettlebell: KettlebellHold?
    /// Which way the handles of a dumbbell press lie.
    var press: Press?
    var grips: [String: HandGrip] = [:]
    var reach: [String: Double] = [:]
    let kinds: [PropKind]

    static let sides: [(String, Double)] = [("r", 1.0), ("l", -1.0)]

    init(kinds: [PropKind], guide: HowToGuide, body: Body3D, lift: Double) {
        self.body = body
        self.guide = guide
        self.lift = lift
        self.kinds = kinds
        stance = PlainStance(body: body, guide: guide, kinds: kinds, lift: lift)
        let single = stance.oneArm != nil
        var radius = 0.016, square = 0.0
        let poses = (0...24).map { Figure.interpolate(guide.keyframes, at: Double($0) / 24) }
        let loop = poses.map { placed($0) }
        // How far apart the keyframes ever put the hands.
        let apart = loop.compactMap { p -> Double? in
            guard let r = PropPlan.grip(p.g, p.h, "r"), let l = PropPlan.grip(p.g, p.h, "l") else { return nil }
            return (r.point - l.point).length
        }
        let widest = apart.max() ?? 0

        if kinds.contains(.cable), Builder.ankleCable(guide) {
            ankle = Builder.strapped { s in loop.compactMap { $0.h["foot.\(s)"] } }
        }
        var bar: Bar?
        for kind in kinds where bar == nil && !each {
            switch kind {
            case .barbell: bar = Bar(radius: 0.014, length: 1.0, lowest: 0.225, wide: 0.6)
            case .ezBar: bar = Bar(radius: 0.014, length: 0.65, lowest: 0.15, wide: 0.28)
            case .smith: bar = Bar(radius: 0.015, length: 0.85, lowest: 0.2, wide: 0.55)
            case .dowel: bar = Bar(radius: 0.012, length: 0.7, level: false, wide: 0.6)
            case .trapBar: bar = Bar(radius: 0.015, length: 0, lowest: 0.225, handles: .forward, narrow: 0.33, wide: 0.33, clear: false)
            case .pulldown: bar = Bar(radius: 0.014, length: 0.6, wide: 0.52)
            case .rower: bar = Bar(radius: 0.016, length: 0.28, wide: 0.2)
            case .abWheel: bar = Bar(radius: 0.012, length: 0.13, narrow: 0.085, wide: 0.1, clear: false, rest: .floor)
            case .cable where ankle != nil: break
            case .cable:
                if Builder.twoCables(guide) || Builder.rope(guide) { each = true } else { bar = Bar(radius: 0.014, length: 0.25, level: false, wide: 0.2) }
            case .plate:
                // One plate held by its rim, unless the hands part: then a plate in each.
                if widest < 0.7 && !single {
                    bar = Bar(radius: 0.02, length: 0, handles: .upright, narrow: 0.21, wide: 0.21, clear: false)
                } else {
                    each = true
                    radius = 0.02
                }
            case .kettlebell:
                // Hands that stay together share one bell.
                if widest < 0.32 && widest > 0 && !single {
                    bar = Bar(radius: 0.012, length: 0.11, narrow: 0.055, wide: 0.06)
                } else {
                    each = true
                    radius = 0.012
                }
            case .dumbbell, .suspension, .rings, .skiErg: each = true
            case .landmine:
                // The hands close round the end of the bar.
                each = true
                radius = 0.025
            case .machine where single:
                // One hand on the lever's handle.
                each = true
            case .battleRope:
                each = true
                radius = 0.018
            case .band, .jumpRope:
                each = true
                radius = 0.012
            default: break
            }
        }
        if let b = bar {
            radius = b.radius
            square = b.handles == .along && b.wide > 0.3 ? 0.5 : 0
        }
        guard bar != nil || each else { return }
        for (s, _) in Self.sides {
            guard let grip = body.grip(s, radius: radius, square: square) else { continue }
            grips[s] = grip
            reach[s] = body.reach(s, grip, bend: 5)
        }
        if each { press = Self.press(guide, kinds) }
        if each, kinds.contains(.kettlebell) {
            let fists = loop.contains { p in
                Self.sides.contains { side in
                    guard let elbow = p.h["ulna.\(side.0)"], let wrist = p.h["hand.\(side.0)"] else { return false }
                    return KettlebellHold.share(wrist - elbow) > 0.5
                }
            }
            kettlebell = KettlebellHold(guide, body, fists: fists)
            if let held = kettlebell { grips = held.grips }
        }
        guard var bar, grips.count == 2 else { return }
        if single {
            // One hand holds the bar by itself: nothing to share or carry round the body.
            bar.half = 0
            bar.track = []
            self.bar = bar
            return
        }
        if let seat = Self.seat(guide, kinds: kinds, loop: loop) {
            let load: LegLoad = seat == .front ? .front : seat == .overhead ? .overhead(.bar) : .back
            if seat == .safety { bar.radius = 0.017 }
            if let held = load.grips(body) {
                self.seat = seat
                seatGrips = held
                bar.clear = false
                self.bar = bar
                return
            }
        }
        bar.behind = guide.exerciseName.contains("behind") || carriedBehind(loop, bar)
        if guide.familyID == "hip-thrust-bridge", bar.lowest > 0 {
            bar.rest = .hips
            bar.clear = false
        }

        // The hands keep one distance apart and one way round on the bar through the whole loop.
        let lines = loop.compactMap { follow($0.g, $0.h, bar) }
        var halves: [Double] = [], turned = ["r": 0.0, "l": 0.0]
        for (p, line) in zip(loop, lines) {
            guard let r = centre("r", p.g, p.h), let l = centre("l", p.g, p.h) else { continue }
            halves.append((l - r).dot(line.axis) / 2)
            for (s, _) in Self.sides {
                guard let grip = grips[s], let hand = p.g["hand.\(s)"] else { continue }
                turned[s, default: 0] += (hand * grip.across).dot(line.axis) / Double(loop.count)
            }
        }
        halves.sort()
        bar.half = min(bar.wide, max(bar.narrow, halves.isEmpty ? 0.2 : halves[halves.count / 2]))
        for (s, m) in Self.sides {
            // Overhand unless the keyframes clearly turn the palm up.
            let t = turned[s] ?? 0
            bar.turn[s] = abs(t) > 0.25 ? (t > 0 ? 1 : -1) : -m
        }
        if bar.clear {
            let loops = guide.keyframes.first?.pose == guide.keyframes.last?.pose
            bar.track = track(loop, bar, loops: loops)
            // A bar the keyframes cannot hold behind the body is held in front after all.
            if bar.behind {
                var front = bar
                front.behind = false
                front.track = track(loop, front, loops: loops)
                func strain(_ b: Bar) -> Double {
                    let leaps = zip(b.track, b.track.dropFirst()).map { ($1 - $0).length }.max() ?? 0
                    return leaps + (b.track.map(\.length).max() ?? 0)
                }
                if strain(bar) > 0.4, strain(front) < strain(bar) { bar = front }
            }
        }
        self.bar = bar
    }

    /// The body for one pose, raised onto its equipment, its legs and free arm put where they
    /// go, and balanced on its feet when it stands (see PlainStance).
    func placed(_ pose: JointPose) -> (g: [String: M], h: [String: V], floor: Double?) {
        stance.place(each ? Self.gripped(pose, guide) : pose, body, contacts: guide.contacts)
    }

    /// A weight in each hand held as the name says: thumbs up (a neutral grip, the forearm half
    /// way between palm forward and palm back) for a hammer, neutral, palms-in or parallel grip,
    /// whatever the family's keyframes turn the forearms to.
    static func gripped(_ pose: JointPose, _ guide: HowToGuide) -> JointPose {
        let name = guide.exerciseName
        guard ["hammer", "neutral", "palms in", "palm in", "parallel grip", "palms facing"].contains(where: name.contains),
              !["to neutral", "pronated to", "supinated to", "rotation", "twist"].contains(where: name.contains) else { return pose }
        var p = pose
        p.angles["forearm"] = 0
        p.angles["forearmL"] = 0
        return p
    }

    /// Where a bar rides on the body, when the keyframes carry it there: the hands stay at the
    /// shoulders (or overhead) all loop long, so the bar does not travel along the trunk.
    static func seat(_ guide: HowToGuide, kinds: [PropKind],
                     loop: [(g: [String: M], h: [String: V], floor: Double?)]) -> Seat? {
        guard kinds.contains(.barbell) || kinds.contains(.smith), seatFamilies.contains(guide.familyID) else { return nil }
        let name = guide.exerciseName
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        var ups: [Double] = []
        for p in loop {
            guard let r = p.h["f3a.r"], let l = p.h["f3a.l"], let sr = p.h["humerus.r"], let sl = p.h["humerus.l"] else { continue }
            ups.append(((r + l) * 0.5 - (sr + sl) * 0.5).dot((p.g["thorax"] ?? .identity) * Body3D.up))
        }
        guard let low = ups.min(), let high = ups.max(), high - low < 0.15 else { return nil }
        let up = ups.sorted()[ups.count / 2]
        if has("zercher") { return .zercher }
        // "Front" in the name of a safety bar lift is not a front rack: the bar stays on the back.
        if has("safety bar", "safety squat bar", "ssb ") { return .safety }
        if up > 0.3 { return .overhead }
        guard up > -0.25 else { return nil }
        if guide.familyID == "jerk-push-press"
            || has("front squat", "front rack", "front chest", "front bench squat", "front box squat", "front pause", "clean grip")
            || guide.subtypeID == "front" && !has("goblet", "safety bar", "dumbbell", "kettlebell") {
            return .front
        }
        return .back(low: has("low bar"))
    }

    /// The pose ready for a bar that rides on the body: the shoulder blades under it, and for a
    /// Zercher hold the arms folded under the bar, elbows bent about 125°, forearms up.
    func ready(_ pose: JointPose) -> JointPose {
        var pose = pose
        switch seat {
        case .front?: LegLoad.front.ready(&pose)
        case .overhead?: LegLoad.overhead(.bar).ready(&pose)
        case .zercher?:
            let arm: [String: Double] = ["shoulderFlex": 30, "shoulderAbd": 12, "shoulderRot": 0, "elbowFlex": 125, "forearm": 90,
                                         "wristExt": 0]
            for (k, v) in arm {
                pose.angles[k] = v
                pose.angles[k + "L"] = v
            }
            pose.scapula = nil
        default: break
        }
        return pose
    }

    /// Fits the arms to a bar that rides on the body, and returns the bar's middle and direction.
    func seated(_ seat: Seat, _ g: inout [String: M], _ h: inout [String: V], root: V) -> (mid: V, axis: V)? {
        guard let neck = h["neck"], let thorax = g["thorax"] else { return nil }
        let across = V(1, 0, 0)
        switch seat {
        case .back(let low):
            let at = neck + thorax * (low ? Self.lowBack : LegLoad.onBack)
            let held = LegLoad.back.take(body, seatGrips, at: at, &g, h)
            h = body.place(g, root: root)
            return held.first.map { ($0, across) }
        case .front:
            // The clean grip: the bar lies in the fingers of a wrist bent back, on the front of the
            // shoulders by the throat, the upper arms raised level in front (elbows high).
            let at = neck + thorax * LegLoad.onFront
            for (s, m) in Self.sides {
                guard let grip = seatGrips[s] else { continue }
                body.clasp(s, grip, at: at + V(-m * 0.3, 0, 0), across: V(-m, 0, 0),
                           fingers: thorax * V(0, 0.5, 0.866), pole: thorax * Self.highElbow(m), &g, h)
            }
            h = body.place(g, root: root)
            return (at, across)
        case .safety:
            // The hands hold the handles' ends in front of the chest, elbows down.
            for (s, m) in Self.sides {
                guard let grip = seatGrips[s] else { continue }
                let end = neck + thorax * Self.ssbHandle(m).end
                body.hold(s, grip, at: end, across: thorax * V(-m * 0.05, -0.401, -0.17).unit,
                          pole: thorax * V(-m * 0.25, 0.1, -1), &g, h)
            }
            h = body.place(g, root: root)
            return (neck + thorax * LegLoad.onBack, across)
        case .overhead:
            guard let r = h["humerus.r"], let l = h["humerus.l"] else { return nil }
            let held = LegLoad.overhead(.bar).take(body, seatGrips, at: (r + l) * 0.5 + V(0, 0.02, 0.5), &g, h)
            h = body.place(g, root: root)
            return held.first.map { ($0, across) }
        case .zercher:
            // In the crook of each elbow, on top of the forearm just past the fold.
            var creases: [V] = []
            for s in ["r", "l"] {
                guard let shoulder = h["humerus.\(s)"], let elbow = h["ulna.\(s)"], let wrist = h["hand.\(s)"] else { continue }
                let forearm = (wrist - elbow).unit
                var inside = shoulder - elbow
                inside = inside - forearm * inside.dot(forearm)
                inside = inside.length > 1e-6 ? inside.unit : V(0, 0, 1)
                creases.append(elbow + forearm * 0.06 + inside * 0.045)
            }
            guard creases.count == 2 else { return nil }
            // The hands make fists in front of the chest.
            for s in ["r", "l"] {
                guard let fist = body.grip(s, radius: 0.012), let hand = g["hand.\(s)"] else { continue }
                for (bone, turn) in fist.turns { g[bone] = hand * turn }
            }
            h = body.place(g, root: root)
            let axis = (creases[1] - creases[0]).flat
            return ((creases[0] + creases[1]) * 0.5, axis.length > 0.05 ? axis.unit : across)
        }
    }

    /// Fits the working arm of a one-arm exercise to a bar held in that hand alone. A loaded bar
    /// is held at its middle, front to back, so its plates pass in front of and behind the body;
    /// a bar on rails or on a cable lies across.
    func single(_ side: String, _ bar: Bar, _ g: inout [String: M], _ h: inout [String: V], root: V, floor: Double?) -> (mid: V, axis: V)? {
        guard let grip = grips[side], let shoulder = h["humerus.\(side)"], var point = centre(side, g, h) else { return nil }
        let m = side == "r" ? 1.0 : -1.0
        let left = PlainStance.facing(g).cross(V(0, 0, 1)) * -1
        let ahead = PlainStance.facing(g)
        let lengthwise = bar.lowest > 0.2 && !kinds.contains(.smith)
        let axis = lengthwise ? ahead : left
        // Thumb forward in a neutral grip; overhand across.
        let across = lengthwise ? ahead * -1 : left * -m
        let rods = body.bulk(g, h, walls: false)
        let out = left * -m
        for _ in 0..<12 {
            guard let move = Body3D.wayOut(point, axis: axis, half: lengthwise ? bar.length : 0.12, radius: bar.radius + 0.006,
                                           of: rods, front: out) else { break }
            point = point + move
        }
        if let floor, bar.lowest > 0 { point.z = max(point.z, floor + bar.lowest) }
        if let length = reach[side], (point - shoulder).length > length { point = shoulder + (point - shoulder).unit * length }
        let hinge = (g["humerus.\(side)"] ?? .identity) * body.hingeAxis(side)
        body.hold(side, grip, at: point, across: across, pole: (point - shoulder).cross(hinge), &g, h)
        h = body.place(g, root: root)
        return (centre(side, g, h) ?? point, axis)
    }

    /// The middle of the handle a hand would close on, as the hand is posed.
    func centre(_ s: String, _ g: [String: M], _ h: [String: V]) -> V? {
        guard let grip = grips[s], let wrist = h["hand.\(s)"], let hand = g["hand.\(s)"] else { return nil }
        return wrist + hand * grip.centre
    }

    /// The bar as it would lie if it simply followed the hands: its middle, its direction (to
    /// the body's left) and the way the chest faces, square to it.
    func follow(_ g: [String: M], _ h: [String: V], _ bar: Bar) -> (mid: V, axis: V, front: V)? {
        guard let r = centre("r", g, h), let l = centre("l", g, h) else { return nil }
        var mid = (r + l) * 0.5
        let between = l - r
        var axis = between.length > 0.08 ? between.unit : (g["thorax"] ?? .identity) * V(1, 0, 0)
        if bar.level {
            let flat = ["thorax", "pelvis"].map { ((g[$0] ?? .identity) * V(1, 0, 0)).flat }.first { $0.length > 0.3 }
            if let flat { axis = flat.unit } else if between.flat.length > 0.08 { axis = between.flat.unit }
        }
        switch bar.rest {
        case .hips: if let pelvis = h["pelvis"] { mid = pelvis + V(0, 0, 0.16) }
        case .floor: mid.z = 0.09
        case nil: break
        }
        var front = (g["thorax"] ?? .identity) * Body3D.forward * (bar.behind ? -1 : 1)
        front = front - axis * front.dot(axis)
        front = front.length > 1e-6 ? front.unit : axis.cross(V(0, 0, 1)).unit
        return (mid, axis, front)
    }

    /// The keyframes hold the bar behind the shoulders (a squat's bar on the back) whenever the
    /// hands are up at the shoulders or the head.
    func carriedBehind(_ loop: [(g: [String: M], h: [String: V], floor: Double?)], _ bar: Bar) -> Bool {
        var depths: [Double] = []
        for p in loop {
            guard let line = follow(p.g, p.h, bar), let r = p.h["humerus.r"], let l = p.h["humerus.l"] else { continue }
            let thorax = p.g["thorax"] ?? .identity
            let from = line.mid - (r + l) * 0.5
            if abs(from.dot(thorax * Body3D.up)) < 0.3 { depths.append(from.dot(thorax * Body3D.forward)) }
        }
        depths.sort()
        return !depths.isEmpty && depths[depths.count / 2] < -0.02
    }

    /// Where each hand closes on a bar centred at `mid`.
    func target(_ s: String, _ m: Double, mid: V, axis: V, _ bar: Bar) -> V { mid - axis * (m * bar.half) }

    /// `mid` moved out of the body and off the floor, and then back within both arms' reach.
    func settle(_ mid: V, axis: V, front: V, rods: [BulkRod], _ h: [String: V], _ bar: Bar, floor: Double?) -> V {
        var c = mid
        for _ in 0..<4 {
            let before = c
            if bar.clear {
                for _ in 0..<12 {
                    guard let move = Body3D.wayOut(c, axis: axis, half: bar.length, radius: bar.radius + 0.006, of: rods, front: front) else { break }
                    c = c + move
                }
            }
            if let floor, bar.lowest > 0 { c.z = max(c.z, floor + bar.lowest) }
            for _ in 0..<4 {
                var moved = false
                for (s, m) in Self.sides {
                    guard let shoulder = h["humerus.\(s)"], let length = reach[s] else { continue }
                    let d = target(s, m, mid: c, axis: axis, bar) - shoulder
                    if d.length > length {
                        c = c - d.unit * (d.length - length)
                        moved = true
                    }
                }
                if !moved { break }
            }
            if (c - before).length < 1e-5 { break }
        }
        return c
    }

    /// How far the bar has to move off the hands' line at each moment of the loop to stay out of
    /// the body. Worked out for the whole loop at once, so the bar keeps to one side of whatever
    /// it meets (it comes down onto the thighs and stays on top of them) and eases out and back
    /// instead of jumping.
    func track(_ loop: [(g: [String: M], h: [String: V], floor: Double?)], _ bar: Bar, loops: Bool) -> [V] {
        let n = loop.count
        let lines = loop.map { follow($0.g, $0.h, bar) }
        let rods = loop.map { body.bulk($0.g, $0.h, behind: bar.behind) }
        guard n > 1, lines.allSatisfy({ $0 != nil }) else { return [] }
        func settled(_ i: Int, _ d: V) -> V {
            let line = lines[i]!
            return settle(line.mid + d, axis: line.axis, front: line.front, rods: rods[i], loop[i].h, bar, floor: loop[i].floor) - line.mid
        }
        var d = [V](repeating: V(0, 0, 0), count: n)
        /// An offset eased a little toward `to`, never by so much that it could cross a limb.
        func eased(_ from: V, toward to: V, _ share: Double) -> V {
            let step = (to - from) * share
            return from + (step.length > 0.03 ? step.unit * 0.03 : step)
        }
        // Start where the bar is clear and furthest out on its own side, if it ever is clear,
        // and carry it on from there: it then meets the body from the side it was really on.
        func out(_ i: Int) -> Double {
            guard let hips = loop[i].h["pelvis"] else { return 0 }
            return (lines[i]!.mid - hips).dot(lines[i]!.front)
        }
        let clear = (0..<n).filter { i in
            Body3D.wayOut(lines[i]!.mid, axis: lines[i]!.axis, half: bar.length, radius: bar.radius + 0.006, of: rods[i],
                          front: lines[i]!.front) == nil
        }.max { out($0) < out($1) }
        let start = clear ?? 0
        if clear == nil {
            // Never clear: it starts on its own side of whatever it is in.
            let line = lines[start]!
            let far = (0...30).first {
                Body3D.wayOut(line.mid + line.front * (0.02 * Double($0)), axis: line.axis, half: bar.length, radius: bar.radius + 0.006,
                              of: rods[start], front: line.front) == nil
            }
            d[start] = line.front * (0.02 * Double(far ?? 2))
        }
        d[start] = settled(start, d[start])
        /// The bar carried from where it was at moment `j` to moment `i`, in steps short enough
        /// that hands moving fast drag it along the body and not through it.
        func carried(_ i: Int, from j: Int) -> V {
            let line = lines[i]!
            var c = lines[j]!.mid + d[j]
            let goal = line.mid + eased(d[j], toward: V(0, 0, 0), 0.15)
            let steps = max(1, Int(((goal - c).length / 0.03).rounded(.up)))
            let stride = (goal - c) * (1 / Double(steps))
            for _ in 0..<steps {
                c = settle(c + stride, axis: line.axis, front: line.front, rods: rods[i], loop[i].h, bar, floor: loop[i].floor)
            }
            return c - line.mid
        }
        if loops {
            // Round the loop once; its last moment is its first.
            let m = n - 1
            let first = start % m
            d[first] = d[start]
            for k in 1..<m {
                let i = (first + k) % m
                d[i] = carried(i, from: (i + m - 1) % m)
            }
            d[m] = d[0]
        } else {
            for i in stride(from: start + 1, to: n, by: 1) { d[i] = carried(i, from: i - 1) }
            for i in stride(from: start - 1, through: 0, by: -1) { d[i] = carried(i, from: i + 1) }
        }
        // Then let it spring back toward the hands wherever it can, evenly through the loop. It
        // goes a little at a time, so it slides along whatever it rests on and never through it.
        let stiff = 1.5
        for _ in 0..<60 {
            for i in 0..<n {
                var before = i > 0 ? d[i - 1] : nil, after = i < n - 1 ? d[i + 1] : nil
                if loops {
                    if i == 0 { before = d[n - 2] }
                    if i == n - 1 { after = d[1] }
                }
                let around = [before, after].compactMap { $0 }
                let pull = around.reduce(V(0, 0, 0), +) * (stiff / (1 + stiff * Double(around.count)))
                d[i] = settled(i, eased(d[i], toward: pull, 0.35))
            }
            if loops { d[n - 1] = d[0] }
        }
        return d
    }

    /// Closes the hand of side `s` on the handle of its own that it holds, where the keyframes put
    /// the hand. A kettlebell that comes up on the fist also turns the forearm under it.
    func close(_ s: String, _ g: inout [String: M], _ h: [String: V], _ held: inout Held) {
        if let kettlebell, let taken = kettlebell.take(s, body, &g, h) {
            held.bells[s] = taken.toward
            held.grips[s] = taken.grip
            return
        }
        guard let grip = grips[s] else { return }
        level(s, grip, &g, h)
        guard let hand = g["hand.\(s)"] else { return }
        for (bone, turn) in grip.turns { g[bone] = hand * turn }
    }

    /// Which way the handles of a dumbbell press lie: front to back with the palms in, or in one
    /// line across the body with the palms forward. Both hands then mirror each other, and no
    /// handle is drawn on a slant because the keyframes turn the upper arm.
    enum Press: Sendable { case palmsIn, palmsForward }

    /// The words of a plain overhead press with the palms forward (ACE, "Seated Overhead Press":
    /// the dumbbells at the shoulders, palms forward).
    static let plainPress: Set<String> = ["dumbbell", "bench", "seated", "standing", "one", "single", "arm", "hand", "alternate",
                                          "alternating", "opposite", "overhead", "shoulder", "shoulders", "press", "military", "half",
                                          "kneeling", "z", "on", "stability", "exercise", "ball", "sitting"]

    static func press(_ guide: HowToGuide, _ kinds: [PropKind]) -> Press? {
        let name = guide.exerciseName
        if name.contains("press"), gripped(JointPose(angles: ["forearm": 90]), guide).angles["forearm"] == 0 { return .palmsIn }
        guard guide.familyID == "overhead-press", kinds.contains(.dumbbell),
              [nil, "dumbbell", "seated"].contains(guide.subtypeID) else { return nil }
        return LegLoad.words(guide).isSubset(of: plainPress) ? .palmsForward : nil
    }

    /// Turns the handle of a press level, as `press` says, round where the keyframes put its
    /// middle. The hand stays on the same spot.
    private func level(_ s: String, _ grip: HandGrip, _ g: inout [String: M], _ h: [String: V]) {
        guard let press, let c = centre(s, g, h), let shoulder = h["humerus.\(s)"], let elbow = h["ulna.\(s)"],
              let wrist = h["hand.\(s)"], c.z > shoulder.z - 0.12 else { return }
        let m = s == "r" ? 1.0 : -1.0
        let thorax = g["thorax"] ?? .identity, left = thorax * V(1, 0, 0), fore = (wrist - elbow).unit
        /// `line` tilted with a forearm that leans along it, so the wrist bends sideways no
        /// more than 10°.
        func eased(_ line: V) -> V {
            let lean = line.dot(fore), most = sin(10 * Double.pi / 180)
            guard abs(lean) > most else { return line }
            let square = (line - fore * lean).unit
            return square * (1 - most * most).squareRoot() + fore * (lean > 0 ? most : -most)
        }
        let hinge = (g["humerus.\(s)"] ?? .identity) * body.hingeAxis(s)
        var pole = (c - shoulder).cross(hinge).unit
        let bend = acos(min(1, max(-1, (elbow - shoulder).unit.dot(fore)))) * 180 / .pi
        let across: V
        switch press {
        case .palmsIn:
            guard c.z > shoulder.z else { return }
            // Lying back, front to back is from the head to the feet.
            let ahead = thorax * Body3D.forward
            across = eased(abs(ahead.dot(fore)) > 0.7 ? left.cross(fore) : ahead)
        case .palmsForward:
            // A long arm has its elbow turned out to the side, so the forearm can bring the palm forward.
            let x = min(1, max(0, (60 - bend) / 50)), long = x * x * (3 - 2 * x)
            pole = pole * (1 - long) + thorax * V(-m, -0.3, 0).unit * long
            across = eased(left) * -m
        }
        // The wrist bends back a little, no more; the elbow keeps the bend the keyframes give it.
        var straight = grip
        straight.wristBack = min(15, grip.wristBack)
        var at = c
        for _ in 0..<4 {
            let made = body.hold(s, straight, at: at, across: across, pole: pole, &g, h)
            let long = Body3D.span(1, 1, bend: bend) - Body3D.span(1, 1, bend: made)
            guard abs(made - bend) > 0.5 else { break }
            at = at + (at - shoulder).unit * (long * (elbow - shoulder).length)
        }
    }

    /// The body at one pose with its hands closed on what they hold. `t` is the moment of the
    /// loop the pose belongs to.
    func frame(_ pose: JointPose, at t: Double) -> (frame: BodyFrame, held: Held) {
        var (g, h, floor) = placed(seat == nil ? pose : ready(pose))
        var held = Held()
        guard let root = h["pelvis"] else { return (body.made(g, h, floor: floor), held) }
        let free = stance.oneArm.map { $0 == "r" ? "l" : "r" }

        if let bar, let side = stance.oneArm {
            held.bar = single(side, bar, &g, &h, root: root, floor: floor)
        } else if bar != nil, let seat {
            held.bar = seated(seat, &g, &h, root: root)
        } else if let bar, let line = follow(g, h, bar) {
            var mid = line.mid
            if bar.rest == nil {
                var d = V(0, 0, 0)
                if bar.track.count > 1 {
                    let x = min(1, max(0, t)) * Double(bar.track.count - 1)
                    let i = min(bar.track.count - 2, Int(x))
                    d = mix(bar.track[i], bar.track[i + 1], x - Double(i))
                }
                mid = settle(mid + d, axis: line.axis, front: line.front, rods: body.bulk(g, h, behind: bar.behind), h, bar, floor: floor)
            }
            let up = V(0, 0, 1)
            let forward = line.axis.cross(up).unit
            var miss = V(0, 0, 0)
            for (s, m) in Self.sides {
                guard let grip = grips[s], let shoulder = h["humerus.\(s)"] else { continue }
                let point = target(s, m, mid: mid, axis: line.axis, bar)
                let across: V
                switch bar.handles {
                case .along: across = line.axis * (bar.turn[s] ?? -m)
                case .forward: across = forward * -1
                case .upright: across = line.axis.cross(line.front)
                }
                // The elbow keeps bending the way the keyframes turned it.
                let hinge = (g["humerus.\(s)"] ?? .identity) * body.hingeAxis(s)
                body.hold(s, grip, at: point, across: across, pole: (point - shoulder).cross(hinge), &g, h)
            }
            h = body.place(g, root: root)
            for (s, m) in Self.sides {
                guard let c = centre(s, g, h) else { continue }
                miss = miss + (c - target(s, m, mid: mid, axis: line.axis, bar)) * 0.5
            }
            // Arms that could not reach still have the bar in their hands.
            if bar.rest == nil { mid = mid + miss }
            held.bar = (mid, line.axis)
        } else if each {
            for (s, _) in Self.sides where s != free { close(s, &g, h, &held) }
            h = body.place(g, root: root)
        }
        for (s, _) in Self.sides {
            // The free hand of a one-arm exercise holds nothing.
            if s == free || held.bells[s] != nil { continue }
            if seat != nil, let open = PropPlan.grip(g, h, s) {
                held.grips[s] = open
            } else if let grip = grips[s], let c = centre(s, g, h), let hand = g["hand.\(s)"] {
                held.grips[s] = PropPlan.Grip(point: c, across: hand * grip.across, palm: hand * grip.palm, fingers: hand * grip.along)
            } else if let open = PropPlan.grip(g, h, s) {
                held.grips[s] = open
            }
        }
        return (body.made(g, h, floor: floor), held)
    }
}

// MARK: - Where the plain picture puts the body

/// What the plain picture does to the body beyond the keyframes' own contacts, for an exercise
/// nothing stages:
/// - a body lifted onto a bench or a ball whose keyframes keep the feet down has its feet flat
///   on the floor (beside the bench, in front of the ball), the knees bent about 85°; one whose
///   name puts the feet on a bench lies on the floor with the calves on the bench;
/// - a body that stands on both flat feet has its hips moved until its weight is over the
///   middle of the feet, as a person standing still keeps it; the trunk keeps the keyframes' lean;
/// - a one-arm exercise takes the other arm out of the work: its hand rests on the belly
///   lying down, braces on the front thigh bent over (with the feet staggered), rests on the
///   thigh sitting, or the arm hangs at the side.
struct PlainStance: Sendable {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// Where the free hand of a one-arm exercise goes.
    enum Free: Sendable, Equatable {
        case hang, belly, thigh, lap
        /// Flat on a bench top at this point, in front of the free shoulder.
        case bench(V)
    }

    /// The knee bend of a body lying on a bench with its feet on the floor (NSCA five-point
    /// position: feet flat, knees about a right angle).
    static let lyingKnee = 85.0
    /// How far the feet stand out from the body's middle line beside a bench.
    static let besideBench = 0.25
    /// The staggered stance of a one-arm bent-over exercise: the free side's foot this far in
    /// front of where the feet stood, the working side's this far behind.
    static let stagger = (front: 0.22, back: 0.16)
    /// How far down the front thigh, from hip to knee, the free hand rests, and the thigh's half
    /// thickness there.
    static let onThigh = 0.75, thighSkin = 0.065, lapSkin = 0.085
    /// Contact words that put only the feet (or hands on a bar) on the floor.
    static let standingWords: Set<String> = ["feet", "foot", "heels", "bar"]
    /// Equipment that pushes or pulls the body, or holds it up, so it does not stand balanced
    /// on its feet alone.
    static let held: Set<PropKind> = [.cable, .pulldown, .band, .suspension, .rings, .sled, .battleRope, .skiErg, .rower,
                                      .pullUpBar, .dipBars, .poles, .machine, .smith, .bench, .box, .step, .bosu,
                                      .stabilityBall, .reformer, .treadmill, .bike, .elliptical, .stairs, .climber,
                                      .parallettes, .landmine]

    /// A BOSU: a dome 25 cm high on a base 66 cm across, drawn as half of a flattened ball.
    static let domeHeight = 0.25, domeBase = 0.33
    /// How far from the dome's middle each foot stands, at most.
    static let domeStance = 0.15
    /// The dome's surface over the point `p` (its distance from the middle kept inside the
    /// base), and its outward normal there.
    static func dome(_ centre: V, at p: V) -> (point: V, normal: V) {
        let a = domeBase, h = domeHeight
        var flat = (p - centre).flat
        if flat.length > a * 0.95 { flat = flat.unit * (a * 0.95) }
        let d = flat.length
        let z = h * max(0, 1 - d * d / (a * a)).squareRoot()
        let point = V(centre.x + flat.x, centre.y + flat.y, z)
        return (point, V(flat.x / (a * a), flat.y / (a * a), z / (h * h)).unit)
    }

    /// What the hands can hold on to while the feet stand: it takes part of the weight.
    static let holds: Set<PropKind> = [.suspension, .rings, .cable, .band]
    /// The families whose standing body may sit back against what the hands hold.
    static let supportFamilies: Set<String> = ["squat", "single-leg-squat", "lunge-split-squat", "squat-hold", "wall-sit"]
    /// How far behind the middle of the feet a body held by its hands may have its weight.
    static let sitBackHeld = 0.4

    /// What a body hangs or pushes up from: a one-arm exercise on these is another picture.
    static let hanging: Set<PropKind> = [.pullUpBar, .rings, .suspension, .dipBars, .parallettes]

    let lift: Double
    /// Where the planted ankles of a lying body go, and which way each knee points.
    private(set) var ankles: [String: V] = [:]
    private(set) var poles: [String: V] = [:]
    /// The calves rest on a bench: the feet hang square to the shins.
    private(set) var feetUp = false
    /// How high the hips lie on the floor of a body with its calves up on a bench: a crunch
    /// curls the trunk up off the floor, never the seat.
    private(set) var seat: Double?
    /// The lower back's arch is taken by the hips, so the seat and the upper back both lie on
    /// the bench (the five points of contact).
    private(set) var level = false
    /// A standing body is balanced over its feet.
    private(set) var balance = false
    /// The post that hands holding on to "a support" grip, on the floor in front of them.
    private(set) var post: V?
    /// Standing on the dome of a BOSU: its middle on the floor, between where the feet stand.
    private(set) var dome: V?
    /// The hands hold on to something that takes part of the weight (straps, a cable, a band, a
    /// post): the weight may sit behind the feet, as far back as the keyframes lean it.
    private(set) var supported = false
    /// The working side of a one-arm exercise, and where the other hand goes.
    private(set) var oneArm: String?
    private(set) var free = Free.hang
    /// How far (degrees) the fingers of a hand on the lap turn in from the line of the thigh. The elbow is
    /// out to the side, so a hand in line with the thigh bends far to the little finger.
    private(set) var lapTurn = 0.0
    /// The staggered feet of a one-arm exercise done bent over, from where the feet stood.
    private(set) var stagger: [String: V] = [:]
    /// Where the ankles of a balanced body stand flat at the start: feet that lift off the
    /// floor later in the keyframes (toes and all) stay planted here.
    private(set) var base: [String: V] = [:]
    private(set) var baseTurn: [String: Double] = [:]
    let idle: HandPress?
    let open: HandGrip?

    init(body: Body3D, guide: HowToGuide, kinds: [PropKind], lift: Double) {
        self.lift = lift
        idle = body.flatHand(Self.freeSide(guide) ?? "l", spread: 1.0)
        if guide.familyID == "overhead-press" { lapTurn = 24 }
        open = body.grip("l", radius: BenchStagings.openHand)
        let keys = guide.keyframes
        guard !keys.isEmpty else { return }
        let raw = (0...12).map { i -> (g: [String: M], h: [String: V], floor: Double?) in
            var p = body.posed(Figure.interpolate(keys, at: Double(i) / 12), contacts: guide.contacts)
            if lift != 0 { p.h = p.h.mapValues { $0 + V(0, 0, lift) } }
            return p
        }
        guard let first = raw.first, let pelvis = first.h["pelvis"], let neck = first.h["neck"] else { return }
        let thorax = first.g["thorax"] ?? .identity
        let lying = abs(neck.z - pelvis.z) < 0.3
        let faceUp = (thorax * Body3D.forward).z > 0.5
        let words = Set(guide.contacts.map { $0.lowercased() })

        // Lying back on a bench or a ball, with the feet down in the keyframes: the feet go to the floor.
        let feetDown = words.contains { $0.contains("feet") || $0.contains("foot") }
            && raw.allSatisfy { p in ["r", "l"].allSatisfy { (p.h["foot.\($0)"]?.z ?? 1) - lift < 0.2 } }
        let name = guide.exerciseName
        if lying, faceUp, Self.feetOnBench(guide) {
            feetUp = true
            seat = pelvis.z
            legs(body, first.h, up: true)
        } else if lying, faceUp, lift > 0, feetDown, !name.contains("decline"),
                  kinds.contains(.bench) || kinds.contains(.stabilityBall),
                  !kinds.contains(.machine), !kinds.contains(.reformer) {
            level = kinds.contains(.bench)
            var start = first.h
            if level {
                start = body.posed(Self.leveled(Figure.interpolate(keys, at: 0)), contacts: guide.contacts).h
                if let back = Self.back(raw[0].h), let now = Self.back(start) {
                    start = start.mapValues { $0 + V(0, 0, back - lift - now) }
                }
                if lift != 0 { start = start.mapValues { $0 + V(0, 0, lift) } }
            }
            legs(body, start, up: false, ball: !kinds.contains(.bench))
        }

        // Standing on the feet alone, with nothing that holds or pulls the body.
        let feetOnly = guide.contacts.isEmpty || words.allSatisfy { w in Self.standingWords.contains { w.contains($0) } }
        let steady = lift == 0 && feetOnly && ankles.isEmpty
            && !["wall", "lean", "leaning", "against", "jump", "hop", "kick"].contains { name.contains($0) }
        balance = steady && kinds.allSatisfy { !Self.held.contains($0) }
        // Held on by the hands: a squat on suspension straps, a cable or a band, or one that
        // holds on to a support.
        let toward = Self.facing(first.g)
        let reaching = ["r", "l"].allSatisfy { s in
            guard let hand = first.h["hand.\(s)"], let shoulder = first.h["humerus.\(s)"] else { return false }
            return (hand - shoulder).dot(toward) > 0.3
        }
        let byName = ["supported", "with support", "assisted", "holding"].contains(where: name.contains)
            && kinds.allSatisfy { $0 == .mat } && reaching
        let holding = kinds.contains(where: Self.holds.contains) && kinds.allSatisfy { !Self.held.contains($0) || Self.holds.contains($0) }
            || byName
        if steady, holding, Self.supportFamilies.contains(guide.familyID) {
            balance = true
            supported = true
            if byName, let r = first.h["hand.r"], let l = first.h["hand.l"] {
                // Nothing in the hands: they hold a post in front of them.
                let mid = (r + l) * 0.5
                post = V(mid.x, mid.y, 0) + toward * 0.05
            }
        }
        // Both feet on the dome of a BOSU: balanced over the feet, each foot tilted to the dome.
        // (Not one that sits or kneels on it: the family's standing keyframes do not show that.)
        if steady, kinds.contains(.bosu), kinds.allSatisfy({ !Self.held.contains($0) || $0 == .bosu }),
           !["sit", "seated", "kneel", "lying", "plank", "push"].contains(where: name.contains),
           let floor = first.floor, let r = first.h["foot.r"], let l = first.h["foot.l"],
           max(r.z, l.z) - floor < body.ankleHeight + 0.03, (r - l).flat.length < 0.6 {
            balance = true
            dome = (r + l) * 0.5 + toward * 0.055
        }
        if balance, let floor = first.floor {
            for s in ["r", "l"] {
                guard let ankle = first.h["foot.\(s)"], let toe = body.tip("toes.\(s)", first.g, first.h),
                      abs(ankle.z - floor - body.ankleHeight) < 0.03, toe.z - floor < 0.04 else { base = [:]; break }
                base[s] = ankle
                baseTurn[s] = Self.turnout(s, ankle: ankle, toe: toe)
            }
        }

        // One arm at a time: where the other hand goes.
        if let side = Self.working(guide, kinds) {
            oneArm = side
            let trunk = neck - pelvis
            let lean = acos(min(1, max(-1, trunk.unit.z))) * 180 / .pi
            let standing = first.floor.map { pelvis.z - $0 > 0.75 } ?? false
            if lying && faceUp {
                free = side == "r" ? .belly : .hang
            } else if standing && lean > 35 {
                free = .thigh
                let forward = Self.facing(first.g)
                let other = side == "r" ? "l" : "r"
                if let a = first.h["foot.\(other)"] { stagger[other] = a + forward * Self.stagger.front }
                if let a = first.h["foot.\(side)"] { stagger[side] = a - forward * Self.stagger.back }
                if name.contains("bench"), let shoulder = first.h["humerus.\(other)"], let grip = open {
                    // The free hand on a bench in front of its shoulder, the arm all but straight.
                    let down = body.reach(other, grip, bend: 8)
                    let at = shoulder + forward * 0.05 - V(0, 0, down)
                    if at.z > 0.35 { free = .bench(at) }
                }
                balance = false
            } else if !standing, PropPlan.sits([body.made(first.g, first.h, floor: first.floor)]) {
                free = .lap
            }
        }
    }

    /// The side that works in a one-arm exercise ("left" in the name makes it the left), or nil.
    static func working(_ guide: HowToGuide, _ kinds: [PropKind]) -> String? {
        let name = guide.exerciseName
        guard ["one arm", "single arm", "one hand", "single hand", "one-arm", "single-arm", "unilateral"].contains(where: name.contains),
              !["alternate", "alternating", "each arm", "both arms"].contains(where: name.contains),
              !kinds.contains(where: Self.hanging.contains) else { return nil }
        // A one-arm move done holding on with the other hand in plank or on the floor is another picture.
        guard !guide.contacts.contains(where: { $0.lowercased().contains("hand") }) else { return nil }
        return name.contains("left") ? "l" : "r"
    }

    static func freeSide(_ guide: HowToGuide) -> String? {
        guard ["one arm", "single arm", "one hand", "single hand", "unilateral"].contains(where: guide.exerciseName.contains) else { return nil }
        return guide.exerciseName.contains("left") ? "r" : "l"
    }

    /// The name puts the feet (or the calves) up on a bench while the body lies on the floor.
    static func feetOnBench(_ guide: HowToGuide) -> Bool {
        let name = guide.exerciseName
        return ["feet on bench", "legs on bench", "feet on a bench", "legs on a bench", "feet up on bench", "feet on the bench",
                "legs on the bench", "calves on bench"].contains(where: name.contains)
    }

    /// The way the hips face, flat on the floor.
    static func facing(_ g: [String: M]) -> V {
        let left = ((g["pelvis"] ?? .identity) * V(1, 0, 0)).flat
        return left.length > 0.3 ? left.unit.cross(V(0, 0, 1)) : V(0, -1, 0)
    }

    /// Where the planted feet of a lying body go: flat on the floor beside the bench (or in
    /// front of a ball), or with the calves up on a bench, found from the hips as they first lie.
    private mutating func legs(_ body: Body3D, _ h: [String: V], up: Bool, ball: Bool = false) {
        guard let pelvis = h["pelvis"], let neck = h["neck"] else { return }
        let along = (pelvis - neck).flat
        guard along.length > 0.2 else { return }
        let toward = along.unit
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let hip = h["femur.\(s)"], let rHip = body.head["femur.\(s)"], let rKnee = body.head["shin.\(s)"],
                  let rAnkle = body.head["foot.\(s)"] else { continue }
            let thigh = (rKnee - rHip).length, shin = (rAnkle - rKnee).length
            var out = (hip - pelvis).flat
            out = out - toward * out.dot(toward)
            out = out.length > 1e-6 ? out.unit : toward.cross(V(0, 0, m))
            if up {
                // Thighs upright, shins level along the bench.
                ankles[s] = hip + out * 0.03 + V(0, 0, thigh * 0.97) + toward * (shin * 0.97)
                // The knee points up and back toward the head, off the line from hip to ankle.
                poles[s] = V(0, 0, 1) - toward
            } else {
                let leg = Body3D.span(thigh, shin, bend: Self.lyingKnee)
                let wide = ball ? abs((hip - pelvis).dot(out)) + 0.08 : Self.besideBench
                let aside = wide - abs((hip - pelvis).dot(out))
                let drop = hip.z - body.ankleHeight
                let forward = max(0.04, leg * leg - drop * drop - aside * aside).squareRoot()
                let at = pelvis.flat + out * wide + toward * (forward + (hip - pelvis).dot(toward))
                ankles[s] = V(at.x, at.y, body.ankleHeight)
                poles[s] = toward + V(0, 0, 0.5) + out * 0.25
            }
        }
    }

    /// A body lying back with its lower back arched, turned so the hips take half the arch:
    /// the pelvis tips down toward the bench as far as the chest tips up, so the seat and the
    /// upper back both lie on the bench, the arch between them.
    /// The lower of the hips and the chest of a body lying back.
    static func back(_ h: [String: V]) -> Double? {
        guard let pelvis = h["pelvis"], let thorax = h["thorax"] else { return nil }
        return min(pelvis.z, thorax.z)
    }

    static func leveled(_ pose: JointPose) -> JointPose {
        var p = pose
        guard let trunk = pose.angles["trunk"], let lumbar = pose.angles["lumbar"], lumbar < 0, abs(trunk + 90) < 10 else { return p }
        p.angles["trunk"] = trunk - lumbar / 2
        return p
    }

    /// How far forward the rib cage leans, in degrees, however the body is laid on its contacts
    /// (kneeling, the keyframes' trunk lean and the lower back's bend all count).
    static func tilt(_ g: [String: M]) -> Double? {
        guard let thorax = g["thorax"] else { return nil }
        let f = thorax * Body3D.forward
        return asin(min(1, max(-1, -f.z))) * 180 / .pi
    }

    /// The pose with the free arm of a one-arm exercise hanging at the side, straight down
    /// however the trunk leans, and the working arm as the keyframes have it.
    static func freed(_ pose: JointPose, working side: String, tilt: Double? = nil, sway: Bool = true) -> JointPose {
        var p = pose
        // The arm hangs straight down from the rib cage, which leans by the trunk and half the
        // lower back's bend. Standing nearly upright (under about 10°, with `sway`) it hangs along
        // the side and goes with the trunk's sway, as a relaxed arm does; between 10° and 20° it
        // eases from one to the other.
        let trunk = tilt ?? (pose.angles["trunk"] ?? 0) + (pose.angles["lumbar"] ?? 0) / 2
        let x = sway ? min(1, max(0, (abs(trunk) - 10) / 10)) : 1, ease = x * x * (3 - 2 * x)
        let lean = min(60, max(-20, trunk)) * ease
        let hang: [String: Double] = ["shoulderFlex": lean, "shoulderAbd": 7, "shoulderRot": 0, "elbowFlex": 10, "forearm": 0,
                                      "wristExt": 0]
        if side == "r" {
            for (k, v) in hang { p.angles[k + "L"] = v }
        } else {
            for k in hang.keys { p.angles[k + "L"] = pose.angles[k + "L"] ?? pose.angles[k] }
            for (k, v) in hang { p.angles[k] = v }
        }
        // Each shoulder blade turns as far as its own arm is raised.
        p.scapula?.upRot = nil
        return p
    }

    /// The body for one pose: posed on its contacts, raised onto its equipment, the legs and
    /// the free arm put where they go, and a standing body balanced over its feet.
    func place(_ pose: JointPose, _ body: Body3D, contacts: [String]) -> (g: [String: M], h: [String: V], floor: Double?) {
        var pose = pose
        // How low the back lies as the keyframes have it: the bench is built to that.
        let back = level ? Self.back(body.posed(pose, contacts: contacts).h) : nil
        if level { pose = Self.leveled(pose) }
        if let side = oneArm { pose = Self.freed(pose, working: side, tilt: Self.tilt(body.posed(pose, contacts: contacts).g)) }
        var (g, h, floor) = body.posed(pose, contacts: contacts)
        if let back, let now = Self.back(h) { h = h.mapValues { $0 + V(0, 0, back - now) } }
        if let seat, let now = h["pelvis"]?.z { h = h.mapValues { $0 + V(0, 0, seat - lift - now) } }
        if lift != 0 { h = h.mapValues { $0 + V(0, 0, lift) } }
        guard let root = h["pelvis"] else { return (g, h, floor) }
        if !ankles.isEmpty {
            for s in ["r", "l"] {
                guard let ankle = ankles[s], let pole = poles[s] else { continue }
                body.plant(s, ankle: ankle, foot: .identity, pole: pole, &g, h)
                // Calves on a bench: the feet square to the shins, toes up.
                if feetUp, let shin = g["shin.\(s)"] {
                    g["foot.\(s)"] = shin * M.x(-8)
                    g["toes.\(s)"] = shin * M.x(-8)
                }
            }
            h = body.place(g, root: root)
        } else if (balance || !stagger.isEmpty), let floor {
            stand(pose, body, &g, &h, floor: floor)
        }
        if let side = oneArm { rest(side, body, &g, &h) }
        return (g, h, floor)
    }

    /// Stands the body on its feet (staggered for a one-arm exercise bent over) with its weight,
    /// arms included, over the middle of the feet. The trunk keeps its lean and the knees their
    /// bend; the hips move.
    private func stand(_ pose: JointPose, _ body: Body3D, _ g: inout [String: M], _ h: inout [String: V], floor: Double) {
        var prints: [LegFootprint] = []
        for s in ["r", "l"] {
            guard var ankle = h["foot.\(s)"], let toe = body.tip("toes.\(s)", g, h) else { return }
            var turnout = Self.turnout(s, ankle: ankle, toe: toe)
            // A foot stays where it first stood flat, unless it has stepped away: hips and knees
            // that turn and spread do not slide it over the floor or tip it onto its edge.
            let flat = abs(ankle.z - floor - body.ankleHeight) < 0.03 && toe.z - floor < 0.04
            if stagger.isEmpty {
                let point = pose.angles[s == "r" ? "ankleDorsi" : "ankleDorsiL"] ?? pose.angles["ankleDorsi"] ?? 0
                if let at = base[s], (at - ankle).flat.length < 0.3 {
                    // A heel the keyframes raise (the ankle pointed, or a back heel up in a split
                    // stance) stays up as it is.
                    if !flat, point <= -5 || (at - ankle).flat.length <= 0.05 && toe.z - floor < 0.04 { return }
                    ankle = at
                    turnout = baseTurn[s] ?? turnout
                } else if !flat {
                    return
                }
            }
            if let moved = stagger[s] { ankle = moved }
            guard var print = body.footprint(s, x: ankle.x, y: ankle.y, turnout: turnout, floor: floor) else { return }
            if let dome { print = Self.onDome(print, dome, floor: floor) }
            prints.append(print)
        }
        guard let pelvis = h["pelvis"], h["thorax"].map({ $0.z - floor > 0.6 }) ?? false, pelvis.z - floor > 0.4 else { return }
        // The arms' weight goes with the trunk; it is a tenth of the body's (Winter).
        let arms = body.arms(g, h)
        let load = (at: arms - pelvis, mass: 0.1 / 0.9)
        let right = pose.angles["kneeFlex"] ?? 0
        let knee = (right + (pose.angles["kneeFlexL"] ?? right)) / 2
        let turn = pose.angles["hipRot"] ?? 0
        // In a staggered stance the weight goes over the front foot, which takes the bent knee;
        // the back leg reaches back long.
        let front = oneArm.flatMap { stagger[$0 == "r" ? "l" : "r"] }
        var over = front.map { $0.y }
        if supported {
            // The weight goes where the keyframes have it, between the middle of the feet and
            // as far back as the hands' hold allows; never in front of the feet's middle.
            let middle = prints.map { $0.ankle.y - 0.055 * abs($0.toe.y) }.reduce(0, +) / Double(prints.count)
            let weight = (body.balance(g, h) + arms * load.mass) * (1 / (1 + load.mass))
            over = min(middle + Self.sitBackHeld, max(middle, weight.y))
        }
        h = body.stand(&g, on: prints, knee: max(2, knee), kneeTurn: turn, load: load, over: over,
                       sitBack: supported ? Self.sitBackHeld + 0.2 : 0.35)
    }

    /// A footprint moved from the floor onto the dome: the middle of the sole on the dome's
    /// surface and the foot tilted with it, as a foot standing on a curved surface lies.
    static func onDome(_ f: LegFootprint, _ centre: V, floor: Double) -> LegFootprint {
        var sole = V(f.ankle.x, f.ankle.y, floor) + f.toe * 0.055
        // On the dome the feet stand about hip width apart, either side of its middle.
        let out = V(sole.x - centre.x, sole.y - centre.y, 0)
        if out.length > domeStance { sole = sole - out + out.unit * domeStance }
        let shift = sole - (V(f.ankle.x, f.ankle.y, floor) + f.toe * 0.055)
        let f = LegFootprint(side: f.side, ankle: f.ankle + shift, ball: f.ball + shift, turn: f.turn, toe: f.toe)
        let (point, normal) = dome(centre, at: sole)
        let tilt = M.between(V(0, 0, 1), normal)
        func moved(_ p: V) -> V { point + tilt * (p - sole) }
        return LegFootprint(side: f.side, ankle: moved(f.ankle), ball: moved(f.ball), turn: tilt * f.turn, toe: f.toe)
    }

    /// The toes' turn out from straight ahead, in degrees (the body faces -y, as the footprint
    /// takes it).
    static func turnout(_ s: String, ankle: V, toe: V) -> Double {
        let m = s == "r" ? 1.0 : -1.0
        let d = (toe - ankle).flat
        return atan2(-m * d.x, -d.y) * 180 / .pi
    }

    /// Puts the free hand of a one-arm exercise where it goes (`place`, or else where this
    /// stance puts it).
    func rest(_ side: String, _ body: Body3D, _ g: inout [String: M], _ h: inout [String: V], place: Free? = nil) {
        let free = place ?? self.free
        let other = side == "r" ? "l" : "r", m = other == "r" ? 1.0 : -1.0
        guard let root = h["pelvis"], let idle else { return }
        let forward = Self.facing(g)
        let outward = forward.cross(V(0, 0, 1)) * m  // to the free side's outside
        switch free {
        case .hang: return
        case .belly:
            guard other == "l", let open else { return }
            BenchStagings.rest(body, open, &g, h)
        case .thigh, .lap:
            guard let hip = h["femur.\(other)"], let knee = h["shin.\(other)"] else { return }
            let axis = (knee - hip).unit
            if free == .thigh {
                // On the front of the thigh near the knee, fingers down the thigh.
                let ahead = forward - axis * forward.dot(axis)
                let out = ahead.length > 1e-6 ? ahead.unit : forward
                let at = hip + (knee - hip) * Self.onThigh + out * Self.thighSkin
                body.press(other, idle, at: at, fingers: axis, normal: out, pole: outward + forward * -0.3, &g, h)
            } else {
                // On top of the thigh, fingers toward the knee.
                let top = V(0, 0, 1) - axis * axis.z
                let up = top.length > 1e-6 ? top.unit : V(0, 0, 1)
                let at = hip + (knee - hip) * 0.6 + up * Self.lapSkin
                let turn = lapTurn * .pi / 180, fingers = lapTurn == 0 ? axis : axis * cos(turn) - outward * sin(turn)
                body.press(other, idle, at: at, fingers: fingers, normal: up, pole: outward + V(0, 0, -0.3), &g, h)
            }
        case .bench(let at):
            body.press(other, idle, at: at, fingers: forward, normal: V(0, 0, 1), pole: outward + forward * -0.3, &g, h)
        }
        h = body.place(g, root: root)
    }
}

extension Body3D {
    /// Where the arms' weight is (Winter's segment masses and centres).
    func arms(_ g: [String: M], _ h: [String: V]) -> V {
        var sum = V(0, 0, 0), mass = 0.0
        for s in ["r", "l"] {
            for (a, b, share, m) in [("humerus.\(s)", "ulna.\(s)", 0.436, 0.028), ("ulna.\(s)", "hand.\(s)", 0.43, 0.016),
                                     ("hand.\(s)", "f3a.\(s)", 0.5, 0.006)] {
                guard let p = h[a], let q = h[b] else { continue }
                sum = sum + (p + (q - p) * share) * m
                mass += m
            }
        }
        return mass > 0 ? sum * (1 / mass) : (h["thorax"] ?? V(0, 0, 1))
    }
}

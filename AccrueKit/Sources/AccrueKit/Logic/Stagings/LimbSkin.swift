import Foundation

/// The skin of the trunk and of a thigh, for keeping an arm out of them. Each row is a cut across the
/// body at rest: the distance from the middle line to the skin, measured on the app's model.
/// `FloorSkin` gives only the points that stick out most; an arm that lies along the belly, the chest
/// or a thigh needs the whole surface.
enum LimbSkin {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// The trunk from the groin to the collarbones: one row per 4 cm of height from `low`, one value per
    /// 15 degrees from the front (0) round the side (90) to the back (180). Both sides are the same.
    static let low = 0.78, step = 0.04
    static let trunk: [[Double]] = [
        [0.02, 0.028, 0.06, 0.067, 0.075, 0.082, 0.09, 0.098, 0.105, 0.113, 0.12, 0.128, 0.093],
        [0.069, 0.061, 0.069, 0.079, 0.088, 0.097, 0.106, 0.115, 0.125, 0.134, 0.143, 0.152, 0.129],
        [0.083, 0.085, 0.091, 0.101, 0.111, 0.121, 0.13, 0.14, 0.15, 0.16, 0.169, 0.158, 0.131],
        [0.101, 0.103, 0.108, 0.116, 0.142, 0.146, 0.149, 0.152, 0.156, 0.159, 0.162, 0.149, 0.115],
        [0.113, 0.118, 0.119, 0.126, 0.145, 0.158, 0.16, 0.161, 0.16, 0.159, 0.145, 0.118, 0.108],
        [0.122, 0.127, 0.128, 0.133, 0.144, 0.148, 0.149, 0.154, 0.155, 0.139, 0.115, 0.108, 0.101],
        [0.115, 0.126, 0.129, 0.135, 0.143, 0.15, 0.153, 0.15, 0.139, 0.126, 0.116, 0.105, 0.098],
        [0.122, 0.129, 0.132, 0.134, 0.142, 0.147, 0.147, 0.143, 0.139, 0.129, 0.118, 0.107, 0.097],
        [0.127, 0.132, 0.136, 0.141, 0.146, 0.15, 0.15, 0.147, 0.147, 0.139, 0.128, 0.114, 0.101],
        [0.131, 0.139, 0.144, 0.148, 0.154, 0.157, 0.157, 0.16, 0.161, 0.152, 0.14, 0.119, 0.105],
        [0.13, 0.139, 0.148, 0.155, 0.158, 0.158, 0.162, 0.171, 0.171, 0.161, 0.149, 0.128, 0.106],
        [0.122, 0.133, 0.148, 0.163, 0.162, 0.159, 0.163, 0.175, 0.181, 0.17, 0.153, 0.135, 0.114],
        [0.114, 0.138, 0.16, 0.176, 0.176, 0.165, 0.171, 0.181, 0.192, 0.177, 0.156, 0.139, 0.122],
        [0.113, 0.135, 0.153, 0.17, 0.177, 0.178, 0.179, 0.18, 0.18, 0.181, 0.161, 0.14, 0.124],
        [0.1, 0.118, 0.134, 0.15, 0.164, 0.166, 0.169, 0.171, 0.173, 0.176, 0.159, 0.137, 0.121],
        [0.08, 0.092, 0.104, 0.12, 0.136, 0.155, 0.174, 0.193, 0.212, 0.165, 0.148, 0.13, 0.114],
        [0.046, 0.053, 0.06, 0.07, 0.083, 0.101, 0.125, 0.149, 0.173, 0.151, 0.135, 0.117, 0.105],
    ]
    /// The height at which the rib cage carries the skin, not the pelvis.
    static let waist = 1.02
    /// Past the end of a table the skin closes like a dome this high (metres), so nothing jumps when a limb passes it.
    static let dome = 0.06
    /// How deep the middle line of an upper arm that lies against the ribs may be.
    static let upperArm = 0.018
    /// The same for a fist, whose middle is some 4 cm under its skin.
    static let fist = 0.008

    /// The right thigh: one row per tenth of its length, from a tenth below the hip joint to the knee, one
    /// value per 20 degrees from the front, first round the outer side.
    static let thigh: [[Double]] = [
        [0.082, 0.089, 0.099, 0.099, 0.096, 0.095, 0.097, 0.102, 0.116, 0.112, 0.109, 0.106, 0.102, 0.099, 0.096, 0.092, 0.089, 0.086],
        [0.085, 0.1, 0.11, 0.107, 0.103, 0.097, 0.095, 0.096, 0.104, 0.114, 0.11, 0.105, 0.101, 0.096, 0.092, 0.087, 0.083, 0.078],
        [0.09, 0.105, 0.115, 0.113, 0.105, 0.096, 0.089, 0.09, 0.094, 0.099, 0.097, 0.093, 0.089, 0.086, 0.082, 0.081, 0.08, 0.079],
        [0.094, 0.107, 0.114, 0.114, 0.104, 0.093, 0.085, 0.083, 0.086, 0.089, 0.094, 0.096, 0.091, 0.086, 0.082, 0.079, 0.077, 0.08],
        [0.096, 0.107, 0.112, 0.112, 0.1, 0.088, 0.078, 0.08, 0.084, 0.089, 0.091, 0.094, 0.089, 0.086, 0.08, 0.076, 0.076, 0.083],
        [0.1, 0.105, 0.11, 0.108, 0.093, 0.079, 0.073, 0.078, 0.081, 0.085, 0.087, 0.088, 0.084, 0.08, 0.077, 0.073, 0.075, 0.091],
        [0.099, 0.102, 0.108, 0.101, 0.083, 0.072, 0.069, 0.073, 0.075, 0.077, 0.08, 0.082, 0.08, 0.075, 0.071, 0.071, 0.08, 0.092],
        [0.093, 0.097, 0.099, 0.088, 0.073, 0.064, 0.063, 0.064, 0.064, 0.066, 0.071, 0.076, 0.073, 0.07, 0.068, 0.069, 0.079, 0.088],
        [0.086, 0.09, 0.086, 0.075, 0.064, 0.06, 0.059, 0.054, 0.05, 0.05, 0.058, 0.071, 0.07, 0.067, 0.065, 0.067, 0.075, 0.079],
        [0.078, 0.086, 0.081, 0.066, 0.06, 0.061, 0.06, 0.058, 0.057, 0.057, 0.057, 0.064, 0.065, 0.062, 0.06, 0.061, 0.061, 0.063],
    ]

    static func between(_ table: [[Double]], _ row: Double, _ column: Double, round: Bool) -> Double {
        let r = min(Double(table.count - 1), max(0, row)), i = min(table.count - 2, Int(r)), f = r - Double(i)
        let n = table[0].count, c = max(0, column), j = Int(c), q = c - Double(j)
        let a = round ? j % n : min(j, n - 1), b = round ? (j + 1) % n : min(j + 1, n - 1)
        func at(_ k: Int) -> Double { table[k][a] * (1 - q) + table[k][b] * q }
        return at(i) * (1 - f) + at(i + 1) * f
    }

    /// The least value of 0...`most` at which `depth` is no more than `limit`. `depth` falls as the value
    /// grows. `most` when no value is enough. A limb that is no deeper than `from` stays as it is, and one that is
    /// little deeper changes little, so nothing jumps where a move crosses `from`.
    static func least(_ most: Double, limit goal: Double, from: Double = 0, _ depth: (Double) -> Double) -> Double {
        let first = depth(0)
        guard first > from else { return 0 }
        let limit: Double = min(goal, from) + (from - min(goal, from)) * max(0, 1 - (first - from) / 0.008)
        guard depth(most) <= limit else { return most }
        var little = 0.0, much = most
        for _ in 0..<12 {
            let mid = (little + much) / 2
            if depth(mid) > limit { little = mid } else { much = mid }
        }
        return much
    }
}

extension Body3D {
    /// How deep `p` is inside the skin of the trunk, in metres (less than 0: outside), or nil
    /// above the collarbones and below the groin.
    func depthInTrunk(_ p: V, _ g: [String: M], _ h: [String: V]) -> Double? {
        var deepest: Double?
        for (bone, from, to) in [("pelvis", LimbSkin.low, LimbSkin.waist), ("thorax", LimbSkin.waist, 1.42)] {
            guard let at = h[bone], let rest = head[bone], let turn = g[bone] else { continue }
            let q = rest + turn.t * (p - at)
            let under: Double = bone == "pelvis" ? max(0, from - 0.02 - q.z) : 0
            guard q.z >= from - 0.02 || under > 0 && under < 2 * LimbSkin.dome, q.z <= to + 0.02 else { continue }
            let angle = atan2(abs(q.x), -q.y) * 180 / .pi
            let skin = LimbSkin.between(LimbSkin.trunk, (q.z - LimbSkin.low) / LimbSkin.step, angle / 15, round: false)
            let past: Double = under / LimbSkin.dome * skin
            deepest = max(deepest ?? -.infinity, skin - (q.x * q.x + q.y * q.y + past * past).squareRoot())
        }
        return deepest
    }

    /// How deep `p` is inside the skin of the thigh of side `s`, in metres (less than 0: outside), or
    /// nil past the ends of the thigh.
    func depthInThigh(_ p: V, _ s: String, _ g: [String: M], _ h: [String: V]) -> Double? {
        guard let at = h["femur.\(s)"], let rest = head["femur.\(s)"], let knee = head["shin.\(s)"], let turn = g["femur.\(s)"] else { return nil }
        let along = knee - rest, line = along.unit, d = turn.t * (p - at), share = d.dot(line) / along.length
        let past: Double = max(0, (share - 1.05) * along.length, (-0.1 - share) * along.length)
        guard past < 2 * LimbSkin.dome else { return nil }
        let m = s == "r" ? 1.0 : -1.0
        let front = (Self.forward - line * Self.forward.dot(line)).unit, outer = (V(-m, 0, 0) - line * -m * line.x)
        let off = d - line * d.dot(line)
        var angle = atan2(off.dot(outer.unit), off.dot(front)) * 180 / .pi
        if angle < 0 { angle += 360 }
        let skin: Double = LimbSkin.between(LimbSkin.thigh, share * 10 - 1, angle / 20, round: true)
        let beyond: Double = past / LimbSkin.dome * skin
        return skin - (off.length * off.length + beyond * beyond).squareRoot()
    }

    /// The middle line of the forearm of side `s`, from near the elbow to the middle of the fist.
    func forearmLine(_ s: String, _ g: [String: M], _ h: [String: V]) -> [V] {
        let p = place(g, root: h["pelvis"] ?? V(0, 0, 0))
        guard let elbow = p["ulna.\(s)"], let wrist = p["hand.\(s)"], let knuckle = p["f3a.\(s)"] else { return [] }
        return (1...12).map { mix(elbow, wrist, Double($0) / 12) } + [mix(wrist, knuckle, 0.5), knuckle]
    }

    /// How deep the middle line of the forearm and the fist is inside the skin of the trunk, in metres.
    /// A forearm that lies on the skin has its middle line 2 to 4 cm outside (-0.02 to -0.04).
    func forearmInTrunk(_ s: String, _ g: [String: M], _ h: [String: V]) -> Double {
        forearmLine(s, g, h).compactMap { depthInTrunk($0, g, h) }.max() ?? -.infinity
    }

    /// The same for the thigh of side `leg` (the arm's own side when nil).
    func forearmInThigh(_ s: String, leg: String? = nil, _ g: [String: M], _ h: [String: V]) -> Double {
        forearmLine(s, g, h).compactMap { depthInThigh($0, leg ?? s, g, h) }.max() ?? -.infinity
    }

    /// The elbow's way `pole` for a hand at `at`, turned out about the line from the shoulder to the hand only as
    /// far as keeps the arm out of the trunk. An arm that is clear with `pole` keeps it. Tested with `hold`,
    /// which poses the arm for a given way.
    func clearPole(_ s: String, at: V, pole: V, most: Double = 45, from: Double = 0, _ g: [String: M], _ h: [String: V],
                   hold: (V, inout [String: M]) -> Void) -> V {
        guard let shoulder = h["humerus.\(s)"] else { return pole }
        let line = (at - shoulder).unit, m = s == "r" ? 1.0 : -1.0
        func turned(_ a: Double) -> V { M.axis(line, a) * pole }
        let way = turned(10).x * m < turned(-10).x * m ? 1.0 : -1.0
        let a = LimbSkin.least(most, limit: -0.01, from: from) { a in
            var t = g
            hold(turned(way * a), &t)
            return armInBody(s, t, h)
        }
        return turned(way * a)
    }

    /// How deep the arm of side `s` is in the trunk or in the thigh of its own side, in metres, above what
    /// the flesh gives way: a forearm 0, a fist and an upper arm more. More than 0 goes into the body.
    /// `rest`: how far outside the skin the middle line of a forearm that rests on it must be.
    func armInBody(_ s: String, rest: Double = 0, _ g: [String: M], _ h: [String: V]) -> Double {
        let p = place(g, root: h["pelvis"] ?? V(0, 0, 0))
        guard let shoulder = p["humerus.\(s)"], let elbow = p["ulna.\(s)"] else { return -.infinity }
        let upper = (5...12).map { mix(shoulder, elbow, Double($0) / 12) }, line = forearmLine(s, g, h)
        func deepest(_ points: [V]) -> Double {
            points.flatMap { [depthInTrunk($0, g, h), depthInThigh($0, s, g, h)] }.compactMap { $0 }.max() ?? -.infinity
        }
        return max(deepest(Array(line.prefix(12))) + rest, deepest(Array(line.suffix(2))) + rest - LimbSkin.fist, deepest(upper) - LimbSkin.upperArm)
    }

    /// The bones of the arm of side `s`: the upper arm, the forearm, the hand and the fingers.
    static func isArm(_ bone: String, _ s: String) -> Bool {
        guard bone.hasSuffix(".\(s)") else { return false }
        if ["humerus", "ulna", "radius", "hand", "fore"].contains(where: { bone.hasPrefix($0) }) { return true }
        return bone.first == "f" && bone.dropFirst().first?.isNumber == true
    }

    /// 1 for a hand at `p` beside or on the thigh of side `s`, 0 for one well inside its line (between the legs),
    /// as seen from the front.
    func besideThigh(_ p: V, _ s: String, _ h: [String: V]) -> Double {
        guard let hip = h["femur.\(s)"], let knee = h["shin.\(s)"] else { return 1 }
        let line = knee - hip, k = min(1, max(0, (p - hip).dot(line) / line.dot(line)))
        return min(1, max(0, (abs(p.x) - abs((hip + line * k).x) + 0.08) / 0.06))
    }

    /// Lifts the arm of side `s` that holds nothing out to the side, from the shoulder, only as far as takes it
    /// out of the trunk and the thigh: beside the body, an arm hangs outside the thigh.
    func clearArm(_ s: String, _ g: inout [String: M], _ h: [String: V]) {
        guard let shoulder = h["humerus.\(s)"], let fist = forearmLine(s, g, h).last else { return }
        // From where the arm points toward the side, so an arm that reaches forward swings out and does not roll.
        // An arm that hangs between the legs stays there.
        let beside: Double = besideThigh(fist, s, h)
        guard beside > 0 else { return }
        let side: V = (g["thorax"] ?? .identity) * V(s == "r" ? -1 : 1, 0, 0), axis: V = (fist - shoulder).cross(side)
        guard axis.length > 0.05 else { return }
        let arm = g.keys.filter { Self.isArm($0, s) }
        let start = g
        func lifted(_ a: Double) -> [String: M] {
            var t = start
            let turn = M.axis(axis.unit, a)
            for bone in arm { t[bone] = turn * (start[bone] ?? .identity) }
            return t
        }
        let a = LimbSkin.least(45, limit: -0.03, from: -0.02) { armInBody(s, lifted($0), h) }
        if a > 0 { g = lifted(a * beside) }
    }
}

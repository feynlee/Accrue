import Foundation

/// Where a resistance band is tied and how it runs, for the plain picture and for any staging.
///
/// Band presses are tied behind the body (a door anchor or posts at chest height) and the band
/// passes the arm on its outside. A high row is tied well above the head, in front of the body
/// (SET FOR SET, "Resistance band rows": "a couple of feet above your head").
enum BandKit {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// The drawn band's half thickness, and the clear air kept between it and the skin.
    static let radius = 0.007, air = 0.012
    /// How far above the head's joint with the neck a high anchor is: about 40 cm above the crown.
    static let aboveHead = 0.65
    /// The places for the ties behind a press, tried in turn: how far out from the middle and
    /// how far behind the shoulders. The first is a cross bar near the body's own width, the
    /// last two posts just behind and wide of the shoulders.
    static let behind: [(out: Double, back: Double)] = [(0.34, 0.8), (0.5, 0.65), (0.65, 0.5), (0.8, 0.4), (0.95, 0.3)]

    // MARK: What the band must pass

    /// The arm of side `s` as rods, for a band to pass: the forearm from just below the wrist,
    /// the upper arm and the deltoid. Radii are to the model's skin.
    static func arm(_ s: String, _ h: [String: V]) -> [BulkRod] {
        guard let shoulder = h["humerus.\(s)"], let elbow = h["ulna.\(s)"], let wrist = h["hand.\(s)"] else { return [] }
        return [BulkRod(a: wrist, b: elbow, ra: 0.03, rb: 0.045),
                BulkRod(a: elbow, b: shoulder, ra: 0.045, rb: 0.055),
                BulkRod(a: mix(shoulder, elbow, 0.12), b: shoulder, ra: 0.066, rb: 0.066)]
    }

    /// The room between the straight line from `a` to `b` and the rods, less than nothing when it
    /// goes into one. `skip` leaves out the first part of the line, next to the fist.
    static func room(_ a: V, _ b: V, _ rods: [BulkRod], skip: Double = 0.1) -> Double {
        let from = a + (b - a).unit * min(skip, (b - a).length)
        return rods.map { rod in
            let (s, t) = Body3D.nearest(from, b, rod.a, rod.b)
            return (mix(from, b, s) - mix(rod.a, rod.b, t)).length - (rod.ra + (rod.rb - rod.ra) * t) - radius
        }.min() ?? .infinity
    }

    // MARK: The band's way

    /// The way of a tight band from `start` (the handle's eye) to its tie `end`: straight where
    /// it is clear, and round the `out` side of every rod in between where it is not. The points
    /// are the corners of the drawn band.
    static func route(from start: V, to end: V, round rods: [BulkRod], out: V) -> [V] {
        if room(start, end, rods, skip: 0.02) > air { return [start, end] }
        let n = 32, line = (end - start).unit
        var side = out - line * out.dot(line)
        side = side.length > 1e-6 ? side.unit : V(0, 0, 1)
        // Start from a wide bow on the outside, then pull it tight against the arm.
        var p = (0...n).map { i -> V in
            let t = Double(i) / Double(n)
            return mix(start, end, t) + side * (0.45 * sin(.pi * t))
        }
        func pushed(_ q: V) -> V {
            var q = q
            for _ in 0..<3 {
                for rod in rods {
                    let t = Body3D.nearest(q, q, rod.a, rod.b).1
                    let gap = q - mix(rod.a, rod.b, t), need = rod.ra + (rod.rb - rod.ra) * t + radius + air
                    if gap.length < need { q = q + (gap.length > 1e-6 ? gap.unit : side) * (need - gap.length) }
                }
            }
            return q
        }
        for _ in 0..<400 {
            for i in 1..<n { p[i] = pushed((p[i - 1] + p[i + 1]) * 0.5) }
        }
        // Keep the corners only.
        func corners(_ a: Int, _ b: Int) -> [Int] {
            guard b > a + 1 else { return [] }
            var far = 0.0, at = a
            for i in (a + 1)..<b {
                let t = Body3D.nearest(p[i], p[i], p[a], p[b]).1, d = (p[i] - mix(p[a], p[b], t)).length
                if d > far { (far, at) = (d, i) }
            }
            return far > 0.004 ? corners(a, at) + [at] + corners(at, b) : []
        }
        return ([0] + corners(0, n) + [n]).map { p[$0] }
    }

    /// The band along `points`.
    static func pieces(_ points: [V]) -> [PropPiece] {
        zip(points, points.dropFirst()).map { Plan.rod($0, $1, radius, .accent) }
            + points.dropFirst().dropLast().map { Plan.ball($0, radius, .accent) }
    }

    /// One hand's handle and its band to `tie`, passing outside the arm that holds it.
    static func strand(_ body: Body3D, _ grip: PropPlan.Grip, _ s: String, to tie: V, _ f: BodyFrame) -> [PropPiece] {
        let h = f.heads.mapValues { V($0) }
        let m = s == "r" ? 1.0 : -1.0
        let out = M(f.rotations["thorax"] ?? .identity) * V(-m, 0, 0)
        let rods = arm(s, h) + body.bulk(f.rotations.mapValues { M($0) }, h, walls: false)
        return handle(grip, along: route(from: grip.point, to: tie, round: rods, out: out))
    }

    /// A handle in the hand and its band along `way`, whose first point is the grip. `lift` moves
    /// the point where the straps meet, to keep the straps off the wrist.
    static func handle(_ grip: PropPlan.Grip, along way: [V], lift: V = V(0, 0, 0)) -> [PropPiece] {
        var way = way
        // The handle's two straps meet a hand's length along the band.
        var left = 0.12
        while way.count > 2, (way[1] - way[0]).length <= left {
            left -= (way[1] - way[0]).length
            way.removeFirst()
        }
        let eye = way[0] + (way[1] - way[0]).unit * left + lift
        way[0] = eye
        let a = grip.point - grip.across * 0.065, b = grip.point + grip.across * 0.065
        return [Plan.rod(a, b, 0.016, .dark), Plan.rod(a, eye, 0.005, .accent), Plan.rod(b, eye, 0.005, .accent),
                Plan.ball(eye, 0.009, .metal)] + pieces(way)
    }

    // MARK: Anchors

    /// Where to tie a band behind a press so it runs straight past the outside of the arm in
    /// every frame: the narrowest place of `behind` that is clear, or the widest. `hands` gives
    /// the grips in the same frames. The ties are at height `z`; `side` is the body's left.
    static func tiesBehind(_ frames: [BodyFrame], sides: [String], z: Double, forward: V, side: V) -> [String: V] {
        func ties(_ place: (out: Double, back: Double)) -> [String: V] {
            guard let f = frames.first, let r = f.heads["humerus.r"], let l = f.heads["humerus.l"] else { return [:] }
            let mid = ((V(r) + V(l)) * 0.5).flat - forward * place.back
            return Dictionary(uniqueKeysWithValues: sides.map { ($0, V(mid.x, mid.y, z) + side * ($0 == "r" ? -place.out : place.out)) })
        }
        for place in behind {
            let t = ties(place)
            let clear = frames.allSatisfy { f in
                let h = f.heads.mapValues { V($0) }
                return sides.allSatisfy { s in
                    guard let tie = t[s], let grip = Plan.grip(f, s) else { return true }
                    return room(grip.point, tie, arm(s, h), skip: 0.12) > air
                }
            }
            if clear { return t }
        }
        return ties(behind[behind.count - 1])
    }

    /// Two posts that hold `ties` behind the body, joined by a cross bar when they are close.
    static func posts(_ ties: [String: V], forward: V, side: V) -> [PropPiece] {
        var p: [PropPiece] = []
        let ends = ["r", "l"].compactMap { ties[$0] }
        guard let first = ends.first else { return [] }
        if ends.count == 2, (ends[0] - ends[1]).length < 0.75 {
            let mid = (ends[0] + ends[1]) * 0.5
            p.append(Plan.rod(V(mid.x, mid.y, 0) - forward * 0.04, V(mid.x, mid.y, max(first.z + 0.15, 1)) - forward * 0.04, 0.03, .metal))
            p.append(Plan.box(V(mid.x, mid.y, 0.015) - forward * 0.04, (0.4, 0.4, 0.03), x: side, .metal))
            p.append(Plan.rod(ends[0], ends[1], 0.02, .metal))
        } else {
            for tie in ends {
                let base = V(tie.x, tie.y, 0) - forward * 0.04
                p.append(Plan.rod(base, base + V(0, 0, max(tie.z + 0.15, 1.3)), 0.03, .metal))
                p.append(Plan.box(base + V(0, 0, 0.015), (0.35, 0.35, 0.03), x: side, .metal))
            }
        }
        return p + ends.map { Plan.ball($0, 0.03, .dark) }
    }

    /// A post in front of the body with the band tied above the head, for a high row or a
    /// pulldown: `head` is the head's joint with the neck, `ahead` how far in front of it the post
    /// stands. A sitting or kneeling body gets a lower tie than a standing one.
    static func high(head: V, forward: V, side: V, ahead: Double = 1.1) -> (tie: V, pieces: [PropPiece]) {
        let tie = V(head.x, head.y, 0) + forward * ahead + V(0, 0, head.z + aboveHead)
        let base = V(tie.x, tie.y, 0) + forward * 0.05
        return (tie, [Plan.rod(base, base + V(0, 0, tie.z + 0.12), 0.03, .metal),
                      Plan.box(base + V(0, 0, 0.015), (0.4, 0.4, 0.03), x: side, .metal),
                      Plan.ball(tie, 0.035, .dark)])
    }
}

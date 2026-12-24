import Foundation

/// A body that stands on the balls of its feet, or on whole feet, and works at the ankles.
///
/// The keyframes give the angle at the ankle joint (`ankleDorsi`), as a goniometer measures it
/// between the shin and the sole. The shin leans a little when the weight is over the balls of the
/// feet, so the tilt of the foot is found from the two together. The toes stay flat, the ball of
/// the foot stays in its place, and the foot turns on it.
struct CalfStance: Sendable {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// Where the body goes, forward and back.
    enum Place: Sendable {
        /// The weight of the body and its load is over a point: this far in front of (-) or behind (+)
        /// the balls of the feet.
        case balanced(Double)
        /// A load on fixed rails: this point, seen from the neck in the axes of the rib cage, stays at `y`.
        case rail(point: V, y: Double)
        /// The hips stay at one place in the room.
        case hips(V)
        /// The hip joints are this far behind the balls of the feet, for a body that also rests on its arms.
        case over(Double)
    }

    /// One foot that carries the body in a pose.
    struct Leg: Sendable {
        var print: LegFootprint
        /// The ankle angle, positive with the shin forward over the foot.
        var dorsi: Double
        var knee: Double
        /// A foot on the floor cannot go lower than flat.
        var floor: Bool
        /// The tilt of the foot, when the keyframes give it (`heelUp`) and not the ankle angle.
        var tilt: Double? = nil
        /// How far the sole turns to face outward (+) or inward (-), about the ball of the foot.
        var roll = 0.0
        /// How far the front of the foot is up, with the heel on the ground.
        var toesUp = 0.0
        /// How far the knee points outward.
        var out = 8.0
        /// Which way the knee points, when it is not forward.
        var pole: V? = nil
    }

    /// How far behind the ankle joint the heel rests on the ground when the toes come up.
    static let heel = 0.03

    let body: Body3D

    /// The angle at the ankle of side `s`: 0 when the shin is square to the sole, more when the
    /// shin is forward over the foot, less when the foot points down.
    static func dorsi(_ body: Body3D, _ s: String, _ g: [String: M], _ h: [String: V]) -> Double {
        guard let knee = h["shin.\(s)"], let ankle = h["foot.\(s)"], let foot = g["foot.\(s)"],
              let a = body.head["foot.\(s)"], let tip = body.tail["toes.\(s)"] else { return 0 }
        let shin = (knee - ankle).unit, toe = (foot * (tip - a).flat).unit
        return asin(min(1, max(-1, shin.dot(toe)))) * 180 / .pi
    }

    /// The ankle and the foot for a heel that is `tilt` degrees up on the ball of the foot.
    func footing(_ leg: Leg, _ tilt: Double) -> (ankle: V, foot: M) {
        let f = leg.print
        if leg.toesUp != 0 {
            // The foot turns on the back of the heel, which rests on the ground behind the ankle.
            let heel = V(f.ankle.x, f.ankle.y, f.ankle.z - body.ankleHeight) - f.toe * Self.heel
            let turn = M.axis(V(0, 0, 1).cross(f.toe), -leg.toesUp)
            return (heel + turn * (f.ankle - heel), turn * f.turn)
        }
        let up = body.lifted(f, heel: tilt)
        guard leg.roll != 0 else { return up }
        let turn = M.axis(f.toe, (f.side == "r" ? -1 : 1) * leg.roll)
        return (f.ball + turn * (up.ankle - f.ball), turn * up.foot)
    }

    /// Plants each foot with its heel `tilts` degrees up. The toes stay flat.
    private func planted(_ legs: [Leg], _ tilts: [Double], root: V, _ g: inout [String: M]) -> [String: V] {
        let h = body.place(g, root: root)
        for (leg, tilt) in zip(legs, tilts) {
            let s = leg.print.side, m = s == "r" ? 1.0 : -1.0, a = leg.out * .pi / 180
            let at = footing(leg, tilt)
            body.plant(s, ankle: at.ankle, foot: at.foot, pole: leg.pole ?? V(-m * sin(a), -cos(a), 0), &g, h)
            g["toes.\(s)"] = leg.toesUp != 0 ? at.foot : leg.print.turn
        }
        return body.place(g, root: root)
    }

    /// Stands the posed body `g` on its legs and returns the bone heads and the tilt of each foot.
    /// `load` is a point from the pelvis and its mass as a share of the body's.
    func stand(_ g: inout [String: M], on legs: [Leg], place: Place, load: (at: V, mass: Double)? = nil) -> (h: [String: V], tilts: [Double]) {
        let rel = body.place(g, root: V(0, 0, 0))
        guard !legs.isEmpty, let rHip = body.head["femur.r"], let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"]
        else { return (rel, []) }
        let thigh = (rKnee - rHip).length, shin = (rAnkle - rKnee).length
        var tilts: [Double] = legs.map { $0.tilt ?? ($0.floor ? max(0, -$0.dorsi) : -$0.dorsi) }
        let ball: Double = legs.map(\.print.ball.y).reduce(0, +) / Double(legs.count)
        var y = ball + 0.04

        func root(_ y: Double) -> V {
            if case .hips(let at) = place { return at }
            // As high as the leg that reaches least; the other knee bends more.
            var z = Double.infinity
            for (leg, tilt) in zip(legs, tilts) {
                let ankle = footing(leg, tilt).ankle
                guard let hip = rel["femur.\(leg.print.side)"] else { continue }
                let long = Body3D.span(thigh, shin, bend: max(1, leg.knee))
                let dx: Double = hip.x - ankle.x, dy: Double = y + hip.y - ankle.y
                z = min(z, ankle.z + max(0, long * long - dx * dx - dy * dy).squareRoot() - hip.z)
            }
            return V(0, y, z.isFinite ? z : 0)
        }
        var h = rel
        for _ in 0..<24 {
            h = planted(legs, tilts, root: root(y), &g)
            var off = 0.0
            for (i, leg) in legs.enumerated() where leg.tilt == nil {
                let more: Double = Self.dorsi(body, leg.print.side, g, h) - leg.dorsi
                let next = leg.floor ? max(0, tilts[i] + more) : tilts[i] + more
                off = max(off, abs(next - tilts[i]))
                tilts[i] = next
            }
            // Two legs that do the same stay the same.
            if let a = legs.first, let b = legs.last, legs.count == 2, a.tilt == nil, b.tilt == nil, a.dorsi == b.dorsi, a.knee == b.knee {
                let mean: Double = (tilts[0] + tilts[1]) / 2
                tilts = [mean, mean]
            }
            switch place {
            case .hips: break
            case .over(let back):
                guard let hip = h["femur.r"] else { break }
                let miss: Double = hip.y - (ball + back)
                y -= miss
                off = max(off, abs(miss) * 100)
            case .balanced(let ahead):
                var weight = body.balance(g, h)
                if let load { weight = (weight + (root(y) + load.at) * load.mass) * (1 / (1 + load.mass)) }
                let miss: Double = weight.y - (ball + ahead)
                y -= miss
                off = max(off, abs(miss) * 100)
            case .rail(let point, let line):
                guard let neck = h["neck"], let thorax = g["thorax"] else { break }
                let miss: Double = (neck + thorax * point).y - line
                y -= miss
                off = max(off, abs(miss) * 100)
            }
            if off < 0.02 { break }
        }
        h = planted(legs, tilts, root: root(y), &g)
        return (h, tilts)
    }
}

/// Equipment that the calf raises share.
enum CalfGear {
    typealias V = Body3D.V
    typealias Plan = PropPlan

    /// The step: its height and depth, and how far its edge is behind the ball joint of the foot.
    static let step = 0.1, depth = 0.2, edge = 0.02
    static let railRadius = 0.016

    /// A step whose edge is just behind the balls of the feet, so the heels hang free.
    static func block(_ ball: Double, top: Double = step, width: Double = 0.6) -> [PropPiece] {
        [Plan.box(V(0, ball + edge - depth / 2, top / 2), (width, depth, top), .wood)]
    }

    /// A rail across at `at`, on a post at each end.
    static func rail(_ at: V, half: Double = 0.42) -> [PropPiece] {
        var p = [Plan.rod(at - V(half, 0, 0), at + V(half, 0, 0), railRadius, .metal)]
        for x in [-half, half] {
            p.append(Plan.rod(V(at.x + x, at.y, 0.03), V(at.x + x, at.y, at.z), 0.022, .metal))
            p.append(Plan.box(V(at.x + x, at.y, 0.015), (0.07, 0.4, 0.03), .dark))
        }
        return p
    }

    /// An upright post to hold with one hand.
    static func post(_ at: V, height: Double = 1.9) -> [PropPiece] {
        [Plan.rod(V(at.x, at.y, 0.03), V(at.x, at.y, height), 0.022, .metal),
         Plan.box(V(at.x, at.y - 0.05, 0.015), (0.3, 0.3, 0.03), .dark)]
    }

    /// A chair with its back to the lifter: the top bar of the back is at `at`.
    static func chair(_ at: V) -> [PropPiece] {
        let half = 0.21, seat = 0.45, deep = 0.4
        var p = [Plan.rod(at - V(half, 0, 0), at + V(half, 0, 0), railRadius, .wood),
                 Plan.rod(V(at.x - half, at.y, at.z - 0.22), V(at.x + half, at.y, at.z - 0.22), 0.012, .wood),
                 Plan.box(V(at.x, at.y - deep / 2, seat - 0.02), (2 * half + 0.03, deep, 0.04), .wood)]
        for x in [-half, half] {
            p.append(Plan.rod(V(at.x + x, at.y, 0), V(at.x + x, at.y, at.z), 0.016, .wood))
            p.append(Plan.rod(V(at.x + x, at.y - deep + 0.02, 0), V(at.x + x, at.y - deep + 0.02, seat - 0.02), 0.016, .wood))
        }
        return p
    }

    /// Stairs that go up in front. The feet stand on the first one.
    static let riser = 0.17, tread = 0.28
    static func stairs(_ ball: Double) -> [PropPiece] {
        (0..<4).map { (i: Int) -> PropPiece in
            let top: Double = riser * Double(i + 1), y: Double = ball + edge - tread * (Double(i) + 0.5)
            return Plan.box(V(0, y, top / 2), (0.9, tread, top), .wood)
        }
    }
    /// The hand rail beside the stairs, on the left of the lifter, and the way it slopes.
    static let slope = V(0, -tread, riser).unit
    static func handRail(_ at: V) -> [PropPiece] {
        let low = at - slope * 0.45, high = at + slope * 0.75
        var p = [Plan.rod(low, high, railRadius, .metal)]
        for end in [low + slope * 0.05, high - slope * 0.05] {
            p.append(Plan.rod(V(end.x, end.y, 0), end, 0.014, .metal))
        }
        return p
    }
}

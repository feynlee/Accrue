import Foundation

// MARK: - Squats combined with an arm movement

/// What the hands hold when the keyframes move the arms themselves (a squat with a press, a
/// curl, a row, a reach, a twist): nothing, a dumbbell or a water bottle in each hand, the
/// handles of a band or cable in front (both, or the right one only), or a rope attachment held
/// in both hands together.
enum LegHands: Sendable, Equatable {
    case empty, dumbbells, bottles, handles(single: Bool), rope

    /// The low line runs to the hands from an anchor in front.
    var line: Bool {
        switch self {
        case .handles, .rope: return true
        default: return false
        }
    }
}

/// A weight that the hands carry along a set way while the squat goes on: the keyframes'
/// `path` value says how far along it is (0 at the start; the way's points are numbered 0, 1, 2...).
enum LegPath: Sendable, Equatable {
    typealias V = Body3D.V
    /// A barbell from the front of the shoulders to overhead, passing in front of the face.
    case barPress
    /// A weight plate from the chest to overhead, in both hands on its rim.
    case platePress
    /// A barbell from arm's length in front of the thighs up under the chin, elbows high.
    case uprightRow
    /// One dumbbell held by its top head in both hands: at the chest, and down to arm's length.
    case gobletCurl
    /// One kettlebell by its handle in both hands: swung up from between the legs, cleaned to
    /// the chest, and (`press`) pushed overhead.
    case swingClean(press: Bool)
    /// A steel mace held upright in front of the chest, both hands on the handle, the ball on top.
    case mace
    /// One kettlebell sitting upright on the upper back behind the neck, both hands on its horns.
    case bellBehind
    /// A barbell or a dumbbell in each hand held behind the legs on straight arms (a hack squat
    /// with free weights).
    case behind(bar: Bool)

    static let barHalf = 0.27, rowHalf = 0.12, bellHalf = 0.045, behindBar = 0.24, behindBells = 0.22

    var mass: Double {
        switch self {
        case .barPress, .uprightRow, .behind(bar: true): return 0.5
        default: return 0.25
        }
    }

    var kinds: [PropKind] {
        switch self {
        case .barPress, .uprightRow, .behind(bar: true): return [.barbell]
        case .behind(bar: false): return [.dumbbell]
        case .platePress: return [.plate]
        case .gobletCurl: return [.dumbbell]
        case .swingClean, .bellBehind: return [.kettlebell]
        case .mace: return []
        }
    }

    var grip: (radius: Double, square: Double) {
        switch self {
        case .barPress, .uprightRow, .behind(bar: true): return (LegWeights.barRadius, 0.6)
        case .behind(bar: false): return (LegWeights.dumbbellGrip, 0)
        case .platePress: return (0.02, 0)
        case .gobletCurl: return (LegLoad.headRadius, 0)
        case .swingClean, .bellBehind: return (LegLoad.hornRadius, 0)
        case .mace: return (0.016, 0)
        }
    }

    /// How far the straight arms reach from the shoulder to the hand's grip, with the hands
    /// `out` from the middle of the shoulders.
    static func reach(_ body: Body3D, _ grips: [String: HandGrip], _ shoulders: (r: V, l: V), out: Double, bend: Double = 4) -> (up: Double, r: Double) {
        let r = grips["r"].map { body.reach("r", $0, bend: bend) } ?? 0.6
        let dx = abs(out - abs(shoulders.r.x - shoulders.l.x) / 2)
        return (max(0.05, r * r - dx * dx).squareRoot(), r)
    }

    /// The weight's point (from the pelvis) at `u` for a body posed with its pelvis at the
    /// origin (`h`); `planted` heads, when known, keep it clear of the knees.
    func point(_ u: Double, _ body: Body3D, _ grips: [String: HandGrip], _ g: [String: Body3D.M], _ h: [String: V]) -> V {
        let thorax = g["thorax"] ?? .identity
        guard let neck = h["neck"], let rs = h["humerus.r"], let ls = h["humerus.l"] else { return V(0, 0, 0) }
        let shoulders = (rs + ls) * 0.5
        func between(_ pts: [V]) -> V {
            let k = min(Double(pts.count - 1), max(0, u))
            let i = min(pts.count - 2, Int(k))
            let f = k - Double(i)
            // Smooth in and out of each point, so the weight does not jerk round a corner.
            let e = f * f * (3 - 2 * f)
            return pts[i] + (pts[i + 1] - pts[i]) * e
        }
        switch self {
        case .barPress, .platePress:
            let half = self == .barPress ? Self.barHalf : LegLoad.plateRadius
            let rack = self == .barPress ? neck + thorax * V(0, -0.09, -0.015) : neck + thorax * LegLoad.plateAtChest
            let top = shoulders + V(0, 0.03, Self.reach(body, grips, (rs, ls), out: half).up)
            var at = between([rack, top])
            at.x = shoulders.x
            return clearOfFace(at, h, g, depth: self == .barPress ? LegWeights.barRadius : 0.02)
        case .uprightRow:
            let (up, _) = Self.reach(body, grips, (rs, ls), out: Self.rowHalf, bend: 6)
            let low = V(shoulders.x, shoulders.y - 0.06, shoulders.z - up)
            let top = neck + thorax * V(0, -0.13, -0.17)
            return between([low, top])
        case .gobletCurl:
            let (up, _) = Self.reach(body, grips, (rs, ls), out: 0.0, bend: 8)
            let chest = neck + thorax * LegLoad.headAtChest
            let low = V(shoulders.x, shoulders.y - 0.14, shoulders.z - up + 0.03)
            return between([chest, low])
        case .swingClean(let press):
            let (up, r) = Self.reach(body, grips, (rs, ls), out: Self.bellHalf, bend: 4)
            // Between the legs on hanging arms, level in front at the top of the swing, in front
            // of the chest, and overhead.
            let hike = V(shoulders.x, shoulders.y + 0.04, shoulders.z - up)
            let swing = shoulders + V(0, -r * 0.97, -0.08)
            let chest = neck + thorax * V(0, -0.2, -0.12)
            var pts = [hike, swing, chest]
            if press { pts.append(shoulders + V(0, 0.03, up)) }
            return between(pts)
        case .mace: return neck + thorax * V(0, -0.3, -0.27)
        case .bellBehind: return neck + thorax * V(0, 0.17, 0.13)
        case .behind(let bar):
            // Straight down from the shoulders, behind the backs of the thighs.
            let half = bar ? Self.behindBar : Self.behindBells
            let (_, r) = Self.reach(body, grips, (rs, ls), out: half, bend: 4)
            let hips = [h["femur.r"], h["femur.l"]].compactMap { $0 }.map(\.y).max() ?? 0
            let y = max(shoulders.y + 0.03, hips + 0.13)
            let dx = abs(half - abs(rs.x - ls.x) / 2), dy = y - shoulders.y
            return V(shoulders.x, y, shoulders.z - max(0.05, r * r - dx * dx - dy * dy).squareRoot())
        }
    }

    /// The weight kept in front of the face and the head on its way up: never nearer than a
    /// few centimetres to the front of the face while it is between the chin and the crown.
    func clearOfFace(_ at: V, _ h: [String: V], _ g: [String: Body3D.M], depth: Double) -> V {
        guard let head = h["head"], let neck = h["neck"] else { return at }
        // The head's middle is about 10 cm above its joint; the face about 11 cm in front of it.
        let turn = g["head"] ?? .identity
        let middle = head + turn * V(0, 0, 0.1)
        let front = middle.y - 0.11 - depth - 0.03
        let low = neck.z + 0.02, high = middle.z + 0.14
        guard at.z > low - 0.05, at.z < high + 0.05, at.y > front else { return at }
        // Fade the clearance in and out at the chin and over the crown.
        let fade = min(1, max(0, (at.z - (low - 0.05)) / 0.05), max(0, ((high + 0.05) - at.z) / 0.05))
        return V(at.x, at.y + (front - at.y) * fade, at.z)
    }

    /// Hands fitted to the weight at `at` (world), `u` along the way. Returns what `props` draws.
    func take(_ body: Body3D, _ grips: [String: HandGrip], at: V, u: Double, _ g: inout [String: Body3D.M], _ h: [String: V]) -> [V] {
        let thorax = g["thorax"] ?? .identity
        let sides: [(String, Double)] = [("r", 1.0), ("l", -1.0)]
        func mixV(_ a: V, _ b: V, _ t: Double) -> V { a + (b - a) * min(1, max(0, t)) }
        switch self {
        case .barPress:
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                // Elbows under the bar and a little in front at the shoulders, out to the
                // sides overhead.
                let pole = mixV(thorax * V(-m * 0.6, -0.6, -1), V(-m, 0.5, -0.3), u)
                body.hold(s, grip, at: at + V(-m * Self.barHalf, 0, 0), across: V(-m, 0, 0), pole: pole, &g, h)
            }
            return [at]
        case .platePress:
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                let pole = mixV(thorax * V(-m * 0.5, 0.2, -1), V(-m, 0.5, -0.3), u)
                body.hold(s, grip, at: at + V(-m * LegLoad.plateRadius, 0, 0), across: V(0, 0, 1), pole: pole, &g, h)
            }
            return [at, at + V(0, -1, 0)]
        case .uprightRow:
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                // Elbows lead up and out as the bar rises.
                let pole = mixV(V(-m * 0.4, 0.2, -1), V(-m, 0.1, 0.25), u)
                body.hold(s, grip, at: at + V(-m * Self.rowHalf, 0, 0), across: V(-m, 0, 0), pole: pole, &g, h)
            }
            return [at]
        case .gobletCurl:
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                body.clasp(s, grip, at: at, across: V(0, 0, -1), fingers: V(0, -1, 0), pole: V(-m * 0.45, 0.1, -1), &g, h)
            }
            return [at]
        case .swingClean(let press):
            let over = press ? max(0, u - 2) : 0
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                // Straight arms in the swing; elbows down at the chest; out overhead.
                let swing = V(-m * 0.4, 0.3, -1), chest = thorax * V(-m * 0.45, -0.2, -1), top = V(-m, 0.5, -0.3)
                let pole = u < 1.5 ? swing : u < 2 ? mixV(swing, chest, (u - 1.5) * 2) : mixV(chest, top, over)
                body.hold(s, grip, at: at + V(-m * Self.bellHalf, 0, 0), across: V(-m, 0, 0), pole: pole, &g, h)
            }
            return [at]
        case .mace:
            // One hand above the other on the upright handle, elbows down and a little out.
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                body.hold(s, grip, at: at + V(0, 0, m * 0.05), across: V(0, 0, 1), pole: V(-m * 0.6, 0.2, -1), &g, h)
            }
            return [at]
        case .behind(let bar):
            // Palms back, elbows straight and pointing back.
            var held: [V] = []
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                let point = at + V(-m * (bar ? Self.behindBar : Self.behindBells), 0, 0)
                body.hold(s, grip, at: point, across: V(-m, 0, 0), pole: V(-m * 0.3, 1, 0), &g, h)
                held.append(point)
            }
            return bar ? [at] : held
        case .bellBehind:
            // A hand on each horn behind the head, elbows forward and out.
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                body.hold(s, grip, at: at + V(-m * LegLoad.halfHorns, 0, 0.055), across: V(0, 0, 1), pole: V(-m * 0.7, -0.8, -0.3), &g, h)
            }
            // The bell lies down the upper back from its handle, clear of the neck as the trunk leans.
            return [at, at + thorax * V(0, 0.35, -1).unit]
        }
    }

    func props(_ held: [V]) -> [PropPiece] {
        guard let at = held.first else { return [] }
        switch self {
        case .barPress, .uprightRow: return LegWeights.barbell(at)
        case .platePress:
            return [PropPlan.disc(at, axis: V(0, -1, 0), radius: LegLoad.plateRadius, thickness: 0.03, .plate),
                    PropPlan.disc(at, axis: V(0, -1, 0), radius: 0.03, thickness: 0.04, .metal)]
        case .gobletCurl: return LegWeights.dumbbell(at - V(0, 0, 0.1), along: V(0, 0, 1))
        case .swingClean:
            return LegWeights.kettlebell(handle: at, halfHorns: LegLoad.halfHorns, radius: LegLoad.hornRadius)
        case .bellBehind:
            let toward = held.count > 1 ? (held[1] - at).unit : V(0, 0, -1)
            return PropPlan.kettlebell(handle: at + V(0, 0, 0.055), across: V(1, 0, 0), half: LegLoad.halfHorns, toward: toward)
        case .behind(let bar):
            return bar ? LegWeights.barbell(at) : held.flatMap { LegWeights.dumbbell($0, along: V(1, 0, 0)) }
        case .mace:
            let up = V(0, 0, 1)
            return [PropPlan.rod(at - up * 0.3, at + up * 0.62, 0.016, .metal), PropPlan.ball(at + up * 0.7, 0.085, .dark)]
        }
    }
}

/// Suspension straps (or a towel round a post) the hands hold: both handles, the right one
/// only, or both over the head. The straps keep their length: the hands are where the
/// keyframes point them, at the straps' length from the anchor.
enum LegStrap: Sendable, Equatable {
    typealias V = Body3D.V
    /// `pull`: the right hand's strap, the arm and trunk moved by the keyframes (a power pull).
    case both, single, overhead, towel, pull

    /// The anchor high in front (a door or a rack), or the post the towel goes round, and how
    /// long the strap is from it to the hands.
    var anchor: (at: V, length: Double) {
        switch self {
        case .towel: return (V(0, -0.87, 1.0), 0.49)
        default: return (V(0, -1.05, 2.3), 1.45)
        }
    }
}

extension LegLoad {
    /// Hands closed on what the keyframed arms hold. For each hand that holds something: the
    /// grip's middle, and a point along the grip.
    func keyframedTake(_ what: LegHands, _ grips: [String: HandGrip], _ g: inout [String: M], _ h: [String: V]) -> [V] {
        var held: [V] = []
        switch what {
        case .empty: return []
        case .rope:
            // A rope's two ends, one in each fist, the knot between them.
            for s in ["r", "l"] {
                guard let grip = grips[s], let hand = g["hand.\(s)"] else { continue }
                for (bone, turn) in grip.turns { g[bone] = hand * turn }
            }
            guard let r = h["hand.r"], let l = h["hand.l"], let rh = g["hand.r"], let lh = g["hand.l"],
                  let gr = grips["r"], let gl = grips["l"] else { return [] }
            return [r + rh * gr.centre, l + lh * gl.centre]
        default:
            for s in ["r", "l"] {
                if case .handles(single: true) = what, s == "l" { continue }
                guard let grip = grips[s], let hand = g["hand.\(s)"], let wrist = h["hand.\(s)"] else { continue }
                for (bone, turn) in grip.turns { g[bone] = hand * turn }
                let point = wrist + hand * grip.centre
                held += [point, point + hand * grip.across]
            }
            return held
        }
    }

    func keyframedProps(_ what: LegHands, _ held: [V]) -> [PropPiece] {
        let pairs = stride(from: 0, to: held.count - 1, by: 2).map { (held[$0], held[$0 + 1] - held[$0]) }
        switch what {
        case .empty: return []
        case .dumbbells: return pairs.flatMap { LegWeights.dumbbell($0.0, along: $0.1) }
        case .bottles:
            // A small water bottle in each fist, sticking out past the thumb and the little finger.
            return pairs.map { PropPlan.rod($0.0 - $0.1 * 0.09, $0.0 + $0.1 * 0.11, LegLoad.bottleRadius * 0.75, .accent) }
        case .handles: return pairs.map { PropPlan.rod($0.0 - $0.1 * 0.06, $0.0 + $0.1 * 0.06, 0.016, .dark) }
        case .rope:
            // The rope's ends below the fists; the rest of it is drawn with the cable.
            return held.map { PropPlan.ball($0 - V(0, 0, 0.05), 0.022, .dark) }
        }
    }

    /// Both hands on the straps at `at` (the point between the handles), or the right one only.
    func strapTake(_ what: LegStrap, _ body: Body3D, _ grips: [String: HandGrip], at: V, _ g: inout [String: M], _ h: [String: V]) -> [V] {
        var held: [V] = []
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            if what == .single || what == .pull, s == "l" { continue }
            guard let grip = grips[s] else { continue }
            let half = what == .single || what == .pull ? 0.0 : what == .towel ? 0.08 : 0.14
            let point = at + V(-m * half, 0, 0)
            // Palms facing each other on the handles, elbows down; overhead, out to the sides.
            let pole = what == .overhead ? V(-m, 0.3, -0.2) : V(-m * 0.3, 0.3, -1)
            body.hold(s, grip, at: point, across: V(0, 0, -1), pole: pole, &g, h)
            held.append(point)
        }
        return held
    }

    func strapProps(_ what: LegStrap, _ held: [V]) -> [PropPiece] {
        let anchor = what.anchor.at
        var p: [PropPiece] = []
        if what == .towel {
            // A towel round the post, an end in each hand.
            for hand in held { p.append(PropPlan.rod(anchor, hand, 0.018, .accent)) }
            return p
        }
        for hand in held {
            // The strap to just above the handle, and the handle across the palm.
            let top = hand + (anchor - hand).unit * 0.08
            p.append(PropPlan.rod(anchor, top, 0.012, .dark))
            p.append(PropPlan.rod(hand + V(0, 0, 0.07), hand - V(0, 0, 0.07), 0.016, .dark))
        }
        return p
    }
}

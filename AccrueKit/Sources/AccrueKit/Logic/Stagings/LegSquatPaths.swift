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
    /// One kettlebell for a deck squat, by its horns: at the chest, out in front on long arms for
    /// the sit and the roll forward, and over the face on long arms when rolled back.
    case deck
    /// A weight plate by its edges on straight arms: in front of the thighs or between the legs (0),
    /// and swept up across the body to above and just outside the right (1) or left (-1) shoulder.
    case plateSide
    /// A steel mace held upright in front of the chest, both hands on the handle, the ball on top.
    case mace
    /// One kettlebell sitting upright on the upper back behind the neck, both hands on its horns.
    case bellBehind
    /// A barbell or a dumbbell in each hand held behind the legs on straight arms (a hack squat
    /// with free weights).
    case behind(bar: Bool)

    static let barHalf = 0.27, rowHalf = 0.18, bellHalf = 0.045, behindBar = 0.36
    /// The knee bends (degrees) between which a weight behind the legs goes from behind the thighs
    /// to under them.
    static let underFrom = 70.0, underAt = 112.0

    /// How far the right knee is bent, in degrees.
    static func kneeBend(_ h: [String: V]) -> Double {
        guard let hip = h["femur.r"], let knee = h["shin.r"], let ankle = h["foot.r"] else { return 0 }
        return 180 - acos(min(1, max(-1, (hip - knee).unit.dot((ankle - knee).unit)))) * 180 / .pi
    }

    /// Half the distance between the hands behind the legs: just outside the legs, and for
    /// dumbbells further out as the knees spread in the bottom.
    static func behindHalf(bar: Bool, _ h: [String: V]) -> Double {
        if bar { return behindBar }
        let k = min(1, max(0, (kneeBend(h) - 40) / (underAt - 40)))
        return 0.35 + 0.09 * k * k * (3 - 2 * k)
    }

    var mass: Double {
        switch self {
        case .barPress: return 0.8
        case .uprightRow, .behind(bar: true): return 0.5
        default: return 0.25
        }
    }

    var kinds: [PropKind] {
        switch self {
        case .barPress, .uprightRow, .behind(bar: true): return [.barbell]
        case .behind(bar: false): return [.dumbbell]
        case .platePress, .plateSide: return [.plate]
        case .gobletCurl: return [.dumbbell]
        case .swingClean, .bellBehind, .deck: return [.kettlebell]
        case .mace: return []
        }
    }

    var grip: (radius: Double, square: Double) {
        switch self {
        case .barPress, .uprightRow, .behind(bar: true): return (LegWeights.barRadius, 0.6)
        case .behind(bar: false): return (LegWeights.dumbbellGrip, 1)
        case .platePress, .plateSide: return (0.02, 1)
        case .gobletCurl: return (LegLoad.headRadius, 0)
        case .bellBehind: return (LegLoad.hornRadius, 1)
        case .swingClean, .deck: return (LegLoad.hornRadius, 0)
        case .mace: return (0.016, 1)
        }
    }

    /// How far in front of the straight line between two postures a weight passes the body on its way up or down,
    /// for a press past the face, and how far in front of the shoulders the weight of a curl hangs (metres).
    static let round = 0.08, pressRound = 0.1, curlRound = 0.12, curlOut = 0.24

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
            // On the shoulders it touches the body; on its way up it goes round the face.
            guard u > 0 else { return at }
            return clearOfFace(at, h, g, depth: self == .barPress ? LegWeights.barRadius : 0.02)
        case .uprightRow:
            let (up, _) = Self.reach(body, grips, (rs, ls), out: Self.rowHalf, bend: 6)
            let low = V(shoulders.x, shoulders.y - 0.06, shoulders.z - up)
            let top = neck + thorax * V(0, -0.17, -0.2)
            // On its way up the bar passes in front of the belly.
            let k = min(1, max(0, u))
            return between([low, top]) + thorax * V(0, -Self.round * 4 * k * (1 - k), 0)
        case .plateSide:
            let half = LegLoad.plateRadius, m = u < 0 ? -1.0 : 1.0
            let (up, r) = Self.reach(body, grips, (rs, ls), out: half, bend: 5)
            var low = V(shoulders.x, shoulders.y - 0.1, shoulders.z - up)
            // Standing tall it hangs just in front of the thighs, not in them.
            if let hr = h["femur.r"], let hl = h["femur.l"] {
                let clear = (hr.y + hl.y) / 2 - 0.15
                if low.y > clear {
                    let out = shoulders.y - clear
                    low = V(low.x, clear, shoulders.z - max(0.04, up * up - out * out).squareRoot())
                }
            }
            // In front of the chest on its way, then above and just outside the shoulder.
            let front = shoulders + V(-m * 0.12, -0.58, -0.08), top = shoulders + V(-m * 0.27, -0.2, 0.5)
            // Never further than both arms reach.
            func held(_ p: V) -> V {
                var share = 1.0
                for _ in 0..<60 {
                    let q = shoulders + (p - shoulders) * share
                    let far = max((q + V(-half, 0, 0) - rs).length, (q + V(half, 0, 0) - ls).length)
                    if far <= r { break }
                    share *= 0.995
                }
                return shoulders + (p - shoulders) * share
            }
            let k = min(1, abs(u))
            // One smooth arc through the three points.
            let a = held(low), b = held(front), c = held(top)
            let ctrl = b * 2 - (a + c) * 0.5
            return held(a * ((1 - k) * (1 - k)) + ctrl * (2 * k * (1 - k)) + c * (k * k))
        case .gobletCurl:
            let (up, _) = Self.reach(body, grips, (rs, ls), out: 0.0, bend: 8)
            let chest = neck + thorax * LegLoad.headAtChest
            // The forearms lie on the front of the hips, not in it, on soft elbows.
            let low = V(shoulders.x, shoulders.y - Self.curlOut, shoulders.z - max(0.05, up * up - Self.curlOut * Self.curlOut).squareRoot() + 0.01)
            let k = min(1, max(0, u))
            return between([chest, low]) + V(0, -Self.curlRound * 4 * k * (1 - k), 0)
        case .swingClean(let press):
            let (up, r) = Self.reach(body, grips, (rs, ls), out: Self.bellHalf, bend: 4)
            // Between the legs on hanging arms, level in front at the top of the swing, in front
            // of the chest, and overhead.
            // Between the legs: the hands high between the thighs, the bell behind them.
            let hips = ((h["femur.r"] ?? shoulders) + (h["femur.l"] ?? shoulders)) * 0.5
            let hike = shoulders + (hips + V(0, 0.02, -0.28) - shoulders).unit * r * 0.99
            let swing = shoulders + V(0, -r * 0.97, -0.08)
            // The bell swings round the shoulders on straight arms.
            if u > 0, u < 1 {
                let e = u * u * (3 - 2 * u)
                let a: V = hike - shoulders, b: V = swing - shoulders
                return shoulders + (a + (b - a) * e).unit * (r * (0.99 - 0.02 * e))
            }
            let chest = neck + thorax * V(0, -0.26, -0.17)
            var pts = [hike, swing, chest]
            if press { pts.append(shoulders + V(0, 0.03, up)) }
            // On its way overhead the bell passes in front of the chest and the face.
            let k = min(1, max(0, u - 2))
            return between(pts) + V(0, -Self.pressRound * 4 * k * (1 - k), 0)
        case .deck:
            let (_, r) = Self.reach(body, grips, (rs, ls), out: LegLoad.halfHorns, bend: 6)
            let chest = neck + thorax * LegLoad.atChest
            return between([chest, shoulders + V(0, -r * 0.98, 0.02), shoulders + thorax * V(0, -0.8, 0.55).unit * r])
        case .mace:
            // The upright handle passes just in front of the face.
            let at = neck + thorax * V(0, -0.3, -0.27)
            let face = (h["head"] ?? neck) + (g["head"] ?? .identity) * V(0, -0.17, 0.08)
            return V(at.x, min(at.y, face.y), at.z)
        case .bellBehind: return neck + thorax * V(0, 0.155, 0.12)
        case .behind(let bar):
            // Straight down from the shoulders, behind the backs of the thighs.
            let half = Self.behindHalf(bar: bar, h)
            let (_, r) = Self.reach(body, grips, (rs, ls), out: half, bend: 4)
            let hips = [h["femur.r"], h["femur.l"]].compactMap { $0 }.map(\.y).max() ?? 0
            let y = max(shoulders.y + 0.03, hips + 0.13)
            let dx = abs(half - abs(rs.x - ls.x) / 2), dy = y - shoulders.y
            return V(shoulders.x, y, shoulders.z - max(0.05, r * r - dx * dx - dy * dy).squareRoot())
        }
    }

    /// Whether the weight stays just behind (or, on long arms in front, just ahead of) the legs
    /// as they bend.
    var followsLegs: Bool {
        switch self {
        case .behind, .uprightRow: return true
        default: return false
        }
    }

    /// Where a bar (or the middle between two dumbbells) held on straight arms close to the legs is
    /// for a standing body: level with the hands, just behind the backs of the thighs or calves, or
    /// just in front of the thighs or shins.
    /// `calves`: how much further back a bar is that hangs lower than the hollow of the knee, behind the thick of the calves.
    func besideLegs(_ body: Body3D, _ grips: [String: HandGrip], _ h: [String: V], calves: Double = 0) -> V? {
        guard let rs = h["humerus.r"], let ls = h["humerus.l"], let hip = h["femur.r"],
              let knee = h["shin.r"], let ankle = h["foot.r"] else { return nil }
        let shoulders = (rs + ls) * 0.5
        let half: Double, clear: Double, side: Double
        switch self {
        case .behind(let bar): (half, clear, side) = (Self.behindHalf(bar: bar, h), bar ? 0.022 : 0.08, 1)
        case .uprightRow: (half, clear, side) = (Self.rowHalf, 0.045, -1)
        default: return nil
        }
        let (_, r) = Self.reach(body, grips, (rs, ls), out: half, bend: 4)
        let dx = abs(half - abs(rs.x - ls.x) / 2)
        /// The back (or front) of the leg at height `z`: the skin's distance behind the bones, square to them.
        func back(_ z: Double) -> Double {
            func line(_ a: V, _ b: V, _ ra: Double, _ rb: Double) -> Double {
                let t = min(1, max(0, (a.z - z) / max(0.01, a.z - b.z))), slope = (b.y - a.y) / max(0.05, a.z - b.z)
                return a.y + (b.y - a.y) * t + side * (ra + (rb - ra) * t) * min(1.6, (1 + slope * slope).squareRoot())
            }
            if side < 0 { return z > knee.z ? line(hip, knee, 0.09, 0.06) : line(knee, ankle, 0.06, 0.045) }
            return z > knee.z ? line(hip, knee, 0.145, 0.065) : line(knee, ankle, 0.075, 0.05)
        }
        /// The weight at `y`, as low as the arms reach.
        func height(_ y: Double) -> Double {
            shoulders.z - max(0.05, r * r - dx * dx - (y - shoulders.y) * (y - shoulders.y)).squareRoot()
        }
        var z = shoulders.z - r, y = shoulders.y
        for _ in 0..<12 {
            y = side > 0 ? back(z) + clear : min(shoulders.y - 0.02, back(z) - clear)
            z = height(y)
        }
        guard side > 0 else { return V(shoulders.x, y, z) }
        // Deep in the squat a weight behind the legs hangs under the thighs, just behind the
        // calves, on arms that point almost straight down. It goes there from behind the thighs
        // as the knees bend.
        let k = min(1, max(0, (Self.kneeBend(h) - Self.underFrom) / (Self.underAt - Self.underFrom)))
        guard k > 0 else { return V(shoulders.x, y, z) }
        var low = shoulders.y, lowZ = shoulders.z - r
        for _ in 0..<12 {
            let t = min(1, max(0, (knee.z - lowZ) / max(0.01, knee.z - ankle.z)))
            low = knee.y + (ankle.y - knee.y) * t + 0.075 - 0.02 * t + clear
            low += calves
            lowZ = height(low)
        }
        y += (low - y) * k * k * (3 - 2 * k)
        return V(shoulders.x, y, height(y))
    }

    /// Which way the kettlebell of a swing lies from the hands: in line with the arms at the back
    /// and at the top of the swing, and over the thumbs once it is held at the chest.
    static func swingBell(_ u: Double, from shoulders: V, to at: V) -> V {
        let along = (at - shoulders).unit
        guard u > 1 else { return along }
        let up = V(0, 0, 1)
        if u <= 2 { return (along + (up - along) * (u - 1)).unit }
        // Overhead the fists turn with the arms: the bell lies up and back over them.
        return (up + (V(0, 0.9, 0.45) - up) * min(1, u - 2)).unit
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
        guard at.z > low - 0.05, at.z < high + 0.2, at.y > front else { return at }
        // Fade the clearance in at the chin and slowly out over the crown, so the hips do not snap forward.
        let fade = min(1, max(0, (at.z - (low - 0.05)) / 0.05), max(0, ((high + 0.2) - at.z) / 0.2))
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
            // Elbows down at the chest, out to the sides overhead, where the plate lies flat above the head.
            let face = LegLoad.holdPlate(body, grips, at: at, .identity, back: 90, out: 0, &g, h) { m in
                mixV(thorax * V(-m * 0.8, 0.2, -1), V(-m, 0.5, -0.3), u)
            }
            return [at, at + face]
        case .plateSide:
            let face = LegLoad.holdPlate(body, grips, at: at, .identity, back: 90, out: 65, &g, h) { m in
                mixV(V(-m, 0.4, -0.2), V(-m, 0.2, -0.6), abs(u))
            }
            return [at, at + face]
        case .uprightRow:
            // The hands turn a little on the bar as the elbows go out: the bar goes from square
            // across the palm to a slant, and the wrists stay near straight.
            let slant = 0.6 - 1.3 * min(1, max(0, u))
            for (s, m) in sides {
                guard let grip = body.grip(s, radius: LegWeights.barRadius, square: slant) else { continue }
                // Elbows lead up and out as the bar rises.
                let pole = mixV(V(-m * 0.4, 0.2, -1), V(-m, 0.1, 0.25), u)
                body.hold(s, grip, at: at + V(-m * Self.rowHalf, 0, 0), across: V(-m, 0, 0), pole: pole, &g, h)
            }
            return [at]
        case .gobletCurl:
            // The hands turn as the arms straighten: thumbs toward the face at the chest, and
            // under the top head with the fingers down where the dumbbell hangs.
            let tip = Body3D.M.x(90 * min(1, max(0, u))), across = tip * V(0, 0, -1), fingers = tip * V(0, -1, 0)
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                // Elbows down at the chest, out to the sides as the arms straighten.
                let way = mixV(V(-m * 0.45, 0.1, -1), V(-m, 0.3, -0.3), u)
                let pole = body.clearPole(s, at: at, pole: way, from: -0.004, g, h) {
                    body.clasp(s, grip, at: at, across: across, fingers: fingers, pole: $0, &$1, h)
                }
                body.clasp(s, grip, at: at, across: across, fingers: fingers, pole: pole, &g, h)
            }
            return [at]
        case .swingClean(let press):
            let over = press ? max(0, u - 2) : 0
            // Both hands over the handle in the swing; at the chest they have slid down to its
            // sides, thumbs up, with the bell above them.
            let k = min(1, max(0, u - 1))
            let from = ((h["humerus.r"] ?? at) + (h["humerus.l"] ?? at)) * 0.5
            let bell = Self.swingBell(u, from: from, to: at)
            // A chest that leans over the bell pushes it forward.
            let at = u > 1 ? at + body.offTrunk([at + bell * 0.145], 0.105, toward: thorax * V(0, -1, 0), g, h) : at
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                // Straight arms in the swing; elbows down at the chest; out overhead.
                let swing = V(-m * 0.4, 0.3, -1), chest = thorax * V(-m * 0.45, -0.2, -1), top = V(-m, 0.5, -0.3)
                let held = u < 1.5 ? swing : u < 2 ? mixV(swing, chest, (u - 1.5) * 2) : mixV(chest, top, over)
                // In the clean the elbows go up and out, then under the bell, and the hands turn once the arms bend.
                let pole = mixV(held, V(-m, 0.2, 0.7), 4 * k * (1 - k)), turn = max(0, (k - 0.3) / 0.7)
                let half = Self.bellHalf + (LegLoad.halfHorns - Self.bellHalf) * k
                body.hold(s, grip, at: at + V(-m * half, 0, 0) + bell * (0.04 * k), across: mixV(V(-m, 0, 0), bell * -1, turn).unit, pole: pole, &g, h)
            }
            return [at, at + bell]
        case .deck:
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                // Elbows tucked at the chest; long arms in front and over the face.
                body.clasp(s, grip, at: at + V(-m * LegLoad.halfHorns, 0, 0), across: thorax * V(0, 0, -1), fingers: thorax * V(0, -1, 0),
                           pole: mixV(V(-m * 0.45, 0.1, -1), thorax * V(-m, 0.1, -0.6), u), &g, h)
            }
            // The bell hangs under the hands at the chest and in front; rolled back it lies
            // past them, over the face.
            let k = min(1, max(0, u - 1))
            // Lying on the back it lies along the chest, not in it.
            let lying = min(1, max(0, 1 - 2 * (thorax * V(0, 0, 1)).z))
            let rest = mixV(V(0, 0, -1), thorax * V(0, -0.3, -1), lying)
            return [at, at + mixV(rest, V(0, 0, 1), k).unit]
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
                let point = at + V(-m * Self.behindHalf(bar: bar, h), 0, 0)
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
            return [at, at + thorax * V(0, 0.2, -1).unit]
        }
    }

    func props(_ held: [V]) -> [PropPiece] {
        guard let at = held.first else { return [] }
        switch self {
        case .barPress, .uprightRow: return LegWeights.barbell(at)
        case .platePress, .plateSide:
            let axis = held.count > 1 ? held[1] - at : V(0, -1, 0)
            return [PropPlan.disc(at, axis: axis, radius: LegLoad.plateRadius, thickness: 0.03, .plate),
                    PropPlan.disc(at, axis: axis, radius: 0.03, thickness: 0.04, .metal)]
        case .gobletCurl: return LegWeights.dumbbell(at - V(0, 0, 0.1), along: V(0, 0, 1))
        case .swingClean:
            guard held.count > 1 else { return [] }
            return PropPlan.kettlebell(handle: at, across: V(1, 0, 0), half: LegLoad.halfHorns, toward: held[1] - at)
        case .deck:
            guard held.count > 1 else { return [] }
            let toward = held[1] - at
            return PropPlan.kettlebell(handle: at - toward * 0.04, across: V(1, 0, 0), half: LegLoad.halfHorns, toward: toward)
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
        case .towel: return (V(0, -0.69, 1.05), 0.49)
        // A high anchor far enough in front for the strap to stay tight, and the arm in line with
        // it, at the bottom of the squat.
        case .pull: return (V(0, -1.5, 2.2), 1.72)
        // The anchor is a long step away, so that the straps steady the lifter and do not carry the weight. In front of the chest standing tall, and in line with the
        // long arms at the bottom, the strap is tight.
        case .both: return (V(0, -2.0, 2.4), 1.8)
        default: return (V(0, -1.05, 2.3), 1.45)
        }
    }
}

extension LegLoad {
    /// The hands on the line of a taut band, cable or strap: with the arms long, the shoulder, the
    /// hand and the anchor are on one line. `taut` (0...1) blends from where the keyframes hold
    /// the arms to that line. `apart` is half the space between two hands.
    static func alongLine(_ body: Body3D, _ grips: [String: HandGrip], to anchor: V, taut: Double, apart: Double, sides: [String],
                          _ g: inout [String: M], _ h: [String: V]) {
        for s in sides {
            guard let grip = grips[s], let shoulder = h["humerus.\(s)"], let elbow = h["ulna.\(s)"],
                  let wrist = h["hand.\(s)"], let hand = g["hand.\(s)"] else { continue }
            let m = s == "r" ? 1.0 : -1.0
            // Two hands on one line stay a little apart: each arm points at its own side of it.
            let reach = body.reach(s, grip, bend: 5)
            let aim = V(anchor.x - m * apart, anchor.y, anchor.z)
            let long = shoulder + (aim - shoulder).unit * reach
            let now = wrist + hand * grip.centre
            let point = now + (long - now) * taut
            let bent = elbow - (shoulder + wrist) * 0.5
            let pole = (bent.length > 0.02 ? bent.unit : V(0, 0.3, -1)) * (1 - taut) + V(-m * 0.3, 0.2, -1) * taut
            // The palm keeps facing in and the thumb stays on top: the hand does not turn on the handle.
            let line: V = mix(hand * grip.across, V(0, 0, -1), min(1, 4 * taut))
            body.hold(s, grip, at: point, across: line, pole: pole, &g, h)
        }
    }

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
        // The types are written out: the compiler needs too long to find them.
        let pairs: [(V, V)] = stride(from: 0, to: held.count - 1, by: 2).map { (i: Int) -> (V, V) in
            let at: V = held[i]
            return (at, held[i + 1] - at)
        }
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
            // The handle hangs free on its strap, and a towel's end is soft: each turns a little with the hand.
            let line = body.holdFree(s, grip, at: point, across: V(0, 0, -1), pole: pole, most: 25, &g, h)
            held += [point, point + line]
        }
        return held
    }

    func strapProps(_ what: LegStrap, _ held: [V]) -> [PropPiece] {
        let anchor = what.anchor.at
        var p: [PropPiece] = []
        // For each hand: where it holds, and a point along the handle.
        let hands: [(at: V, line: V)] = stride(from: 0, to: held.count - 1, by: 2).map { (i: Int) -> (at: V, line: V) in
            (at: held[i], line: held[i + 1] - held[i])
        }
        if what == .towel {
            // A towel round the post, an end in each hand.
            for (hand, _) in hands { p.append(PropPlan.rod(anchor, hand, 0.018, .accent)) }
            return p
        }
        for (hand, line) in hands {
            // The strap to just above the handle, and the handle across the palm.
            let top = hand + (anchor - hand).unit * 0.08
            p.append(PropPlan.rod(anchor, top, 0.012, .dark))
            p.append(PropPlan.rod(hand + line * 0.07, hand - line * 0.07, 0.016, .dark))
        }
        return p
    }
}

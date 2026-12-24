import Foundation

// MARK: - Squats whose feet move, that kneel, or that sit down

/// Keyframe values that move the feet and the hips beyond a squat on two planted feet. All
/// are 0 when not given:
/// - `stepR`, `stepL`: the foot out to its side (metres; less than 0 is in toward the other foot).
/// - `fwdR`, `fwdL`: the foot forward (metres; less than 0 is back).
/// - `turnR`, `turnL`: the toes turned further out (degrees), for a stance that widens on the way.
/// - `liftR`, `liftL`: the foot up off the floor (metres), for a step.
/// - `shift`: the hips moved sideways over one planted foot (metres; more than 0 to the right):
///   that knee takes the keyframe's bend and the other leg stretches out to its own planted foot.
/// - `taut`: 1 with the arms long and in line with the band, cable or strap they hold.
/// - `kneelR`, `kneelL`: 1 with the knee down on the floor and the shin and instep along it
///   behind; between 0 and 1 the leg is on its way between kneeling and standing.
/// - `sit`: 1 with the hips down on the floor behind the heels, as in the roll back of a deck squat.
/// - `roll`: 1 rolled back onto the upper back from the seat on the floor, the feet off it and
///   the legs where the keyframe's angles hold them (knees to the chest).
enum LegMoves {
    typealias V = Body3D.V
    typealias M = Body3D.M

    static func value(_ pose: JointPose, _ key: String) -> Double { pose.angles[key] ?? 0 }

    /// Whether the pose kneels or sits, and needs `SquatStaging.Lifter.kneeling`.
    static func lowered(_ pose: JointPose) -> Bool {
        value(pose, "kneelR") > 0 || value(pose, "kneelL") > 0 || value(pose, "sit") > 0 || value(pose, "roll") > 0
    }

    /// The feet where the keyframes move them, on the floor, and how high each is lifted.
    static func moved(_ feet: [LegFootprint], _ pose: JointPose) -> (prints: [LegFootprint], lift: [String: Double]) {
        var lift: [String: Double] = [:]
        let prints = feet.map { f -> LegFootprint in
            let side = f.side == "r" ? "R" : "L", m = f.side == "r" ? -1.0 : 1.0
            lift[f.side] = max(0, value(pose, "lift" + side))
            return f.turned(out: value(pose, "turn" + side))
                .moved(by: V(m * value(pose, "step" + side), -value(pose, "fwd" + side), 0))
        }
        return (prints, lift)
    }

    /// How high the middle of the hip joints is when sitting on the floor, and how far behind
    /// the ankles they are.
    static let sitHip = 0.165, sitBehind = 0.3
    /// How much further out the front knee points in a half kneel, to be over its foot, in degrees.
    static let halfKneel = 12.0
    /// How much further out the knees point when sitting on the floor, in degrees.
    static let sitKnees = 22.0
    /// How much the knees point up, next to forward and out, when sitting on the floor.
    static let sitUp = 1.4
    /// How far the bone heads of the back are above the floor when lying on it.
    static let backDepth = 0.11
    /// The least height of the hip joints as the body rolls over its seat and lower back.
    static let rollHip = 0.15
}

extension LegFootprint {
    /// The same foot with its toes turned `degrees` further out about the ankle.
    func turned(out degrees: Double) -> LegFootprint {
        guard degrees != 0 else { return self }
        let z = Body3D.M.z(side == "r" ? -degrees : degrees)
        return LegFootprint(side: side, ankle: ankle, ball: ankle + z * (ball - ankle), turn: z * turn, toe: z * toe)
    }

    func moved(by d: Body3D.V) -> LegFootprint {
        LegFootprint(side: side, ankle: ankle + d, ball: ball + d, turn: turn, toe: toe)
    }
}

extension SquatStaging.Lifter {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// A lifted foot taken back up off the floor after the body has stood on both.
    func lifting(_ prints: [LegFootprint], _ lift: [String: Double], _ g: inout [String: M], _ h: [String: V]) {
        for f in prints {
            guard let up = lift[f.side], up > 0 else { continue }
            let m = f.side == "r" ? 1.0 : -1.0, a = turnout * .pi / 180
            body.plant(f.side, ankle: f.ankle + V(0, 0, up), foot: f.turn, pole: V(-m * sin(a), -cos(a), 0), &g, h)
            g["toes.\(f.side)"] = f.turn
        }
    }

    /// The body with its hips shifted over one of its planted feet, the other leg long (a side
    /// shift). The whole foot of both stays where it stands.
    func shifted(_ pose: JointPose, _ shift: Double, on feet: [LegFootprint], turnout: Double, load: (at: V, mass: Double)?, over: Double?, heel: Double,
                 _ g: inout [String: M]) -> [String: V] {
        let side = shift > 0 ? "r" : "l", across = V(shift, 0, 0)
        guard let work = feet.first(where: { $0.side == side })?.moved(by: across),
              let free = feet.first(where: { $0.side != side })?.moved(by: across) else { return body.place(g, root: V(0, 0, 0)) }
        /// Stands on the bent leg with this much knee bend, the knee over its foot as in a squat on two feet.
        func bent(_ knee: Double) -> (g: [String: M], h: [String: V]) {
            func outside(_ turn: Double) -> Double {
                var t = g
                return kneesOutside(body.stand(&t, on: [work], knee: knee, kneeTurn: turn, heel: heel, load: load, over: over, sitBack: sitBack), [work])
            }
            var good = turnout
            if knee > 10 {
                let a = outside(turnout), b = outside(turnout + 15)
                if abs(b - a) > 1e-4 {
                    let out = min(turnout + 45, max(turnout - 20, turnout - 15 * a / (b - a)))
                    good = turnout + (out - turnout) * min(1, (knee - 10) / 30)
                }
            }
            let turn = min(80, max(-25, good + depth.off("hipAbd", pose) + depth.off("hipRot", pose)))
            var t = g
            let h = body.stand(&t, on: [work], knee: knee, kneeTurn: turn, heel: heel, load: load, over: over, sitBack: sitBack)
            return (t, h)
        }
        // The hips can only go as far sideways as the long leg reaches its planted foot: on the way
        // over, the other knee bends as much as that takes.
        var knee = pose.angles["kneeFlex"] ?? 0
        var long = 0.0
        if let hip = body.head["femur.\(free.side)"], let k = body.head["shin.\(free.side)"], let ankle = body.head["foot.\(free.side)"] {
            long = Body3D.span((k - hip).length, (ankle - k).length, bend: 2)
        }
        func short(_ knee: Double) -> Bool { bent(knee).h["femur.\(free.side)"].map { (free.ankle - $0).length > long } ?? false }
        if short(knee) {
            var (low, high) = (knee, 130.0)
            for _ in 0..<14 {
                let mid = (low + high) / 2
                if short(mid) { low = mid } else { high = mid }
            }
            knee = high
        }
        var h: [String: V]
        (g, h) = bent(knee)
        let m = free.side == "r" ? 1.0 : -1.0, a = turnout * .pi / 180
        body.plant(free.side, ankle: free.ankle, foot: free.turn, pole: V(-m * sin(a), -cos(a), 0), &g, h)
        g["toes.\(free.side)"] = free.turn
        h = body.place(g, root: (h["pelvis"] ?? V(0, 0, 0)) - across)
        return h
    }

    /// The body kneeling on one or both knees, on its way between kneeling and standing, or
    /// sitting down on the floor. The hips go where the kneeling knees (or the floor) put them,
    /// blended with where they stand; each leg then reaches its knee, foot or instep from there.
    func kneeling(_ pose: JointPose) -> (frame: BodyFrame, held: [V]) {
        var pose = pose
        carry.ready(&pose, reach: depth(pose))
        if carry == .free { pose.angles["shoulderAbd"] = 10 }
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let (prints, lift) = LegMoves.moved(feet, pose)
        var carried = carry.load(g, rel)
        let u = pose.angles["path"] ?? 0
        if case .path(let path) = carry { carried = (path.point(u, body, grips, g, rel), path.mass) }
        var stood = g
        let down = LegMoves.value(pose, "kneelR") > 0 || LegMoves.value(pose, "kneelL") > 0
        let knee = min(down ? 120 : 180, pose.angles["kneeFlex"] ?? 0)
        let rootS = body.stand(&stood, on: prints, knee: knee, kneeTurn: turnout, load: carried, sitBack: sitBack)["pelvis"] ?? V(0, 0, 0)

        let shin = (body.head["foot.r"].flatMap { a in body.head["shin.r"].map { (a - $0).length } }) ?? 0.42
        let instep = PostureStaging.instep
        /// How far a side kneels, 0 to 1.
        func kneels(_ side: String) -> Double { min(1, max(0, LegMoves.value(pose, side == "r" ? "kneelR" : "kneelL"))) }
        let most = max(kneels("r"), kneels("l"))
        // How far the hips sit back behind a knee that is down.
        var sat = 0.0
        for s in ["r", "l"] where kneels(s) >= 0.999 {
            if let hip = rel["femur.\(s)"], let knee = rel["shin.\(s)"] { sat = max(sat, hip.y - knee.y) }
        }
        let pad = PostureStaging.kneeHeight(back: sat)
        let back = max(0.05, shin * shin - pow(pad - instep, 2)).squareRoot()
        // The hips over the kneeling knees, as far as the legs kneel. A knee on its way up or down hardly
        // counts beside one that is down, so that one stays on the floor.
        var sum = V(0, 0, 0), weight = 0.0
        for f in prints {
            let k = max(0, kneels(f.side) - 0.8 * most)
            guard k > 0, let kneeRel = rel["shin.\(f.side)"] else { continue }
            sum = sum + (V(f.ankle.x, f.ankle.y, pad) - kneeRel) * k
            weight += k
        }
        var root = rootS
        if weight > 0 { root = rootS + (sum * (1 / weight) - rootS) * most }
        // Sitting: the hip joints down on the floor behind the heels.
        let sit = min(1, max(0, LegMoves.value(pose, "sit")))
        if sit > 0, let hr = rel["femur.r"], let hl = rel["femur.l"] {
            let hips = (hr + hl) * 0.5
            let heel = prints.map(\.ankle.y).reduce(0, +) / Double(max(1, prints.count))
            let floor = V(0, heel + LegMoves.sitBehind - hips.y, LegMoves.sitHip - hips.z)
            root = root + (floor - root) * sit
        }
        // Rolled back: the back of the rib cage and the shoulder blades down on the floor.
        let roll = min(1, max(0, LegMoves.value(pose, "roll")))
        if roll > 0 {
            let placed = body.place(g, root: root)
            let back = ["thorax", "scapula.r", "scapula.l", "pelvis"].compactMap { placed[$0]?.z }.min() ?? 0
            root = root + V(0, 0, (LegMoves.backDepth - back) * roll)
            // Between the seat and the upper back it rolls over the back of the pelvis, not through the floor.
            if let hip = rel["femur.r"] { root.z = max(root.z, LegMoves.rollHip - hip.z) }
        }
        var h = body.place(g, root: root)
        // A front knee that caves in points inside its toes.
        let inward = min(0, depth.off("hipAbd", pose) + depth.off("hipRot", pose))
        for f in prints {
            // Rolled all the way back, the legs stay as the angles hold them, the feet in the air.
            if roll >= 0.999 { continue }
            let k = kneels(f.side)
            let m = f.side == "r" ? 1.0 : -1.0, a = (turnout + LegMoves.sitKnees * sit + LegMoves.halfKneel * most * (1 - k) + inward) * .pi / 180
            let stand = f.ankle + V(0, 0, lift[f.side] ?? 0)
            let kneel = V(f.ankle.x, f.ankle.y + back, instep)
            // On its way the foot comes up off the floor, clear of it.
            var ankle = stand + (kneel - stand) * k + V(0, 0, 4 * k * (1 - k) * 0.2)
            var foot = M.x(PostureStaging.footOver * k) * f.turn
            // Rolling back, the feet leave the floor late and come back to it early, and never go into it.
            let off = roll * roll
            if roll > 0, let free = h["foot.\(f.side)"], let hung = g["foot.\(f.side)"] {
                ankle = ankle + (free - ankle) * off
                ankle.z = max(ankle.z, stand.z)
                foot = body.part(from: foot, to: hung, share: off)
            }
            // Sitting with the feet flat and close, the knees point up more than out.
            let swing = V(-m * sin(a) * (1 - k), -cos(a) * (1 - k) - k, LegMoves.sitUp * sit - k).unit
            // A knee that kneels stays on its place while the hips sit back: it does not slide in or sink.
            let down = ((h["shin.\(f.side)"] ?? ankle) - ((h["femur.\(f.side)"] ?? ankle) + ankle) * 0.5).unit
            let bent = max(k * k, off)
            let pole = (swing * (1 - bent) + down * bent).unit
            body.plant(f.side, ankle: ankle, foot: foot, pole: pole, &g, h)
            g["toes.\(f.side)"] = foot
        }
        h = body.place(g, root: root)
        let at = carried.map { root + $0.at }
        let held: [V]
        if case .path(let path) = carry {
            held = path.take(body, grips, at: at ?? root, u: u, &g, h)
        } else {
            held = carry.take(body, grips, at: at, &g, h)
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), held)
    }
}

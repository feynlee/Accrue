import Foundation

/// A lift done on a plate-loaded lever instead of a free bar: a T-bar or chest-supported
/// lever row, a lever deadlift. The body does the free-bar lift as another group stages it;
/// in place of the bar the hands hold the crossbar of a fork whose two arms turn on an axle
/// in front of the lifter, with the plates on the arms beside the hands. The fork is rigid: the
/// crossbar moves on an arc about the axle, and the arms swing at the shoulders to stay on it.
struct MachineForkLeverStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    let body: Body3D
    let inner: any BodyStaging
    /// The middle of the axle, and each arm's distance from the middle.
    let pivot: V
    let half: Double
    /// A belt squat machine's lever lies under the bar, which hangs from its end by a strap
    /// of this length.
    let strapped: Bool
    let strap: Double
    /// The belt machine's lever: its length from the axle to the end the strap hangs from, and
    /// the radius of its plates.
    private(set) var lever = 0.0, plate = 0.15
    /// The belt machine's axle: how far in front of the bar and how high; how high the lever's
    /// end is with the bar on the floor; how far from the end toward the axle the plates sit.
    static let reach = 1.05, axle = 0.45, endLow = 0.05, pegIn = 0.27

    /// Where a lever of length `lever` round `pivot` has its end, a strap's length from the bar's
    /// middle `mid`: of the two such points, the lower one (the lever is under the bar).
    static func end(of mid: V, pivot: V, lever: Double, strap: Double) -> V {
        let to = V(0, mid.y - pivot.y, mid.z - pivot.z), d = to.length
        guard d > 1e-6 else { return pivot }
        let u = to * (1 / d)
        // Beyond reach the strap would have to stretch: the end is as close as the lever lets it be.
        guard d < lever + strap, d > abs(lever - strap) else { return pivot + u * lever }
        let a = (lever * lever - strap * strap + d * d) / (2 * d), h = max(0, lever * lever - a * a).squareRoot()
        let n = V(0, -u.z, u.y)
        let p1 = pivot + u * a + n * h, p2 = pivot + u * a - n * h
        return p1.z < p2.z ? p1 : p2
    }
    /// The fork's arc: how far the crossbar is from the axle, and the radius of the plates.
    private(set) var arm = 0.0, disc = 0.17
    /// How far from the crossbar toward the axle the plates are.
    static let peg = 0.24
    /// Hands on a bar that lies on the hips are held to it; hanging arms swing instead.
    private(set) var held: [String: HandGrip] = [:]
    let kinds: [PropKind] = [.machine]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.equipment == "machine", let name = Self.freeBar(guide) else { return nil }
        strapped = MachineStagings.words(guide).contains("belt")
        var free = guide
        free.equipment = "barbell"
        free.exerciseName = name
        guard let inner = Stagings.make(free, body) else { return nil }
        self.body = body
        self.inner = inner

        // Where the free bar goes, and how wide the hands are on it.
        var ys: [Double] = [], zs: [Double] = [], wide = 0.2
        for k in 0...24 {
            let made = inner.frame(Figure.smooth(guide.keyframes, at: Double(k) / 24))
            guard let bar = MachineSmithStaging.bar(made.props) else { return nil }
            ys.append(bar.center[1])
            zs.append(bar.center[2])
            for s in ["r", "l"] { wide = max(wide, abs(made.body.heads["f3a.\(s)"]?[0] ?? 0)) }
        }
        guard let front = ys.min(), let low = zs.min(), let high = zs.max(),
              let bottom = zs.firstIndex(of: low) else { return nil }
        half = wide + 0.1
        var p = inner.fixed
        if strapped {
            // One rigid lever from a low axle out in front; the bar hangs from its end by a strap
            // of fixed length. At the bottom the lever's end is just off the floor, under the bar;
            // as the bar rises the end goes up round the axle and the strap leans a little toward it.
            strap = max(0.1, low - Self.endLow)
            let pivot = V(0, front - Self.reach, Self.axle)
            self.pivot = pivot
            lever = (V(0, ys[bottom], low - strap) - pivot).length
            // The plates' size: as large as stays off the floor all the way (they do not change size).
            var floor = Double.infinity
            for (y, z) in zip(ys, zs) {
                let end = Self.end(of: V(0, y, z), pivot: pivot, lever: lever, strap: strap)
                floor = min(floor, (end + (pivot - end).unit * Self.pegIn).z)
            }
            plate = min(0.15, max(0.05, floor - 0.01))
            for x in [-0.09, 0.09] { p.append(Plan.box(V(x, pivot.y, (pivot.z + 0.05) / 2), (0.05, 0.06, pivot.z + 0.05), .metal)) }
            p.append(Plan.rod(pivot - V(0.12, 0, 0), pivot + V(0.12, 0, 0), 0.022, .metal))
            p.append(Plan.box(V(0, pivot.y, 0.02), (0.6, 0.08, 0.04), .metal))
            fixed = p
            return
        }
        strap = 0
        // The axle is where an arc about it is closest to the way the free bar goes. The arc runs
        // through the nearest of the bar's places, so the bar is never pushed into the legs.
        let path = zip(ys, zs).map { V(0, $0, $1) }
        var pivot = V(0, front - 0.95, max(0.3, (low + high) / 2)), spread = Double.infinity
        for out in stride(from: 0.95, through: 1.25, by: 0.05) {
            for z in stride(from: 0.2, through: 1.2, by: 0.025) {
                let at = V(0, front - out, z), far = path.map { ($0 - at).length }
                let off = (far.max() ?? 0) - (far.min() ?? 0)
                // Arms longer than this take the machine out of the picture.
                if (far.min() ?? 0) > 1.12 { continue }
                if off < spread - 0.001 { (pivot, spread) = (at, off) }
            }
        }
        self.pivot = pivot
        arm = path.map { ($0 - pivot).length }.min() ?? 1
        // One size of plate, as large as stays off the floor all the way.
        let lowest = path.map { at in (at + (pivot - at).unit * Self.peg).z }.min() ?? 0.2
        disc = min(0.17, max(0.06, lowest - 0.02))
        if guide.familyID == "hip-thrust-bridge" {
            for s in ["r", "l"] { held[s] = body.grip(s, radius: 0.017) }
        }
        for m in [-1.0, 1.0] {
            let x = m * (half + 0.07)
            p.append(Plan.box(V(x, pivot.y, (pivot.z + 0.05) / 2), (0.06, 0.06, pivot.z + 0.05), .metal))
            p.append(Plan.box(V(x, pivot.y + 0.2, 0.025), (0.07, 0.8, 0.05), .metal))
        }
        p.append(Plan.rod(pivot - V(half + 0.07, 0, 0), pivot + V(half + 0.07, 0, 0), 0.025, .metal))
        p.append(Plan.box(V(0, pivot.y, 0.025), (2 * half + 0.2, 0.07, 0.05), .metal))
        fixed = p
    }

    /// The free-bar lift that is the same movement, or nil for a lever lift this does not show.
    static func freeBar(_ guide: HowToGuide) -> String? {
        let words = MachineStagings.words(guide)
        // One hand on its own lever is a different machine.
        guard words.isDisjoint(with: ["single", "one", "banded", "sled"]) else { return nil }
        switch (guide.familyID, guide.subtypeID) {
        case ("row", "chest-supported"):
            guard words.isSubset(of: ["lever", "incline", "prone", "row", "neutral", "grip", "lying", "t", "bar", "bent", "over",
                                      "with", "chest", "support", "wide"]) else { return nil }
            return "barbell bent over row (chest supported)"
        case ("row", nil):
            guard words.contains("row"), !words.isDisjoint(with: ["t", "bent"]),
                  words.isSubset(of: ["lever", "t", "bar", "row", "close", "grip", "plate", "loaded", "reverse", "bent", "over",
                                      "with", "v", "wide"]) else { return nil }
            return "barbell bent over row"
        case ("deadlift", nil):
            // On a belt squat machine the lever is under the bar, which hangs from it by a strap.
            if words.contains("belt") {
                return words.isSubset(of: ["lever", "belt", "deadlift", "straight", "bar"]) ? "barbell deadlift" : nil
            }
            return words == ["lever", "deadlift"] ? "barbell deadlift" : nil
        case ("deadlift", "romanian"):
            if words.contains("belt") {
                return words.isSubset(of: ["lever", "belt", "romanian", "deadlift", "straight", "bar"]) ? "barbell romanian deadlift" : nil
            }
            if words == ["lever", "t", "bar", "romanian", "deadlift"] { return "barbell romanian deadlift" }
            return words == ["lever", "romanian", "deadlift", "plate", "loaded"] ? "barbell stiff legged deadlift" : nil
        case ("hip-thrust-bridge", nil):
            // The lever's bar lies over the hips where the free bar would, hinged beyond the feet.
            return words.isSubset(of: ["lever", "hip", "thrust", "plate", "loaded", "v", "2"]) ? "barbell hip thrust" : nil
        default: return nil
        }
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let made = inner.frame(pose)
        guard let bar = MachineSmithStaging.bar(made.props) else { return made }
        let free = V(0, bar.center[1], bar.center[2])
        let (frame, mid) = strapped ? (made.body, free) : onArc(made.body, free)
        // The free bar and its plates go; the fork's crossbar is where the hands already are.
        var p = made.props.filter { abs($0.center[1] - free.y) > 0.02 || abs($0.center[2] - free.z) > 0.02 }
        p.append(Plan.rod(mid - V(half, 0, 0), mid + V(half, 0, 0), bar.size[0] / 2, .dark))
        if strapped {
            // The strap down from the middle of the bar to the lever's end, and the plates
            // on the lever a little way toward its axle, clear of the toes.
            let end = Self.end(of: mid, pivot: pivot, lever: lever, strap: strap)
            p.append(Plan.rod(mid, end, 0.006, .cable))
            p.append(Plan.rod(pivot, end, 0.028, .metal))
            p.append(Plan.ball(end, 0.03, .metal))
            let peg = end + (pivot - end).unit * Self.pegIn
            p.append(Plan.rod(peg - V(0.13, 0, 0), peg + V(0.13, 0, 0), 0.02, .metal))
            for x in [-0.085, 0.085] {
                p.append(Plan.disc(peg + V(x, 0, 0), axis: V(1, 0, 0), radius: plate, thickness: 0.05, .plate))
            }
            return (made.body, p)
        }
        for m in [-1.0, 1.0] {
            let end = mid + V(m * half, 0, 0), hinge = pivot + V(m * half, 0, 0)
            p.append(Plan.rod(end, hinge, 0.022, .metal))
            p.append(Plan.ball(end, 0.024, .metal))
            // A plate on a peg outside each arm, a little way up it from the hands.
            let peg = end + (hinge - end).unit * Self.peg
            p.append(Plan.rod(peg, peg + V(m * 0.12, 0, 0), 0.02, .metal))
            p.append(Plan.disc(peg + V(m * 0.07, 0, 0), axis: V(1, 0, 0), radius: disc, thickness: 0.06, .plate))
        }
        return (frame, p)
    }

    /// The body with its hands brought from the free bar at `free` onto the fork's arc, and the
    /// crossbar there. Hanging arms swing at the shoulders as they are, so they stay as straight
    /// as they were; `held` hands are fitted to the bar again.
    func onArc(_ made: BodyFrame, _ free: V) -> (BodyFrame, V) {
        var g = made.rotations.mapValues { M($0) }
        // The helper bones follow the others when the frame is made.
        for bone in body.rig.bones where bone.between != nil { g[bone.name] = nil }
        var h = made.heads.mapValues { V($0) }
        guard let root = h["pelvis"], let r = h["humerus.r"], let l = h["humerus.l"], arm > 0 else { return (made, free) }
        let near = pivot + (free - pivot).unit * arm
        if !held.isEmpty {
            for s in ["r", "l"] {
                guard let grip = held[s], let shoulder = h["humerus.\(s)"], let elbow = h["ulna.\(s)"],
                      let wrist = h["hand.\(s)"], let knuckle = h["f3a.\(s)"] else { continue }
                let across = V(((g["hand.\(s)"] ?? .identity) * V(s == "r" ? 1 : -1, 0, 0)).x < 0 ? -1 : 1, 0, 0)
                let pole = elbow - (shoulder + wrist) * 0.5
                body.hold(s, grip, at: V(knuckle.x, near.y, near.z), across: across,
                          pole: pole.length > 0.02 ? pole : V(0, 0.3, -1), &g, h)
            }
            return (body.made(g, body.place(g, root: root), floor: made.floor), near)
        }
        // The two circles, about the axle and about the shoulders, cross where the bar goes.
        let shoulders = V(0, (r.y + l.y) / 2, (r.z + l.z) / 2)
        let reach = (free - shoulders).length, to = shoulders - pivot, d = to.length
        let a = (arm * arm - reach * reach + d * d) / (2 * d)
        guard d > 1e-6, arm * arm > a * a else { return (made, near) }
        let u = to * (1 / d), n = V(0, -u.z, u.y), up = (arm * arm - a * a).squareRoot()
        let one = pivot + u * a + n * up, two = pivot + u * a - n * up
        let at = (one - free).length < (two - free).length ? one : two
        let was = free - shoulders, now = at - shoulders
        let turn = M.x((atan2(now.z, now.y) - atan2(was.z, was.y)) * 180 / .pi)
        for s in ["r", "l"] {
            for bone in body.rig.bones where bone.name.hasSuffix(".\(s)") && under(bone.name, "humerus.\(s)") {
                g[bone.name] = turn * (g[bone.name] ?? .identity)
            }
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: made.floor), at)
    }

    /// Whether `bone` is `top` or hangs from it.
    private func under(_ bone: String, _ top: String) -> Bool {
        var at: String? = bone
        while let b = at {
            if b == top { return true }
            at = body.rig.bones.first { $0.name == b }?.parent
        }
        return false
    }
}

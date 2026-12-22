import Foundation

// MARK: - Handstand hold and wall walk

/// A handstand held on flat hands, free or with the chest to a wall, and a wall walk: from a
/// plank with the feet against the wall, up to that handstand. The hands lie flat on the floor
/// just outside the shoulders, fingers toward the way the chest faces (toward the wall). The
/// wall stands where the front of the body (chest, hips, knees, toes) touches it in the
/// handstand, so the hands are a short way out from it; in the plank the soles rest on it.
struct HandstandStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// How far outside the shoulder joints the middle of each hand lies.
    static let handsOut = 0.05
    /// The wall's thickness and width, and how high it stands.
    static let wallDepth = 0.12, wallWidth = 1.8, wallHeight = 2.6
    /// A trunk turned past this (degrees) is upside down; less is the plank.
    static let upside = 120.0

    let body: Body3D
    let hands: [String: HandPress]
    /// The face of the wall along the forward line (y), or nil with no wall.
    let wall: Double?
    let kinds: [PropKind] = []
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.familyID == "overhead-press", guide.equipment == nil,
              guide.subtypeID == "handstand-hold" || guide.subtypeID == "wall-walk",
              let r = body.flatHand("r"), let l = body.flatHand("l") else { return nil }
        self.body = body
        hands = ["r": r, "l": l]
        let walk = guide.subtypeID == "wall-walk"
        guard walk || guide.exerciseName.contains("wall"),
              let top = guide.keyframes.first(where: { ($0.pose.angles["trunk"] ?? 0) > Self.upside })?.pose else {
            wall = nil
            fixed = []
            return
        }
        // The wall touches the front of the body in the handstand.
        let posed = body.posed(top, contacts: ["hands"])
        let face = Self.front(posed.h)
        wall = face
        fixed = [PropPlan.box(V(0, face + Self.wallDepth / 2, Self.wallHeight / 2),
                              (Self.wallWidth, Self.wallDepth, Self.wallHeight), .pad)]
    }

    /// The front of an upside-down body along the forward line: the furthest of the chest,
    /// the hips, the knees and the toes, each with the flesh in front of its bone.
    static func front(_ h: [String: V]) -> Double {
        let parts: [(String, Double)] = [("toes.r", 0.065), ("toes.l", 0.065), ("shin.r", 0.06), ("shin.l", 0.06),
                                         ("pelvis", 0.1), ("pec.r", 0.05), ("pec.l", 0.05)]
        return parts.compactMap { b, skin in h[b].map { $0.y + skin } }.max() ?? 0
    }

    /// The back of the feet in the plank: the heels that rest on the wall.
    static func heels(_ h: [String: V]) -> Double {
        ["foot.r", "foot.l", "toes.r", "toes.l"].compactMap { h[$0]?.y }.max().map { $0 + 0.068 } ?? 0
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let upside = (pose.angles["trunk"] ?? 0) > Self.upside
        var (g, h, _) = body.posed(pose, contacts: upside ? ["hands"] : ["hands", "toes"])
        guard var root = h["pelvis"] else { return (body.made(g, h, floor: 0), []) }
        // Along the forward line: the hands stay where they are in the handstand (the chest on
        // the wall), and the plank slides back until the heels rest on the wall.
        var shift = V(0, 0, 0)
        if let wall, !upside { shift = V(0, wall - Self.heels(h), 0) }
        // A body bent out of line (a mistake) moves back off the wall rather than into it.
        if let wall, upside { shift = V(0, min(0, wall - Self.front(h)), 0) }
        // The fingers point the way the chest faces, along the floor.
        let thorax = g["thorax"] ?? .identity
        var fingers = thorax * Body3D.forward
        fingers = V(0, fingers.y, 0)
        if fingers.length < 0.2 { fingers = V(0, upside ? 1 : -1, 0) }
        fingers = fingers.unit
        root = root + shift
        h = body.place(g, root: root)
        // Where each hand lies: a little outside its shoulder. Upside down, where the keyframes
        // put it (the shoulders stacked over it); in the plank, the wrist under the shoulder.
        func spots(_ h: [String: V]) -> [String: V] {
            var out: [String: V] = [:]
            for (s, m) in [("r", -1.0), ("l", 1.0)] {
                guard let shoulder = h["humerus.\(s)"], let knuckle = h["f3a.\(s)"] else { continue }
                let y = upside ? knuckle.y : shoulder.y + fingers.y * 0.08
                out[s] = V(shoulder.x + m * Self.handsOut, y, 0)
            }
            return out
        }
        let toes = ["toes.r", "toes.l"].compactMap { h[$0] }
        let pivot = toes.isEmpty ? V(0, 0, 0) : toes.reduce(V(0, 0, 0), +) * (1 / Double(toes.count))
        var at = spots(h)
        // Lay the hands flat. A body set too high for straight arms comes down until they reach;
        // a plank whose arms would bend turns up about the toes until they are straight.
        for _ in 0..<12 {
            var gap = 0.0, bend = 0.0
            for (s, press) in hands {
                guard let spot = at[s] else { continue }
                bend = max(bend, body.press(s, press, at: spot, fingers: fingers,
                                            pole: fingers * -1 + V(0, 0, upside ? 0 : -0.3), &g, h))
                let placed = body.place(g, root: root)
                let want = body.pressWrist(press, at: spot, fingers: fingers, normal: V(0, 0, 1))
                if let wrist = placed["hand.\(s)"] { gap = max(gap, wrist.z - want.z) }
            }
            h = body.place(g, root: root)
            if gap > 0.002, upside {
                root = root - V(0, 0, gap)
            } else if gap > 0.002 {
                // The plank turns down about the toes, which stay on the floor.
                let reach = max(0.3, abs((root - pivot).y) + 0.6)
                let turn = M.x((fingers.y < 0 ? 1 : -1) * min(4, asin(min(1, gap / reach)) * 180 / .pi))
                for (k, r) in g { g[k] = turn * r }
                root = pivot + turn * (root - pivot)
                h = body.place(g, root: root)
                at = spots(h)
            } else if !upside, bend > 3 {
                // The head is toward the fingers: turning it up raises the shoulders.
                let turn = M.x((fingers.y < 0 ? -1 : 1) * min(4, bend * 0.12))
                for (k, r) in g { g[k] = turn * r }
                root = pivot + turn * (root - pivot)
                h = body.place(g, root: root)
                at = spots(h)
            } else {
                break
            }
            h = body.place(g, root: root)
        }
        return (body.made(g, h, floor: 0), [])
    }
}

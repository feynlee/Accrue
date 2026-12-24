import Foundation

// MARK: - Handstand hold and wall walk

/// A handstand held on flat hands, free or with the chest to a wall, and a wall walk: from a
/// plank with the feet against the wall, over a diagonal with the feet part-way up it, to that
/// handstand. The hands lie flat on the floor just outside the shoulders, the fingers toward the
/// back of the body, as when the hands push a ceiling: with the chest to the wall they point away
/// from it, as they do in the plank. The wall stands where the front of the body (chest, hips,
/// knees, toes) touches it in the handstand, so the hands are a short way out from it; in the
/// plank the soles rest on it, on the diagonal the balls of the feet.
struct HandstandStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// How far outside the shoulder joints the middle of each hand lies.
    static let handsOut = 0.05
    /// The wall's thickness and width, and how high it stands.
    static let wallDepth = 0.12, wallWidth = 1.8, wallHeight = 2.6
    /// A trunk turned past this (degrees) is upside down; less is the plank, or past `low` the
    /// diagonal between them.
    static let upside = 160.0, low = 110.0
    /// The knuckles lie this far past the shoulders toward the fingers, which puts the shoulders
    /// over the middle of the palms.
    static let palm = 0.045

    let body: Body3D
    let hands: [String: HandPress]
    /// The face of the wall along the forward line (y), or nil with no wall.
    let wall: Double?
    /// How deep the skin of the trunk is in the wall in the clean handstand.
    let skinDeep: Double
    /// How far the keyframes' own knuckles are from the shoulders along the forward line in the
    /// handstand; a mistake that closes the shoulders changes it.
    let reach: Double
    let kinds: [PropKind] = []
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.familyID == "overhead-press", guide.equipment == nil,
              guide.subtypeID == "handstand-hold" || guide.subtypeID == "wall-walk",
              let r = body.flatHand("r"), let l = body.flatHand("l") else { return nil }
        self.body = body
        hands = ["r": r, "l": l]
        let walk = guide.subtypeID == "wall-walk"
        let top = guide.keyframes.first { ($0.pose.angles["trunk"] ?? 0) > Self.upside }?.pose
        let onWall = walk || guide.exerciseName.contains("wall")
        reach = top.map { Self.reach(body.posed(onWall ? $0 : Self.free($0), contacts: ["hands"]).h) } ?? 0
        guard onWall, let top else {
            wall = nil
            skinDeep = 0
            fixed = []
            return
        }
        // The wall touches the front of the body in the handstand.
        let posed = body.posed(top, contacts: ["hands"])
        let face = Self.front(posed.h)
        wall = face
        skinDeep = max(0, Self.skin(body, posed.g, posed.h) - face)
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

    /// With no wall to lean the feet on, the body stands upright over the palms: the keyframes'
    /// line leans to the wall by `lean` degrees.
    static let lean = 3.0
    static func free(_ pose: JointPose) -> JointPose {
        var pose = pose
        pose.angles["trunk"] = (pose.angles["trunk"] ?? 0) + lean
        return pose
    }

    /// How far the knuckles are from the shoulders along the forward line.
    static func reach(_ h: [String: V]) -> Double {
        guard let shoulder = h["humerus.r"], let knuckle = h["f3a.r"] else { return 0 }
        return knuckle.y - shoulder.y
    }

    /// The furthest skin of the trunk along the forward line.
    static func skin(_ body: Body3D, _ g: [String: M], _ h: [String: V]) -> Double {
        ["thorax", "lumbar", "pelvis"].flatMap { body.floorSkin($0, g, h) }.map(\.y).max() ?? 0
    }

    /// The back of the feet in the plank: the heels that rest on the wall.
    static func heels(_ h: [String: V]) -> Double {
        ["foot.r", "foot.l", "toes.r", "toes.l"].compactMap { h[$0]?.y }.max().map { $0 + 0.068 } ?? 0
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let pose = wall == nil ? Self.free(pose) : pose
        let trunk = pose.angles["trunk"] ?? 0
        let upside = trunk > Self.upside, plank = trunk < Self.low
        var (g, h, _) = body.posed(pose, contacts: plank ? ["hands", "toes"] : ["hands"])
        guard var root = h["pelvis"] else { return (body.made(g, h, floor: 0), []) }
        let open = Self.reach(h)
        // Along the forward line: the plank slides back until the heels rest on the wall, the
        // diagonal until the balls of the feet do.
        var shift = V(0, 0, 0)
        if let wall, plank { shift = V(0, wall - Self.heels(h), 0) }
        if let wall, !plank, !upside, let feet = body.contactPoints("toes", g, h).map({ $0.0.y + $0.1 }).max() {
            shift = V(0, wall - feet, 0)
        }
        // A body bent out of line (a mistake) moves back off the wall rather than into it.
        if let wall, upside {
            let front = Self.front(h)
            shift = V(0, min(0, wall - front), 0)
            // An arched back pushes the ribs and the belly forward: their skin stays on the wall.
            if abs(front - wall) > 0.002 { shift.y = min(shift.y, wall + skinDeep - Self.skin(body, g, h)) }
        }
        // The fingers point along the floor to the back of the body: away from the wall.
        let fingers = V(0, -1, 0)
        root = root + shift
        h = body.place(g, root: root)
        // Where each hand lies: a little outside its shoulder. Upside down the shoulders are
        // stacked over the palms, off them as far as a mistake closes the shoulders; in the
        // plank the wrist is under the shoulder.
        let off = upside ? open - reach : 0
        func spots(_ h: [String: V]) -> [String: V] {
            var out: [String: V] = [:]
            for (s, m) in [("r", -1.0), ("l", 1.0)] {
                guard let shoulder = h["humerus.\(s)"] else { continue }
                let y = shoulder.y + (plank ? fingers.y * 0.08 : fingers.y * Self.palm + off)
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
                                            pole: fingers * -1 + V(0, 0, plank ? -0.3 : 0), &g, h))
                let placed = body.place(g, root: root)
                let want = body.pressWrist(press, at: spot, fingers: fingers, normal: V(0, 0, 1))
                if let wrist = placed["hand.\(s)"] { gap = max(gap, wrist.z - want.z) }
            }
            h = body.place(g, root: root)
            if gap > 0.002, !plank {
                root = root - V(0, 0, gap)
            } else if gap > 0.002 {
                // The plank turns down about the toes, which stay on the floor.
                let reach = max(0.3, abs((root - pivot).y) + 0.6)
                let turn = M.x((fingers.y < 0 ? 1 : -1) * min(4, asin(min(1, gap / reach)) * 180 / .pi))
                for (k, r) in g { g[k] = turn * r }
                root = pivot + turn * (root - pivot)
                h = body.place(g, root: root)
                at = spots(h)
            } else if plank, bend > 3 {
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

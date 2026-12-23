import Foundation

/// A triceps dip on the floor: the hands flat on the floor behind the hips with the fingers
/// toward the feet, the knees bent and the hips off the floor. The elbows bend straight back,
/// so the chest and the hips sink together. With one leg, the right foot stands and the left
/// leg is held long, in line with the thigh of the other.
struct DipFloorStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    static let halfHands = 0.2
    /// The hips never come nearer to the floor than their own skin.
    static let hipsLowest = 0.135
    /// How far the shoulders are in front of the wrists as the elbows bend, for each degree.
    static let forward = 0.0012

    let body: Body3D
    let single: Bool
    let hands: [String: HandPress]
    let ankles: [String: V]
    let kinds: [PropKind] = []
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let r = body.flatHand("r"), let l = body.flatHand("l"), let hip = body.head["femur.r"],
              let first = guide.keyframes.first?.pose else { return nil }
        self.body = body
        single = guide.exerciseName.contains("single leg")
        hands = ["r": r, "l": l]
        // The feet stand where the knees are bent by as much as the first posture says.
        let root = Self.root(first, body: body, hands: hands)
        let h = body.place(body.rotations(first), root: root)
        let leg = body.legSpan(bend: first.angles["kneeFlex"] ?? 90)
        let up = (h["femur.r"]?.z ?? 0.3) - body.ankleHeight
        let y = (h["femur.r"]?.y ?? 0) - max(0.01, leg * leg - up * up).squareRoot()
        ankles = ["r": V(hip.x, y, body.ankleHeight), "l": V(-hip.x, y, body.ankleHeight)]
    }

    static func knuckle(_ s: String) -> V { V(s == "r" ? -halfHands : halfHands, 0, 0) }

    /// The hips: as low as the arms let the shoulders down over the hands.
    static func root(_ pose: JointPose, body: Body3D, hands: [String: HandPress]) -> V {
        let bend = DipKit.bend(pose)
        let rel = body.place(body.rotations(pose), root: V(0, 0, 0))
        guard let shoulder = rel["humerus.r"], let hand = hands["r"] else { return V(0, 0, 0.3) }
        let wrist = body.pressWrist(hand, at: knuckle("r"), fingers: Body3D.forward, normal: Body3D.up)
        let ahead = forward * bend, reach = body.armSpan("r", bend: bend), dx = wrist.x - shoulder.x
        let z = wrist.z + max(0, reach * reach - dx * dx - ahead * ahead).squareRoot() - shoulder.z
        return V(0, wrist.y - ahead - shoulder.y, max(hipsLowest, z))
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var g = body.rotations(pose)
        let root = Self.root(pose, body: body, hands: hands)
        var h = body.place(g, root: root)
        for s in ["r", "l"] where !(single && s == "l") {
            guard let ankle = ankles[s] else { continue }
            body.plant(s, ankle: ankle, foot: .identity, pole: V(0, -0.2, 1), &g, h)
        }
        if single, let thigh = g["femur.r"] {
            // The free leg: thigh beside the other thigh, the knee straight.
            g["femur.l"] = thigh
            g["shin.l"] = thigh * M.x(4)
            g["foot.l"] = thigh * M.x(4)
            g["toes.l"] = thigh * M.x(4)
        }
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let hand = hands[s] else { continue }
            let flare = tan(min(60, max(0, (pose.angles["shoulderAbd"] ?? 15) - 15)) * .pi / 180)
            body.press(s, hand, at: Self.knuckle(s), fingers: Body3D.forward, pole: V(-m * flare, 1, 0.1), &g, h)
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), [])
    }
}

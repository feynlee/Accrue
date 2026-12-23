import Foundation

// MARK: - Dumbbell press sitting on a ball

/// A dumbbell press sitting on a stability ball of the lifter's own size: the thighs level or a
/// little below, the knees at about a right angle, both feet flat on the floor. The trunk and the
/// arms are as the posture group stages them; the hips sit lower than on its ball, the ball is
/// that much smaller, and the feet are planted under the knees.
struct FreeWeightBallPressStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// How far the hip joints are above the knees, and how far outside the hips the feet stand.
    static let above = 0.04, apart = 0.07
    /// How much the ball gives under the lifter.
    static let sink = 0.03

    let body: Body3D
    let under: PostureStaging
    /// How far the whole picture above the hips comes down.
    let drop: Double
    let ankles: [String: V]
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.familyID == "overhead-press", guide.equipment == "dumbbell", guide.exerciseName.contains("ball"),
              PostureStagings.support(for: guide, body) == .ball, let under = PostureStaging(guide, body, .ball),
              let hip = body.head["femur.r"], let other = body.head["femur.l"], let knee = body.head["shin.r"],
              let ankle = body.head["foot.r"] else { return nil }
        self.body = body
        self.under = under
        let thigh = (knee - hip).length, shin = (ankle - knee).length
        let height = body.ankleHeight + shin + Self.above
        drop = under.hip.z - height
        // The feet stand under the knees.
        let out = abs(other.x - hip.x) / 2 + Self.apart
        let ahead = (thigh * thigh - Self.above * Self.above).squareRoot()
        ankles = ["r": V(-out, -ahead + 0.01, body.ankleHeight), "l": V(out, -ahead + 0.01, body.ankleHeight)]
        let top = height - MachineFit.seat
        fixed = [PropPlan.ball(V(0, 0.03, top / 2), (top + Self.sink) / 2, .accent, squash: top / (top + Self.sink))]
        kinds = under.kinds
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (made, props) = under.frame(pose)
        var g = made.rotations.mapValues { M($0) }
        var h = made.heads.mapValues { V($0) - V(0, 0, drop) }
        guard let root = h["pelvis"] else { return (made, props) }
        for s in ["r", "l"] {
            guard let ankle = ankles[s] else { continue }
            body.plant(s, ankle: ankle, foot: .identity, pole: V(0, -0.3, 1), &g, h)
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), props.map { MachineSmithStaging.moved($0, by: V(0, 0, -drop)) })
    }
}

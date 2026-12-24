import Foundation

/// What a lifter stands on, off the floor: a flat bench or a box. A staging stages the lift with
/// the feet at height 0, lets the weight go below the feet as far as `lowest` says, and then
/// raises the body and the weight onto it.
struct RaisedStance: Sendable {
    typealias V = Body3D.V
    typealias Plan = PropPlan

    enum Look: Sendable { case bench, box }

    let look: Look
    /// How high the feet are.
    let top: Double
    /// The support, from its front edge just past the toes. It is narrow enough for a bar's
    /// plates to go down past its sides.
    let pieces: [PropPiece]
    /// The front edge (y) and half the width.
    let front: Double, half: Double

    var kind: PropKind { look == .bench ? .bench : .box }

    static let benchTop = 0.43, boxTop = 0.3

    /// Under `feet`, which stand side by side and face -y.
    init(_ look: Look, feet: [LegFootprint]) {
        self.look = look
        let toes = feet.map { $0.ball.y }.min() ?? -0.1, heels = feet.map { $0.ankle.y }.max() ?? 0
        let wide = feet.map { abs($0.ball.x) }.max() ?? 0.12
        front = toes - 0.09
        half = max(look == .bench ? 0.15 : 0.22, wide + 0.055)
        top = look == .bench ? Self.benchTop : Self.boxTop
        let back = look == .bench ? front + 1.15 : heels + 0.14
        let mid = (front + back) / 2, long = back - front
        if look == .box {
            pieces = [Plan.box(V(0, mid, top / 2), (half * 2, long, top), .wood)]
            return
        }
        var p = [Plan.box(V(0, mid, top - 0.035), (half * 2, long, 0.07), .pad),
                 Plan.box(V(0, mid, top - 0.09), (0.07, long - 0.1, 0.04), .metal)]
        for y in [front + 0.14, back - 0.14] {
            p.append(Plan.box(V(0, y, (top - 0.11) / 2), (0.06, 0.06, top - 0.11), .metal))
            p.append(Plan.box(V(0, y, 0.02), (half * 2 + 0.06, 0.06, 0.04), .metal))
        }
        pieces = p
    }

    /// The lowest a weight's middle can be, from the feet: its own `radius` off the real floor
    /// when it is loaded outside the support or held in front of it. A weight held over the feet
    /// stops at `overFeet`, just clear of the toes.
    func lowest(radius: Double, overFeet: Double?) -> Double { max(radius - top, overFeet ?? -top) }

    func raised(_ f: BodyFrame) -> BodyFrame {
        var f = f
        f.root[2] += top
        f.heads = f.heads.mapValues { [$0[0], $0[1], $0[2] + top] }
        return f
    }

    func raised(_ p: [PropPiece]) -> [PropPiece] {
        p.map { var q = $0; q.center[2] += top; return q }
    }
}

/// A stiff-leg deadlift standing on a bench (or a box): the knees stay nearly straight and still,
/// the back stays flat, and the weight goes down the shins toward the tops of the feet, lower
/// than the floor would let a bar's plates go (ExRx, "Barbell stiff-leg deadlift": on a platform,
/// bar to the top of the feet, no further than a mild stretch; Muscle & Strength, "Dumbbell stiff
/// leg deadlift on bench": over the tops of the feet, close to the body).
struct RaisedHingeStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// How far the arms may draw the weight back to the legs, in degrees, and its weight next to
    /// the body's, for the balance.
    static let drawn = 38.0, mass = 0.6
    /// How high above the feet the weight's middle goes at the bottom, and the furthest the
    /// trunk leans to take it there, in degrees: a little past level with the back flat.
    static let want = 0.12, lean = 104.0
    /// Clear of the tops of the feet and the toes.
    static let toes = 0.08

    let lifter: FreeWeightLifter
    let stance: RaisedStance
    let course: FreeWeightCourse
    let hips: FreeWeightRange
    private(set) var sink = 0.0
    let kinds: [PropKind]
    var fixed: [PropPiece] { stance.pieces }

    static func make(_ guide: HowToGuide, _ body: Body3D) -> (any BodyStaging)? { RaisedHingeStaging(guide, body) }

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let words = LegLoad.words(guide)
        guard guide.familyID == "deadlift", words.contains("on"), !words.isDisjoint(with: ["bench", "box"]),
              !words.isDisjoint(with: ["stiff", "straight", "romanian"]),
              words.isSubset(of: ["barbell", "dumbbell", "stiff", "straight", "romanian", "leg", "legs", "legged", "deadlift",
                                  "on", "a", "bench", "box"]),
              let tool: FreeWeightTool = guide.equipment == "barbell" ? .barbell : guide.equipment == "dumbbell" ? .dumbbells : nil,
              let hip = body.head["femur.l"],
              let lifter = FreeWeightLifter(body, tool, stance: hip.x + 0.005, turnout: 5, grip: tool == .barbell ? 0.26 : 0.2),
              let bottom = guide.keyframes.max(by: { ($0.pose.angles["hipFlex"] ?? 0) < ($1.pose.angles["hipFlex"] ?? 0) })?.pose
        else { return nil }
        self.lifter = lifter
        stance = RaisedStance(words.contains("bench") ? .bench : .box, feet: lifter.feet)
        kinds = tool.kinds + [stance.kind]
        course = FreeWeightCourse(guide.keyframes, drivers: ["hipFlex", "kneeFlex"])
        hips = FreeWeightRange(guide.keyframes, "hipFlex")
        var little = 0.0, much = max(0, Self.lean - (bottom.angles["trunk"] ?? 0))
        if solve(bottom).bar.z > Self.want {
            for _ in 0..<8 {
                sink = (little + much) / 2
                if solve(bottom).bar.z > Self.want { little = sink } else { much = sink }
            }
            sink = much
        }
    }

    /// The frame with the feet at height 0, and where the weight's middle is.
    func solve(_ pose: JointPose) -> (frame: BodyFrame, bar: V) {
        let body = lifter.body
        var bowed = pose
        let depth = hips(pose)
        bowed.angles["trunk", default: 0] += sink * depth * depth
        // Nearly straight all the way: a few degrees more at the bottom, never a squat.
        let knee = min(15, max(5, pose.angles["kneeFlex"] ?? 5)) + max(0, course.off("kneeFlex", pose))
        var g = body.rotations(bowed)
        let rel = body.place(g, root: V(0, 0, 0))
        let (mid, reach) = lifter.shoulders(rel)
        let drift = min(40, max(0, course.off("shoulderFlex", pose)))
        var load = mid + V(0, 0, -reach), h = rel, root = V(0, 0, 0), bar = load
        for _ in 0..<3 {
            h = body.stand(&g, on: lifter.feet, knee: knee, kneeTurn: lifter.kneeTurn, load: (load, Self.mass), sitBack: 0.3)
            root = h["pelvis"] ?? root
            bar = lifter.hang(g, h, back: Self.drawn, swing: drift)
            load = bar - root
        }
        bar.z = max(bar.z, stance.lowest(radius: lifter.tool.lowest, overFeet: bar.y > stance.front - lifter.tool.bulk ? Self.toes : nil))
        lifter.close(&g, h, on: bar) { m in V(-m * 0.3, 1, 0) }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), bar)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, bar) = solve(pose)
        return (stance.raised(frame), stance.raised(lifter.tool.props(bar, half: lifter.half)))
    }
}

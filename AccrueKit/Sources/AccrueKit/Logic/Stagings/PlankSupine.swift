import Foundation

/// The planks that face up: on the heels, and on the hands, the forearms or the upper back. The
/// feet stay where they are put. The keyframes give the shape of the body; the staging turns the
/// body about its heels until the arms (or the back) reach what they rest on.
///
/// Keys that only this staging reads (centimetres, "L" is the left side):
/// - `ref`: 1 in the posture that sets where the hands and the elbows are; the first one when missing.
/// - `handX`, `elbowX`: how far they are from the middle line. `handBack`: how far the wrist or the
///   elbow is behind the shoulder, toward the head, in the `ref` posture.
/// - `seat`: 1 when the hips rest on the floor; the arms then bend as much as they must.
/// - `footUp`: 1 when the leg is off the floor and takes the angles of the keyframe.
struct PlankSupineStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Arms: Sendable { case hands, forearms, back }
    enum Feet: Sendable { case floor, straps, bench }

    static let sink = 0.004, benchTop = 0.44
    /// The heels in the straps are this high.
    static let strapHeight = 0.3

    let body: Body3D
    let arms: Arms
    let feet: Feet
    let presses: [String: HandPress]
    let upper, fore, dip: Double
    /// Where the wrists or the elbows are along the floor.
    private(set) var armsAt = 0.0
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D, arms: Arms, feet: Feet = .floor) {
        guard let first = (guide.keyframes.first { ($0.pose.angles["ref"] ?? 0) > 0.5 } ?? guide.keyframes.first)?.pose,
              let r = body.flatHand("r", spread: 1.4), let l = body.flatHand("l", spread: 1.4),
              let shoulder = body.head["humerus.r"], let elbow = body.head["ulna.r"], let wrist = body.head["hand.r"] else { return nil }
        self.body = body
        self.arms = arms
        self.feet = feet
        presses = ["r": r, "l": l]
        upper = (elbow - shoulder).length
        fore = (wrist - elbow).length
        dip = asin((PlankLineStaging.elbowPad - r.wristLift) / fore)
        kinds = feet == .straps ? [.suspension] : arms == .back ? [.bench] : []
        let back = (first.angles["handBack"] ?? 3) / 100
        if arms != .back {
            let hands = arms == .hands
            let far = hands ? body.armSpan("r", bend: first.angles["elbowFlex"] ?? 0) : upper
            let low = hands ? r.wristLift : PlankLineStaging.elbowPad
            let out = (first.angles[hands ? "handX" : "elbowX"] ?? 20) / 100 - abs((turned(first, 0).h["humerus.r"] ?? shoulder).x)
            let height = low + max(0.01, far * far - out * out - back * back).squareRoot()
            let rise = PushUpStaging.root(near: 0) { (turned(first, $0).h["humerus.r"]?.z ?? 0) - height }
            armsAt = (turned(first, rise).h["humerus.r"]?.y ?? 1.2) + back
        }
        fixed = own(first)
    }

    func value(_ pose: JointPose, _ key: String, _ s: String, _ other: Double = 0) -> Double {
        (s == "l" ? pose.angles[key + "L"] : nil) ?? pose.angles[key] ?? other
    }

    var feetHeight: Double { feet == .floor ? 0 : feet == .bench ? Self.benchTop : Self.strapHeight }

    /// The body turned by `rise` degrees about its heels, which stay at y = 0.
    func turned(_ pose: JointPose, _ rise: Double) -> (g: [String: M], h: [String: V]) {
        let turn = M.x(rise)
        let g = body.rotations(pose).mapValues { turn * $0 }
        var h = body.heads(g)
        var down = ["r", "l"].filter { value(pose, "footUp", $0) < 0.001 }
        if down.isEmpty { down = ["r", "l"] }
        let bones = feet == .straps ? down.map { "foot.\($0)" } : down.flatMap { ["shin.\($0)", "foot.\($0)"] }
        if let low = body.floorLowest(bones, g, h) {
            // One foot that has just left the floor must not move the body: the heel sets the place.
            let shift = V(0, -low.at.y, feetHeight - Self.sink - low.at.z)
            for (k, v) in h { h[k] = v + shift }
        }
        return (g, h)
    }

    func target(_ s: String, _ pose: JointPose) -> V {
        let m = s == "r" ? 1.0 : -1.0
        let hands = arms == .hands
        return V(-m * value(pose, hands ? "handX" : "elbowX", s, 20) / 100, armsAt,
                 hands ? (presses[s]?.wristLift ?? 0.027) : PlankLineStaging.elbowPad)
    }

    func place(_ pose: JointPose) -> (g: [String: M], h: [String: V]) {
        var rise: Double
        if arms == .back {
            // The upper back lies on the bench.
            rise = PushUpStaging.root(near: 0) { deg in
                let (g, h) = turned(pose, deg)
                return body.floorLow(["thorax"], g, h) + Self.sink * 2 - Self.benchTop
            }
        } else {
            let to = target("r", pose)
            let far = arms == .hands ? body.armSpan("r", bend: value(pose, "elbowFlex", "r")) : upper
            rise = PushUpStaging.root(near: 0) { deg in
                guard let p = turned(pose, deg).h["humerus.r"] else { return 0 }
                return p.z < to.z ? -(far + to.z - p.z) : (p - to).length - far
            }
        }
        let seat = min(1, max(0, pose.angles["seat"] ?? 0))
        if seat > 0 {
            let down = PushUpStaging.root(near: 0) { deg in
                let (g, h) = turned(pose, deg)
                return body.floorLow(["pelvis"], g, h) + Self.sink
            }
            rise += (down - rise) * seat
        }
        var (g, h) = turned(pose, rise)
        let root = h["pelvis"] ?? V(0, 0, 0)
        guard arms != .back else { return (g, h) }
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let press = presses[s], let shoulder = h["humerus.\(s)"] else { continue }
            let to = target(s, pose), fingers = Body3D.forward, up = Body3D.up
            let flat = body.pressWrist(press, at: V(0, 0, 0), fingers: fingers, normal: up)
            let wrist = arms == .hands ? to : to + (fingers * cos(dip) - up * sin(dip)) * fore
            var pole = arms == .hands ? V(-m * 0.15, 1, 0.2) : to - mix(shoulder, wrist, 0.5)
            for _ in 0..<12 {
                body.press(s, press, at: V(wrist.x - flat.x, wrist.y - flat.y, 0), fingers: fingers, pole: pole, &g, h)
                // A shoulder that comes down pushes the elbow out and not into the floor.
                guard arms == .forearms, let elbow = body.place(g, root: root)["ulna.\(s)"], elbow.z < to.z - 0.004 else { break }
                pole = pole + V(-m * 0.04, 0, 0.02)
            }
        }
        h = body.place(g, root: root)
        return (g, h)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (g, h) = place(pose)
        return (body.made(g, h, floor: 0), moving(pose, g, h))
    }

    func own(_ first: JointPose) -> [PropPiece] {
        var p: [PropPiece] = []
        if arms == .back, let chest = place(first).h["thorax"] {
            p += BenchDipStaging.bench(front: chest.y + 0.12 - BenchDipStaging.depth / 2)
            p += BenchDipStaging.bench(front: -BenchDipStaging.depth / 2)
        }
        if feet == .straps {
            let y = -0.03, z = PushUpStaging.beam
            p += [Plan.rod(V(-0.6, y, z), V(0.95, y, z), 0.03, .metal), Plan.box(V(0.92, y, z / 2), (0.08, 0.08, z), .metal),
                  Plan.box(V(0.92, y, 0.02), (0.1, 1.0, 0.04), .metal)]
        }
        return p
    }

    func moving(_ pose: JointPose, _ g: [String: M], _ h: [String: V]) -> [PropPiece] {
        guard feet == .straps else { return [] }
        var p: [PropPiece] = []
        for (s, m) in [("r", 1.0), ("l", -1.0)] where value(pose, "footUp", s) < 0.5 {
            // The loop goes round the heel and the ankle.
            guard let ankle = h["foot.\(s)"], let turn = g["shin.\(s)"] else { continue }
            p += PlankLineStaging.cradle(ankle + turn * V(0, 0.015, 0.03), turn * M.x(-90), V(-m * 0.1, -0.03, PushUpStaging.beam))
        }
        return p
    }
}

/// A hollow hold and a hollow rock. The hold is the body of `FloorLyingStaging`. For the rock (key
/// `rock`, degrees, plus lifts the head) that body keeps its shape and rolls on its back without a slip.
struct PlankHollowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    let body: Body3D
    let lying: FloorLyingStaging
    let kinds: [PropKind] = []
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let lying = FloorLyingStaging(guide, body, .init()) else { return nil }
        self.body = body
        self.lying = lying
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (g, h) = lying.solve(pose)
        let rock = pose.angles["rock"] ?? 0
        guard abs(rock) > 0.01, let root = h["pelvis"] else { return (body.made(g, h, floor: 0), []) }
        let bones = body.floorBranch("pelvis").filter { FloorSkin.rest[$0] != nil }
        let skin = bones.flatMap { body.floorSkin($0, g, h) }
        // `FloorRoll` takes a body that stands up; this one lies.
        let roll = FloorRoll(skin.map { M.x(90) * ($0 - root) }, over: min(0, rock)...max(0, rock))
        let turn = M.x(rock), shift = roll(rock) - roll(0)
        let turned = h.mapValues { root + shift + turn * ($0 - root) }
        return (body.made(g.mapValues { turn * $0 }, turned, floor: 0), [])
    }
}

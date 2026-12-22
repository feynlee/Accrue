import Foundation

// MARK: - Over the bar: the muscle-up

/// The muscle-up on a fixed bar: hang, pull the bar to the lower chest, lean the chest over
/// the bar, press up from a dip to straight arms over the bar, and back down. The hands stay on
/// the bar all through; the body goes from under the bar to over it. The keyframes give the
/// body's shape, and HoldFit puts it on the bar: weight under (or over) the hands, the body
/// behind the bar and never through it.
struct OverBarStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    static let barRadius = PullUpStaging.barRadius
    /// Half the hand spacing: hands just outside the shoulders.
    static let halfGrip = 0.25
    /// How far the body moves back until the bar only touches it. In the transition the
    /// weight is behind the bar, so this is more than in a hang.
    static let give = 0.35

    /// The dip belt stands this far off the skin, metres.
    static let beltThick = 0.021

    let body: Body3D
    let grips: [String: HandGrip]
    let loaded: Bool
    let band: BarHangStaging.Band?
    let kinds: [PropKind]
    private(set) var barHeight = PullUpStaging.barHeight
    private(set) var fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D, band: BarHangStaging.Band? = nil) {
        guard let r = body.grip("r", radius: Self.barRadius, square: 0.6),
              let l = body.grip("l", radius: Self.barRadius, square: 0.6) else { return nil }
        self.body = body
        grips = ["r": r, "l": l]
        self.band = band
        loaded = guide.equipment == "weighted" || guide.exerciseName.contains("weighted")
        kinds = band != nil ? [.pullUpBar, .band] : [.pullUpBar]
        // The bar goes up until the toes clear the floor in every posture.
        var low = Double.infinity
        for key in guide.keyframes {
            low = min(low, BarHoldKit.toes(body, frame(key.pose).body))
        }
        if low < BarHangStaging.toesClear { barHeight += BarHangStaging.toesClear - low }
        fixed = BarHoldKit.bar(z: barHeight)
    }

    func hold(_ s: String) -> V { V(s == "r" ? -Self.halfGrip : Self.halfGrip, 0, barHeight) }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var g = body.rotations(pose)
        let holds = ["r", "l"].map { HoldFit.Hold(side: $0, at: hold($0), across: V($0 == "r" ? -1 : 1, 0, 0)) }
        let bends = BarHoldKit.bends(pose)
        var bar = HoldFit.Rod(a: V(-0.66, 0, barHeight), b: V(0.66, 0, barHeight), radius: Self.barRadius)
        // The weight goes straight under (or over) the hands: in a kip's arch the chest goes in
        // front of the bar and the legs behind it, in the hollow the other way round.
        func placed() -> V {
            HoldFit.place(body, g, holds: holds, grips: grips, bends: bends,
                          balance: [V(0, 1, 0)], rods: [bar], away: V(0, 1, 0), give: Self.give)
        }
        var root = placed()
        if loaded {
            // Where the bar is level with the dip belt, the belt lies between it and the skin.
            let level = body.place(g, root: root)["pelvis"].map { $0.z + BarHoldKit.beltUp } ?? 0
            let near = min(1, max(0, (0.16 - abs(level - barHeight)) / 0.1))
            if near > 0 {
                bar.radius += Self.beltThick * near
                root = placed()
            }
        }
        var h = body.place(g, root: root)
        let thorax = g["thorax"] ?? .identity
        for hold in holds {
            guard let grip = grips[hold.side], let shoulder = h["humerus.\(hold.side)"] else { continue }
            let m = hold.side == "r" ? 1.0 : -1.0
            // Under the bar the elbows point down and out; over it they point back.
            let fallback = hold.at.z > shoulder.z ? thorax * V(-m * 0.5, -0.15, -1) : thorax * V(-m * 0.2, 1, 0)
            let pole = HoldFit.pole(hold.side, h, hold: hold.at, fallback: fallback)
            body.hold(hold.side, grip, at: hold.at, across: hold.across, pole: pole, &g, h)
        }
        h = body.place(g, root: root)
        var props = loaded ? BarHoldKit.beltPlate(body, g, h) : []
        if let band { props += BarHangStaging.bandPieces(band, body: body, barHeight: barHeight, g, h) }
        return (body.made(g, h, floor: 0), props)
    }
}

/// Small pieces the hold stagings share.
enum BarHoldKit {
    typealias V = Body3D.V

    /// The fixed bar of the pull-up, on two uprights `post` metres each side, at height `z`.
    static func bar(z: Double, post: Double = 0.62) -> [PropPiece] {
        var pieces = [PropPlan.rod(V(-post - 0.04, 0, z), V(post + 0.04, 0, z), PullUpStaging.barRadius, .metal)]
        for x in [-post, post] {
            pieces.append(PropPlan.rod(V(x, 0, 0), V(x, 0, z + 0.04), 0.03, .metal))
            pieces.append(PropPlan.box(V(x, 0, 0.02), (0.09, 1.0, 0.04), .metal))
        }
        return pieces
    }

    /// The belt is this far over the middle of the pelvis, metres.
    static let beltUp = 0.05

    /// A belt round the hips, on the skin: its distance from the middle of the body every 30
    /// degrees, from the front to the back.
    static func belt(_ pelvis: V, _ turn: Body3D.M) -> [PropPiece] {
        let half = [0.107, 0.115, 0.15, 0.168, 0.168, 0.162, 0.132].map { $0 + 0.009 }
        let round = half + half[1...5].reversed()
        // The pelvis joint is 5 mm behind the middle of the body.
        let rest = -0.005
        let points = round.enumerated().map { i, r -> V in
            let a = Double(i) * .pi / 6
            return pelvis + turn * V(r * sin(a), rest - r * cos(a), beltUp)
        }
        return points.indices.map { PropPlan.rod(points[$0], points[($0 + 1) % points.count], 0.012, .dark) }
    }

    /// A plate on a dip belt: straps from the hips to a ring in front, and the plate on a chain
    /// from the ring. The chain hangs straight down unless the legs are in the way (legs
    /// forward, a lean back): then the plate rests on the front of the thighs.
    static func beltPlate(_ body: Body3D, _ g: [String: Body3D.M], _ h: [String: V]) -> [PropPiece] {
        guard let pelvis = h["pelvis"] else { return [] }
        let turn = g["pelvis"] ?? .identity
        let ring = pelvis + turn * V(0, -0.125, 0.0)
        let chain = 0.3, radius = 0.15, thick = 0.04
        let rods = body.bulk(g, h, walls: false)
        // Points on the back face of the plate, which faces the body.
        func inLegs(_ c: V) -> Bool {
            for i in 0...6 {
                for j in 0...6 {
                    let u = (Double(i) / 3 - 1) * radius, w = (Double(j) / 3 - 1) * radius
                    guard u * u + w * w <= radius * radius else { continue }
                    let p = c + V(u, thick / 2, w)
                    for rod in rods {
                        let (_, t) = Body3D.nearest(p, p, rod.a, rod.b)
                        let q = rod.a + (rod.b - rod.a) * t
                        if (p - q).length < rod.ra + (rod.rb - rod.ra) * t { return true }
                    }
                }
            }
            return false
        }
        var angle = 0.0
        var plate = V(0, ring.y - 0.015, ring.z - chain)
        while angle < 80, inLegs(plate) {
            angle += 2
            let a = angle * .pi / 180
            plate = ring + V(0, -0.015 - chain * sin(a), -chain * cos(a))
        }
        var p = belt(pelvis, turn)
        p.append(PropPlan.rod(pelvis + turn * V(0, -0.12, beltUp), ring, 0.005, .metal))
        p.append(PropPlan.rod(ring, plate, 0.005, .metal))
        p.append(PropPlan.disc(plate, axis: V(0, 1, 0), radius: radius, thickness: thick, .plate))
        return p
    }

    /// The elbow bend each side's keyframe asks for, degrees.
    static func bends(_ pose: JointPose) -> [String: Double] {
        let r = pose.angles["elbowFlex"] ?? 0
        return ["r": r, "l": pose.angles["elbowFlexL"] ?? r]
    }

    /// The height of the lowest toe tip of a frame, metres.
    static func toes(_ body: Body3D, _ f: BodyFrame) -> Double {
        let low = ["r", "l"].compactMap { s -> Double? in
            guard let root = f.heads["toes.\(s)"], let turn = f.rotations["toes.\(s)"],
                  let a = body.head["toes.\(s)"], let b = body.tail["toes.\(s)"] else { return nil }
            return root[2] + (Body3D.M(turn) * (b - a)).z
        }
        return low.min() ?? 1
    }
}

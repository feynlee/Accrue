import Foundation

// MARK: - Rope climbs

/// The rope climbs, shown in place, the way a camera that rises with the climber sees them:
/// the pelvis stays at one height while the hands go one over the other up the rope and the
/// legs come up and stand. One rope with the feet locked on it (a J-hook: the rope down the
/// outside of the right leg, under the right foot, the left foot on top), one rope with the legs
/// held out straight (L-sit), or two ropes, one in each hand, with the legs hanging.
/// Each hand holds its rope at the height its keyframe's shoulder and elbow give it.
struct RopeClimbStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Legs: Sendable, Equatable {
        /// The feet lock the rope: J-hook.
        case lock
        /// The legs held out straight in front, the rope between them.
        case lSit
        /// The legs hang; the arms do all the work.
        case hang
    }

    static let ropeRadius = HangHoldStaging.ropeRadius
    /// How far behind the rope the middle of the shoulders hangs.
    static let behind = 0.2
    /// Half the space between two ropes.
    static let twoRopes = 0.24

    let body: Body3D
    let legs: Legs
    /// Each rope's x.
    let ropes: [Double]
    let grips: [String: HandGrip]
    let kinds: [PropKind] = [.pullUpBar]
    /// The pelvis stays at this height; the beam the ropes hang from is at `top`.
    let pelvis: Double
    let top: Double
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D, ropes count: Int, legs: Legs) {
        guard let r = body.grip("r", radius: Self.ropeRadius, square: 0),
              let l = body.grip("l", radius: Self.ropeRadius, square: 0) else { return nil }
        self.body = body
        self.legs = legs
        ropes = count == 2 ? [-Self.twoRopes, Self.twoRopes] : [0]
        grips = ["r": r, "l": l]
        // The feet stay well off the floor; the beam is over the highest reach.
        var low = 0.0, high = 0.0
        for key in guide.keyframes {
            let g = body.rotations(key.pose)
            let rel = body.place(g, root: V(0, 0, 0))
            guard let p = rel["pelvis"] else { continue }
            for s in ["r", "l"] {
                if let t = rel["toes.\(s)"] { low = min(low, t.z - p.z) }
                if let sh = rel["humerus.\(s)"] { high = max(high, sh.z - p.z + 0.75) }
            }
        }
        pelvis = max(1.4, 0.45 - low)
        top = pelvis + high + 0.35
        var p: [PropPiece] = [Plan.rod(V(-0.7, 0, top), V(0.7, 0, top), 0.05, .metal)]
        for x in [-0.66, 0.66] {
            p.append(Plan.rod(V(x, 0, 0), V(x, 0, top + 0.05), 0.035, .metal))
            p.append(Plan.box(V(x, 0, 0.02), (0.1, 1.2, 0.04), .metal))
        }
        fixed = p
    }

    /// The rope that side's hand holds.
    func ropeX(_ s: String) -> Double { ropes.count == 1 ? ropes[0] : s == "r" ? ropes[0] : ropes[1] }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let shoulders = ["r", "l"].compactMap { rel["humerus.\($0)"] }
        let mid = shoulders.reduce(V(0, 0, 0), +) * 0.5
        let root = V(-mid.x, Self.behind - mid.y, pelvis - (rel["pelvis"]?.z ?? 0))
        var h = body.place(g, root: root)
        let bends = BarHoldKit.bends(pose)
        let thorax = g["thorax"] ?? .identity
        var hands: [String: V] = [:]
        for s in ["r", "l"] {
            guard let grip = grips[s], let shoulder = h["humerus.\(s)"], let posed = h["hand.\(s)"] else { continue }
            // Up the rope (or down it, for a hand under the shoulder) as far as the arm reaches
            // with its bend.
            let x = ropeX(s)
            let reach = body.reach(s, grip, bend: bends[s] ?? 0)
            let flat = hypot(x - shoulder.x, shoulder.y)
            let rise = max(0.05, reach * reach - flat * flat).squareRoot()
            // A raised arm (flexed 90 degrees or more) holds above the shoulder.
            let flex = s == "r" ? pose.angles["shoulderFlex"] : pose.angles["shoulderFlexL"] ?? pose.angles["shoulderFlex"]
            let up = (flex ?? 0) >= 90 || posed.z >= shoulder.z
            let at = V(x, 0, shoulder.z + (up ? rise : -rise))
            hands[s] = at
            let m = s == "r" ? 1.0 : -1.0
            let pole = HoldFit.pole(s, h, hold: at, fallback: thorax * V(-m * 0.7, 0.1, -1))
            body.hold(s, grip, at: at, across: V(0, 0, -1), pole: pole, &g, h)
            h = body.place(g, root: root)
        }
        return (body.made(g, h, floor: 0), rope(g, h, hands))
    }

    /// Each rope from the beam down through its hands, then (feet locked) down the outside of
    /// the right leg, under the right foot and over the left, and on down to the floor.
    func rope(_ g: [String: M], _ h: [String: V], _ hands: [String: V]) -> [PropPiece] {
        let rods = body.bulk(g, h, walls: false)
        var pieces: [PropPiece] = []
        for x in ropes {
            let held = hands.values.filter { abs($0.x - x) < 0.01 }.sorted { $0.z > $1.z }
            var path = [V(x, 0, top)] + held
            let last = path.last ?? V(x, 0, top)
            if legs == .lock, let knee = h["shin.r"], let ankle = h["foot.r"], let toes = h["toes.r"],
               let lAnkle = h["foot.l"], let lToes = h["toes.l"] {
                let under = mix(ankle, toes, 0.45) + V(-0.01, 0, -body.ankleHeight - 0.03)
                let over = mix(lAnkle, lToes, 0.45) + V(0, 0, 0.035)
                path += [knee + V(-0.08, -0.02, 0), mix(knee, ankle, 0.6) + V(-0.07, 0, 0), under, over,
                         V(over.x, over.y - 0.05, max(0.01, over.z - 0.4)), V(over.x, over.y - 0.05, 0.01)]
            } else {
                path.append(V(last.x, last.y, 0.01))
            }
            var points = [path[0]]
            for (a, b) in zip(path, path.dropFirst()) {
                let bent = BarHangStaging.wrap(from: a, to: b, over: rods, clear: Self.ropeRadius + 0.004)
                points += bent.dropFirst()
            }
            for (a, b) in zip(points, points.dropFirst()) {
                pieces.append(Plan.rod(a, b, Self.ropeRadius, .wood))
                pieces.append(Plan.ball(b, Self.ropeRadius, .wood))
            }
        }
        return pieces
    }
}

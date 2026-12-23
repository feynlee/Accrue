import Foundation

/// A seated dip machine. The body sits against the back pad with both feet on the floor. Each
/// hand presses a handle down beside the hips. The handles are the ends of two levers that turn
/// on an axle behind the back pad. A lever ends in a cable to the stack, or carries plates on its
/// other side of the axle: both rise as the handles go down. A handle along its lever tips down
/// at the back when it is up, and gets level as it goes down, as the forearm needs.
struct DipMachineStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    static let gripRadius = 0.016, stackHeight = 1.6
    /// From the axle to the handles, and how far the plates sit behind the axle.
    static let lever = 0.56, horn = 0.34
    /// How far behind the shoulder joints the handles are, halfway down: beside the hips.
    static let handsBack = -0.01
    /// How far the back end of a handle along its lever tips down from the lever's line (radians).
    static let pitch = 0.28

    let body: Body3D
    let chair: MachineChair
    /// Handles across the levers with the palms down, not along them with the palms in.
    let overhand: Bool
    let plates: Bool
    let half: Double, leverX: Double
    let grips: [String: HandGrip]
    let pivot: V
    /// The highest the handles go, where the stack rests.
    let top: Double
    let kinds: [PropKind] = [.machine]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        overhand = guide.exerciseName.contains("overhand")
        plates = guide.exerciseName.contains("plate loaded")
        let square = overhand ? 0.5 : 0
        guard let chair = MachineChair(body, lean: 2),
              let r = body.grip("r", radius: Self.gripRadius, square: square),
              let l = body.grip("l", radius: Self.gripRadius, square: square) else { return nil }
        self.body = body
        self.chair = chair
        grips = ["r": r, "l": l]
        half = 0.29
        leverX = overhand ? half + 0.1 : half
        // The axle is level with the middle of the handles' travel.
        var tops: [Double] = [], y = 0.0
        for key in guide.keyframes {
            let h = chair.sit(key.pose).h
            guard let s = h["humerus.r"] else { return nil }
            y = s.y + Self.handsBack
            let reach = body.reach("r", r, bend: DipKit.bend(key.pose)), dx = half - abs(s.x)
            tops.append(s.z - max(0.05, reach * reach - dx * dx - Self.handsBack * Self.handsBack).squareRoot())
        }
        guard let high = tops.max(), let low = tops.min() else { return nil }
        pivot = V(0, y + Self.lever, (high + low) / 2)
        top = high

        var p = chair.pieces(top: 0.6)
        // A narrow back pad leaves room for the elbows behind the body.
        p[2] = chair.rest.backPad(from: 0.02, to: 0.6, width: 0.26)
        let column = pivot.y
        for x in [-leverX - 0.05, leverX + 0.05] {
            p.append(Plan.box(V(x, column, (pivot.z + 0.04) / 2), (0.06, 0.06, pivot.z + 0.04), .metal))
            p.append(Plan.box(V(x, column - 0.25, 0.02), (0.07, 0.8, 0.04), .metal))
        }
        p.append(Plan.rod(pivot - V(leverX + 0.05, 0, 0), pivot + V(leverX + 0.05, 0, 0), 0.022, .metal))
        // The feet of the frame: across behind the seat, and one beam forward to its post.
        p.append(Plan.box(V(0, column, 0.02), (2 * leverX + 0.16, 0.07, 0.04), .metal))
        p.append(Plan.box(V(0, (column - 0.1) / 2, 0.02), (0.08, column + 0.1, 0.04), .metal))
        if !plates {
            p += stackFrame(y: column + 0.4, height: Self.stackHeight)
            p.append(Plan.box(V(0, column + 0.2, 0.02), (0.08, 0.4, 0.04), .metal))
        }
        fixed = p
    }

    /// The end of a lever turned `a` below level.
    func end(_ a: Double) -> V { pivot + V(0, -cos(a), -sin(a)) * Self.lever }

    /// How far below level the levers are when the elbows are bent as the pose asks.
    func turn(_ pose: JointPose, _ h: [String: V]) -> Double {
        guard let s = h["humerus.r"], let grip = grips["r"] else { return 0 }
        let reach = body.reach("r", grip, bend: DipKit.bend(pose)), dx = half - abs(s.x)
        var lo = -0.6, hi = 0.6
        for _ in 0..<30 {
            let a = (lo + hi) / 2, d = end(a) - V(0, s.y, s.z)
            if d.y * d.y + d.z * d.z + dx * dx < reach * reach { lo = a } else { hi = a }
        }
        return lo
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var (g, h, root) = chair.sit(pose)
        let a = turn(pose, h), tip = end(a), along = (pivot - tip).unit
        // From the thumb to the little finger, along a handle that lies along its lever.
        let handle = V(0, cos(Self.pitch - a), -sin(Self.pitch - a))
        var p: [PropPiece] = []
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let grip = grips[s] else { continue }
            let at = tip + V(-m * half, 0, 0), hinge = pivot + V(-m * leverX, 0, 0)
            body.hold(s, grip, at: at, across: overhand ? V(-m, 0, 0) : handle, pole: DipKit.pole(s, pose), &g, h)
            if overhand {
                let out = tip + V(-m * leverX, 0, 0)
                p += [Plan.rod(hinge, out, 0.02, .metal), Plan.ball(out, 0.02, .metal), Plan.rod(out, at + V(m * 0.06, 0, 0), Self.gripRadius, .dark)]
            } else {
                let back = at + handle * 0.09
                p += [Plan.rod(hinge, back, 0.02, .metal), Plan.ball(back, 0.02, .metal), Plan.rod(back, at - handle * 0.07, Self.gripRadius, .dark)]
            }
            if plates {
                let front = hinge + along * Self.horn, peg = V(-m, 0, 0)
                p += [Plan.rod(hinge, front, 0.02, .metal), Plan.rod(front, front + peg * 0.16, 0.018, .metal),
                      Plan.disc(front + peg * 0.09, axis: peg, radius: 0.19, thickness: 0.05, .plate)]
            }
        }
        h = body.place(g, root: root)
        if !plates { p += liftedPlates(y: pivot.y + 0.4, height: Self.stackHeight, travel: max(0, top - tip.z)) }
        return (body.made(g, h, floor: 0), p)
    }
}

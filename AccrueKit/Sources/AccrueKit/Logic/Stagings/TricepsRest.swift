import Foundation

extension TricepsStaging {
    /// What the body rests on. It puts the trunk and the legs there and leaves the arms to the staging.
    struct Rest: Sendable {
        let base: Base
        let first: JointPose
        private(set) var pieces: [PropPiece] = []
        private var stance: CableKit.Stance?
        private var split: CableKit.SplitStance?
        private var posture: PostureStaging?
        private var recline: BenchStagings.Recline?
        private var chair: MachineChair?
        private var ball: V?
        /// A knee and a hand on a bench: where the ankles are, and the bench's top.
        private var ankles: [String: V] = [:]
        private var feet: [String: M] = [:]
        private var toes: [String: M] = [:]
        private var hip = V(0, 0, 0)
        private var benchTop = 0.0
        /// How far the hips go forward of their usual place (a weight behind the head).
        var ahead = 0.0

        /// A seat's back pad ends under the shoulder blades, so that a weight behind the head has room.
        static let lowBack = 0.34, seatLean = 2.0
        /// How high the bench is that a knee and a hand rest on.
        static let kneeBench = 0.37
        static let bellyBall = 0.275, bellySink = 0.04

        init?(_ base: Base, _ guide: HowToGuide, _ body: Body3D) {
            guard let first = guide.keyframes.first?.pose else { return nil }
            self.base = base
            self.first = first
            // The support is the same for each family, so the guide says only how the body is posed.
            var plain = guide
            plain.familyID = "overhead-press"
            plain.equipment = nil
            plain.familyEquipment = []
            plain.exerciseName = "body"
            plain.subtypeID = nil
            // The support limits how far a seated trunk may lean from what the first posture says. Here
            // the keyframes give the lean.
            for i in plain.keyframes.indices { plain.keyframes[i].pose.angles["trunk"] = min(30, plain.keyframes[i].pose.angles["trunk"] ?? 0) }
            switch base {
            case .stand: stance = CableKit.Stance(body, first: first)
            case .split(let length): split = CableKit.SplitStance(body, front: "l", length: length)
            case .handOnThigh: split = CableKit.SplitStance(body, front: "l", length: 0.55, heel: 34)
            case .stork:
                guard let print = body.footprint("r", x: -0.05, y: 0, turnout: 5) else { return nil }
                ankles = ["r": print.ankle]
                feet = ["r": print.turn]
            case .kneeOnBench: kneel(body)
            case .seat(back: true): sit(body)
            case .seat(back: false):
                guard let made = PostureStaging(plain, body, .seat(back: false)) else { return nil }
                posture = made
                pieces = made.fixed
            case .ballSeat:
                guard let made = PostureStaging(plain, body, .ball) else { return nil }
                posture = made
                pieces = made.fixed
            case .kneel(let half):
                guard let made = PostureStaging(plain, body, .kneel(half: half)) else { return nil }
                posture = made
                pieces = made.fixed
            case .kneelAtBench:
                guard let made = PostureStaging(plain, body, .kneel(half: false)) else { return nil }
                posture = made
                pieces = Self.crossBench(body, made.settle(first).h, first)
            case .prone(let lean):
                guard let made = PostureStaging(plain, body, .prone(lean: lean)) else { return nil }
                posture = made
                pieces = made.fixed
            case .supine(let tilt):
                let pad = BenchStagings.Recline(body, lying: first, onFloor: false, lean: tilt)
                recline = pad
                pieces = pad.bench()
            case .floor:
                recline = BenchStagings.Recline(body, lying: first, onFloor: true, knees: 95)
            case .backOnBall:
                func lie(_ raise: Double) -> BenchStagings.Recline {
                    BenchStagings.Recline(body, lying: first, onFloor: false, knees: 90, bridge: BenchPressStaging.ballSlope,
                                          raise: raise, lean: 0, restsHead: false)
                }
                guard let at = BenchPressStaging.ballRest(body, lie(0), first) else { return nil }
                recline = lie(at.raise)
                ball = at.centre
                pieces = [Plan.ball(at.centre, BenchPressStaging.ballRadius, .accent)]
            case .bellyOnBall: guard lieOnBall(body) else { return nil }
            }
        }

        /// The trunk and the legs of the pose where they rest.
        func settle(_ body: Body3D, _ pose: JointPose) -> (g: [String: M], h: [String: V], root: V) {
            var g = body.rotations(pose)
            if let stance {
                var (root, h) = stance.stand(body, &g)
                if ahead != 0 {
                    // A weight behind the head: the hips go forward so that the feet stay under both.
                    root.y -= ahead
                    h = body.place(g, root: root)
                    for s in ["r", "l"] {
                        guard let ankle = stance.ankles[s], let foot = stance.feet[s] else { continue }
                        body.plant(s, ankle: ankle, foot: foot, pole: V(0, -1, 0.3), &g, h)
                    }
                    h = body.place(g, root: root)
                }
                return (g, h, root)
            }
            if let split {
                let (root, h) = split.stand(body, &g)
                return (g, h, root)
            }
            if let posture {
                var (g, h, root) = posture.settle(pose)
                if base == .kneel(half: true), let hip = h["femur.l"], let knee = body.head["shin.l"], let top = body.head["femur.l"] {
                    // The front thigh points out, so that the elbow on its inner side is below the shoulder.
                    let out = Self.kneeOut * .pi / 180, thigh = (knee - top).length
                    let ankle = V(hip.x + thigh * sin(out), hip.y - thigh * cos(out) + 0.01, body.ankleHeight)
                    body.plant("l", ankle: ankle, foot: M.z(Self.kneeOut), pole: V(sin(out) * 0.3, -cos(out) * 0.3, 1), &g, h)
                    h = body.place(g, root: root)
                }
                return (g, h, root)
            }
            if let chair {
                let lean = (pose.angles["trunk"] ?? 0) - (first.angles["trunk"] ?? 0)
                let sat = chair.sit(pose, forward: lean)
                return (sat.g, sat.h, sat.root)
            }
            if let recline {
                let arch = max(0, min(1, ((first.angles["lumbar"] ?? 0) - (pose.angles["lumbar"] ?? 0)) / 20))
                var (g, h) = recline.settle(pose, lift: base == .backOnBall ? 0 : 6 * arch)
                if let ball { Self.restHead(body, on: ball, &g, &h) }
                recline.plant(&g, h)
                if recline.kind == .flat || recline.kind == .incline {
                    // The knees point where the feet do, so they are not inside the line of the feet.
                    for (s, m) in [("r", 1.0), ("l", -1.0)] {
                        guard let ankle = recline.ankles[s] else { continue }
                        body.plant(s, ankle: ankle, foot: .identity, pole: V(-m * Self.kneeSide, -1, 0.5), &g, h)
                    }
                }
                let root = h["pelvis"] ?? V(0, 0, 0)
                return (g, body.place(g, root: root), root)
            }
            if base == .stork, let ankle = ankles["r"], let print = body.footprint("r", x: ankle.x, y: ankle.y, turnout: 5) {
                // The free leg goes back in line with the trunk; the weight is over the one foot.
                let h = body.stand(&g, on: [print], knee: pose.angles["kneeFlex"] ?? 15, kneeTurn: 4)
                return (g, h, h["pelvis"] ?? V(0, 0, 0.8))
            }
            let rel = body.place(g, root: V(0, 0, 0))
            let mid = ((rel["femur.r"] ?? V(0, 0, 0)) + (rel["femur.l"] ?? V(0, 0, 0))) * 0.5
            let root = hip - mid
            let h = body.place(g, root: root)
            for s in ["r", "l"] {
                guard let ankle = ankles[s], let foot = feet[s] else { continue }
                body.plant(s, ankle: ankle, foot: foot, pole: base == .kneeOnBench && s == "l" ? V(0, -1, -1) : V(0, -1, 0.1), &g, h)
                if let flat = toes[s] { g["toes.\(s)"] = flat }
            }
            return (g, body.place(g, root: root), root)
        }

        /// Puts the arm that does not work on the support. False where it has none.
        func braces(_ s: String, _ body: Body3D, _ g: inout [String: M], _ h: [String: V]) -> Bool {
            let m = s == "r" ? 1.0 : -1.0
            guard let shoulder = h["humerus.\(s)"] else { return false }
            switch base {
            case .kneeOnBench:
                // Flat on the bench under the shoulder.
                guard let press = body.flatHand(s) else { return false }
                body.press(s, press, at: V(-m * 0.115, shoulder.y - 0.09, benchTop), fingers: V(m * 0.15, -1, 0),
                           pole: V(-m * 0.5, 0.9, 0), &g, h)
                return true
            case .handOnThigh:
                // On the front thigh, just above the knee.
                guard let press = body.flatHand(s, curl: [16, 20, 12]), let top = h["femur.\(s)"], let knee = h["shin.\(s)"] else { return false }
                let along = (knee - top).unit, up = (V(0, 0, 1) - along * along.z).unit
                body.press(s, press, at: mix(top, knee, 0.76) + up * 0.09, fingers: along + V(m * 0.35, 0, 0), normal: up,
                           pole: V(-m * 1.0, 0.4, 0.2), &g, h)
                return true
            default: return false
            }
        }

        // MARK: Supports of its own

        /// How far (degrees) the front thigh of a kneeling body points out, and how far to the side the
        /// knees of a lying one point (1 is as far as forward).
        static let kneeOut = 28.0, kneeSide = 0.55
        /// From the middle line of an upper arm that lies on a pad to the top of the pad.
        static let armPad = 0.05

        /// A flat bench across the front of a kneeling body: the upper arms lie on it.
        private static func crossBench(_ body: Body3D, _ h: [String: V], _ pose: JointPose) -> [PropPiece] {
            guard let shoulder = h["humerus.r"], let upper = body.benchUpperArm("r") else { return [] }
            let raised = M.x(-(pose.angles["shoulderFlex"] ?? 0))
            let turn = TricepsStaging.trunk(pose) * raised
            let way = turn * Body3D.down
            let elbow = shoulder + way * upper
            let top = min(shoulder.z, elbow.z) - armPad, mid = elbow.y + 0.09
            var p = [Plan.box(V(0, mid, top - 0.035), (1.1, 0.3, 0.07), .pad), Plan.box(V(0, mid, top - 0.09), (1.0, 0.07, 0.04), .metal)]
            for x in [-0.42, 0.42] {
                p.append(Plan.box(V(x, mid, (top - 0.11) / 2), (0.06, 0.06, top - 0.11), .metal))
                p.append(Plan.box(V(x, mid, 0.02), (0.06, 0.36, 0.04), .metal))
            }
            return p
        }

        /// An upright seat with a low back.
        private mutating func sit(_ body: Body3D) {
            guard let made = MachineChair(body, lean: Self.seatLean) else { return }
            chair = made
            pieces = made.pieces(top: Self.lowBack)
            pieces.append(Plan.box(V(0, -0.05, 0.015), (0.46, 0.5, 0.03), .metal))
            let low = made.rest.behind(0.0, 0.1)
            pieces.append(Plan.rod(low, V(0, low.y + 0.12, 0.03), 0.03, .metal))
            pieces.append(Plan.box(V(0, low.y + 0.12, 0.015), (0.46, 0.06, 0.03), .metal))
        }

        /// The left knee and shin along a flat bench, the right foot on the floor beside it.
        private mutating func kneel(_ body: Body3D) {
            guard let rHip = body.head["femur.l"], let knee = body.head["shin.l"], let ankle = body.head["foot.l"] else { return }
            let thigh = (knee - rHip).length, shin = (ankle - knee).length, pad = PostureStaging.kneePad
            benchTop = Self.kneeBench
            hip = V(0, 0, benchTop + pad + thigh * 0.999)
            // The bench lies under the left leg and the left hand, so the body stands beside its middle.
            let x = 0.115
            let back = max(0.05, shin * shin - pow(pad - PostureStaging.instep, 2)).squareRoot()
            ankles["l"] = V(x, back - 0.01, benchTop + PostureStaging.instep)
            feet["l"] = M.x(PostureStaging.footOver)
            if let print = body.footprint("r", x: -0.2, y: 0.06, turnout: 6) {
                ankles["r"] = print.ankle
                feet["r"] = print.turn
            }
            pieces = PostureStaging.flatBench(from: -0.75, to: 0.5, top: benchTop, posts: [-0.6, 0.35])
                .map { piece in
                    var p = piece
                    p.center[0] += 0.12
                    return p
                }
        }

        /// The belly on a ball, the trunk sloping up to the shoulders and the feet on the floor behind.
        private mutating func lieOnBall(_ body: Body3D) -> Bool {
            guard let rHip = body.head["femur.r"], let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"] else { return false }
            let lean = first.angles["trunk"] ?? 60, t = lean * .pi / 180
            let along = V(0, -sin(t), cos(t)), front = V(0, -cos(t), -sin(t))
            let r = Self.bellyBall
            let to = along * 0.36 + front * (MachineFit.front + r - Self.bellySink)
            let centre = V(0, 0, r)
            hip = centre - to
            let reach = Body3D.span((rKnee - rHip).length, (rAnkle - rKnee).length, bend: 14)
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                guard let print = body.footprint(s, x: -m * 0.16, y: 0, turnout: 6) else { return false }
                let up = body.lifted(print, heel: 50)
                let dz = hip.z - up.ankle.z, dx = 0.08
                let back = max(0.05, reach * reach - dz * dz - dx * dx).squareRoot()
                ankles[s] = V(up.ankle.x, hip.y + back, up.ankle.z)
                feet[s] = up.foot
                toes[s] = print.turn
            }
            ball = centre
            pieces = [Plan.ball(centre, r, .accent)]
            return true
        }

        /// The head on the ball with the neck in line, as a bench press on a ball has it.
        static func restHead(_ body: Body3D, on centre: V, _ g: inout [String: M], _ h: inout [String: V]) {
            guard let thorax = g["thorax"], let neck = h["neck"], let rNeck = body.head["neck"], let rHead = body.head["head"] else { return }
            func gap(_ nod: Double) -> Double {
                let base = neck + thorax * M.x(nod / 2) * (rHead - rNeck), turn = thorax * M.x(nod)
                return BenchStagings.Skin.skull.map { (base + turn * (V(0, $0.0, $0.1) - rHead) - centre).length }.min().map {
                    $0 - (BenchPressStaging.ballRadius - BenchPressStaging.skullSink)
                } ?? 0
            }
            let clear = stride(from: -12.0, through: 25.0, by: 0.5).filter { gap($0) > -0.003 }
            let touching = clear.filter { gap($0) < 0.01 }
            let nod = (touching.isEmpty ? clear : touching).min { abs($0) < abs($1) } ?? 0
            g["neck"] = thorax * M.x(nod / 2)
            g["head"] = thorax * M.x(nod)
            h["head"] = neck + thorax * M.x(nod / 2) * (rHead - rNeck)
        }
    }
}

import Foundation

// MARK: - The pulldown station

/// Every pulldown of the lat-pulldown family: the body on its support (the seat with the thigh
/// pads, a bench, the floor, the knees, or a hip hinge), the handle that the name asks for, and
/// what pulls it up (one wheel, two wheels, a band, or lever arms).
///
/// The straight arms point along the cable, so the handle starts on the line from the shoulders
/// to the wheel. It comes down in front of the face to the upper chest (or behind the neck). The
/// keyframes give the trunk, the shoulder blades and how far the pull has gone.
struct PulldownStationStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// What carries the body.
    enum Base: Sendable, Equatable { case seat, bench, floor, knees, hinge }
    /// What the hands hold: the long lat bar, a bar with a handle hanging at each end, the close
    /// V handle, the rope, or a stirrup in each working hand.
    enum Handle: Sendable, Equatable { case latBar, parallelBar, vHandle, rope, stirrups }
    /// Palms away from the face, toward it, facing each other, or turning from away to facing in.
    enum Grip: Sendable, Equatable { case over, under, neutral, turning }
    /// Both arms, the right arm alone, or one arm after the other.
    enum Arms: Sendable, Equatable { case both, right, turns }
    enum Rig: Sendable, Equatable {
        /// One wheel over the lifter.
        case wheel
        /// Two wheels, each this far from the middle.
        case twin(Double)
        /// A band tied to a post in front of the body.
        case band
        /// Lever arms, with a weight stack or with plates on them.
        case lever(plates: Bool)
    }

    struct Setup: Sendable, Equatable {
        var base = Base.seat
        var handle = Handle.latBar
        var grip = Grip.over
        /// Half the distance between the hands at the chest and with the arms long.
        var half = PulldownStationStaging.medium
        var top: Double?
        var arms = Arms.both
        var rig = Rig.wheel
        var behind = false
        /// Each hand holds the handle of the other side's wheel, with the arms crossed overhead.
        var crossed = false
    }

    /// Half the grip width. The model is 37 cm wide between the acromia: 1, 1.5 and 2 times that.
    static let shoulder = 0.185, medium = 0.28, wide = 0.37, close = 0.12
    static let barRadius = 0.014, gripRadius = 0.015
    /// The lat bar: half its straight middle, then an end that slopes down. Wide hands hold the ends.
    static let bend = 0.32, end = 0.3, slope = 0.36
    /// The V handle: half the distance between its grips, and how far above them its swivel is.
    static let vHalf = 0.07, vEye = 0.16
    /// How far under their bar the handles of the parallel bar hang.
    static let drop = 0.07
    /// The rope's ends with the arms long and at the chest.
    static let ropeFar = 0.06, ropeNear = 0.17
    /// How far a hanging handle can tip off the square line of its cable, in degrees.
    static let tip = 38.0
    /// How far the wrist can bend to the side on a handle that tips, and on the rope (degrees).
    static let give = 16.0, ropeGive = 22.0
    /// The slope of the grips of a wide lever machine.
    static let leverSlope = 0.35
    /// How far to the front and the back of the line to the wheel two crossed arms point.
    static let passing = 0.23
    /// The ring of a stirrup, from its grip.
    static let ring = 0.13
    /// A neck bent more than this lets the bar pass behind the head.
    static let bowed = 25.0
    /// The bend of an arm that is long: straight, not locked.
    static let long = 4.0
    static let top = 2.3
    /// A lever arm from its axle to the grip, and its tail behind the axle.
    static let tail = 0.3

    let body: Body3D
    private(set) var setup: Setup
    let progress: PullProgress
    let grips: [String: HandGrip]
    let idle: HandPress?
    let kinds: [PropKind]
    let posture: PostureStaging?
    let stance: CableKit.Stance?
    let hip: V
    let ankles: [String: V]
    let foot: M
    /// The wheel (or the band's tie) of each hand, and where the stack of each wheel stands.
    let wheels: [String: V]
    let column: Double
    let pivot: V
    /// The swing of a lever arm with the arms long and at the chest, and its length.
    let swing: (far: Double, near: Double)
    let radius: Double
    /// How the shoulder blade moves with the arm, by how far the arm is raised.
    let blades: [(raised: Double, blade: Scapula)]
    private(set) var fixed: [PropPiece] = []
    private(set) var slack: [String: Double] = [:]

    init?(_ guide: HowToGuide, _ body: Body3D, _ setup: Setup) {
        let r = setup.handle == .rope ? CableKit.rope : setup.handle == .latBar ? Self.barRadius : Self.gripRadius
        let square = setup.grip == .neutral || setup.handle == .rope || setup.handle == .vHandle ? 0.0
            : setup.grip == .under ? 0.55 : setup.handle == .stirrups ? 0.4 : setup.half > Self.bend || setup.behind ? 0.6 : setup.half > 0.2 ? 0.95 : 0.3
        guard let right = body.grip("r", radius: r, square: square), let left = body.grip("l", radius: r, square: square),
              let rHip = body.head["femur.r"], let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"],
              let first = guide.keyframes.first?.pose else { return nil }
        self.body = body
        self.setup = setup
        progress = PullProgress(guide.keyframes)
        grips = ["r": right, "l": left]
        var seen: [Double: Scapula] = [:]
        for k in guide.keyframes { if let blade = k.pose.scapula { seen[k.pose.angles["shoulderFlex"] ?? 0] = seen[k.pose.angles["shoulderFlex"] ?? 0] ?? blade } }
        blades = seen.sorted { $0.key < $1.key }.map { (raised: $0.key, blade: $0.value) }
        idle = setup.arms == .right ? body.flatHand("l") : nil
        let thigh = (rKnee - rHip).length, shin = (rAnkle - rKnee).length, apart = abs(rHip.x)

        // The body on its support.
        var pieces: [PropPiece] = []
        var posture: PostureStaging?
        var stance: CableKit.Stance?
        switch setup.base {
        case .seat, .bench:
            // Thighs level and shins upright: the hips sit as high as the knees.
            hip = V(0, 0, body.ankleHeight + shin)
            ankles = ["r": V(-0.1, 0.01 - thigh, body.ankleHeight), "l": V(0.1, 0.01 - thigh, body.ankleHeight)]
            foot = .identity
            if setup.base == .seat {
                pieces += Self.seat(hip: hip, thigh: thigh)
            } else {
                pieces += PostureStaging.flatBench(from: -0.26, to: 0.7, top: hip.z - MachineFit.seat, posts: [-0.14, 0.56])
            }
        case .floor:
            // Sitting on the floor with the legs out in front and a little bent.
            let ankle = body.ankleHeight - 0.01
            hip = V(0, 0, MachineFit.seat + 0.005)
            let leg = Body3D.span(thigh, shin, bend: 25), out = 0.05, fall = hip.z - ankle
            let forward = max(0, leg * leg - fall * fall - out * out).squareRoot()
            ankles = ["r": V(-(apart + out), -forward, ankle), "l": V(apart + out, -forward, ankle)]
            foot = M.x(-70)
        case .knees:
            guard let knelt = PostureStaging(guide, body, .kneel(half: false)) else { return nil }
            posture = knelt
            hip = knelt.hip
            ankles = [:]
            foot = .identity
        case .hinge:
            stance = CableKit.Stance(body, first: first)
            hip = V(0, 0, 0.9)
            ankles = [:]
            foot = .identity
        }
        self.posture = posture
        self.stance = stance

        // Where the pull comes from.
        var ends: [String: V] = [:]
        var column = -1.0
        let ahead = setup.crossed ? 0.72 : setup.behind ? 0.3 : setup.base == .floor ? 0.4 : setup.base == .knees ? 0.48 : setup.handle == .stirrups ? 0.38 : [.vHandle, .rope].contains(setup.handle) ? 0.33 : 0.25
        let wheel = V(0, -ahead, Self.top - 0.2)
        switch setup.rig {
        case .wheel:
            column = setup.base == .floor ? -1.35 : -1.05
            ends = ["r": wheel, "l": wheel]
            pieces += CableKit.highStation(pulley: wheel, column: column, top: Self.top)
        case .twin(let out):
            column = -1.05
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                let side = setup.crossed ? -m : m
                ends[s] = V(-side * out, wheel.y, wheel.z)
                pieces += CableKit.moved(CableKit.highStation(pulley: wheel, column: column, top: Self.top),
                                         turn: .identity, by: V(-m * out, 0, 0))
            }
            // The beam that ties the two stations into one frame.
            pieces.append(Plan.box(V(0, column, Self.top - 0.03), (2 * out, 0.08, 0.06), .metal))
        case .band:
            // A post with the band tied near its top; bent over, level with the head of someone standing.
            let tie = setup.base == .hinge ? V(0, -1.35, 1.9) : V(0, -0.75, 2.1)
            ends = ["r": tie, "l": tie]
            let post = V(0, tie.y - 0.045, 0)
            pieces += [Plan.rod(post, post + V(0, 0, tie.z + 0.12), 0.03, .metal),
                       Plan.box(post + V(0, 0, 0.015), (0.45, 0.45, 0.03), .metal), Plan.ball(tie, 0.022, .dark)]
        case .lever:
            break
        }
        wheels = ends
        self.column = column

        // A lever arm turns about one axle, so the axle is as far from the start as from the end.
        var pivot = V(0, 0, 0), swing = (far: 0.0, near: 0.0), radius = 0.0
        if case .lever(let plates) = setup.rig, let last = guide.keyframes.max(by: { Self.bend($0) < Self.bend($1) })?.pose {
            let sat = Self.settle(first, body: body, hip: hip, ankles: ankles, foot: foot, posture: nil, stance: nil)
            let end = Self.settle(last, body: body, hip: hip, ankles: ankles, foot: foot, posture: nil, stance: nil)
            guard let a = sat.h["humerus.r"], let b = sat.h["humerus.l"], let neck = end.h["neck"] else { return nil }
            let mid = V(0, (a.y + b.y) / 2, (a.z + b.z) / 2)
            let lateral = setup.half - abs(a.x)
            let reach = body.reach("r", right, bend: Self.long)
            let up = V(0, -sin(15 * .pi / 180), cos(15 * .pi / 180))
            let far = mid + up * max(0, reach * reach - lateral * lateral).squareRoot()
            let near = neck + (end.g["thorax"] ?? .identity) * V(0, -0.165, -0.095)
            let chord = near - far
            let out = V(0, -chord.z, chord.y).unit
            pivot = (far + near) * 0.5 + out * 0.72
            radius = (far - pivot).length
            func angle(_ p: V) -> Double { atan2(p.z - pivot.z, -(p.y - pivot.y)) }
            swing = (angle(far), angle(near))
            pieces += Self.leverFrame(pivot: pivot, half: setup.half, plates: plates, single: setup.arms == .right)
        }
        self.pivot = pivot
        self.swing = swing
        self.radius = radius

        switch setup.rig {
        case .band: kinds = [.band]
        case .lever: kinds = [.machine]
        default: kinds = setup.base == .bench ? [.pulldown, .bench] : [.pulldown]
        }
        fixed = pieces
        // A stack rests where its cable is shortest.
        let start = layout(first)
        for s in ["r", "l"] {
            if let eye = start.eyes[s], let wheel = wheels[s] { slack[s] = (eye - wheel).length }
        }
    }

    static func bend(_ k: Keyframe) -> Double { k.pose.angles["elbowFlex"] ?? 0 }

    // MARK: The machine

    /// The seat on its post, and the pads that hold the thighs down, on a post between the legs.
    static func seat(hip: V, thigh: Double) -> [PropPiece] {
        let seat = hip.z - 0.1, side = V(1, 0, 0)
        var p = [Plan.box(V(0, 0.02, seat - 0.035), (0.38, 0.34, 0.07), .pad),
                 Plan.box(V(0, 0.02, (seat - 0.07) / 2), (0.07, 0.07, seat - 0.07), .metal)]
        let y = -thigh * 0.62, z = hip.z + 0.078 + 0.05
        for x in [-0.13, 0.13] {
            p.append(Plan.disc(V(x, y, z), axis: side, radius: 0.05, thickness: 0.17, .pad))
        }
        p += [Plan.rod(V(-0.2, y, z), V(0.2, y, z), 0.014, .metal),
              Plan.box(V(0, y, z / 2), (0.05, 0.05, z), .metal),
              Plan.box(V(0, -0.4, 0.025), (0.09, 1.2, 0.05), .metal),
              Plan.box(V(0, 0.2, 0.025), (0.5, 0.09, 0.05), .metal)]
        return p
    }

    /// How far outside the hand a lever arm runs.
    static let beside = 0.1

    /// The two uprights that carry the axle behind the lifter, and the stack under the arms' tails.
    static func leverFrame(pivot: V, half: Double, plates: Bool, single: Bool) -> [PropPiece] {
        let x = half + beside + 0.07
        var p: [PropPiece] = []
        for m in [-1.0, 1.0] {
            p.append(Plan.box(V(m * x, pivot.y, (pivot.z + 0.05) / 2), (0.06, 0.08, pivot.z + 0.05), .metal))
            p.append(Plan.box(V(m * x, pivot.y, 0.025), (0.08, 0.9, 0.05), .metal))
        }
        p += [Plan.rod(V(-x, pivot.y, pivot.z), V(x, pivot.y, pivot.z), 0.022, .metal),
              Plan.box(V(0, pivot.y, 0.025), (2 * x, 0.08, 0.05), .metal),
              Plan.box(V(0, pivot.y / 2 + 0.1, 0.025), (0.09, pivot.y, 0.05), .metal)]
        guard !plates else { return p }
        // Two guide rods, and the part of the stack that stays down.
        for c in stacks(half: half, single: single) {
            let y = pivot.y + tail
            for g in [-0.08, 0.08] { p.append(Plan.rod(V(c + g, y, 0.05), V(c + g, y, pivot.z - 0.35), 0.009, .metal)) }
            p.append(Plan.box(V(c, y, pivot.z - 0.35), (0.26, 0.06, 0.04), .metal))
            p.append(Plan.box(V(c, y, 0.05 + 0.14), (0.24, 0.1, 0.28), .plate))
            p.append(Plan.box(V(c, y - 0.14, 0.025), (0.09, 0.4, 0.05), .metal))
            p.append(Plan.box(V(c, y - 0.05, (pivot.z - 0.35) / 2), (0.05, 0.04, pivot.z - 0.35), .metal))
        }
        return p
    }

    /// Where the stacks of a lever machine stand: one in the middle, or one for each arm.
    static func stacks(half: Double, single: Bool) -> [Double] { single ? [-(half + beside - 0.02), half + beside - 0.02] : [0] }

    // MARK: The body

    static func settle(_ pose: JointPose, body: Body3D, hip: V, ankles: [String: V], foot: M, posture: PostureStaging?,
                       stance: CableKit.Stance?) -> (g: [String: M], h: [String: V], root: V) {
        if let posture { return posture.settle(pose) }
        var g = body.rotations(pose)
        if let stance {
            let (root, h) = stance.stand(body, &g)
            return (g, h, root)
        }
        let h = body.place(g, root: hip)
        for s in ["r", "l"] {
            guard let ankle = ankles[s] else { continue }
            body.plant(s, ankle: ankle, foot: foot, pole: V(0, -0.3, 1), &g, h)
        }
        return (g, body.place(g, root: hip), hip)
    }

    /// How far each arm's pull has gone.
    func pulls(_ pose: JointPose) -> [String: Double] {
        let right = progress(pose)
        guard setup.arms == .turns else { return ["r": right, "l": right] }
        var left = pose
        left.angles["elbowFlex"] = pose.angles["elbowFlexL"] ?? pose.angles["elbowFlex"]
        return ["r": right, "l": progress(left)]
    }

    struct Layout {
        var frame: BodyFrame
        /// The grip's middle line under each palm, and its direction from thumb to little finger.
        var hands: [String: V] = [:]
        var across: [String: V] = [:]
        /// The way the rope runs through each fist toward its end.
        var run: [String: V] = [:]
        /// Midway between the hands, and the swivel each cable ends in.
        var centre = V(0, 0, 0)
        var eyes: [String: V] = [:]
        /// How far each lever arm has swung.
        var angles: [String: Double] = [:]
    }

    /// The upper chest or the back of the neck, where a bar ends.
    func finish(_ h: [String: V], _ g: [String: M]) -> V {
        let thorax = g["thorax"] ?? .identity, neck = h["neck"] ?? hip
        if setup.behind { return neck + thorax * V(0, 0.095, 0.005) }
        func at(_ y: Double, _ z: Double) -> V { neck + thorax * V(0, -y, z) }
        switch setup.handle {
        case .vHandle: return at(0.24, -0.07)
        case .parallelBar: return at(0.17, -0.08)
        case .rope: return at(0.19, -0.12)
        case .stirrups:
            // The hands stop in front of the shoulders, so the elbows do not go behind the ribs.
            if setup.base == .hinge { return at(0.22, -0.08) }
            if setup.rig == .band {
                return setup.half < 0.15 ? at(0.19, -0.12) : setup.half < 0.2 ? at(0.19, -0.11) : at(0.18, -0.1)
            }
            if case .twin = setup.rig { return setup.crossed ? at(0.175, -0.09) : setup.arms == .both ? at(0.2, -0.08) : at(0.19, -0.08) }
            return at(0.185, -0.08)
        case .latBar where setup.grip == .under && setup.half < Self.shoulder:
            // Close together with the palms up, the elbows stay in front of the ribs.
            return at(0.23, -0.085)
        case .latBar where setup.grip == .over && setup.half < Self.shoulder: return at(0.21, -0.09)
        case .latBar where setup.grip == .under: return at(0.175, -0.1)
        case .latBar: return at(0.158, setup.half < Self.medium ? -0.1 : -0.085)
        }
    }

    /// The handle's place on its way from `far` to `near`: down in front of the face first, then
    /// in to the chest. It never cuts through the face.
    func way(_ u: Double, from far: V, to near: V, _ g: [String: M], _ h: [String: V], beside: Bool = false) -> V {
        var p = V(far.x + (near.x - far.x) * u, far.y + (near.y - far.y) * (setup.behind ? u : pow(u, 1.6)), far.z + (near.z - far.z) * u)
        guard !beside, let neck = h["neck"] else { return p }
        let turn = g["head"] ?? .identity
        if setup.behind {
            // Behind the head, which is about 11 cm deep behind the neck's joint.
            for (back, up) in [(0.07, 0.03), (0.09, 0.09), (0.1, 0.14), (0.08, 0.19), (0.04, 0.23)] {
                let q = neck + turn * V(0, back, up), dz = p.z - q.z
                let clear = Self.barRadius + 0.03
                guard abs(dz) < clear else { continue }
                p.y = max(p.y, q.y + (clear * clear - dz * dz).squareRoot())
            }
            return p
        }
        let clear = (setup.handle == .latBar ? Self.barRadius : 0.03) + 0.025
        let above = setup.handle == .vHandle ? Self.vEye : setup.handle == .parallelBar ? Self.drop : 0
        for (forward, up) in PullUpStaging.face {
            let q = neck + turn * V(0, -forward, up)
            let dz = max(0, abs(p.z + above / 2 - q.z) - above / 2)
            guard dz < clear else { continue }
            p.y = min(p.y, q.y - (clear * clear - dz * dz).squareRoot())
        }
        return p
    }

    /// The way of crossed hands: they open above the head, one in front of the other, then go down
    /// in front of the shoulders. `apart` is how far the hand is in front of the middle at the top.
    func opened(_ m: Double, _ u: Double, from far: V, to near: V, apart: Double) -> V {
        let open = min(1, u / 0.6), side = open * open * (3 - 2 * open)
        let y = far.y - apart
        return V(
            // Hands wider than the shoulders on the way down.
            far.x + (near.x - far.x) * side - m * 0.04 * sin(.pi * u),
            y + (near.y - y) * pow(u, 1.6) + apart * (1 - side),
            far.z + (near.z - far.z) * u)
    }

    /// A handle hangs in line with its cable, so its grip lies square to the cable.
    func square(_ across: V, to cable: V) -> V {
        let c = cable.unit
        return (across - c * across.dot(c)).unit
    }

    /// The hand tips a hanging handle off its square line, as far as the wrist needs to stay near
    /// the line of the forearm.
    func tipped(_ s: String, _ grip: HandGrip, at hand: V, across: V, pole: V, _ g: [String: M], _ h: [String: V], root: V) -> V {
        let rest = acos(min(1, max(-1, grip.across.dot(body.forearmAxis(s))))) * 180 / .pi
        var line = across
        for _ in 0..<4 {
            var tried = g
            body.hold(s, grip, at: hand, across: line, pole: pole, &tried, h)
            let posed = body.place(tried, root: root)
            guard let wrist = posed["hand.\(s)"], let elbow = posed["ulna.\(s)"] else { return across }
            let kept = CableKit.keep(across, from: wrist - elbow, within: (rest - Self.give)...(rest + Self.give))
            line = CableKit.keep(kept, from: across, within: 0...Self.tip)
        }
        return line
    }

    /// The way from a handle that both hands hold to the wheel.
    func up(_ centre: V) -> V { wheels["r"].map { V(0, $0.y - centre.y, $0.z - centre.z).unit } ?? V(0, 0, 1) }

    /// The way from the middle of a grip to its swivel: square to the grip, toward the cable.
    func hang(_ across: V, _ cable: V) -> V { (cable.unit - across.unit * cable.unit.dot(across.unit)).unit }

    /// Which way the grip runs under the hand of side `m` (1 right, -1 left) from thumb to little
    /// finger, and where that elbow goes.
    func line(_ m: Double, u: Double, half: Double, thorax: M) -> (across: V, pole: V) {
        switch setup.grip {
        case .over:
            if setup.behind { return (V(-m, 0, 0), thorax * V(-m * 0.5, 0.1, -1)) }
            return (V(-m, 0, 0), thorax * V(-m * (half > 0.2 ? 0.45 : 0.3), half > 0.2 ? 0.1 : -0.15, -1))
        case .under:
            return (V(m, 0, 0), thorax * (half < Self.shoulder ? V(-m * 0.02, -0.6, -1) : V(-m * 0.15, -0.3, -1)))
        case .neutral:
            let tilt = setup.handle == .vHandle ? SeatedRowStaging.tilt * .pi / 180 : 0
            return (V(0, -cos(tilt), -sin(tilt)), thorax * V(-m * (half > 0.2 ? 0.35 : 0.2), -0.15, -1))
        case .turning:
            let a = u * u * 80 * .pi / 180
            return (V(-m * cos(a), -sin(a), 0), thorax * V(-m * 0.3 - m * (setup.rig == .band ? 0.05 : 0.2) * u, 0.05, -1))
        }
    }

    func layout(_ pose: JointPose) -> Layout {
        if !setup.behind, [.latBar, .parallelBar].contains(setup.handle), setup.rig == .wheel, (pose.angles["neck"] ?? 0) > Self.bowed {
            // The mistake "behind the neck": the head drops forward and the handle passes behind it.
            var other = self
            other.setup.behind = true
            return other.layout(pose)
        }
        var pose = pose
        if setup.arms == .right { pose = CableKit.oneArmed(pose) }
        let pulls = pulls(pose)
        if setup.arms == .turns { pose = apart(pose, pulls) }
        var (g, h, root) = Self.settle(pose, body: body, hip: hip, ankles: ankles, foot: foot, posture: posture, stance: stance)
        let thorax = g["thorax"] ?? .identity
        let working = setup.arms == .right ? [("r", 1.0)] : [("r", 1.0), ("l", -1.0)]
        var at = Layout(frame: body.made(g, h, floor: 0))
        var poles: [String: V] = [:]
        let near = finish(h, g)
        let shoulders = ["r", "l"].compactMap { h["humerus.\($0)"] }
        // Shoulders that stay up at the chest push the elbows away from the ribs.
        // So does a trunk that turns toward the working arm.
        let shrugged = max(0, (pose.scapula?.elevation ?? 0) - 1), turned = max(0, pose.angles["trunkRot"] ?? 0)
        // Under a lever's fixed grip a smaller push keeps the wrist straight.
        var leverUnder = false
        if case .lever = setup.rig { leverUnder = setup.grip == .under }
        let raised = shrugged * 0.6 + turned / 30 * (leverUnder ? 0.25 : 0.5)
        guard shoulders.count == 2 else { return at }
        var mid = (shoulders[0] + shoulders[1]) * 0.5
        mid.x = 0

        if case .lever = setup.rig {
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                let u = setup.arms == .right && s == "l" ? 0 : pulls[s] ?? 0
                var a = swing.far + (swing.near - swing.far) * u
                at.angles[s] = a
                guard working.contains(where: { $0.0 == s }), let shoulder = h["humerus.\(s)"], let grip = grips[s] else { continue }
                // When the shoulder comes down on a long arm, the lever comes down with it.
                let reach = body.reach(s, grip, bend: Self.long), step = (swing.near - swing.far) / 200
                for _ in 0..<200 where (lever(m, a) - shoulder).length > reach { a += step }
                at.angles[s] = a
                at.hands[s] = lever(m, a)
                (at.across[s], poles[s]) = line(m, u: u, half: setup.half, thorax: thorax)
                if setup.grip == .over { at.across[s] = leverGrip(m, a) }
            }
        } else if setup.handle == .stirrups {
            for (s, m) in working {
                guard let shoulder = h["humerus.\(s)"], let grip = grips[s], let wheel = wheels[s] else { continue }
                let u = pulls[s] ?? 0
                var target = wheel
                // Both ends of a band run to one tie. The arms close in half as much as the band does.
                if setup.rig == .band { target.x = shoulder.x / 2 }
                // Crossed arms pass each other, the right one in front.
                let level = shoulder + (target - shoulder).unit * body.reach(s, grip, bend: Self.long)
                if setup.crossed { target.y -= m * Self.passing }
                let far = shoulder + (target - shoulder).unit * body.reach(s, grip, bend: Self.long)
                let end = near + thorax * V(-m * setup.half, 0, 0)
                at.hands[s] = way(u, from: far, to: end, g, h, beside: setup.half > 0.14)
                if setup.crossed { at.hands[s] = opened(m, u, from: far, to: end, apart: far.y - level.y) }
                (at.across[s], poles[s]) = line(m, u: u, half: setup.half, thorax: thorax)
                at.across[s] = square(at.across[s]!, to: wheel - at.hands[s]!)
            }
        } else if let wheel = wheels["r"] {
            let u = pulls["r"] ?? 0
            let wide = setup.top ?? setup.half
            let half = setup.handle == .rope ? Self.ropeFar + (Self.ropeNear - Self.ropeFar) * u
                : setup.handle == .vHandle ? Self.vHalf : wide + (setup.half - wide) * u
            let reach = body.reach("r", grips["r"]!, bend: Self.long)
            let lateral = abs(shoulders[0].x) - half
            let far = mid + (wheel - mid).unit * max(0, reach * reach - lateral * lateral).squareRoot()
            at.centre = way(u, from: far, to: near, g, h)
            // The straight middle of the bar is higher than hands on its sloping ends.
            let sloped = setup.handle == .latBar && half > Self.bend
            if sloped { at.centre.z += (half - Self.bend) * tan(Self.slope) }
            for (s, m) in working {
                at.hands[s] = at.centre + V(-m * half, 0, 0)
                (at.across[s], poles[s]) = line(m, u: u, half: half, thorax: thorax)
                if setup.grip == .neutral { at.across[s] = square(at.across[s]!, to: up(at.centre)) }
                if sloped {
                    // A wide hand lies on the sloping end of the bar.
                    let along = V(-m * cos(Self.slope), 0, -sin(Self.slope)), out = (half - Self.bend) / cos(Self.slope)
                    at.hands[s] = at.centre + V(-m * Self.bend, 0, 0) + along * out
                    at.across[s] = setup.grip == .under ? along * -1 : along
                }
            }
        }

        for (s, m) in working { poles[s] = poles[s].map { $0 + V(-m * raised, 0, 0) } }

        if setup.handle == .rope, let wheel = wheels["r"] {
            holdRope(&at, poles: poles, wheel: wheel, &g, h, root: root)
        } else {
            for (s, _) in working {
                guard let grip = grips[s], let hand = at.hands[s], var across = at.across[s], let pole = poles[s] else { continue }
                if [.stirrups, .parallelBar, .vHandle].contains(setup.handle) {
                    across = tipped(s, grip, at: hand, across: across, pole: pole, g, h, root: root)
                    // The two grips of one handle stay parallel.
                    if setup.handle != .stirrups { across = V(0, across.y, across.z).unit }
                    at.across[s] = across
                }
                // Each arm starts from the shoulders `h` holds, so one arm never moves the other.
                body.hold(s, grip, at: hand, across: across, pole: pole, &g, h)
            }
        }
        if setup.arms == .right, let idle, setup.base != .knees, let hip = h["femur.l"], let knee = h["shin.l"] {
            // The free hand lies on the thigh, between the pad and the belly. On a lever machine the
            // trunk leans forward, so the hand lies farther out.
            var out = 0.06, inward = 1.2
            if case .lever = setup.rig { (out, inward) = (0.1, 1.0) }
            let along = (knee - hip).unit
            body.press("l", idle, at: hip + (knee - hip) * 0.31 + V(out, 0, 0.084), fingers: (along + V(-inward, 0, 0)).unit,
                       normal: V(0, 0, 1), pole: V(1, 0.4, -0.1), &g, h)
        }
        h = body.place(g, root: root)
        at.frame = body.made(g, h, floor: 0)

        switch setup.handle {
        case .latBar: at.eyes = ["r": at.centre + up(at.centre) * 0.075]
        case .parallelBar: at.eyes = ["r": at.centre + hang(at.across["r"] ?? V(0, -1, 0), up(at.centre)) * (Self.drop + 0.075)]
        case .vHandle: at.eyes = ["r": at.centre + hang(at.across["r"] ?? V(0, -1, 0), up(at.centre)) * Self.vEye]
        case .rope: break
        case .stirrups:
            for (s, hand) in at.hands {
                if let wheel = wheels[s], let across = at.across[s] { at.eyes[s] = hand + hang(across, wheel - hand) * Self.ring }
            }
        }
        return at
    }

    /// Both fists on the rope with the palms facing each other. The rope comes in at the thumb and
    /// leaves at the little finger, as far down as the wrist lets it go.
    func holdRope(_ at: inout Layout, poles: [String: V], wheel: V, _ g: inout [String: M], _ h: [String: V], root: V) {
        for s in ["r", "l"] {
            guard let grip = grips[s], let hand = at.hands[s], let pole = poles[s] else { continue }
            let rest = acos(min(1, max(-1, grip.across.dot(body.forearmAxis(s))))) * 180 / .pi
            let angle = (rest + Self.ropeGive) * .pi / 180
            var line = V(0, -1, 0)
            for _ in 0..<5 {
                var tried = g
                body.hold(s, grip, at: hand, across: line, pole: pole, &tried, h)
                let posed = body.place(tried, root: root)
                guard let wrist = posed["hand.\(s)"], let elbow = posed["ulna.\(s)"] else { break }
                // To the front of the forearm, then down.
                let f = (wrist - elbow).unit, front = (V(0, -1, 0) - f * V(0, -1, 0).dot(f)).unit
                line = f * cos(angle) + front * sin(angle)
            }
            var turned = g
            body.hold(s, grip, at: hand, across: line, pole: pole, &turned, h)
            for (bone, turn) in turned where bone.hasSuffix(".\(s)") { g[bone] = turn }
            (at.across[s], at.run[s]) = (line, line)
        }
        let edges = ["r", "l"].compactMap { s in at.hands[s].flatMap { p in at.run[s].map { p - $0 * CableKit.fist } } }
        guard edges.count == 2 else { return }
        let mid = (edges[0] + edges[1]) * 0.5, apart = (edges[0] - edges[1]).length / 2
        let rim = CableKit.rim(wheel, from: mid, side: V(0, 1, 0))
        at.eyes = ["r": mid + (rim - mid).unit * max(0.02, CableKit.strand * CableKit.strand - apart * apart).squareRoot()]
    }

    /// The pose with each shoulder blade moved by its own arm: the left blade is where the right
    /// one is when the right arm is raised as far as the left arm is now.
    func apart(_ pose: JointPose, _ u: [String: Double]) -> JointPose {
        guard let first = blades.first, let last = blades.last else { return pose }
        var pose = pose
        let raised = pose.angles["shoulderFlexL"] ?? pose.angles["shoulderFlex"] ?? 0
        var left = raised <= first.raised ? first.blade : last.blade
        for (a, b) in zip(blades, blades.dropFirst()) where raised > a.raised && raised <= b.raised {
            let t = (raised - a.raised) / (b.raised - a.raised)
            func between(_ x: Double?, _ y: Double?) -> Double { (x ?? 0) + ((y ?? 0) - (x ?? 0)) * t }
            left.protraction = between(a.blade.protraction, b.blade.protraction)
            left.elevation = between(a.blade.elevation, b.blade.elevation)
            left.upRot = between(a.blade.upRot, b.blade.upRot)
        }
        pose.angles["scapProtractionL"] = left.protraction ?? 0
        pose.angles["scapElevationL"] = left.elevation ?? 0
        pose.angles["scapUpRotL"] = left.upRot ?? 0
        return pose
    }

    /// Where the lever arm of side `m` holds its grip when it has swung to `angle`.
    func lever(_ m: Double, _ angle: Double) -> V {
        pivot + V(-m * setup.half, -cos(angle) * radius, sin(angle) * radius)
    }

    /// The way the grip of a lever arm runs, outward from the hand. Wide grips slope down.
    func leverGrip(_ m: Double, _ angle: Double) -> V {
        let slope = setup.half > Self.bend ? Self.leverSlope : 0
        return V(-m * cos(slope), -sin(slope) * sin(angle), -sin(slope) * cos(angle))
    }

    // MARK: What moves

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let at = layout(pose)
        if case .lever(let plates) = setup.rig { return (at.frame, levers(at, plates: plates)) }
        if setup.rig == .band { return (at.frame, bands(at)) }
        var p = handle(at)
        for s in ["r", "l"] {
            guard let eye = at.eyes[s], let wheel = wheels[s] else { continue }
            let rim = CableKit.rim(wheel, from: eye, side: V(0, 1, 0))
            p.append(Plan.rod(eye, rim, CableKit.cable, .cable))
        }
        // The plates that each cable lifts.
        switch setup.rig {
        case .twin(let out):
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                let side = setup.crossed ? -m : m
                let travel = at.eyes[s].map { max(0, ($0 - (wheels[s] ?? $0)).length - (slack[s] ?? 0)) } ?? 0
                p += CableKit.moved(liftedPlates(y: column, height: Self.top, travel: travel), turn: .identity, by: V(-side * out, 0, 0))
            }
        default:
            let travel = at.eyes["r"].map { max(0, ($0 - (wheels["r"] ?? $0)).length - (slack["r"] ?? 0)) } ?? 0
            p += liftedPlates(y: column, height: Self.top, travel: travel)
        }
        return (at.frame, p)
    }

    func handle(_ at: Layout) -> [PropPiece] {
        var p: [PropPiece] = []
        let bar = at.centre
        switch setup.handle {
        case .latBar:
            // Straight in the middle, its ends bent down, with rubber grips on the ends.
            let bend = Self.bend, tip = V(Self.end * cos(Self.slope), 0, -Self.end * sin(Self.slope))
            p.append(Plan.rod(bar - V(bend, 0, 0), bar + V(bend, 0, 0), Self.barRadius, .metal))
            for m in [-1.0, 1.0] {
                let a = bar + V(m * bend, 0, 0), b = a + V(m * tip.x, 0, tip.z)
                p += [Plan.rod(a, b, Self.barRadius, .metal), Plan.ball(a, Self.barRadius, .metal),
                      Plan.rod(a + (b - a) * 0.05, b, Self.barRadius + 0.002, .dark)]
            }
            if let eye = at.eyes["r"] { p += CableKit.swivel(from: bar, eye: eye) }
        case .parallelBar:
            // A straight bar with a grip hanging at each end, front to back.
            let rise = hang(at.across["r"] ?? V(0, -1, 0), up(bar)) * Self.drop, top = bar + rise, out = setup.half
            p.append(Plan.rod(top - V(out + 0.03, 0, 0), top + V(out + 0.03, 0, 0), Self.barRadius, .metal))
            for m in [-1.0, 1.0] {
                let centre = bar + V(m * out, 0, 0)
                p += grip(centre, at.across[m < 0 ? "r" : "l"] ?? V(0, -1, 0), hang: rise)
                p.append(Plan.ball(top + V(m * (out + 0.03), 0, 0), Self.barRadius, .metal))
            }
            if let eye = at.eyes["r"] { p += CableKit.swivel(from: top, eye: eye) }
        case .vHandle:
            for s in ["r", "l"] {
                if let hand = at.hands[s], let across = at.across[s], let eye = at.eyes["r"] { p += grip(hand, across, to: eye) }
            }
            if let eye = at.eyes["r"] { p.append(Plan.ball(eye, 0.014, .metal)) }
        case .rope:
            if let eye = at.eyes["r"] { p += CableKit.ropePieces(eye: eye, hands: at.hands, run: at.run) }
        case .stirrups:
            for s in ["r", "l"] {
                guard let hand = at.hands[s], let across = at.across[s], let eye = at.eyes[s] else { continue }
                p += grip(hand, across, to: eye)
                p.append(Plan.ball(eye, 0.014, .metal))
            }
        }
        return p
    }

    /// One grip with a strap from each end to `eye`, or by `hang` up to the bar over it.
    func grip(_ centre: V, _ across: V, to eye: V? = nil, hang: V = V(0, 0, 0)) -> [PropPiece] {
        let a = centre - across.unit * 0.065, b = centre + across.unit * 0.065
        var p = [Plan.rod(a, b, Self.gripRadius, .dark)]
        for end in [a, b] {
            p += [Plan.rod(end, eye ?? centre + hang, 0.006, .metal), Plan.ball(end, 0.008, .metal)]
        }
        return p
    }

    /// The handles of the band, and the band from each hand to the tie.
    func bands(_ at: Layout) -> [PropPiece] {
        ["r", "l"].flatMap { s -> [PropPiece] in
            guard let hand = at.hands[s], let across = at.across[s], let tie = wheels[s] else { return [] }
            let held = PropPlan.Grip(point: hand, across: across, palm: V(0, -1, 0), fingers: V(0, 0, 1))
            return BandKit.strand(body, held, s, to: tie, at.frame)
        }
    }

    /// The lever arms with their grips and tails, and the weight on them.
    func levers(_ at: Layout, plates: Bool) -> [PropPiece] {
        var p: [PropPiece] = []
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let a = at.angles[s] else { continue }
            let hand = lever(m, a), out = leverGrip(m, a) * Self.beside
            let end = hand + out, axle = V(end.x, pivot.y, pivot.z)
            let back = axle + (axle - end).unit * Self.tail
            p += [Plan.rod(back, end, 0.02, .metal), Plan.ball(end, 0.02, .metal),
                  Plan.rod(end, hand - out * 0.75, Self.gripRadius, .dark)]
            if plates {
                // A plate on the peg at the end of each tail: it rises as the grip comes down.
                p += [Plan.rod(back, back + V(-m * 0.12, 0, 0), 0.02, .metal),
                      Plan.disc(back + V(-m * 0.065, 0, 0), axis: V(1, 0, 0), radius: 0.2, thickness: 0.04, .plate)]
            }
        }
        guard !plates else { return p }
        let single = setup.arms == .right, places = Self.stacks(half: setup.half, single: single)
        func tail(_ a: Double) -> V { V(0, pivot.y + cos(a) * Self.tail, pivot.z - sin(a) * Self.tail) }
        for (i, c) in places.enumerated() {
            let a = at.angles[i == 0 ? "r" : "l"] ?? swing.far
            let end = tail(a), rise = end.z - tail(swing.far).z
            let bottom = 0.33 + rise
            p += [Plan.box(V(c, pivot.y + Self.tail, bottom + 0.08), (0.24, 0.1, 0.16), .plate),
                  Plan.rod(V(c, pivot.y + Self.tail, bottom + 0.16), V(c, end.y, end.z), 0.006, .cable)]
        }
        if !single, let a = at.angles["r"] {
            let end = tail(a), x = setup.half + Self.beside
            p.append(Plan.rod(V(-x, end.y, end.z), V(x, end.y, end.z), 0.018, .metal))
        }
        return p
    }
}

// MARK: - Which pulldown a name asks for

enum PulldownStations {
    typealias Setup = PulldownStationStaging.Setup

    static func make(_ guide: HowToGuide, _ body: Body3D) -> (any BodyStaging)? {
        setup(guide).flatMap { PulldownStationStaging(guide, body, $0) }
    }

    /// The setup of each exercise. The subtype names the picture; the words of the name add the grip.
    static func setup(_ guide: HowToGuide) -> Setup? {
        typealias P = PulldownStationStaging
        let said = CableStagings.words(guide.exerciseName)
        var s = Setup()
        switch guide.subtypeID {
        case nil:
            // The variations of the main exercise add the grip to its name.
            if said.contains("wide") { s.half = P.wide }
            if said.contains("underhand") { (s.grip, s.half) = (.under, P.shoulder) }
            if said.contains("neutral") { (s.grip, s.handle, s.half) = (.neutral, .parallelBar, P.shoulder + 0.02) }
        case "wide": s.half = P.wide
        case "close": s.half = P.close
        case "underhand": (s.grip, s.half) = (.under, P.shoulder)
        case "underhand-close": (s.grip, s.half) = (.under, 0.16)
        case "v-bar": (s.grip, s.handle, s.half) = (.neutral, .vHandle, P.vHalf)
        case "neutral": (s.grip, s.handle, s.half) = (.neutral, .parallelBar, P.shoulder + 0.02)
        case "neutral-wide": (s.grip, s.handle, s.half) = (.neutral, .parallelBar, 0.3)
        case "rope": (s.grip, s.handle, s.half) = (.neutral, .rope, P.ropeNear)
        case "behind-neck": (s.half, s.behind) = (P.wide, true)
        case "one-arm": (s.grip, s.handle, s.half, s.arms) = (.turning, .stirrups, 0.2, .right)
        case "alternating": (s.grip, s.handle, s.half, s.arms, s.rig) = (.turning, .stirrups, 0.23, .turns, .twin(0.26))
        case "crossover": (s.base, s.grip, s.handle, s.half, s.rig) = (.knees, .turning, .stirrups, 0.27, .twin(0.5))
        case "full-range":
            (s.base, s.grip, s.handle, s.half, s.rig, s.crossed) = (.bench, .turning, .stirrups, 0.22, .twin(0.4), true)
        case "floor-seated": (s.base, s.grip, s.handle, s.half) = (.floor, .neutral, .parallelBar, P.shoulder + 0.02)
        case "kneeling": s.base = .knees
        case "kneeling-one-arm": (s.base, s.grip, s.handle, s.half, s.arms) = (.knees, .turning, .stirrups, 0.2, .right)
        case "lever": (s.rig, s.half) = (.lever(plates: said.contains("plate")), said.contains("wide") ? P.wide : P.medium + 0.02)
        case "lever-underhand": (s.rig, s.grip, s.half) = (.lever(plates: said.contains("plate")), .under, P.shoulder + 0.02)
        case "lever-one-arm": (s.rig, s.half, s.arms) = (.lever(plates: said.contains("plate")), P.wide, .right)
        case "lever-one-arm-underhand":
            (s.rig, s.grip, s.half, s.arms) = (.lever(plates: said.contains("plate")), .under, P.shoulder + 0.02, .right)
        case "band-kneeling": (s.base, s.handle, s.half, s.rig) = (.knees, .stirrups, 0.22, .band)
        case "band-close": (s.base, s.handle, s.grip, s.half, s.rig) = (.knees, .stirrups, .neutral, P.close, .band)
        case "band-underhand": (s.base, s.handle, s.grip, s.half, s.rig) = (.knees, .stirrups, .under, P.shoulder, .band)
        case "band-one-arm": (s.base, s.handle, s.grip, s.half, s.arms, s.rig) = (.knees, .stirrups, .turning, 0.2, .right, .band)
        case "band-bent-over": (s.base, s.handle, s.grip, s.half, s.rig) = (.hinge, .stirrups, .turning, 0.18, .band)
        default: return nil
        }
        return s
    }
}

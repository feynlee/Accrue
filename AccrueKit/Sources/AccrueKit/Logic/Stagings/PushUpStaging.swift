import Foundation

/// Every push-up that rests on fixed holds: the floor, a bench, a bar, a wall, a ball, handles or
/// straps. The hands and the feet stay where they are put. The keyframes give the shape of the
/// body and the bend of the elbows; the staging turns the body about its feet until the arms have
/// that bend. So the elbow angle on screen is the angle in the family file.
///
/// Keys that only this staging reads (lengths in centimetres, "L" is the left side):
/// - `handX`: how far the wrist (or the handle) is from the middle line. `handAhead`: how far it
///   is in front of the shoulder, set at the first posture. A later posture with another value
///   moves the hand by the difference. `handUp`: the hand is this high above its place.
/// - `clap`: 1 when the palms are turned to each other. `ballX`: how far a rolling ball is to the left.
/// - `free`: 1 when the hand has left its place. The arm then takes the angles of the keyframe.
///   `touch`: 1 when the free hand lies on the front of the other shoulder, 2 when it lies on the lower back.
/// - `drive`: how much this arm counts when the body is set to the elbow bend (1 when missing).
/// - `fingersIn`: the fingers turn toward the other hand; less than 0 turns them out.
/// - `elbowUp`: how much the elbow points out of the back (35 when missing), against 100 toward the feet.
/// - `fingersDown`: how far a hand in the air points down (a hand that hangs has a straighter wrist).
/// - `step`: the hand is lifted and put down again while this goes from one whole number to the next.
/// - `hipsUp`: how far the hips are bent up while both feet are in the air.
/// - `footX`: how far the foot is from the middle line. `footUp`: 1 when the leg is free.
/// - `sway`: how far the shoulders move to the right. `lie`: 1 when the chest is on the floor.
/// - `lean`: how far the shoulders are in front of the wrists when only the hands carry the body.
struct PushUpStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// What the body turns about.
    enum Base: Sendable, Equatable {
        /// The balls of the feet, the knees, or flat feet (the body leans on a wall).
        case toes, knees, flat
        /// The tops of the feet on a ball.
        case insteps
        /// The whole soles on a wall behind the body.
        case wallSoles
        /// Nothing: only the hands carry the body.
        case hands
        /// Only the hands, with the heels on a wall.
        case wallHeels
    }

    /// How a hand rests on its place.
    enum Hand: Sendable, Equatable {
        case palm, fist, tips
        /// Closed round a grip that runs across the body, or along it.
        case across, along
        /// On the side of a ball of this radius, `tilt` degrees from its top.
        case ball(radius: Double, tilt: Double)
        /// On top of a BOSU dome.
        case dome
        /// Flat on a wall in front of the body, fingers up.
        case wall
    }

    enum Gear: Sendable, Equatable {
        case handBench, footBench, handBox, chair, wall, heelWall, footWall, bar, smithBar
        case ball(Double), footBall(Double), rollingBall(Double), dome
        case handles, dumbbells, kettlebells, lowBars, sideBenches
        case straps, rings, band, plate
    }

    struct Setup: Sendable {
        var base = Base.toes
        var feetHeight = 0.0
        var hand = Hand.palm
        /// The other hand, when it rests on something else.
        var leftHand: Hand?
        /// How high the hands rest above the floor.
        var handHeight = 0.0
        var leftHeight: Double?
        var gear: [Gear] = []
        var kinds: [PropKind] = []
        /// The straps come from behind the body. It then faces away from the beam, as on a slope.
        var strapsBehind = false
    }

    static let benchTop = 0.44, benchDepth = 0.3
    /// The middle of the knee above the floor it kneels on. The hips are far in front of the knees, so
    /// the knee rests on its front. The skin there is thicker than under a knee with the hips above it.
    static let kneePad = PostureStaging.kneePad + 0.016
    /// Half the usual distance between the feet, metres.
    static let stance = 0.09
    static let gripRadius = 0.016
    /// A foot with its sole on a wall behind the body, toes down.
    static let onWall = M.x(90)
    /// The beam that carries the straps.
    static let beam = 2.3

    let body: Body3D
    let setup: Setup
    let presses: [String: HandPress]
    let grips: [String: HandGrip]
    /// Where the turning point of the feet (or knees) is.
    let pivot: V
    /// How far the hands are along the floor from the feet at the first posture (y), or the height
    /// of the hands on a wall.
    let handsAt: Double
    let ahead: Double
    let wallY: Double
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece]

    // MARK: Making it

    init?(_ guide: HowToGuide, _ body: Body3D, _ setup: Setup) {
        let small: Bool = { if case .ball(let r, _) = setup.hand { return r < 0.2 } else { return false } }()
        let curl: [Double] = small ? [18, 22, 22] : [0, 0, 0]
        guard let first = guide.keyframes.first?.pose,
              let r = setup.hand == .tips ? body.tipHand("r") : body.flatHand("r", curl: curl, spread: 1.6),
              let l = setup.hand == .tips ? body.tipHand("l") : body.flatHand("l", curl: curl, spread: 1.6),
              let gr = body.grip("r", radius: setup.hand == .fist ? 0.011 : Self.gripRadius),
              let gl = body.grip("l", radius: setup.hand == .fist ? 0.011 : Self.gripRadius) else { return nil }
        self.body = body
        self.setup = setup
        presses = ["r": r, "l": l]
        grips = ["r": gr, "l": gl]
        var ball = 0.03
        if let root = body.head["toes.r"], let tip = body.tail["toes.r"] {
            ball = 0.011 - (M.x(ProneLine.toesTip) * (tip - root)).z
        }
        let up: Double
        switch setup.base {
        case .toes: up = ball
        case .knees: up = Self.kneePad
        case .flat: up = body.ankleHeight
        case .insteps: up = 0.041
        case .wallSoles: up = 0
        case .hands, .wallHeels: up = 0
        }
        let pivot = V(0, 0, setup.feetHeight + up)
        self.pivot = pivot
        ahead = (first.angles["handAhead"] ?? 0) / 100

        // The first posture sets where the hands are.
        let shape = Shape(body, first, setup)
        let bend = max(3, first.angles["elbowFlex"] ?? 0)
        let trunk = first.angles["trunk"] ?? 75
        func shoulder(_ deg: Double) -> V { pivot + M.x(deg) * (shape.shoulder("r") - shape.pivot) }
        let half = (first.angles["handX"] ?? 24) / 100
        if setup.hand == .wall {
            // The lean of the first posture is given: the wall is an arm's length in front of it.
            let s = shoulder(trunk)
            let dx = half - abs(s.x), reach = body.armSpan("r", bend: bend)
            let wrist = body.pressWrist(r, at: V(0, 0, 0), fingers: V(0, 0, 1), normal: V(0, 1, 0))
            wallY = s.y - max(0.01, reach * reach - dx * dx - ahead * ahead).squareRoot() - wrist.y
            handsAt = s.z + ahead
        } else {
            // A hand that rests on a ball is higher. The straight arm sets the height.
            func raised(_ key: String) -> Double { (first.angles["handUp" + key] ?? first.angles["handUp"] ?? 0) / 100 }
            let drives = (first.angles["drive"] ?? 1, first.angles["driveL"] ?? first.angles["drive"] ?? 1)
            let base = setup.handHeight + (raised("") * drives.0 + raised("L") * drives.1) / max(0.01, drives.0 + drives.1)
            var low = 0.0, reach = 0.0
            switch setup.hand {
            case .palm, .tips, .wall: low = base + r.wristLift; reach = body.armSpan("r", bend: bend)
            case .fist: low = base + 0.12; reach = body.armSpan("r", bend: bend)
            case .across, .along: low = base; reach = body.reach("r", gr, bend: bend)
            case .ball(let rad, let tilt): low = base + rad + rad * cos(tilt * .pi / 180) + 0.02; reach = body.armSpan("r", bend: bend)
            case .dome: low = base + PlainStance.domeHeight * 0.8; reach = body.armSpan("r", bend: bend)
            }
            let dx = half - abs(shape.shoulder("r").x)
            let height = low + max(0.01, reach * reach - dx * dx - ahead * ahead).squareRoot()
            if setup.base == .hands || setup.base == .wallHeels {
                handsAt = 0
            } else {
                // The turn nearest to the keyframe's trunk that brings the shoulder to that height.
                let turn = Self.root(near: trunk) { shoulder($0).z - height }
                handsAt = shoulder(turn).y - ahead
            }
            // Hands go down near a wall, a hand's length and a little from it.
            wallY = -0.30
        }
        kinds = setup.kinds
        fixed = []
        fixed = gearFixed(first).map { Self.turned($0, scene) }
    }

    /// The body's own shape before it is turned: rotations and heads with the trunk upright.
    struct Shape {
        var g: [String: M]
        var h: [String: V]
        var pivot: V
        func shoulder(_ s: String) -> V { h["humerus.\(s)"] ?? V(0, 0, 1.4) }

        init(_ body: Body3D, _ pose: JointPose, _ setup: Setup) {
            var pose = pose
            let trunk = pose.angles["trunk"] ?? 75
            pose.angles["trunk"] = 0
            func up(_ side: String) -> Double { min(1, max(0, pose.angles["footUp" + side] ?? pose.angles["footUp"] ?? 0)) }
            for side in ["", "L"] {
                let free = pose.angles["ankleDorsi" + side] ?? pose.angles["ankleDorsi"] ?? -25
                switch setup.base {
                case .toes:
                    // The foot stays nearly upright on its toes, whatever the slope of the leg is.
                    // On a steep leg (a pike, or hands on a high bar) the heel comes down a little.
                    let leg = trunk - (pose.angles["hipFlex" + side] ?? pose.angles["hipFlex"] ?? 0)
                    let bent = pose.angles["kneeFlex" + side] ?? pose.angles["kneeFlex"] ?? 0
                    let shin = leg + bent
                    let ankle = max(-50, min(20, -ProneLine.ankleOut + (shin - 76) + max(0, 62 - shin) * 0.7))
                    pose.angles["ankleDorsi" + side] = ankle * (1 - up(side)) + free * up(side)
                case .knees:
                    // Lower legs up behind, or long on the floor for a knee that stays bent.
                    if pose.angles["kneeFlex" + side] == nil { pose.angles["kneeFlex" + side] = pose.angles["kneeFlex"] ?? 65 }
                    pose.angles["ankleDorsi" + side] = -25
                case .insteps:
                    // The tops of the feet stay on the ball when the legs come down.
                    pose.angles["ankleDorsi" + side] = -50 - 0.6 * max(0, trunk - 95)
                case .wallSoles:
                    // The sole is upright on the wall, whatever the slope of the leg is.
                    let hip = pose.angles["hipFlex" + side] ?? pose.angles["hipFlex"] ?? 0
                    let knee = pose.angles["kneeFlex" + side] ?? pose.angles["kneeFlex"] ?? 0
                    pose.angles["ankleDorsi" + side] = trunk - hip + knee - 93
                case .flat, .hands, .wallHeels: break
                }
            }
            g = body.rotations(pose)
            h = body.heads(g)
            let hinge = setup.base == .knees ? "shin" : setup.base == .toes || setup.base == .wallSoles ? "toes" : "foot"
            var r = 1 - up(""), l = 1 - up("L")
            if up("") > 0, up("L") > 0 {
                // Both feet are in the air: the body turns about the place where the feet of straight legs are.
                var line = pose
                for side in ["", "L"] {
                    line.angles["hipFlex" + side] = 2 + (pose.angles["hipsUp"] ?? 0)
                    for key in ["kneeFlex", "hipAbd", "hipRot"] { line.angles[key + side] = 0 }
                    line.angles["ankleDorsi" + side] = -ProneLine.ankleOut + (trunk - 78)
                }
                let all = body.heads(body.rotations(line))
                pivot = ((all["\(hinge).r"] ?? V(0, 0, 0)) + (all["\(hinge).l"] ?? V(0, 0, 0))) * 0.5
                return
            }
            if up("") > 0, up("L") == 0 { r = 0 } else if up("L") > 0, up("") == 0 { l = 0 }
            let sum = max(1e-6, r + l)
            let a = h["\(hinge).r"] ?? V(0, 0, 0), b = h["\(hinge).l"] ?? V(0, 0, 0)
            pivot = (a * r + b * l) * (1 / sum)
        }
    }

    /// The zero of `f` nearest to `start`, at most 30 degrees from it; where `f` is smallest when there is none.
    static func root(near start: Double, _ f: (Double) -> Double) -> Double {
        let step = 1.5
        var best = start, least = abs(f(start))
        var found: Double?
        for way in [1.0, -1.0] {
            var a = start, fa = f(start)
            for _ in 0..<20 {
                let b = a + way * step, fb = f(b)
                if fa * fb <= 0 {
                    var lo = a, hi = b, flo = fa
                    for _ in 0..<30 {
                        let mid = (lo + hi) / 2, fm = f(mid)
                        if flo * fm <= 0 { hi = mid } else { lo = mid; flo = fm }
                    }
                    let at = (lo + hi) / 2
                    if found == nil || abs(at - start) < abs(found! - start) { found = at }
                    break
                }
                if abs(fb) < least { least = abs(fb); best = b }
                a = b
                fa = fb
            }
        }
        return found ?? best
    }

    // MARK: Where a hand rests

    /// One hand's place in a posture.
    struct Spot {
        var hand: Hand
        /// The point under the middle knuckle, the grip's middle, or the wrist for a fist.
        var at: V
        var fingers: V
        var normal: V
        /// Where the wrist is (the grip's middle for a closed hand), to measure the arm to.
        var target: V
        /// Along the grip of a closed hand, from the thumb side to the little finger.
        var axis = V(0, 1, 0)
    }

    /// How far the outer end of a strap's handle is up. The handle turns with the forearm, which leans
    /// out at the top and in at the bottom.
    static let handleTilt = 0.18
    /// The line of a fist on the floor. The first two knuckles carry the load, and the wrist is straight.
    static let fistLine = V(0, 0.17, -1).unit

    static let stepHeight = 0.08
    /// From the joint of the lower back to the palm of a hand that lies behind it.
    static let backOfLoin = 0.12
    /// How far a hand that goes to another place is up: 0 on the floor, 1 in the middle of the way.
    func stepping(_ pose: JointPose, _ s: String) -> Double { abs(sin(.pi * value(pose, "step", s, 0))) }

    func value(_ pose: JointPose, _ key: String, _ s: String, _ other: Double) -> Double {
        (s == "l" ? pose.angles[key + "L"] : nil) ?? pose.angles[key] ?? other
    }

    /// Where the hand of side `s` belongs when it is down.
    func spot(_ s: String, _ pose: JointPose) -> Spot {
        let m = s == "r" ? 1.0 : -1.0
        let hand = s == "l" ? setup.leftHand ?? setup.hand : setup.hand
        let x = -m * value(pose, "handX", s, 24) / 100
        let y = handsAt - (value(pose, "handAhead", s, ahead * 100) / 100 - ahead)
        let base = (s == "l" ? setup.leftHeight : nil) ?? setup.handHeight
        let z = base + value(pose, "handUp", s, 0) / 100 + Self.stepHeight * stepping(pose, s)
        let turned = value(pose, "fingersIn", s, 0) * .pi / 180
        let level = V(m * sin(turned), -cos(turned), 0), drop = value(pose, "fingersDown", s, 0) * .pi / 180
        let fingers = level * cos(drop) - V(0, 0, sin(drop)), up = V(0, 0, cos(drop)) + level * sin(drop)
        guard let press = presses[s], let grip = grips[s] else {
            return Spot(hand: hand, at: V(x, y, z), fingers: fingers, normal: up, target: V(x, y, z))
        }
        /// The place under the knuckle that puts the wrist over `p`.
        func flat(_ p: V, _ fingers: V, _ normal: V) -> Spot {
            let off = body.pressWrist(press, at: V(0, 0, 0), fingers: fingers, normal: normal)
            let along = off - normal * off.dot(normal)
            return Spot(hand: hand, at: p - along, fingers: fingers, normal: normal, target: p + normal * off.dot(normal))
        }
        switch hand {
        case .palm, .tips:
            let clap = min(1, max(0, value(pose, "clap", s, 0)))
            let fingers = clap > 0 ? (fingers * (1 - clap) + V(0, -0.45, -0.9) * clap).unit : fingers
            return flat(V(x, y, z), fingers, clap > 0 ? (up * (1 - clap) + V(-m, 0, 0) * clap).unit : up)
        case .fist:
            let turn = Self.frameMap(grip, along: Self.fistLine, across: V(0, 1, 0))
            let wrist = V(x, y, z + 0.02) - turn * press.knuckle
            let at = V(x, y, wrist.z)
            return Spot(hand: hand, at: at, fingers: V(0, 0, -1), normal: up, target: at)
        case .across, .along:
            let straps = setup.gear.contains(.straps)
            return Spot(hand: hand, at: V(x, y, z), fingers: fingers, normal: up, target: V(x, y, z),
                        axis: hand == .along ? V(0, 1, 0) : V(-m, 0, straps ? Self.handleTilt : 0).unit)
        case .ball(let radius, let tilt):
            let a = tilt * .pi / 180
            let n = V(-m * sin(a), 0, cos(a))
            let on = V(0, y - 0.03, base + radius) + n * (radius + value(pose, "handUp", s, 0) / 100)
            return Spot(hand: hand, at: on, fingers: fingers, normal: n,
                        target: body.pressWrist(press, at: on, fingers: fingers, normal: n))
        case .dome:
            let on = PlainStance.dome(V(0, y - 0.03, 0), at: V(x, y - 0.03, 0))
            return Spot(hand: hand, at: on.point, fingers: fingers, normal: on.normal,
                        target: body.pressWrist(press, at: on.point, fingers: fingers, normal: on.normal))
        case .wall:
            let n = V(0, 1, 0)
            let p = V(x, wallY, handsAt - (value(pose, "handAhead", s, ahead * 100) / 100 - ahead))
            return flat(p + n * (value(pose, "handUp", s, 0) / 100), V(m * sin(turned), 0, cos(turned)), n)
        }
    }

    static func frameMap(_ grip: HandGrip, along: V, across: V) -> M {
        Body3D.frameMap(grip.along, grip.across, to: along, across)
    }

    // MARK: A frame

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = pose
        var placed = place(pose)
        // A mistake that drops the hips or the head must not go through the floor: the arms give.
        var tries = 0
        while tries < 14, value(pose, "lie", "r", 0) < 0.5, sunk(placed.g, placed.h) {
            for key in ["elbowFlex", "elbowFlexL"] where pose.angles[key] != nil {
                pose.angles[key] = max(0, (pose.angles[key] ?? 0) - 4)
            }
            placed = place(pose)
            tries += 1
        }
        let turn = scene
        let props = moving(pose, placed.g, placed.h).map { Self.turned($0, turn) }
        return (body.made(placed.g.mapValues { turn * $0 }, placed.h.mapValues { turn * $0 }, floor: 0), props)
    }

    /// A wall in front of the hands would hide the body, because the app looks from the front.
    /// The whole picture then turns, so the wall is behind the body.
    var scene: M {
        setup.gear.contains { [.wall, .heelWall, .chair].contains($0) } ? M.z(60) : .identity
    }

    static func turned(_ piece: PropPiece, _ turn: M) -> PropPiece {
        var piece = piece
        piece.center = (turn * V(piece.center)).array
        piece.rotation = (turn * M(piece.rotation)).quat
        return piece
    }

    /// The front of the body is in the floor.
    func sunk(_ g: [String: M], _ h: [String: V]) -> Bool {
        guard setup.base != .flat, setup.base != .hands, setup.base != .wallHeels else { return false }
        let line = ProneLine(body: body, onKnees: setup.base == .knees)
        return line.clearance(g, h, gap: 0.0) < -0.008
    }

    func place(_ pose: JointPose) -> (g: [String: M], h: [String: V]) {
        let shape = Shape(body, pose, setup)
        func key(_ k: String, _ s: String = "r", _ other: Double = 0) -> Double { value(pose, k, s, other) }
        let sides = ["r", "l"]
        let trunk = pose.angles["trunk"] ?? 75
        let spots = ["r": spot("r", pose), "l": spot("l", pose)]

        // The feet's place: the planted ones only.
        func foot(_ s: String) -> V {
            let m = s == "r" ? 1.0 : -1.0
            return V(-m * key("footX", s, Self.stance * 100) / 100, 0, pivot.z)
        }
        let planted = ["r": 1 - min(1, max(0, key("footUp"))), "l": 1 - min(1, max(0, key("footUp", "l")))]
        var at = pivot
        if [.toes, .flat, .knees, .wallSoles].contains(setup.base) {
            var r = planted["r"]!, l = planted["l"]!
            if r < 1, l < 1 { (r, l) = (1, 1) } else if r < 1 { r = 0 } else if l < 1 { l = 0 }
            at = (foot("r") * r + foot("l") * l) * (1 / max(1e-6, r + l))
            // A body that has rolled to its side stands on the edge of its foot.
            at.z += 0.035 * abs(sin((pose.angles["roll"] ?? 0) * .pi / 180))
        }

        // How far each arm is from the length that its elbow bend gives it.
        let length = Dictionary(uniqueKeysWithValues: sides.map { (s: String) -> (String, Double) in
            let bend = key("elbowFlex", s), hand = spots[s]!.hand
            let closed = hand == .across || hand == .along
            return (s, closed && grips[s] != nil ? body.reach(s, grips[s]!, bend: max(3, bend)) : body.armSpan(s, bend: bend))
        })
        let rolls = abs(pose.angles["roll"] ?? 0) > 0.01
        let weight = Dictionary(uniqueKeysWithValues: sides.map { (s: String) -> (String, Double) in
            // A body that rolls to its side leaves the hand that comes up at once. If that arm still carried, the
            // shoulders would go down and forward past the other hand.
            let free = min(1, max(0, key("free", s))) * (rolls ? 4 : 1)
            return (s, (1 - min(1, free)) * key("drive", s, 1) * (1 - 0.99 * stepping(pose, s)))
        })
        let sway = key("sway") / 100
        let long = max(0.3, (shape.shoulder("r") - shape.pivot).length)
        let yaw = M.z(-asin(max(-0.6, min(0.6, sway / long))) * 180 / .pi)
        func turned(_ deg: Double) -> M { yaw * M.x(deg) }
        func miss(_ deg: Double, _ root: V) -> Double {
            let turn = turned(deg)
            var out = 0.0
            for s in sides where weight[s]! > 0 {
                let p = root + turn * (shape.shoulder(s) - shape.pivot)
                // The body is above its hands. A shoulder below them never counts as far enough.
                if setup.hand != .wall, p.z < spots[s]!.target.z { out -= weight[s]! * (length[s]! + spots[s]!.target.z - p.z); continue }
                out += weight[s]! * ((p - spots[s]!.target).length - length[s]!)
            }
            return out
        }

        var turn = trunk
        switch setup.base {
        case .hands, .wallHeels:
            // Only the hands: the shoulders are `lean` in front of the wrists.
            let lean = key("lean") / 100
            func root(_ deg: Double) -> V {
                let t = turned(deg)
                let r = t * (shape.shoulder("r") - shape.pivot), l = t * (shape.shoulder("l") - shape.pivot)
                let mid = (r + l) * 0.5, target = (spots["r"]!.target + spots["l"]!.target) * 0.5
                let dx = (r.x - l.x) / 2 - (spots["r"]!.target.x - spots["l"]!.target.x) / 2
                let reach = (length["r"]! + length["l"]!) / 2
                let up = max(0.0001, reach * reach - dx * dx - lean * lean).squareRoot()
                return V(-mid.x, target.y - lean - mid.y, target.z + up - mid.z)
            }
            if setup.base == .wallHeels, key("offWall") < 0.5 {
                // The heels stay on the wall.
                let heel = V(0, 0.062, -0.045)
                turn = Self.root(near: trunk) { deg in
                    let t = turned(deg)
                    let p = root(deg) + t * ((shape.h["foot.r"] ?? V(0, 0, 0)) - shape.pivot) + t * (shape.g["foot.r"] ?? .identity) * heel
                    return p.y - 0.004 - wallY
                }
            }
            at = root(turn)
        default:
            let hung = weight["r"]! + weight["l"]!
            let lie = min(1, max(0, key("lie")))
            if hung > 0.01 { turn = Self.root(near: trunk) { miss($0, at) } }
            if sway != 0, setup.hand == .palm {
                // The shoulders go over one hand. The other arm must still reach the floor: the
                // body goes down until it does, and the bent arm bends more.
                func short(_ deg: Double) -> Double {
                    let t = turned(deg)
                    return sides.filter { weight[$0]! > 0.99 }.map { (s: String) -> Double in
                        (at + t * (shape.shoulder(s) - shape.pivot) - spots[s]!.target).length - body.armSpan(s, bend: 2)
                    }.max() ?? 0
                }
                if short(turn) > 0.001 { turn = Self.root(near: turn, short) }
            }
            if lie > 0 || hung <= 0.01 {
                // Down on the floor: the chest touches it.
                let down = Self.root(near: 86) { (deg: Double) -> Double in
                    let t = turned(deg)
                    let g = ["thorax": t * (shape.g["thorax"] ?? .identity)]
                    let p = at + t * ((shape.h["thorax"] ?? V(0, 0, 0)) - shape.pivot)
                    return p.z + (g["thorax"]! * V(0.08, -0.15, 0.2)).z - 0.028
                }
                turn = hung > 0.01 ? turn + (down - turn) * lie : down
            }
        }

        let whole = turned(turn)
        var g = shape.g.mapValues { whole * $0 }
        var h = shape.h.mapValues { at + whole * ($0 - shape.pivot) }
        let root = h["pelvis"] ?? at
        legs(pose, planted, yaw, &g, h)
        h = body.place(g, root: root)
        for s in sides { arm(s, spots[s]!, pose, &g, h) }
        h = body.place(g, root: root)
        return (g, h)
    }

    /// Puts each planted foot on its own spot. A body that has rolled on its side keeps the
    /// foot as the keyframe has it.
    func legs(_ pose: JointPose, _ planted: [String: Double], _ yaw: M, _ g: inout [String: M], _ h: [String: V]) {
        guard [.toes, .flat, .wallSoles].contains(setup.base) else { return }
        let roll = min(1, abs(pose.angles["roll"] ?? 0) / 40)
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            let share = (planted[s] ?? 1) * (1 - roll)
            guard share > 0, let ankle = h["foot.\(s)"], let hip = h["femur.\(s)"], let knee = h["shin.\(s)"],
                  let rAnkle = body.head["foot.\(s)"], let rToe = body.head["toes.\(s)"] else { continue }
            let x = -m * value(pose, "footX", s, Self.stance * 100) / 100
            // The feet do not turn when the shoulders move to one side.
            var turn = body.part(from: .identity, to: yaw.t, share: share) * (g["foot.\(s)"] ?? .identity)
            var want: V
            if setup.base == .flat {
                turn = M.z(-m * 8)
                want = V(x, 0, pivot.z)
            } else if setup.base == .wallSoles {
                turn = Self.onWall
                want = V(x, 0, pivot.z) - turn * (rToe - rAnkle)
            } else {
                // The foot stands upright on its toes: no lean to the side.
                want = V(x, 0, pivot.z) - turn * (rToe - rAnkle)
                if value(pose, "sway", "r", 0) != 0 {
                    // Shoulders over one hand turn the hips a little. The heel moves over the toes,
                    // so the leg keeps the length that its knee bend gives.
                    let upright = turn, leg = (ankle - hip).length
                    func off(_ deg: Double) -> Double {
                        (V(x, 0, pivot.z) - M.x(deg) * upright * (rToe - rAnkle) - hip).length - leg
                    }
                    var tilt = 0.0
                    for _ in 0..<5 {
                        let slope = (off(tilt + 0.5) - off(tilt - 0.5))
                        guard abs(slope) > 1e-5 else { break }
                        tilt = max(-16, min(16, tilt - off(tilt) / slope))
                    }
                    turn = M.x(tilt) * upright
                    want = V(x, 0, pivot.z) - turn * (rToe - rAnkle)
                }
            }
            want = mix(ankle, want, share)
            if share < 1 { want.z = max(want.z + 0.12 * sin(.pi * share), pivot.z - (turn * (rToe - rAnkle)).z + 0.03 * sin(.pi * share)) }
            let line = (ankle - hip).unit
            var out = knee - hip
            out = out - line * out.dot(line)
            let front = (g["femur.\(s)"] ?? .identity) * Body3D.forward
            let old = g["toes.\(s)"] ?? turn
            let pole = out.length > 0.02 ? out.unit + front * 0.2 : front
            body.plant(s, ankle: want, foot: turn, pole: pole, &g, h)
            if share < 1, let pelvis = h["pelvis"] {
                // A moving knee that would touch the floor goes out to the side.
                for i in 1...10 {
                    guard let k = body.place(g, root: pelvis)["shin.\(s)"], k.z < 0.065 else { break }
                    let t = Double(i) / 10
                    body.plant(s, ankle: want, foot: turn, pole: pole.unit * (1 - t) + V(-m, 0, 0.5) * t, &g, h)
                }
            }
            if setup.base == .wallSoles { g["toes.\(s)"] = Self.onWall }
            if setup.base == .toes {
                g["toes.\(s)"] = body.part(from: old, to: M.x(ProneLine.toesTip), share: share)
            }
        }
    }

    /// One arm: on its place, free, or on the way between the two.
    func arm(_ s: String, _ spot: Spot, _ pose: JointPose, _ g: inout [String: M], _ h: [String: V]) {
        guard let press = presses[s], let grip = grips[s], let shoulder = h["humerus.\(s)"] else { return }
        let m = s == "r" ? 1.0 : -1.0
        let thorax = g["thorax"] ?? .identity
        let free = min(1, max(0, value(pose, "free", s, 0)))
        // The elbow: toward the feet, out by the keyframe's angle from the side, and a little up.
        let out = tan(min(80, max(0, value(pose, "shoulderAbd", s, 45))) * .pi / 180)
        let back = value(pose, "elbowUp", s, 35) / 100
        let along = value(pose, "elbowDown", s, 100) / 100
        let pole = thorax * V(-m * out, back, -along)
        let closed = spot.hand == .across || spot.hand == .along

        let before = g
        func down(_ g: inout [String: M]) {
            switch spot.hand {
            case .fist:
                let turn = Self.frameMap(grip, along: Self.fistLine, across: V(0, 1, 0))
                body.arm(s, wrist: spot.at, hand: turn, pole: pole, &g, h)
                for (bone, t) in grip.turns { g[bone] = turn * t }
            case .across, .along:
                body.hold(s, grip, at: spot.at, across: spot.axis, pole: pole, &g, h)
            default:
                body.press(s, press, at: spot.at, fingers: spot.fingers, normal: spot.normal, pole: pole, &g, h)
            }
        }
        if free < 1 { down(&g) }
        guard free > 0 else { return }
        let held = g, hWas = body.place(g, root: h["pelvis"] ?? shoulder)

        // The free hand: on the other shoulder, or as the keyframe has the arm.
        var loose = before
        if value(pose, "touch", s, 0) > 1.5, let loin = h["lumbar"], let pelvis = g["pelvis"] {
            // The back of the hand lies on the lower back.
            let at = loin + pelvis * V(-m * 0.06, Self.backOfLoin, 0.03)
            body.press(s, press, at: at, fingers: pelvis * V(m, 0, -0.35), normal: pelvis * V(0, -1, 0),
                       pole: thorax * V(-m, 0.5, -0.5), &loose, h)
        } else if value(pose, "touch", s, 0) > 0.5 {
            let other = h["humerus.\(s == "r" ? "l" : "r")"] ?? shoulder
            let at = other + thorax * V(-m * 0.05, -0.115, -0.03)
            body.press(s, press, at: at, fingers: thorax * V(m, 0, 0.35), normal: thorax * V(0, -1, 0),
                       pole: thorax * V(-m * 0.6, -1.4, -0.9), &loose, h)
        } else {
            let hand = loose["hand.\(s)"] ?? .identity
            for (bone, t) in closed ? grip.turns : press.turns { loose[bone] = hand * (closed ? t : body.part(from: .identity, to: t, share: 0.6)) }
        }
        if free >= 1 { g = loose; return }
        let hFree = body.place(loose, root: h["pelvis"] ?? shoulder)
        guard let a = hWas["hand.\(s)"], let b = hFree["hand.\(s)"], let ta = held["hand.\(s)"], let tb = loose["hand.\(s)"],
              let ea = hWas["ulna.\(s)"], let eb = hFree["ulna.\(s)"] else { return }
        if value(pose, "touch", s, 0) > 1.5 {
            // To the lower back: each joint turns, so the hand goes round the side of the body.
            var up = thorax * M.axis(V(0, 1, 0), m * 60 * sin(.pi * free * free)), upHeld = thorax, upLoose = thorax
            func turn(_ bone: String, _ parent: M, _ a: M, _ b: M) {
                guard let x = held[bone], let y = loose[bone] else { return }
                g[bone] = parent * body.part(from: a.t * x, to: b.t * y, share: free)
            }
            for bone in ["humerus", "ulna", "radius", "hand"].map({ "\($0).\(s)" }) {
                turn(bone, up, upHeld, upLoose)
                guard let x = held[bone], let y = loose[bone], let now = g[bone] else { return }
                if bone.hasPrefix("ulna") { for i in 1...3 { turn("fore\(i).\(s)", now, x, y) } }
                if bone.hasPrefix("hand") {
                    for f in 1...5 { for seg in ["a", "b", "c"] { turn("f\(f)\(seg).\(s)", now, x, y) } }
                }
                (up, upHeld, upLoose) = (now, x, y)
            }
            return
        }
        // Off the floor first, then across.
        let lift = spot.normal * (0.05 * sin(.pi * free))
        let turn = body.part(from: ta, to: tb, share: free)
        let way = mix(ea, eb, free) - shoulder
        body.arm(s, wrist: mix(a, b, free) + lift, hand: turn, pole: way, &g, h)
        for f in 1...5 {
            for seg in ["a", "b", "c"] {
                let bone = "f\(f)\(seg).\(s)"
                guard let x = held[bone], let y = loose[bone] else { continue }
                g[bone] = turn * body.part(from: ta.t * x, to: tb.t * y, share: free)
            }
        }
    }
}

extension Body3D {
    /// The hand of side `s` on its spread fingertips: the palm is off the floor and each finger
    /// slopes down to it.
    func tipHand(_ s: String) -> HandPress? {
        guard var hand = flatHand(s, spread: 1.9), let wrist = head["hand.\(s)"], let k3 = head["f3a.\(s)"] else { return nil }
        hand.wristLift = 0.088
        hand.knuckleLift = 0.062
        let along = hand.along, palm = hand.palm
        let tilt = asin((hand.wristLift - hand.knuckleLift) / (k3 - wrist).length)
        let down = (palm * cos(tilt) + along * sin(tilt)).unit
        for f in 1...5 {
            let names = ["a", "b", "c"].map { "f\(f)\($0).\(s)" }
            guard let p0 = head[names[0]], let p1 = head[names[1]], let p2 = head[names[2]], let p3 = tail[names[2]] else { continue }
            let d = p0 - wrist
            let high = hand.wristLift - d.dot(palm) * cos(tilt) - d.dot(along) * sin(tilt)
            let bones = [p1 - p0, p2 - p1, p3 - p2]
            let long = bones.reduce(0.0) { $0 + $1.length }
            // A straight finger from its knuckle to the floor, the last bone a little bent back.
            let slope = asin(min(0.95, max(0.05, (high - 0.007) / long)))
            for (i, rest) in bones.enumerated() {
                var heading = rest - down * rest.dot(down)
                heading = heading + hand.across * (heading.dot(hand.across) * (f == 1 ? 0 : 0.9))
                heading = heading.unit
                let a = slope + (i == 0 ? 0.12 : i == 2 ? -0.2 : 0)
                hand.turns[names[i]] = Self.frameMap(rest, palm, to: heading * cos(a) + down * sin(a), down * cos(a) - heading * sin(a))
            }
        }
        return hand
    }
}

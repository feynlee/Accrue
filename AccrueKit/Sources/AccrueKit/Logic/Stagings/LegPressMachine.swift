import Foundation

/// A leg press of the leg press family. The back lies on a pad, the hips stay in the seat, and the
/// legs push a foot plate away. The knee angle of the keyframes says how far the plate is. The
/// plate then moves only the way its machine lets it: straight along two rails (a sled), or on the
/// arc of a pair of equal arms that turn on fixed axles and keep the plate at one angle (a lever).
///
/// The same legs also press a Smith bar from the floor, and a band held in the hands.
///
/// Extra pose keys: `footOff` and `footOffL` (0 to 1) take a foot off the plate to its rest.
struct LegPressStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Drive: Sendable { case rails, lever, smith, band }
    enum Load: Sendable { case plates, stack }

    /// Which press this is, and where the feet stand on it.
    struct Setup: Sendable {
        var drive = Drive.rails
        var load = Load.plates
        /// How steeply the push goes up from level, in degrees.
        var rise = 45.0
        /// How far the back pad lies back from upright. The angle between the pad and the push is
        /// 90 + recline - rise: 115 degrees for a sled and a seated press.
        var recline = 70.0
        var hipHeight = 0.5
        /// Each ankle from the middle of the body, the turn-out of the toes, and how far the ankle
        /// is above the line of the hips on the plate.
        var stance = 0.17, turnout = 12.0, high = 0.11
        /// Only the right leg presses.
        var single = false
        /// Each leg has a plate and a lever of its own.
        var split = false
        /// The resting foot stands on the floor in front of the seat (a level press), or on a step
        /// of the frame.
        var restsOnFloor = false
        /// The frame has a step for the foot that does not press.
        var steps = false
        /// How much farther out than the toes the knees are pushed, in degrees: a wide stance needs it.
        var kneesOut = 0.0
        /// How far the middle of the plate is above the middle of a foot at hip height, toward the toes.
        /// The feet stand on the lower half, so that there is room to put them higher.
        var plateUp = 0.14
        /// From the ankle joint to the sole.
        var sole = 0.075
        /// A Smith bar lets the foot tilt round it: the tilt with the knees bent most.
        var tilt = 0.0
    }

    /// The plate of a big press holds the whole foot, also with the feet high, low or wide.
    static let plate = (wide: 0.78, tall: 0.5, thick: 0.03)
    static let railX = 0.45, railDrop = 0.36, gripRadius = 0.015
    /// The lever: the length of each arm between its axles, how far behind the plate the first
    /// arm hangs, and the space between the first and the second arm.
    static let arm = 0.74, armBehind = 0.16, armSpace = 0.24
    static let sides: [(String, Double)] = [("r", 1.0), ("l", -1.0)]

    let body: Body3D
    let setup: Setup
    let rest: MachineRest
    let grips: [String: HandGrip]
    /// The way the feet push, and up the plate from heel to toe.
    let push: V, toes: V
    /// Each foot flat on the plate, and its ankle and ball with the plate drawn up to the hips.
    let flat: [String: M]
    let ankles: [String: V]
    let handles: [String: V]
    /// Good form at each knee angle: what the other joints do there.
    let form: [JointPose]
    /// The plate's nearest and farthest place along the push.
    let near: Double, far: Double
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let setup = Self.setup(for: guide) else { return nil }
        self.init(guide, body, setup: setup)
    }

    init?(_ guide: HowToGuide, _ body: Body3D, setup: Setup) {
        guard let r = body.grip("r", radius: Self.gripRadius), let l = body.grip("l", radius: Self.gripRadius)
        else { return nil }
        self.body = body
        self.setup = setup
        grips = ["r": r, "l": l]
        let hip = V(0, 0, setup.hipHeight)
        let rest = MachineRest(body, hip: hip, lean: setup.recline)
        self.rest = rest
        let a: Double = setup.rise * .pi / 180
        let push = V(0, -cos(a), sin(a)), toes = V(0, sin(a), cos(a))
        self.push = push
        self.toes = toes

        var flat: [String: M] = [:], ankles: [String: V] = [:], handles: [String: V] = [:]
        for (s, m) in Self.sides {
            guard let ankle = body.head["foot.\(s)"], let tip = body.tail["toes.\(s)"] else { return nil }
            // The foot already points a little outward at rest.
            let heading: Double = atan2(-m * (tip.x - ankle.x), -(tip.y - ankle.y)) * 180 / .pi
            flat[s] = M.x(-(90 + setup.rise)) * M.z(-m * (setup.turnout - heading))
            ankles[s] = hip + V(-m * setup.stance, 0, 0) + toes * setup.high
            // A grip beside each hip, square to the back pad: the arm lies along the trunk, so the wrist is straight.
            handles[s] = hip + V(-m * 0.29, 0, 0) + push * 0.03 - toes * 0.02
        }
        self.flat = flat
        self.ankles = ankles
        self.handles = handles
        form = guide.keyframes.map(\.pose).sorted { ($0.angles["kneeFlex"] ?? 0) < ($1.angles["kneeFlex"] ?? 0) }

        // The machine is as long as the legs: found from the loop.
        let bends: [Double] = guide.keyframes.flatMap { k -> [Double] in
            let right = k.pose.angles["kneeFlex"] ?? 0
            return setup.split ? [right, k.pose.angles["kneeFlexL"] ?? right] : [right]
        }
        let hips = rest.settle(JointPose()).h
        func reach(_ bend: Double) -> Double {
            guard let h = hips["femur.r"], let from = ankles["r"] else { return 0.7 }
            return Self.travel(body, hip: h, from: from, push: push, bend: bend)
        }
        far = reach(bends.min() ?? 10)
        near = reach(bends.max() ?? 90)
        switch setup.drive {
        case .rails, .lever: kinds = [.machine]
        case .smith: kinds = [.smith]
        case .band: kinds = [.band]
        }
        fixed = Self.frame(setup, rest: rest, push: push, toes: toes, handles: handles, near: near, far: far)
    }

    // MARK: Which press

    /// The press that the subtype names, or nil for one this machine does not show honestly.
    static func setup(for guide: HowToGuide) -> Setup? {
        guard guide.familyID == "leg-press" else { return nil }
        var setup = Setup()
        switch guide.subtypeID {
        case nil, "sled", "sled-wide", "sled-narrow", "sled-high", "sled-single", "sled-negative":
            // The family's own motion is the 45 degree sled. A name that no subtype takes is
            // not staged.
            if guide.subtypeID == nil { return nil }
        case "seated", "seated-single":
            setup.drive = .lever
            setup.load = .stack
            (setup.rise, setup.recline, setup.hipHeight) = (0, 25, 0.56)
            setup.restsOnFloor = true
        case "alternate":
            setup.drive = .lever
            (setup.rise, setup.recline, setup.hipHeight) = (0, 25, 0.56)
            setup.split = true
        case "angled", "angled-single":
            setup.drive = .lever
        case "vertical":
            (setup.rise, setup.recline, setup.hipHeight, setup.high) = (90, 90, 0.36, 0)
            (setup.kneesOut, setup.plateUp) = (8, 0.05)
        case "smith":
            setup.drive = .smith
            (setup.rise, setup.recline, setup.hipHeight) = (90, 90, MachineFit.back + 0.008)
            (setup.high, setup.tilt) = (-0.12, -20)
        case "band":
            setup.drive = .band
            (setup.rise, setup.recline, setup.hipHeight) = (45, 90, MachineFit.back + 0.008)
        default: return nil
        }
        setup.single = guide.subtypeID?.hasSuffix("-single") ?? false
        if setup.single { setup.stance = 0.12 }
        setup.steps = (setup.single && !setup.restsOnFloor) || guide.subtypeID == "sled-negative"
        if guide.subtypeID == "sled-wide" { (setup.stance, setup.turnout, setup.kneesOut) = (0.27, 30, 12) }
        if guide.subtypeID == "sled-narrow" { (setup.stance, setup.turnout) = (0.12, 6) }
        if guide.subtypeID == "sled-high" { (setup.stance, setup.turnout, setup.high, setup.kneesOut) = (0.25, 25, 0.2, 8) }
        // The variations: the feet higher or lower on the plate.
        if guide.variationID?.hasSuffix("feet-high") == true { setup.high = 0.19 }
        if guide.variationID?.hasSuffix("feet-low") == true { setup.high = 0.05 }
        return setup
    }

    // MARK: The legs

    /// How far along `push` an ankle that starts at `from` is, with the knee bent by `bend`.
    static func travel(_ body: Body3D, hip: V, from: V, push: V, bend: Double) -> Double {
        guard let rHip = body.head["femur.r"], let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"] else { return 0 }
        let leg = Body3D.span((rKnee - rHip).length, (rAnkle - rKnee).length, bend: max(1, bend))
        let o = from - hip
        let along: Double = o.dot(push)
        let across: Double = o.dot(o) - along * along
        return -along + max(0, leg * leg - across).squareRoot()
    }

    /// How far the plate drops from the straight line of the push when the arms of a lever are
    /// not square to it. A sled has no drop.
    func drop(_ travel: Double) -> Double {
        guard setup.drive == .lever else { return 0 }
        let s: Double = travel - (near + far) / 2
        return Self.arm - max(0, Self.arm * Self.arm - s * s).squareRoot()
    }

    /// The other joint's angle in good form at this knee angle.
    func good(_ key: String, _ pose: JointPose) -> Double {
        let bend = pose.angles["kneeFlex"] ?? 0
        guard let first = form.first, let last = form.last else { return 0 }
        func value(_ p: JointPose, _ k: String) -> Double { p.angles[k] ?? 0 }
        if bend <= value(first, "kneeFlex") { return value(first, key) }
        for (a, b) in zip(form, form.dropFirst()) {
            let x = value(a, "kneeFlex"), y = value(b, "kneeFlex")
            if bend <= y { return y - x < 0.01 ? value(b, key) : value(a, key) + (value(b, key) - value(a, key)) * (bend - x) / (y - x) }
        }
        return value(last, key)
    }

    /// How far a joint is from good form, in degrees: a mistake.
    func off(_ key: String, _ pose: JointPose) -> Double { (pose.angles[key] ?? 0) - good(key, pose) }

    /// A foot on the plate with its heel up by `heel` degrees: its turn, and the ankle's move.
    func foot(_ s: String, heel: Double, tilt: Double) -> (turn: M, move: V) {
        guard let flat = flat[s], let ankle = body.head["foot.\(s)"], let ball = body.head["toes.\(s)"],
              let tip = body.tail["toes.\(s)"] else { return (.identity, V(0, 0, 0)) }
        // A Smith bar is under the middle of the foot, and the foot turns round it.
        if tilt != 0 {
            let middle = V((ankle.x + ball.x) / 2, (ankle.y + ball.y) / 2, tip.z - 0.01)
            let turn = M.x(-tilt) * flat
            return (turn, flat * (middle - ankle) - turn * (middle - ankle))
        }
        let along = flat * (tip - ball)
        let turn = M.axis((push * -1).cross(along), heel) * flat
        return (turn, turn * (ankle - ball) - flat * (ankle - ball))
    }

    /// Where a foot that does not press is: its ankle and its turn.
    func resting(_ s: String, _ m: Double, hip: V) -> (ankle: V, turn: M) {
        if setup.restsOnFloor {
            return (V(-m * 0.15, rest.hip.y - 0.38, body.ankleHeight), .identity)
        }
        return (Self.step(m, hip: rest.hip, push: push, toes: toes), Self.stepTurn)
    }

    /// The ankle of a foot that rests on the step of the frame, below the lowest place of the plate.
    static func step(_ m: Double, hip: V, push: V, toes: V) -> V {
        hip + V(-m * 0.15, 0, 0) + push * 0.33 - toes * 0.37
    }

    /// The step is level, with its far edge a little higher.
    static let stepTurn = M.x(-20)

    /// The posed body, and how far each foot's plate is along the push.
    func solve(_ pose: JointPose) -> (frame: BodyFrame, travel: [String: Double], hands: [String: V]) {
        if setup.drive == .band { return banded(pose) }
        var (g, h) = rest.settle(pose)
        let root = h["pelvis"] ?? rest.hip
        let bend = pose.angles["kneeFlex"] ?? 0
        let most = form.last?.angles["kneeFlex"] ?? 90
        let tilt: Double = setup.drive == .smith ? setup.tilt * min(1, max(0, bend / max(1, most))) : 0
        let heel: Double = setup.drive == .smith ? 0 : min(30, max(0, -off("ankleDorsi", pose) - 3))
        // Knees go over the toes; knees that fall in point inside them. In an alternate press only the leg that
        // presses can fall in: the other one waits, with its knee over its foot.
        let caved: Double = off("hipAbd", pose) + off("hipRot", pose)
        let least: Double = min(bend, pose.angles["kneeFlexL"] ?? bend)
        func turn(_ s: String) -> Double {
            let own: Double = s == "l" ? pose.angles["kneeFlexL"] ?? bend : bend
            let waits = setup.split && own > least + 1
            return min(60, max(-30, setup.turnout + setup.kneesOut + (waits ? 0 : caved))) * .pi / 180
        }
        var travel: [String: Double] = [:]
        let offRight: Double = setup.single ? 0 : pose.angles["footOff"] ?? 0
        let offLeft: Double = setup.single ? 1 : pose.angles["footOffL"] ?? 0
        let away: [String: Double] = ["r": offRight, "l": offLeft]
        for (s, _) in Self.sides {
            guard let hip = h["femur.\(s)"], let from = ankles[s] else { continue }
            let own = s == "l" ? pose.angles["kneeFlexL"] ?? bend : bend
            let start = from + foot(s, heel: heel, tilt: tilt).move
            var t = Self.travel(body, hip: hip, from: start, push: push, bend: own)
            for _ in 0..<4 where setup.drive == .lever {
                t = Self.travel(body, hip: hip, from: start - toes * drop(t), push: push, bend: own)
            }
            travel[s] = t
        }
        // One plate for both feet: the leg that presses says where it is.
        if !setup.split {
            let lead = (away["r"] ?? 0) > (away["l"] ?? 0) ? "l" : "r"
            travel = ["r": travel[lead] ?? 0, "l": travel[lead] ?? 0]
        }
        for (s, m) in Self.sides {
            guard let from = ankles[s], let hip = h["femur.\(s)"] else { continue }
            let t = travel[s] ?? 0, up = away[s] ?? 0
            let f = foot(s, heel: heel, tilt: tilt)
            let k = turn(s)
            var ankle = from + f.move + push * t - toes * drop(t)
            var turned = f.turn
            var pole = toes * cos(k) + V(-m * sin(k), 0, 0)
            if up > 0 {
                let other = resting(s, m, hip: hip)
                ankle = mix(ankle, other.ankle, up)
                if up >= 1 { turned = other.turn } else {
                    turned = Body3D.frameMap(V(0, -1, 0), V(0, 0, 1),
                                             to: mix(f.turn * V(0, -1, 0), other.turn * V(0, -1, 0), up),
                                             mix(f.turn * V(0, 0, 1), other.turn * V(0, 0, 1), up))
                }
                pole = mix(pole, toes + push * 0.5 + V(-m * 0.1, 0, 0), up)
            }
            body.plant(s, ankle: ankle, foot: turned, pole: pole, &g, h)
            // The toes stay flat on the plate when the heel comes up.
            if heel > 0, up == 0, let flat = flat[s] { g["toes.\(s)"] = flat }
        }
        h = body.place(g, root: root)
        for (s, m) in Self.sides {
            guard let grip = grips[s], let at = handles[s] else { continue }
            if setup.drive == .smith { continue }
            body.hold(s, grip, at: at, across: rest.out * -1, pole: V(-m * 0.5, 1, -0.6), &g, h)
        }
        h = body.place(g, root: root)
        if setup.drive == .smith { FloorSupine(body).layHead(&g, &h, nod: 0, held: 0) }
        return (body.made(g, h, floor: 0), travel, [:])
    }

    /// Lying on the floor with a band from the hands round both soles: the keyframes give the legs.
    func banded(_ pose: JointPose) -> (frame: BodyFrame, travel: [String: Double], hands: [String: V]) {
        // A lower back that arches: the hips and the shoulders stay on the floor, the part between lifts.
        let arch: Double = max(0, -(pose.angles["lumbar"] ?? 0))
        var (g, h) = rest.settle(pose, forward: -arch * 0.46, shift: V(0, 0, arch * 0.0035))
        let root = h["pelvis"] ?? rest.hip
        var hands: [String: V] = [:]
        for (s, m) in Self.sides {
            guard let grip = grips[s], let shoulder = h["humerus.\(s)"] else { continue }
            // The fists stay beside the upper chest; the elbows stay on the floor.
            let at = shoulder + V(-m * 0.06, -0.13, 0.2)
            hands[s] = at
            body.hold(s, grip, at: at, across: V(0, -1, -0.25).unit, pole: V(-m * 1.0, -0.3, -0.52 + arch * 0.02), &g, h)
        }
        h = body.place(g, root: root)
        FloorSupine(body).layHead(&g, &h, nod: 0, held: 0)
        return (body.made(g, h, floor: 0), [:], hands)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, travel, hands) = solve(pose)
        switch setup.drive {
        case .band: return (frame, band(frame, hands: hands))
        case .smith: return (frame, bar(travel["r"] ?? near))
        case .rails: return (frame, carriage(travel["r"] ?? near))
        case .lever:
            guard setup.split else { return (frame, lever(0, travel["r"] ?? near)) }
            return (frame, lever(-1, travel["r"] ?? near) + lever(1, travel["l"] ?? near))
        }
    }

    // MARK: What moves

    /// The sole is this far from the ankle joint, along the push.
    var sole: Double { body.ankleHeight }

    /// The middle of the plate's face. The plate reaches from below the heels to above the toes.
    static func face(_ setup: Setup, hip: V, push: V, toes: V, sole: Double, travel: Double, drop: Double) -> V {
        hip + push * (travel + sole) + toes * (0.055 - drop)
    }

    func face(_ travel: Double) -> V {
        Self.face(setup, hip: rest.hip, push: push, toes: toes, sole: sole, travel: travel, drop: drop(travel))
    }

    /// The sled: the plate, the sleeves on the two rails, and the weights on a horn at each side.
    func carriage(_ travel: Double) -> [PropPiece] {
        let face = face(travel), size = Self.plate
        var p = [Plan.box(face + toes * setup.plateUp + push * (size.thick / 2), (size.wide, size.tall, size.thick), z: push, .dark)]
        let back = face + push * (size.thick + 0.025)
        // The two braces behind the plate, near its lower and its upper edge.
        let low: Double = setup.plateUp - 0.19, high: Double = setup.plateUp + 0.15
        for up in [low, high] { p.append(Plan.box(back + toes * up, (size.wide - 0.06, 0.06, 0.05), z: push, .metal)) }
        let foot = (face - rest.hip).dot(toes) + Self.railDrop
        let axis = V(1, 0, 0)
        for m in [-1.0, 1.0] {
            let x = V(m * Self.railX, 0, 0)
            let sleeve = face - toes * foot + push * 0.12 + x
            p.append(Plan.rod(sleeve - push * 0.13, sleeve + push * 0.13, 0.038, .dark))
            let hold = back + V(m * (size.wide / 2 - 0.05), 0, 0)
            p.append(Plan.rod(sleeve - push * 0.08, hold + toes * low, 0.022, .metal))
            p.append(Plan.rod(sleeve + push * 0.1, hold + toes * high, 0.022, .metal))
            // The horn stands out to the side, behind the plate.
            let horn = sleeve + push * 0.2 - toes * 0.02
            p.append(Plan.rod(sleeve + push * 0.1, horn, 0.024, .metal))
            p.append(Plan.rod(horn, horn + axis * (m * 0.3), 0.024, .metal))
            for i in 0..<2 {
                let out: Double = 0.1 + 0.06 * Double(i)
                p.append(Plan.disc(horn + axis * (m * out), axis: axis, radius: 0.18, thickness: 0.05, .plate))
            }
        }
        return p
    }

    /// The fixed axles of the lever's two arms on this side: each arm stands square to the push
    /// when the plate is halfway.
    static func axles(_ setup: Setup, hip: V, push: V, toes: V, sole: Double, near: Double, far: Double) -> [V] {
        let middle = face(setup, hip: hip, push: push, toes: toes, sole: sole, travel: (near + far) / 2, drop: 0)
        // A level press has its axles just above the floor. The arms of an angled one hang from the
        // plate's middle.
        let up: Double = setup.rise < 1 ? arm + 0.13 - middle.z : 0.05
        let first = middle + push * armBehind + toes * (up - arm)
        return [first, first + push * armSpace]
    }

    /// The lever that carries the plate: two equal arms on two fixed axles, joined by a bar behind
    /// the plate, so that the plate keeps its angle. `side` -1 or 1 is one leg's own half.
    func lever(_ side: Double, _ travel: Double) -> [PropPiece] {
        let face = face(travel), size = Self.plate
        let wide: Double = side == 0 ? size.wide : 0.33
        let x = V(side * 0.18, 0, 0)
        var p = [Plan.box(face + x + toes * setup.plateUp + push * (size.thick / 2), (wide, size.tall, size.thick), z: push, .dark)]
        let axles = Self.axles(setup, hip: rest.hip, push: push, toes: toes, sole: sole, near: near, far: far)
        let s: Double = travel - (near + far) / 2
        let swing = push * s + toes * max(0, Self.arm * Self.arm - s * s).squareRoot()
        let across = V(1, 0, 0)
        let bars: [Double] = side == 0 ? [-0.22, 0.22] : [side * 0.24]
        for at in bars {
            let tops = axles.map { $0 + swing + V(at, 0, 0) }
            for (axle, top) in zip(axles, tops) { p.append(Plan.rod(axle + V(at, 0, 0), top, 0.024, .metal)) }
            // The bar that joins the arms, and the plate's bracket on it.
            p.append(Plan.rod(tops[0] - push * 0.05, tops[1], 0.026, .metal))
            let bracket = V(at, face.y, face.z) + push * (size.thick + 0.02)
            let height: Double = (tops[0] - bracket).dot(toes)
            p.append(Plan.rod(bracket + toes * (setup.plateUp - 0.2), bracket + toes * max(setup.plateUp + 0.2, height), 0.022, .metal))
            p.append(Plan.rod(bracket + toes * height, tops[0], 0.024, .metal))
        }
        // The weight is on a crank that is rigid with the first arm.
        let u = swing.unit
        if setup.load == .plates {
            // Toward the user, outside the seat: it goes up as the plate goes away.
            let crank = (u.cross(across) * -1).dot(push) < 0 ? u.cross(across) * -1 : u.cross(across)
            for m in side == 0 ? [-1.0, 1.0] : [side] {
                let root = axles[0] + V(m * 0.5, 0, 0)
                let end = root + crank * 0.36 + u * 0.1
                p.append(Plan.rod(axles[0] + V(m * 0.22, 0, 0), root, 0.026, .metal))
                p.append(Plan.rod(root, end, 0.026, .metal))
                p.append(Plan.rod(end, end + V(m * 0.24, 0, 0), 0.024, .metal))
                for i in 0..<2 {
                    let out: Double = 0.07 + 0.055 * Double(i)
                    p.append(Plan.disc(end + V(m * out, 0, 0), axis: across, radius: 0.17, thickness: 0.045, .plate))
                }
            }
        } else {
            p += stack(axle: axles[1], swing: u, travel: travel)
        }
        return p
    }

    /// The weight stack beyond the plate. A crank on the second arm goes down as the plate goes
    /// away and pulls the cable, which goes over a pulley and lifts the plates.
    static func tower(_ axle: V) -> (pulley: V, y: Double, height: Double) {
        (V(0, axle.y - 0.3, 1.3), axle.y - 0.36, 1.4)
    }

    func crank(_ axle: V, _ swing: V) -> V {
        let away = V(0, -swing.z, swing.y)
        return axle + away * 0.3 + swing * 0.12
    }

    func stack(axle: V, swing: V, travel: Double) -> [PropPiece] {
        let tower = Self.tower(axle)
        let end = crank(axle, swing)
        let s: Double = near - (near + far) / 2
        let first = (push * s + toes * (Self.arm * Self.arm - s * s).squareRoot()).unit
        let rise: Double = max(0, (tower.pulley - end).length - (tower.pulley - crank(axle, first)).length)
        let low = 0.37 + rise
        return [Plan.rod(axle + V(-0.22, 0, 0), axle + V(0.22, 0, 0), 0.024, .metal),
                Plan.rod(axle, end, 0.024, .metal),
                Plan.rod(end, tower.pulley + V(0, 0.03, 0), 0.004, .cable),
                Plan.box(V(0, tower.y - 0.06, low + 0.09), (0.26, 0.1, 0.18), .plate),
                Plan.rod(V(0, tower.y - 0.06, low + 0.18), V(0, tower.y - 0.06, tower.pulley.z), 0.004, .cable)]
    }

    /// The Smith bar across the middle of both soles.
    func bar(_ travel: Double) -> [PropPiece] {
        let at = barLine + push * travel
        var p = [Plan.rod(at - V(0.95, 0, 0), at + V(0.95, 0, 0), 0.014, .metal)]
        for m in [-1.0, 1.0] {
            p.append(Plan.rod(at + V(m * 0.6, 0, -0.07), at + V(m * 0.6, 0, 0.07), 0.035, .dark))
            p.append(Plan.rod(at + V(m * 0.68, 0, 0), at + V(m * 0.95, 0, 0), 0.025, .metal))
            for i in 0..<2 { p.append(Plan.disc(at + V(m * (0.74 + 0.06 * Double(i)), 0, 0), axis: V(1, 0, 0), radius: 0.15, thickness: 0.05, .plate)) }
        }
        return p
    }

    /// The bar's middle with no travel: under the middle of the soles, its skin on them.
    var barLine: V {
        guard let ankle = ankles["r"], let flat = flat["r"], let a = body.head["foot.r"], let b = body.head["toes.r"],
              let tip = body.tail["toes.r"] else { return rest.hip }
        let middle = flat * (V((a.x + b.x) / 2, (a.y + b.y) / 2, tip.z - 0.01) - a)
        let at = ankle + middle + push * 0.014
        return V(0, at.y, at.z)
    }

    /// The band: from each fist to the outside of the foot on its side, and across both soles.
    func band(_ frame: BodyFrame, hands: [String: V]) -> [PropPiece] {
        var ends: [String: V] = [:]
        for (s, m) in Self.sides {
            guard let q = frame.rotations["foot.\(s)"], let at = frame.heads["foot.\(s)"], let ankle = body.head["foot.\(s)"],
                  let ball = body.head["toes.\(s)"], let tip = body.tail["toes.\(s)"] else { continue }
            let middle = V(ankle.x - m * 0.045, (ankle.y + ball.y) / 2, tip.z - 0.018)
            ends[s] = V(at) + M(q) * (middle - ankle)
        }
        guard let r = ends["r"], let l = ends["l"], let hr = hands["r"], let hl = hands["l"] else { return [] }
        var p = [Plan.rod(r, l, 0.008, .accent)]
        for (hand, foot) in [(hr, r), (hl, l)] {
            p.append(Plan.rod(hand, foot, 0.007, .accent))
            p.append(Plan.ball(foot, 0.009, .accent))
            let d = (foot - hand).unit
            p.append(Plan.rod(hand - d * 0.03, hand + d * 0.03, 0.012, .accent))
        }
        return p
    }

    // MARK: What stands still

    static func frame(_ setup: Setup, rest: MachineRest, push: V, toes: V, handles: [String: V], near: Double,
                      far: Double) -> [PropPiece] {
        var p: [PropPiece] = []
        let hip = rest.hip
        if setup.drive == .band { return p }
        if setup.drive == .smith { return smith(rest: rest, y: hip.y + setup.high + 0.05, near: near, far: far) }
        // The back pad, a rest for the head, and the seat along the push.
        p.append(rest.backPad(from: -0.12, to: 0.64))
        p.append(rest.backPad(from: 0.66, to: 0.88, width: 0.26, thick: 0.07 + MachineFit.back - MachineFit.head,
                              proud: MachineFit.back - MachineFit.head))
        let lying = setup.rise > 80
        // The buttocks sink about 2 cm into the seat.
        let seat = hip - toes * (MachineFit.seat + 0.025 + 0.035) + push * 0.05
        if !lying { p.append(Plan.box(seat, (0.4, 0.3, 0.07), z: toes, .pad)) }
        // A spine under the pads, on posts that stand on two runners.
        let low = rest.behind(-0.06, 0.1), high = rest.behind(0.6, 0.1)
        p.append(Plan.box((low + high) * 0.5, (0.08, (high - low).length + 0.1, 0.06), z: rest.out, .metal))
        let under = lying ? low : seat - toes * 0.065
        if !lying { p.append(Plan.box(under, (0.08, 0.26, 0.06), z: toes, .metal)) }
        for at in [high, under] where at.z > 0.1 { p.append(Plan.box(V(0, at.y, at.z / 2), (0.07, 0.07, at.z), .metal)) }

        let back = max(high.y, under.y) + 0.08
        var front = 0.0
        if setup.drive == .rails {
            // The two rails, straight and parallel to the push, each on a post at both ends.
            let base = hip - toes * railDrop
            let from: Double = near - 0.2, to: Double = far + 0.5
            var tops: [V] = []
            for x in [-railX, railX] {
                let a = base + push * from + V(x, 0, 0), b = base + push * to + V(x, 0, 0)
                p.append(Plan.rod(a, b, 0.025, .metal))
                tops.append(b)
                for end in lying ? [a] : [a, b] { p.append(Plan.rod(V(x, end.y, 0.03), end, 0.028, .metal)) }
                // The safety stop on the rail, just below the lowest place of the sled.
                p.append(Plan.rod(a + push * 0.08, a + push * 0.12, 0.042, .dark))
                front = b.y
            }
            p.append(Plan.rod(tops[0], tops[1], 0.025, .metal))
        } else {
            let sole = 0.075
            let axles = axles(setup, hip: hip, push: push, toes: toes, sole: sole, near: near, far: far)
            // Each axle has a bearing on a post of the frame.
            for axle in axles {
                p.append(Plan.rod(axle - V(0.3, 0, 0), axle + V(0.3, 0, 0), 0.02, .dark))
                for x in [-0.3, 0.3] { p.append(Plan.box(V(x, axle.y, axle.z / 2), (0.05, 0.07, axle.z), .metal)) }
            }
            front = (axles.map(\.y).min() ?? 0) - 0.1
            if setup.load == .stack {
                let tower = tower(axles[1])
                front = tower.y - 0.1
                for x in [-0.2, 0.2] { p.append(Plan.box(V(x, tower.y - 0.06, tower.height / 2), (0.05, 0.07, tower.height), .metal)) }
                p.append(Plan.box(V(0, tower.y - 0.06, tower.height - 0.025), (0.44, 0.08, 0.05), .metal))
                p.append(Plan.disc(tower.pulley + V(0, -0.03, 0), axis: V(1, 0, 0), radius: 0.055, thickness: 0.025, .dark))
                p.append(Plan.box(V(0, tower.y - 0.06, 0.21), (0.26, 0.1, 0.32), .plate))
                for x in [-0.09, 0.09] { p.append(Plan.rod(V(x, tower.y - 0.06, 0.05), V(x, tower.y - 0.06, tower.height - 0.05), 0.009, .metal)) }
            }
        }
        // The runners on the floor, and the cross bars that join everything.
        let wide = setup.drive == .rails ? railX : 0.3
        for x in [-wide, wide] { p.append(Plan.box(V(x, (back + front) / 2, 0.025), (0.07, back - front, 0.05), .metal)) }
        for y in [high.y, under.y, front + 0.035] { p.append(Plan.box(V(0, y, 0.025), (2 * wide, 0.07, 0.05), .metal)) }

        // The step for the foot that does not press, on an arm from the frame under the seat.
        if setup.steps {
            for m in setup.single ? [-1.0] : [-1.0, 1.0] {
                let tread = step(m, hip: hip, push: push, toes: toes) + stepTurn * V(0, -0.055, -setup.sole - 0.015)
                p.append(Plan.box(tread, (0.15, 0.27, 0.03), z: stepTurn * V(0, 0, 1), .dark))
                p.append(Plan.rod(tread, V(tread.x, tread.y, 0.04), 0.02, .metal))
            }
        }

        // A grip beside each hip to hold on to, on a rod from the side of the back pad.
        for (s, m) in sides {
            guard let at = handles[s] else { continue }
            p.append(Plan.rod(at - rest.out * 0.065, at + rest.out * 0.065, gripRadius, .dark))
            let depth: Double = (at - rest.hip).dot(rest.out) + MachineFit.back + 0.035
            let foot = at - rest.out * depth
            p.append(Plan.rod(at - rest.out * 0.065, foot, 0.012, .metal))
            p.append(Plan.rod(foot, V(-m * 0.1, foot.y, foot.z), 0.012, .metal))
        }
        return p
    }

    /// A Smith rack over a body that lies on the floor: two upright rails, and the safety stops.
    static func smith(rest: MachineRest, y: Double, near: Double, far: Double) -> [PropPiece] {
        var p: [PropPiece] = []
        for x in [-0.6, 0.6] {
            p.append(Plan.rod(V(x, y, 0.05), V(x, y, 2.05), 0.02, .metal))
            p.append(Plan.box(V(x, y + 0.12, 1.05), (0.06, 0.06, 2.1), .metal))
            p.append(Plan.box(V(x, y + 0.05, 0.025), (0.08, 1.2, 0.05), .metal))
            p.append(Plan.box(V(x, y + 0.06, 2.07), (0.06, 0.18, 0.05), .metal))
            p.append(Plan.box(V(x, y - 0.01, rest.hip.z + near - 0.03), (0.09, 0.12, 0.04), .dark))
        }
        p.append(Plan.box(V(0, y + 0.12, 2.07), (1.2, 0.06, 0.05), .metal))
        return p
    }
}

import Foundation

/// A calf machine that another staging draws. That staging tilts the foot against its plate. Here
/// the keyframes give the angle at the ankle joint, so the tilt is corrected until the ankle of the
/// posed body has the angle that the keyframes state.
struct CalfMachineStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    let body: Body3D
    let inner: any BodyStaging
    var kinds: [PropKind] { inner.kinds }
    var fixed: [PropPiece] { inner.fixed }

    /// The name and the old subtype that the shared machine stagings know each machine by.
    static let known: [String: (name: String, subtype: String?)] = [
        "seated-machine": ("lever seated calf raise", "seated"),
        "seated-machine-single": ("lever seated one leg calf raise", "seated"),
        "standing-machine": ("lever standing calf raise", nil),
        "donkey-machine": ("lever donkey calf raise", "donkey"),
        "press-sled": ("sled 45 calf press", nil),
        "press-sled-single": ("sled one leg calf press on leg press", nil),
        "press-seated": ("lever seated calf press", "seated"),
        "press-seated-single": ("lever seated single calf press", "seated"),
    ]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let known = Self.known[guide.subtypeID ?? ""] else { return nil }
        var guide = guide
        guide.subtypeID = known.subtype
        guide.exerciseName = known.name
        guide.equipment = "machine"
        guard let first = MachineStagings.make(guide, body) else { return nil }
        self.body = body
        // The machine is as long as the legs with the corrected feet.
        for i in guide.keyframes.indices {
            let pose = guide.keyframes[i].pose
            guide.keyframes[i].pose.angles["ankleDorsi"] = Self.tilt(pose, first, body)
        }
        inner = MachineStagings.make(guide, body) ?? first
    }

    /// The angle to give the machine's own staging, so that the ankle comes out as `pose` states.
    static func tilt(_ pose: JointPose, _ inner: any BodyStaging, _ body: Body3D) -> Double {
        let goal = pose.angles["ankleDorsi"] ?? 0
        var given = goal, trial = pose
        for _ in 0..<5 {
            trial.angles["ankleDorsi"] = given
            let made = inner.frame(trial).body
            let miss = goal - CalfStance.dorsi(body, "r", made.rotations.mapValues { M($0) }, made.heads.mapValues { V($0) })
            given += miss
            if abs(miss) < 0.05 { break }
        }
        return given
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = pose
        pose.angles["ankleDorsi"] = Self.tilt(pose, inner, body)
        return inner.frame(pose)
    }
}

/// A calf raise on a hack squat machine. The lifter faces the machine: the chest is on the back pad
/// and the shoulders are under the shoulder pads. The rails lean, so the straight body leans with
/// them. The balls of the feet are on the edge of a block on the foot plate, with the heels free.
/// The carriage goes up and down its rails with the shoulders.
struct CalfHackStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    static let lean = 30.0, block = 0.08, railX = 0.36, gripRadius = 0.015
    /// How far the front of the chest is in front of the base of the neck, and the shoulder pads above it.
    static let chest = 0.165, column = 0.09

    let body: Body3D
    let stance: CalfStance
    let single: Bool
    let feet: [LegFootprint]
    let grips: [String: HandGrip]
    /// From the machine's own axes (rails upright) to the room.
    let turn: M
    let move: V
    /// Where the base of the neck stays, forward and back, in the machine's own axes.
    let neckY: Double
    let kinds: [PropKind] = [.machine]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "hack" || guide.subtypeID == "hack-single", let hip = body.head["femur.l"],
              let r = body.grip("r", radius: Self.gripRadius), let l = body.grip("l", radius: Self.gripRadius) else { return nil }
        self.body = body
        stance = CalfStance(body: body)
        single = guide.subtypeID == "hack-single"
        grips = ["r": r, "l": l]
        let top = Self.block
        let sides = single ? [("r", -0.03)] : [("r", -(hip.x + 0.015)), ("l", hip.x + 0.015)]
        var prints: [LegFootprint] = []
        for (s, x) in sides {
            guard let trial = body.footprint(s, x: x, y: 0, turnout: 6, floor: top),
                  let print = body.footprint(s, x: x, y: -trial.ball.y, turnout: 6, floor: top) else { return nil }
            prints.append(print)
        }
        feet = prints
        neckY = 0.02
        // The rails lean forward, away from the lifter.
        turn = M.x(Self.lean)
        // The back edge of the plate is just off the floor.
        let back = V(0, 0.22, -0.04)
        let low = (M.x(Self.lean) * back).z, front = (M.x(Self.lean) * V(0, -0.24, -0.04)).z
        move = V(0, 0, 0.03 - min(low, front))
        let turn = turn, move = move
        func at(_ p: V) -> V { turn * p + move }
        let x = V(1, 0, 0), up = turn * V(0, 0, 1)
        var p = [Plan.box(at(V(0, -0.01, -0.02)), (0.7, 0.46, 0.04), x: x, z: up, .dark),
                 Plan.box(at(V(0, CalfGear.edge - 0.09, top / 2)), (0.6, 0.18, top), x: x, z: up, .wood)]
        let y = neckY - Self.chest - 0.16
        for m in [-1.0, 1.0] {
            let a = at(V(m * Self.railX, y, -0.02)), b = at(V(m * Self.railX, y, 1.95))
            p.append(Plan.rod(a, b, 0.025, .metal))
            p.append(Plan.box(V(b.x, b.y, b.z / 2), (0.06, 0.06, b.z), .metal))
            p.append(Plan.box(V(a.x, (a.y + b.y) / 2 + 0.1, 0.025), (0.07, abs(b.y - a.y) + 0.6, 0.05), .metal))
            if a.z > 0.1 { p.append(Plan.box(V(a.x, a.y, a.z / 2), (0.05, 0.05, a.z), .metal)) }
        }
        let end = at(V(0, y, 1.95))
        p.append(Plan.box(end, (2 * Self.railX + 0.06, 0.06, 0.06), .metal))
        fixed = p
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = pose
        pose.scapula = nil
        if single { pose.angles.merge(["kneeFlexL": 45, "hipFlexL": 0, "ankleDorsiL": -10]) { $1 } }
        let a = pose.angles
        var g = body.rotations(pose)
        let legs = feet.map { print -> CalfStance.Leg in
            var leg = CalfStance.Leg(print: print, dorsi: a["ankleDorsi"] ?? 0, knee: a["kneeFlex"] ?? 0, floor: false)
            leg.roll = a["ankleEv"] ?? 0
            return leg
        }
        var h = stance.stand(&g, on: legs, place: .rail(point: V(0, 0, 0), y: neckY)).h
        let root = h["pelvis"] ?? V(0, 0, 0), neck = h["neck"] ?? root
        let tips = ["r", "l"].compactMap { h["scapula.\($0)"]?.z }
        let shoulder: Double = (tips.max() ?? neck.z) + 0.03
        func at(_ p: V) -> V { turn * p + move }
        let x = V(1, 0, 0), up = turn * V(0, 0, 1)
        let front = neckY - Self.chest
        // The carriage: the long pad against the chest and belly, its spine, and a pad on each shoulder.
        var p = [Plan.box(at(V(0, front - 0.035, neck.z - 0.36)), (0.34, 0.07, 0.56), x: x, z: up, .pad),
                 Plan.box(at(V(0, front - 0.1, neck.z - 0.44)), (2 * Self.railX + 0.08, 0.05, 0.1), x: x, z: up, .metal)]
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            let pad = V(-m * 0.15, neck.y + 0.01, shoulder)
            p.append(Plan.box(at(pad + V(0, 0, 0.035)), (0.11, 0.18, 0.07), x: x, z: up, .pad))
            let high = pad + V(0, -0.02, 0.085), hang = V(-m * 0.15, front - 0.1, shoulder + 0.085)
            p.append(Plan.rod(at(high), at(hang), 0.02, .metal))
            p.append(Plan.rod(at(hang), at(V(hang.x, front - 0.1, neck.z - 0.44)), 0.02, .metal))
            // The grips hang beside the chest, level with the elbows, so the forearms come to them straight.
            let grip = V(-m * 0.27, front - 0.06, shoulder - 0.24)
            p.append(Plan.rod(at(V(grip.x, grip.y, hang.z)), at(grip - V(0, 0, 0.07)), Self.gripRadius, .dark))
            p.append(Plan.rod(at(V(grip.x, grip.y, hang.z)), at(hang), 0.014, .metal))
            if let hand = grips[s] {
                body.hold(s, hand, at: grip, across: V(0, 0, -1), pole: V(-m * 0.5, 0.2, -1), &g, h)
            }
            let sleeve = V(m * Self.railX, front - 0.16, neck.z - 0.44)
            p.append(Plan.rod(at(sleeve - V(0, 0, 0.14)), at(sleeve + V(0, 0, 0.14)), 0.04, .dark))
            let horn = sleeve + V(m * 0.05, 0, 0)
            p.append(Plan.rod(at(horn), at(horn + V(m * 0.2, 0, 0)), 0.025, .metal))
            p.append(Plan.disc(at(horn + V(m * 0.1, 0, 0)), axis: x, radius: 0.2, thickness: 0.07, .plate))
        }
        for (bone, r) in g { g[bone] = turn * r }
        h = body.place(g, root: at(root))
        return (body.made(g, h, floor: 0), p)
    }
}

/// A donkey calf raise without a machine: bent over from the hips with the forearms on a bench at
/// hip height, the balls of the feet on the edge of a step. The hips stay over the feet and go up
/// and down with the heels. A plate can lie on the low back.
struct CalfDonkeyStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// How far the middle of the forearm is above the pad under it.
    static let underArm = 0.045
    /// The middle of the plate from the pelvis joint, and how far its front edge dips toward the back.
    static let plateAt = V(0, 0.132, 0.17), plateLean = 5.0

    let body: Body3D
    let stance: CalfStance
    let single: Bool, weighted: Bool
    let feet: [LegFootprint]
    /// The top of the support, and the place of each elbow and wrist on it.
    let top: Double
    let elbows: [String: V]
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard ["donkey", "donkey-single", "donkey-weighted"].contains(guide.subtypeID ?? ""), let hip = body.head["femur.l"] else { return nil }
        self.body = body
        stance = CalfStance(body: body)
        single = guide.subtypeID == "donkey-single"
        weighted = guide.subtypeID == "donkey-weighted"
        let sides = single ? [("r", -0.03)] : [("r", -(hip.x + 0.01)), ("l", hip.x + 0.01)]
        var prints: [LegFootprint] = []
        for (s, x) in sides {
            guard let trial = body.footprint(s, x: x, y: 0, turnout: 6, floor: CalfGear.step),
                  let print = body.footprint(s, x: x, y: -trial.ball.y, turnout: 6, floor: CalfGear.step) else { return nil }
            prints.append(print)
        }
        feet = prints
        // The support is where the upper arms hang straight down halfway up.
        guard let halfway = guide.keyframes.min(by: { abs($0.pose.angles["ankleDorsi"] ?? 0) < abs($1.pose.angles["ankleDorsi"] ?? 0) })?.pose,
              let rs = body.head["humerus.r"], let re = body.head["ulna.r"] else { return nil }
        let made = Self.stand(halfway, body, stance, prints, single)
        guard let r = made.h["humerus.r"], let l = made.h["humerus.l"] else { return nil }
        let shoulder: V = (r + l) * 0.5, long: Double = (re - rs).length
        let out: Double = abs(r.x) + 0.01
        let elbow = V(0, shoulder.y - 0.03, shoulder.z - (long * long - 0.001).squareRoot())
        top = elbow.z - Self.underArm
        elbows = ["r": V(-out, elbow.y, elbow.z), "l": V(out, elbow.y, elbow.z)]
        let y: Double = elbow.y
        var p = CalfGear.block(0)
        let mid = V(0, y - 0.13, top)
        p.append(Plan.box(mid - V(0, 0, 0.04), (0.6, 0.42, 0.08), .pad))
        for x in [-0.24, 0.24] {
            p.append(Plan.box(V(x, mid.y, (top - 0.08) / 2), (0.05, 0.3, top - 0.08), .metal))
        }
        p.append(Plan.box(V(0, mid.y, 0.02), (0.56, 0.4, 0.04), .metal))
        fixed = p
        kinds = [.step, .bench] + (weighted ? [.plate] : [])
    }

    /// The body on its feet. With `elbows` on the support, the trunk turns at the hips until the
    /// upper arms just reach them: the shoulders stay in place and the hips go up and down.
    static func stand(_ pose: JointPose, _ body: Body3D, _ stance: CalfStance, _ feet: [LegFootprint], _ single: Bool,
                      elbows: [String: V]? = nil) -> (g: [String: M], h: [String: V]) {
        if let elbow = elbows?["r"], let rs = body.head["humerus.r"], let re = body.head["ulna.r"] {
            let long: Double = (re - rs).length
            var trial = pose
            for _ in 0..<8 {
                let made = stand(trial, body, stance, feet, single)
                guard let s = made.h["humerus.r"] else { break }
                let flat: Double = (s.x - elbow.x) * (s.x - elbow.x) + (s.y - elbow.y) * (s.y - elbow.y)
                let miss: Double = s.z - (elbow.z + max(0, long * long - flat).squareRoot())
                if abs(miss) < 0.0005 { return made }
                let turn: Double = miss / 0.48 * 180 / .pi
                trial.angles["trunk"] = (trial.angles["trunk"] ?? 0) + turn
                trial.angles["hipFlex"] = (trial.angles["hipFlex"] ?? 0) + turn
            }
            return stand(trial, body, stance, feet, single)
        }
        var pose = pose
        pose.scapula = nil
        let a = pose.angles
        if single { pose.angles.merge(["kneeFlexL": 75, "hipFlexL": (a["hipFlex"] ?? 90) - 5, "ankleDorsiL": -10]) { $1 } }
        var g = body.rotations(pose)
        let legs = feet.map { print -> CalfStance.Leg in
            var leg = CalfStance.Leg(print: print, dorsi: a["ankleDorsi"] ?? 0, knee: a["kneeFlex"] ?? 0, floor: false)
            leg.roll = a["ankleEv"] ?? 0
            return leg
        }
        let h = stance.stand(&g, on: legs, place: .over(0.05)).h
        return (g, h)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var (g, h) = Self.stand(pose, body, stance, feet, single, elbows: elbows)
        let root = h["pelvis"] ?? V(0, 0, 0)
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let elbow = elbows[s] else { continue }
            // The forearms lie flat on the pad and point forward, palms down.
            body.restForearm(s, elbow: elbow, along: V(m * 0.25, -1, -0.07).unit, &g, h)
        }
        h = body.place(g, root: root)
        var p: [PropPiece] = []
        if weighted, let pelvis = h["pelvis"], let turn = g["pelvis"] {
            // The plate leans on the back of the hips and on the low ribs, over the hollow of the back.
            let out = turn * (M.x(Self.plateLean) * V(0, 1, 0)), at = pelvis + turn * V(0, Self.plateAt.y, Self.plateAt.z)
            p.append(Plan.disc(at, axis: out, radius: 0.16, thickness: 0.035, .plate))
            p.append(Plan.disc(at, axis: out, radius: 0.03, thickness: 0.042, .metal))
        }
        return (body.made(g, h, floor: 0), p)
    }
}

extension Body3D {
    /// Lays the forearm of side `s` flat from `elbow` along `line`, with the open palm down.
    func restForearm(_ s: String, elbow: V, along line: V, _ g: inout [String: M], _ h: [String: V]) {
        let m = s == "r" ? 1.0 : -1.0
        guard let shoulder = h["humerus.\(s)"], let rShoulder = head["humerus.\(s)"], let rElbow = head["ulna.\(s)"],
              let rRadius = head["radius.\(s)"], let rWrist = head["hand.\(s)"], let middle = head["f3a.\(s)"] else { return }
        let hinge = hingeAxis(s), axis = pronationAxis(s), upper = (elbow - shoulder).unit
        let pronation = 170.0
        let v = rRadius - rElbow + M.axis(axis, -m * pronation) * (rWrist - rRadius)
        // The elbow bends in the plane of the two bones.
        let n = upper.cross(line).unit
        let k = n.dot(hinge) < 0 ? n * -1 : n
        g["humerus.\(s)"] = Self.frameMap(rElbow - rShoulder, hinge, to: upper, k)
        let ulna = Self.frameMap(v, hinge, to: line, k)
        g["ulna.\(s)"] = ulna
        turnForearm(s, ulna: ulna, pronation: pronation, into: &g)
        // At rest the palm faces forward and the fingers point down.
        let hand = Self.frameMap(middle - rWrist, V(0, -1, 0), to: line, V(0, 0, -1))
        g["hand.\(s)"] = hand
        // The open fingers go with the hand.
        for bone in head.keys where bone.hasSuffix(".\(s)") && bone.first == "f" && bone.dropFirst().first?.isNumber == true {
            g[bone] = hand
        }
    }
}

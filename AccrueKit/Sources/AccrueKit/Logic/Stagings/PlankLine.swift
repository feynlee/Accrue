import Foundation

/// Every plank that faces the floor (or a wall): on the forearms, on the hands, or on the way from
/// one to the other. The elbows, the hands and the feet stay where they are put. The keyframes give
/// the shape of the body; the staging turns the body about its feet until the upper arms stand on the
/// elbows, or the arms have the elbow bend of the keyframe.
///
/// It uses the hands, the feet and the equipment of `PushUpStaging`, with all its keys, and adds
/// (lengths in centimetres, "L" is the left side):
/// - `ref`: 1 in the posture that sets where the elbows and the hands are; the first one when missing.
/// - `fore`: 1 when the arm rests on its forearm, 0 when it rests on its hand.
/// - `elbowX`: how far the elbow is from the middle line. `elbowAhead`: how far it is in front of the
///   shoulder in the `ref` posture; another value moves the elbow by the difference. `foreIn`: how far
///   the forearm turns in.
/// - `kneeDown`: 1 when the knee is on the floor while the toes stay on their place.
/// - `toShoulder`, `toHip`, `toFoot`, `toLoad`: 1 when the hand is on the other shoulder, on the hip, at the
///   other foot, or on the weight.
/// - `loadX`: how far the weight on the floor is to the left of the middle line.
/// - `flat`: 1 when the whole foot is on the floor (a body that stands or folds over its feet).
/// - `swing`: how far the straight body has turned to its left about the shoulders (degrees).
/// - `shift`: how far the body moves to its left while its hands and its feet stay (its weight goes over them).
struct PlankLineStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// What a plank has that a push-up does not.
    enum Extra: Sendable, Equatable {
        /// The forearms are on a platform this high, on a ball of this radius, or on a wall.
        case platform(Double), foreBall(Double), foreWall
        /// Each foot that carries the body, in a strap. The post of the beam is this far to the left.
        case footStraps(post: Double)
        /// A weight on the floor that a hand pulls from side to side.
        case passDumbbell, passKettlebell
        /// A loop band round both feet, or round both thighs just above the knees.
        case footLoop, kneeLoop
        /// A band from the free hand to a low post in front of the head.
        case pullBand
    }

    /// The middle of the elbow above the surface it rests on.
    static let elbowPad = 0.057
    /// The beam that carries the foot straps. A foot in a strap is this high.
    static let beam = PushUpStaging.beam, strapHeight = 0.3
    /// How far the weight is behind the hands, toward the feet, and how high its handle is.
    static let loadBack = 0.18, dumbbellUp = PushUpStaging.dumbbellHeight, bellUp = PushUpStaging.bellHeight
    /// How far in front of the shoulders the low post of the band is, and the height of the band on it.
    /// The post stands in front of the right shoulder, so the band goes past the arm and the head.
    static let postAhead = 1.35, postHeight = 0.12, postSide = -0.34

    let body: Body3D
    let inner: PushUpStaging
    let setup: PushUpStaging.Setup
    let extras: [Extra]
    let upper, fore, dip: Double
    /// How high the surface under the forearms is.
    let foreHeight: Double
    let onWall: Bool
    /// Where the elbows are along the floor (y), or up the wall (z).
    private(set) var elbowsAt = 0.0
    private(set) var elbowRef = 0.0
    /// The face of the wall.
    private(set) var wallY = 0.0
    /// How far the hands of `inner` move to be under the shoulders of the `ref` posture.
    private(set) var handShift = 0.0
    private(set) var shoulderRef = V(0, 0, 0)
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D, _ setup: PushUpStaging.Setup, extras: [Extra] = [], kinds: [PropKind] = []) {
        guard let first = (guide.keyframes.first { ($0.pose.angles["ref"] ?? 0) > 0.5 } ?? guide.keyframes.first)?.pose,
              let shoulder = body.head["humerus.r"], let elbow = body.head["ulna.r"], let wrist = body.head["hand.r"] else { return nil }
        var turned = guide
        if let at = guide.keyframes.firstIndex(where: { ($0.pose.angles["ref"] ?? 0) > 0.5 }) {
            turned.keyframes = Array(guide.keyframes[at...] + guide.keyframes[..<at])
        }
        guard let inner = PushUpStaging(turned, body, setup) else { return nil }
        self.body = body
        self.inner = inner
        self.setup = setup
        self.extras = extras
        upper = (elbow - shoulder).length
        fore = (wrist - elbow).length
        dip = asin((Self.elbowPad - (inner.presses["r"]?.wristLift ?? 0.027)) / fore)
        var high = 0.0, wall = false
        for extra in extras {
            if case .platform(let h) = extra { high = h }
            if case .foreBall(let r) = extra { high = 2 * r - 0.022 }
            if extra == .foreWall { wall = true }
        }
        foreHeight = high
        onWall = wall
        self.kinds = setup.kinds + kinds
        elbowRef = (first.angles["elbowAhead"] ?? 0) / 100

        // The posture that sets the places.
        let placed = PushUpStaging.Shape(body, first, setup)
        let trunk = first.angles["trunk"] ?? 80
        func at(_ deg: Double) -> V { inner.pivot + M.x(deg) * (placed.shoulder("r") - placed.pivot) }
        let out = (first.angles["elbowX"] ?? 17) / 100 - abs(placed.shoulder("r").x)
        let far = max(0.01, upper * upper - out * out - elbowRef * elbowRef).squareRoot()
        if wall {
            let s = at(trunk)
            elbowsAt = s.z + elbowRef
            wallY = s.y - far - Self.elbowPad
            shoulderRef = s
        } else if (first.angles["fore"] ?? 0) > 0.5 {
            let height = foreHeight + Self.elbowPad + far
            let s = at(PushUpStaging.root(near: trunk) { at($0).z - height })
            elbowsAt = s.y - elbowRef
            handShift = s.y - (first.angles["handAhead"] ?? 0) / 100 - inner.handsAt
            shoulderRef = s
        } else {
            let y = inner.handsAt + (first.angles["handAhead"] ?? 0) / 100
            elbowsAt = y - elbowRef
            shoulderRef = V(0, y, 0.55)
        }
        fixed = (inner.fixed + own(first)).map { PushUpStaging.turned($0, inner.fixed.isEmpty ? scene : .identity) }
    }

    /// A wall turns the picture, as it does for a push-up.
    var scene: M { onWall ? M.z(60) : inner.scene }

    func value(_ pose: JointPose, _ key: String, _ s: String, _ other: Double = 0) -> Double { inner.value(pose, key, s, other) }
    func share(_ pose: JointPose, _ key: String, _ s: String) -> Double { min(1, max(0, value(pose, key, s))) }

    // MARK: Places

    /// The elbow of a forearm that rests, the way the forearm points, and out of the surface.
    func elbow(_ s: String, _ pose: JointPose) -> (at: V, along: V, normal: V) {
        let m = s == "r" ? 1.0 : -1.0
        let x = -m * value(pose, "elbowX", s, 17) / 100
        let more = value(pose, "elbowAhead", s, elbowRef * 100) / 100 - elbowRef
        let a = value(pose, "foreIn", s) * .pi / 180
        if onWall { return (V(x, wallY + Self.elbowPad, elbowsAt + more), V(m * sin(a), 0, cos(a)), V(0, 1, 0)) }
        return (V(x, elbowsAt - more, foreHeight + Self.elbowPad), V(m * sin(a), -cos(a), 0), V(0, 0, 1))
    }

    func spot(_ s: String, _ pose: JointPose) -> PushUpStaging.Spot {
        var spot = inner.spot(s, pose)
        spot.at.y += handShift
        spot.target.y += handShift
        return spot
    }

    /// The middle of the handle of the weight on the floor.
    func load(_ pose: JointPose) -> V {
        let bell = extras.contains(.passKettlebell)
        return V((pose.angles["loadX"] ?? 0) / 100, inner.handsAt + handShift + Self.loadBack, bell ? Self.bellUp : Self.dumbbellUp)
    }

    /// The handle of that weight, from its head end to its feet end. The head end points out a little, so
    /// the wrist of the arm that crosses under the chest stays straight.
    func loadAxis(_ pose: JointPose) -> V {
        let aside: Double = (pose.angles["loadX"] ?? 0) / 32
        let a: Double = max(-1.0, min(1.0, aside)) * 26.0 * Double.pi / 180.0
        return V(-sin(a), cos(a), 0)
    }

    // MARK: A frame

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (g, h) = place(pose)
        let turn = scene
        let props = (inner.moving(pose, g, h) + moving(pose, g, h)).map { PushUpStaging.turned($0, turn) }
        return (body.made(g.mapValues { turn * $0 }, h.mapValues { turn * $0 }, floor: 0), props)
    }

    func place(_ pose: JointPose) -> (g: [String: M], h: [String: V]) {
        let sides = ["r", "l"]
        let flat = setup.base == .toes ? min(1, max(0, pose.angles["flat"] ?? 0)) : 0
        let shape = flat > 0 ? standing(pose, flat) : PushUpStaging.Shape(body, pose, setup)
        let trunk = pose.angles["trunk"] ?? 80
        let spots = ["r": spot("r", pose), "l": spot("l", pose)]
        let elbows = ["r": elbow("r", pose), "l": elbow("l", pose)]
        let planted = ["r": 1 - share(pose, "footUp", "r"), "l": 1 - share(pose, "footUp", "l")]

        // The turning point: the feet that carry the body.
        var at = inner.pivot
        var r = planted["r"]!, l = planted["l"]!
        if r < 1, l < 1 { (r, l) = (1, 1) } else if r < 1 { r = 0 } else if l < 1 { l = 0 }
        if setup.base == .insteps {
            at.x = shape.pivot.x
        } else {
            let half = PushUpStaging.stance * 100
            at.x = (value(pose, "footX", "l", half) * l - value(pose, "footX", "r", half) * r) / 100 / max(1e-6, r + l)
        }
        // One foot leaves the floor: the hips stay where they are, and do not jump over the other foot.
        if setup.base == .toes, r == 0 || l == 0 { at.x = shape.pivot.x }
        at.x += (pose.angles["shift"] ?? 0) / 100
        if flat > 0, let toe = body.head["toes.r"] { at.z += (toe.z - at.z) * flat }
        let swing = pose.angles["swing"] ?? 0
        if swing != 0 {
            // The straps hang from the beam, so a foot that goes out to the side also goes up.
            let hang = Self.beam - at.z, legs = abs(swing + value(pose, "hipAbd", "r"))
            let away = min(0.9 * hang, 0.45 * sin(abs(swing) * .pi / 180) + 0.85 * sin(legs * .pi / 180))
            at.z += hang - (hang * hang - away * away).squareRoot()
        }

        // What each arm asks: how far its shoulder is from its hand or its elbow.
        struct Ask { var to: V; var far: Double; var weight: Double }
        var asks: [String: [Ask]] = [:]
        for s in sides {
            let up = max(share(pose, "free", s), share(pose, "toShoulder", s), share(pose, "toHip", s), share(pose, "toFoot", s), share(pose, "toLoad", s))
            let weight = (1 - up) * value(pose, "drive", s, 1), f = share(pose, "fore", s)
            let bend = value(pose, "elbowFlex", s), spot = spots[s]!
            let closed = spot.hand == .across || spot.hand == .along
            let long = closed && inner.grips[s] != nil ? body.reach(s, inner.grips[s]!, bend: max(3, bend)) : body.armSpan(s, bend: bend)
            asks[s] = [Ask(to: elbows[s]!.at, far: upper, weight: weight * f), Ask(to: spot.target, far: long, weight: weight * (1 - f))]
        }
        let sway = (pose.angles["sway"] ?? 0) / 100
        let long = max(0.3, (shape.shoulder("r") - shape.pivot).length)
        let yaw = M.z(-asin(max(-0.6, min(0.6, sway / long))) * 180 / .pi)
        func turned(_ deg: Double) -> M { yaw * M.x(deg) }
        /// The feet go round and the shoulders stay over the hands: the turn of the body, and its turning point.
        func swung(_ whole: M) -> (turn: M, at: V) {
            guard swing != 0 else { return (whole, at) }
            let middle = (shape.shoulder("r") + shape.shoulder("l")) * 0.5 - shape.pivot
            var was = at + whole * middle
            was.x = 0
            let now = M.z(swing) * whole, off = was - (at + now * middle)
            return (now, at + V(off.x, off.y, 0))
        }
        func miss(_ deg: Double) -> Double {
            let (turn, at) = swung(turned(deg))
            var out = 0.0
            for s in sides {
                let p = at + turn * (shape.shoulder(s) - shape.pivot)
                for ask in asks[s]! where ask.weight > 0 {
                    if !onWall, setup.hand != .wall, p.z < ask.to.z { out -= ask.weight * (ask.far + ask.to.z - p.z); continue }
                    out += ask.weight * ((p - ask.to).length - ask.far)
                }
            }
            return out
        }
        var turn = PushUpStaging.root(near: trunk, miss)
        let uneven = sides.contains { share(pose, "toFoot", $0) > 0 || value(pose, "step", $0) != 0 }
        if sway != 0 || uneven, setup.hand == .palm {
            // Shoulders over one hand: the body goes down until each arm on the floor reaches it.
            func short(_ deg: Double) -> Double {
                let t = turned(deg)
                return sides.filter { asks[$0]![1].weight > 0.99 && inner.stepping(pose, $0) < 0.02 }.map { (s: String) -> Double in
                    (at + t * (shape.shoulder(s) - shape.pivot) - spots[s]!.target).length - body.armSpan(s, bend: 2)
                }.max() ?? 0
            }
            if short(turn) > 0.001 { turn = PushUpStaging.root(near: turn, short) }
        }
        // Hands that only just leave the floor, or come to it, do not yet hold the body: it goes to them step by step.
        let held = 1 - min(share(pose, "free", "r"), share(pose, "free", "l"))
        turn = trunk + (turn - trunk) * pow(held, 3)

        let whole: M
        (whole, at) = swung(turned(turn))
        var g = shape.g.mapValues { whole * $0 }
        var h = shape.h.mapValues { at + whole * ($0 - shape.pivot) }
        let root = h["pelvis"] ?? at
        // The feet stay on the floor when only the hips turn over.
        var level = pose
        level.angles["roll"] = 0
        // One foot out to the side: the heels come over the toes a little, so both legs stay straight (any
        // `sway` that is not 0 asks for this).
        if value(pose, "footX", "r") != value(pose, "footX", "l"), pose.angles["sway"] ?? 0 == 0 { level.angles["sway"] = 0.001 }
        if flat > 0 { stand(pose, flat, at.z, &g, h) } else { inner.legs(level, planted, yaw, &g, h) }
        knees(pose, &g, h)
        lift(planted, &g, h)
        h = body.place(g, root: root)
        for s in sides { arm(s, spots[s]!, elbows[s]!, pose, &g, h) }
        h = body.place(g, root: root)
        return (g, h)
    }

    /// The body's own shape when its feet go from their toes (0) to flat on the floor (1).
    func standing(_ pose: JointPose, _ flat: Double) -> PushUpStaging.Shape {
        var pose = pose, plain = setup
        plain.base = .flat
        let trunk = pose.angles["trunk"] ?? 80
        for (side, s) in [("", "r"), ("L", "l")] {
            let shin = trunk - value(pose, "hipFlex", s) + value(pose, "kneeFlex", s)
            let onToes = max(-50, min(20, -ProneLine.ankleOut + (shin - 76) + max(0, 62 - shin) * 0.7))
            pose.angles["ankleDorsi" + side] = onToes + (shin - onToes) * flat
        }
        var shape = PushUpStaging.Shape(body, pose, plain)
        shape.pivot = ((shape.h["toes.r"] ?? V(0, 0, 0)) + (shape.h["toes.l"] ?? V(0, 0, 0))) * 0.5
        return shape
    }

    /// Plants both feet while they go from their toes to flat.
    func stand(_ pose: JointPose, _ flat: Double, _ toeHeight: Double, _ g: inout [String: M], _ h: [String: V]) {
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let rAnkle = body.head["foot.\(s)"], let rToe = body.head["toes.\(s)"], let now = g["foot.\(s)"] else { continue }
            let turn = body.part(from: now, to: .identity, share: flat)
            let at = V(-m * value(pose, "footX", s, PushUpStaging.stance * 100) / 100, 0, toeHeight)
            body.plant(s, ankle: at - turn * (rToe - rAnkle), foot: turn, pole: (g["femur.\(s)"] ?? .identity) * Body3D.forward, &g, h)
            g["toes.\(s)"] = M.x(ProneLine.toesTip * (1 - flat))
        }
    }

    /// A foot on its way through the air that would touch the floor: the knee bends more.
    func lift(_ planted: [String: Double], _ g: inout [String: M], _ h: [String: V]) {
        guard setup.base == .toes, let root = h["pelvis"] else { return }
        for (s, down) in planted where down > 0 && down < 1 {
            for _ in 0..<12 {
                let now = body.place(g, root: root)
                guard let toe = now["toes.\(s)"], let tip = body.tip("toes.\(s)", g, now), min(toe.z - 0.03, tip.z - 0.005) < 0 else { break }
                for bone in body.floorBranch("shin.\(s)") { g[bone] = g[bone].map { M.x(3) * $0 } }
            }
        }
    }

    /// Knees that go to the floor in front of toes that stay: the heel comes over the toes.
    func knees(_ pose: JointPose, _ g: inout [String: M], _ h: [String: V]) {
        guard setup.base == .toes, let pelvis = h["pelvis"] else { return }
        for s in ["r", "l"] {
            let down = share(pose, "kneeDown", s)
            guard down > 0, let foot = g["foot.\(s)"], let rAnkle = body.head["foot.\(s)"], let rToe = body.head["toes.\(s)"],
                  let toes = g["toes.\(s)"] else { continue }
            let was = body.place(g, root: pelvis)
            guard let toe = was["toes.\(s)"], let knee = was["shin.\(s)"] else { continue }
            let want = knee.z + (PushUpStaging.kneePad - knee.z) * down
            let start = g
            func turned(_ deg: Double) -> [String: M] {
                var now = start
                let turn = M.x(deg) * foot
                body.plant(s, ankle: toe - turn * (rToe - rAnkle), foot: turn, pole: V(0, -0.3, -1), &now, was)
                now["toes.\(s)"] = toes
                return now
            }
            // More turn of the heel lets the knee go lower.
            let deg = floorCross(0...60) { want - (body.place(turned($0), root: pelvis)["shin.\(s)"]?.z ?? 0) }
            g = turned(deg)
        }
    }

    // MARK: Arms

    func arm(_ s: String, _ spot: PushUpStaging.Spot, _ rest: (at: V, along: V, normal: V), _ pose: JointPose,
             _ g: inout [String: M], _ h: [String: V]) {
        guard let press = inner.presses[s], let grip = inner.grips[s], let shoulder = h["humerus.\(s)"] else { return }
        let m = s == "r" ? 1.0 : -1.0
        let thorax = g["thorax"] ?? .identity, pelvis = g["pelvis"] ?? .identity
        let start = g
        /// On its forearm, palm down.
        func onForearm() -> [String: M] {
            var out = start
            let wrist = rest.at + (rest.along * cos(dip) - rest.normal * sin(dip)) * fore
            let flat = body.pressWrist(press, at: V(0, 0, 0), fingers: rest.along, normal: rest.normal)
            let point = wrist - flat - rest.normal * (wrist - flat).dot(rest.normal)
            let base = onWall ? V(0, wallY, 0) : V(0, 0, foreHeight)
            let on = point + rest.normal * base.dot(rest.normal)
            // A shoulder that comes down, or moves aside, pushes the elbow out and not into the floor.
            var pole = rest.at - mix(shoulder, wrist, 0.5)
            for _ in 0..<12 {
                body.press(s, press, at: on, fingers: rest.along, normal: rest.normal, pole: pole, &out, h)
                guard let elbow = body.place(out, root: h["pelvis"] ?? shoulder)["ulna.\(s)"], !onWall, elbow.z < rest.at.z - 0.004 else { break }
                pole = pole + V(-m * 0.04, 0, 0.02)
            }
            return out
        }
        let f = share(pose, "fore", s), free = share(pose, "free", s)
        var now: [String: M]
        let closed = spot.hand == .across || spot.hand == .along
        if f <= 0, free <= 0 || free >= 1 || closed {
            now = start
            inner.arm(s, spot, pose, &now, h)
        } else {
            var down = pose, up = pose
            for key in ["free", "freeL"] {
                down.angles[key] = 0
                up.angles[key] = 1
            }
            now = start
            if f >= 1 { now = onForearm() } else { inner.arm(s, spot, down, &now, h) }
            if f > 0, f < 1 { now = between(s, now, onForearm(), f, 0.07, start, h) }
            if free > 0 {
                var loose = start
                inner.arm(s, spot, up, &loose, h)
                now = free >= 1 ? loose : between(s, now, loose, 1 - pow(1 - free, 1.6), 0.05, start, h, quick: true)
            }
        }
        if extras.contains(.pullBand), free > 0.5, let hand = now["hand.\(s)"] {
            for (bone, turn) in grip.turns { now[bone] = hand * turn }
        }
        let o = s == "r" ? "l" : "r"
        let tap = share(pose, "toShoulder", s)
        if tap > 0, let other = h["humerus.\(o)"] {
            // The palm lies on the front of the other shoulder, beside the arm that carries the body.
            var out = start
            body.press(s, press, at: other + thorax * V(-m * 0.07, -0.105, 0.03), fingers: thorax * V(m, 0, 0.5),
                       normal: thorax * V(-m * 0.15, -1, 0.1), pole: thorax * V(-m * 0.5, -1.4, -0.9), &out, h)
            now = between(s, now, out, tap, 0.05, start, h, quick: true)
        }
        let hip = share(pose, "toHip", s), toe = share(pose, "toFoot", s), load = share(pose, "toLoad", s)
        if hip > 0, let centre = h["femur.\(s)"] {
            // The palm lies on the side of the hip, the elbow out.
            var out = start
            body.press(s, press, at: centre + pelvis * V(-m * 0.095, -0.015, 0.1), fingers: pelvis * V(0, -0.45, -1),
                       normal: pelvis * V(-m, 0, 0.1), pole: thorax * V(-m, 0.75, 0.1), &out, h)
            now = between(s, now, out, hip, 0.03, start, h, quick: true)
        }
        if toe > 0, let ankle = h["foot.\(o)"], let ball = h["toes.\(o)"], let foot = g["foot.\(o)"] {
            // The fingers touch the front of the other foot.
            var out = start
            let front = (foot * V(0, -0.6, 1)).unit
            let at = mix(ankle, ball, 0.35) + front * 0.045
            body.press(s, press, at: at - (at - shoulder).unit * 0.07, fingers: at - shoulder, normal: front,
                       pole: thorax * V(-m, 0.2, -0.6), &out, h)
            now = between(s, now, out, toe, 0.06, start, h, quick: true)
        }
        if load > 0 {
            var out = start
            body.hold(s, grip, at: self.load(pose), across: loadAxis(pose), pole: thorax * V(-m * 0.4, -0.3, -1), &out, h)
            now = between(s, now, out, load, 0.05, start, h, quick: true)
            if load < 1 { clear(s, &now, h) }
        } else if free + hip + tap > 0 || (toe > 0 && toe < 1), !onWall {
            clear(s, &now, h)
        }
        g = now
    }

    /// A free hand that would go through the floor goes over it.
    func clear(_ s: String, _ g: inout [String: M], _ h: [String: V]) {
        guard let root = h["pelvis"], let shoulder = h["humerus.\(s)"], let hand = g["hand.\(s)"] else { return }
        let m = s == "r" ? 1.0 : -1.0
        for _ in 0..<4 {
            let now = body.place(g, root: root)
            guard let wrist = now["hand.\(s)"], let elbow = now["ulna.\(s)"] else { return }
            var low = wrist.z - 0.035
            for f in 1...5 {
                if let tip = body.tip("f\(f)c.\(s)", g, now) { low = min(low, tip.z - 0.01) }
                if let knuckle = now["f\(f)a.\(s)"] { low = min(low, knuckle.z - 0.02) }
            }
            let sunk = elbow.z < Self.elbowPad - 0.008
            guard low < 0.004 || sunk else { return }
            let fingers = g.filter { $0.key.hasPrefix("f") && $0.key.hasSuffix("." + s) && !$0.key.hasPrefix("fe") && !$0.key.hasPrefix("foo") && !$0.key.hasPrefix("fore") }
            body.arm(s, wrist: wrist + V(0, 0, max(0, 0.008 - low)), hand: hand,
                     pole: elbow - shoulder + (sunk ? V(-m * 0.15, 0, 0.12) : V(0, 0, 0)), &g, h)
            for (bone, turn) in fingers { g[bone] = turn }
        }
    }

    /// One arm between two postures: the wrist goes straight and a little up, the hand and the fingers
    /// turn. A hand that leaves its place turns first (`quick`), so the wrist does not bend back more.
    func between(_ s: String, _ a: [String: M], _ b: [String: M], _ t: Double, _ lift: Double, _ start: [String: M],
                 _ h: [String: V], quick: Bool = false) -> [String: M] {
        if t >= 1 { return b }
        guard t > 0, let root = h["pelvis"], let shoulder = h["humerus.\(s)"] else { return a }
        let ha = body.place(a, root: root), hb = body.place(b, root: root)
        guard let wa = ha["hand.\(s)"], let wb = hb["hand.\(s)"], let ta = a["hand.\(s)"], let tb = b["hand.\(s)"],
              let ea = ha["ulna.\(s)"], let eb = hb["ulna.\(s)"] else { return a }
        var out = start
        let part = quick ? 1 - pow(1 - t, 2.5) : t
        var turn = body.part(from: ta, to: tb, share: part)
        body.arm(s, wrist: mix(wa, wb, t) + V(0, 0, lift * sin(.pi * t)), hand: turn, pole: mix(ea, eb, t) - shoulder, &out, h)
        if let ra = a["radius.\(s)"], let rb = b["radius.\(s)"], let now = out["radius.\(s)"] {
            // The wrist bends from its one angle to the other, and never past them.
            turn = now * body.part(from: ra.t * ta, to: rb.t * tb, share: part)
            out["hand.\(s)"] = turn
        }
        for f in 1...5 {
            // Each finger bone turns against the bone before it, so a fist closes and does not fold back.
            var (now, wasA, wasB) = (turn, ta, tb)
            for seg in ["a", "b", "c"] {
                let bone = "f\(f)\(seg).\(s)"
                guard let x = a[bone], let y = b[bone] else { continue }
                now = now * body.part(from: wasA.t * x, to: wasB.t * y, share: part)
                out[bone] = now
                (wasA, wasB) = (x, y)
            }
        }
        return out
    }
}

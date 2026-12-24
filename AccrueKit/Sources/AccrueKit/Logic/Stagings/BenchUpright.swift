import Foundation

// MARK: - Chest presses done standing or sitting upright

/// A chest press done standing or sitting upright: the hands travel from beside the chest to
/// arms' length in front, level, or tipped up or down. The keyframes pose the trunk and the legs
/// and say how far the elbows are bent; each hand is then put on its line and the arm reaches
/// it. What the hands push: the handles of two cable stacks behind (or one, for one arm), the
/// lever arms of a standing press machine, the end of a landmine bar, a dumbbell, or nothing.
struct BenchUprightStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Load: Sendable, Equatable { case cable, lever, landmine, dumbbells, hands, band, straps }

    /// How far behind the shoulders, and out to each side, a cable wheel at chest height stands.
    static let behind = 0.32, out = 0.9
    /// A landmine bar's length from its pivot to the end of the sleeve, and the plate on it.
    static let mineLength = 2.0, minePlate = 0.15
    /// How far each hand is from the middle of the sleeve, how far in front of the chest the hands hold it, and
    /// how much further out the elbows point than the pose says (radians).
    static let mineHalf = 0.045, mineOut = 0.12, mineFlare = 20.0 * .pi / 180
    /// A band's anchor post: how far out to each side and behind the shoulders it stands.
    static let postOut = 0.9, postBehind = 0.32
    /// The suspension straps' anchors: behind the shoulders, their height, and how far out to
    /// each side of the middle they hang from the bar, so each strap runs outside its shoulder.
    static let strapBehind = 0.7, strapTop = 2.4, strapOut = 0.6
    /// Where the toes stay on the floor in a suspension press, behind the middle: the body
    /// pivots on them as it leans.
    static let strapToes = 0.5
    /// How far outside the shoulder joint a hand held palm up is beside the chest.
    static let underOut = 0.12

    let body: Body3D
    let load: Load
    let progress: PullProgress
    let grips: [String: HandGrip]
    /// Sitting on a seat with a back rest, or standing.
    let chair: MachineChair?
    /// The press's line: tipped up (above zero) or down from level, in degrees.
    let tilt: Double
    /// A band pressed from high to low, from mid-chest to the lower chest.
    let high: Bool
    /// Hands close together in front of the breastbone.
    let close: Bool
    /// Palms pressed flat together (a chair press): the open hands meet on the middle line.
    let palms: Bool
    /// The palm-press fingers are posed round a very wide bar, so they lie nearly straight.
    static let palmRadius = 2.0
    /// How far each hand's bones run in toward the middle line from the palm's plane: the heel
    /// of the hand is thicker than the knuckles. The fingers bend back as far at the knuckles,
    /// so they lie flat on the palm's plane too.
    static let palmInward = 12.0
    static let fingerBack = -0.6
    /// Those nearly straight fingers' turns, for each side.
    private(set) var flatFingers: [String: [String: Body3D.M]] = [:]
    /// Only the right arm presses; the arms work against each other (one pushes, one pulls).
    let oneArm, opposed: Bool
    /// Palms turned up; palms facing each other.
    let under, neutral: Bool
    /// On both knees (tall kneeling); on one foot, the left lifted behind; one hand pressing
    /// across the body.
    let kneel, oneLeg, across: Bool
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []
    private(set) var wheels: [String: V] = [:]
    /// The landmine's pivot on the floor; a lever machine's axle.
    private(set) var pivot: V?
    private(set) var leverRadius = 0.0
    /// A lever machine's arms: how far out to each side they hang from the axle.
    private(set) var leverHalf = 0.0
    /// A suspension strap's fixed length from its anchor to the handle.
    private(set) var strapLength = 0.0

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let name = guide.exerciseName
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        guard guide.familyID == "bench-press" else { return nil }
        var guide = guide
        guide.subtypeID = BenchStagings.base(guide.subtypeID)
        var seated = false
        switch (guide.equipment, guide.subtypeID) {
        case ("cable-stack", "standing"), ("cable-stack", "standing-low"), ("cable-stack", "twisting"): load = .cable
        case ("cable-stack", "seated") where has("close"): (load, seated) = (.cable, true)
        case ("machine", _) where has("standing"): load = .lever
        case ("landmine", _): load = .landmine
        case ("dumbbell", "seated") where has("close"): (load, seated) = (.dumbbells, true)
        case (nil, "chair"), (nil, "chair-incline"), (nil, "chair-decline"): (load, seated) = (.hands, true)
        case (nil, "push-pull"): load = .hands
        // Band presses done standing, kneeling or seated: the band runs from posts behind.
        case ("band", "seated"): (load, seated) = (.band, true)
        case ("band", _) where has("standing", "kneeling", "low", "cross body", "one arm", "alternate"): load = .band
        case ("suspension", "suspension"): load = .straps
        default: return nil
        }
        guard let first = guide.keyframes.first?.pose else { return nil }
        palms = guide.subtypeID?.hasPrefix("chair") == true
        let radius = load == .landmine ? 0.025 : load == .hands ? BenchStagings.openHand : BenchStagings.dumbbellHandle
        // The end of the landmine's bar lies square across the palms: the forearms come up to it from
        // below, and a slant would bend the wrists to the thumb.
        let square = load == .landmine ? 1.0 : 0
        guard let r = body.grip("r", radius: radius, square: square), let l = body.grip("l", radius: radius, square: square) else { return nil }
        self.body = body
        grips = ["r": r, "l": l]
        if load == .hands {
            guard let fr = body.grip("r", radius: Self.palmRadius), let fl = body.grip("l", radius: Self.palmRadius) else { return nil }
            func flat(_ g: HandGrip) -> [String: Body3D.M] {
                let back = M.axis(g.across, Self.fingerBack * Self.palmInward)
                return g.turns.reduce(into: [:]) { out, e in
                    out[e.key] = e.key.hasPrefix("f1") ? e.value : back * e.value
                }
            }
            flatFingers = ["r": flat(fr), "l": flat(fl)]
        }
        progress = PullProgress(guide.keyframes)
        oneArm = has("one arm", "single arm")
        // Pushing against pulling, or alternating arms: one hand goes out as the other comes in.
        opposed = has("push and pull", "alternat")
        kneel = has("kneeling")
        oneLeg = has("one leg")
        across = has("cross body")
        under = has("supinated", "underhand")
        // Hands pressed palm to palm on a chair, dumbbells pressed together, or a cable's
        // handles meeting in the middle.
        close = has("close") || guide.subtypeID?.hasPrefix("chair") == true
        neutral = close || load == .landmine
        // Suspension straps: the body leans forward, so the press runs square to the chest,
        // forward and down.
        // A high-to-low band press: forward and about 15° down, to the lower chest.
        tilt = guide.subtypeID == "chair-incline" ? 30 : guide.subtypeID == "chair-decline" ? -25
            : guide.subtypeID == "standing-decline" ? -15
            // Low pulleys: forward and up, to the height of the upper face. Push and pull, and a
            // seated band press: the hands stay at chest height.
            : guide.subtypeID == "standing-low" ? 20
            : guide.subtypeID == "push-pull" ? -15
            : seated && load == .band ? -15
            : load == .landmine ? 40 : load == .straps ? -(first.angles["trunk"] ?? 35)
            : has("incline") ? 30 : has("low") ? 0 : has("diagonal") ? 20 : 0
        high = guide.subtypeID == "standing-decline"
        chair = seated ? MachineChair(body, lean: 8) : nil
        if seated, chair == nil { return nil }
        var kinds: [PropKind]
        switch load {
        case .cable: kinds = [.cable]
        case .lever: kinds = [.machine]
        case .landmine: kinds = [.landmine]
        case .dumbbells: kinds = [.dumbbell]
        case .hands: kinds = []
        case .band: kinds = [.band]
        case .straps: kinds = [.suspension]
        }
        if seated { kinds.append(.bench) }
        self.kinds = kinds

        // A chair the name asks for is drawn as one: four legs, a seat and a back.
        var pieces = chair.map { has("chair") ? Self.chairPieces($0) : $0.pieces(top: 0.6) } ?? []
        let (_, h) = posed(first)
        guard let rs = h["humerus.r"], let ls = h["humerus.l"] else { return nil }
        let mid = (rs + ls) * 0.5
        switch load {
        case .cable:
            // A mast on each side behind the shoulders, its wheel at chest height; a low chest
            // press runs its cables up from wheels near the floor.
            let wheel = V(0, mid.y + Self.behind, has("low") ? 0.25 : mid.z)
            for (s, side) in [("r", 1.0), ("l", -1.0)] where !(oneArm && s == "l") {
                let turn = M.z(-side * 90), base = V(-side * Self.out, wheel.y, 0)
                let station = CableKit.mastStation(pulley: V(0, 0, wheel.z), top: CableHandlesStaging.top)
                wheels[s] = base + V(0, 0, wheel.z)
                pieces += CableKit.moved(station.pieces, turn: turn, by: base)
            }
        case .landmine:
            // The pivot on the floor in front, the bar rising from it to the hands at the chest.
            let start = line(h, "r", 1).inside
            let along = (Self.mineLength * Self.mineLength - start.z * start.z).squareRoot()
            let base = V(0, start.y - along, 0.06)
            pivot = base
            pieces.append(Plan.box(V(0, base.y, 0.03), (0.3, 0.3, 0.06), .metal))
        case .lever:
            // The axle above and behind the shoulders, as far from where the handles start as
            // from where they end, so the handles' arc runs through both.
            let a = line(h, "r", 1)
            let centre = (a.inside + a.outside) * 0.5, run = a.outside - a.inside
            var square = V(0, -run.z, run.y).unit
            if square.z < 0 { square = square * -1 }
            let axle = V(0, centre.y, centre.z) + square * 0.9
            pivot = axle
            leverRadius = (V(0, a.inside.y, a.inside.z) - axle).length
            let x = Self.leverX(h)
            leverHalf = x
            for side in [-1.0, 1.0] {
                // The posts stand outside the plate horns, so the arms swing clear of them.
                pieces.append(Plan.box(V(side * (x + 0.2), axle.y, axle.z / 2), (0.08, 0.08, axle.z), .metal))
                pieces.append(Plan.box(V(side * (x + 0.2), axle.y, 0.02), (0.1, 0.8, 0.04), .metal))
            }
            pieces.append(Plan.rod(axle - V(x + 0.24, 0, 0), axle + V(x + 0.24, 0, 0), 0.03, .metal))
        case .band:
            // A post on each working side behind the shoulders, the band tied a little below the
            // shoulders (above them for a high-to-low press).
            let tie = V(0, mid.y + Self.postBehind, guide.subtypeID == "standing-decline" ? mid.z + 0.35 : mid.z - 0.2)
            for (s, side) in [("r", 1.0), ("l", -1.0)] where !(oneArm && s == "l") {
                let x = -side * Self.postOut
                wheels[s] = V(x, tie.y, tie.z)
                let post = max(1.6, tie.z + 0.1)
                pieces.append(Plan.box(V(x, tie.y, post / 2), (0.07, 0.07, post), .metal))
                pieces.append(Plan.box(V(x, tie.y, 0.02), (0.3, 0.3, 0.04), .metal))
                pieces.append(Plan.rod(V(x, tie.y, tie.z), V(x, tie.y - 0.06, tie.z), 0.02, .dark))
            }
        case .straps:
            // A bar overhead behind the lifter on two posts; each strap hangs from it a little
            // outside its shoulder.
            let anchor = V(0, mid.y + Self.strapBehind, Self.strapTop)
            wheels["r"] = anchor - V(Self.strapOut, 0, 0)
            wheels["l"] = anchor + V(Self.strapOut, 0, 0)
            // The straps are set so the arms are straight at the first posture; they do not
            // stretch, so the hands stay on a sphere about each anchor and the body leans in.
            if let tie = wheels["r"] { strapLength = (line(h, "r", 1).outside - tie).length }
            pieces.append(Plan.rod(anchor - V(0.75, 0, 0), anchor + V(0.75, 0, 0), 0.02, .metal))
            for x in [-0.75, 0.75] {
                pieces.append(Plan.box(V(x, anchor.y, anchor.z / 2), (0.06, 0.06, anchor.z), .metal))
                pieces.append(Plan.box(V(x, anchor.y, 0.02), (0.08, 0.6, 0.04), .metal))
            }
        case .dumbbells, .hands:
            break
        }
        fixed = pieces
    }

    /// A plain wooden chair at the machine seat's height and slope: a seat on four legs and a
    /// back panel on two uprights rising from the back legs.
    static func chairPieces(_ chair: MachineChair) -> [PropPiece] {
        let rest = chair.rest
        let seat = rest.hip.z - MachineFit.seat
        let front = -0.28, back = MachineFit.back + 0.02, half = 0.21
        var p = [Plan.box(V(0, (front + back) / 2, seat - 0.02), (2 * half, back - front, 0.04), .wood)]
        for x in [-half + 0.02, half - 0.02] {
            for y in [front + 0.02, back - 0.02] {
                p.append(Plan.box(V(x, y, (seat - 0.04) / 2), (0.035, 0.035, seat - 0.04), .wood))
            }
            // An upright from the back leg up behind the back.
            p.append(Plan.rod(V(x, back - 0.02, seat), rest.behind(0.55, 0.02, x: x), 0.017, .wood))
        }
        p.append(Plan.box(rest.behind(0.35, 0.015), (2 * half, 0.32, 0.025), z: rest.out, .wood))
        return p
    }

    /// The lever arms stand just outside the shoulders.
    /// The lever machine's grip, from its arm in toward the middle.
    static let leverGrip = 0.19
    static func leverX(_ h: [String: V]) -> Double { abs(h["humerus.r"]?.x ?? 0.2) + 0.12 }

    /// The body as the keyframes pose it, standing on both feet or sitting on the seat; one
    /// arm that does not press hangs at the side.
    func posed(_ pose: JointPose) -> (g: [String: M], h: [String: V]) {
        var pose = pose
        if oneArm {
            for (key, value) in [("shoulderFlex", 5.0), ("shoulderAbd", 8), ("shoulderRot", 0), ("elbowFlex", 15)] {
                pose.angles[key + "L"] = value
            }
        }
        if kneel {
            // Tall kneeling: the thighs upright, the trunk only a little into the press.
            for key in ["hipFlex", "hipFlexL"] { pose.angles[key] = 0 }
            pose.angles["trunk"] = (pose.angles["trunk"] ?? 0) - Self.taller
            let (g, root) = onKnees(body.rotations(pose))
            return (g, body.place(g, root: root))
        }
        if oneLeg {
            // The left foot lifted off the floor behind.
            pose.angles["hipFlexL"] = 0
            pose.angles["kneeFlexL"] = 70
        }
        if let chair {
            let (g, h, _) = chair.sit(pose)
            return (g, h)
        }
        let contacts = load == .straps ? [oneLeg ? "right toes" : "toes"] : ["feet"]
        let p = body.posed(pose, contacts: contacts)
        if load == .straps {
            // The toes stay in one place on the floor, and the body pivots on them as it leans.
            let toes = (oneLeg ? ["toes.r"] : ["toes.r", "toes.l"]).compactMap { p.h[$0] }
            if !toes.isEmpty {
                let at = toes.reduce(V(0, 0, 0), +) * (1 / Double(toes.count))
                // Centred across on the hips, so a one-leg stance does not put a strap through a shoulder.
                let shift = V(-(p.h["pelvis"]?.x ?? at.x), Self.strapToes - at.y, -(p.floor ?? 0))
                return (p.g, p.h.mapValues { $0 + shift })
            }
        }
        // Stand over the middle of the floor.
        guard let pelvis = p.h["pelvis"] else { return (p.g, p.h) }
        let shift = V(-pelvis.x, -pelvis.y, -(p.floor ?? 0))
        return (p.g, p.h.mapValues { $0 + shift })
    }

    /// How high the middle of the knee is, and the ankle above the tucked toes; how far the foot is tipped
    /// onto its ball (degrees). The toes lie flat, bent back under it.
    static let kneeUp = PostureStaging.kneePad + 0.003, tuckedAnkle = 0.142, tucked = 62.0
    /// How much less a kneeling trunk leans than one that stands in the same press (degrees).
    static let taller = 8.0

    /// Tall kneeling: the hips over the knees, the skin of the knees on the floor, the toes tucked, the heels up.
    func onKnees(_ turns: [String: M]) -> (g: [String: M], root: V) {
        var g = turns
        let rel = body.place(g, root: V(0, 0, 0))
        guard let rHip = body.head["femur.r"], let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"],
              let hip = rel["femur.r"] else { return (g, V(0, 0, 0)) }
        let thigh = (rKnee - rHip).length, shin = (rAnkle - rKnee).length, rise = Self.tuckedAnkle - Self.kneeUp
        let root = V(0, 0, Self.kneeUp + thigh - hip.z), h = rel.mapValues { $0 + root }
        for s in ["r", "l"] {
            guard let hip = h["femur.\(s)"] else { continue }
            let knee = hip - V(0, 0, thigh), ankle = knee + V(0, (shin * shin - rise * rise).squareRoot(), rise)
            body.plant(s, ankle: ankle, foot: M.x(Self.tucked), pole: (knee - (hip + ankle) * 0.5).unit, &g, h)
            g["toes.\(s)"] = .identity
        }
        return (g, root)
    }

    /// Side `s`'s hand beside the chest and at arms' length, on the press's line.
    func line(_ h: [String: V], _ s: String, _ m: Double) -> (inside: V, outside: V) {
        guard let shoulder = h["humerus.\(s)"], let grip = grips[s] else { return (V(0, 0, 0), V(0, 0, 0)) }
        let t = tilt * .pi / 180
        let dir = V(0, -cos(t), sin(t))
        // Suspension handles a little outside the shoulders, so the straps clear them.
        let x = close ? -m * 0.05 : load == .landmine ? -m * Self.mineHalf : across ? m * 0.12 : load == .straps ? shoulder.x * 1.6 : shoulder.x
        let reach = body.reach(s, grip, bend: 8)
        let aside = x - shoulder.x
        var outside = V(x, shoulder.y, shoulder.z) + dir * max(0.05, reach * reach - aside * aside).squareRoot()
        if load == .landmine { outside.x = x }
        // A high-to-low band press starts at mid-chest height, so the hands travel down a little.
        let z = high ? shoulder.z - 0.06 : shoulder.z - 0.1 + sin(t) * 0.08
        let front = CableKit.front(h, at: z)
        // Palm up, the hand comes back over its elbow, a little outside the shoulder.
        let wide = under ? shoulder.x - m * Self.underOut : shoulder.x * (load == .straps ? 2.2 : 1.15)
        let inside = V(close || load == .landmine ? x : wide, min(front, shoulder.y) - (close ? 0.1 : load == .landmine ? Self.mineOut : 0.07), z)
        return (inside, outside)
    }

    /// A palm press: where side `s`'s hand must hold its (very wide) bar so the palm lies flat on
    /// the middle line, the fingers' direction and the bar's line. `u` is 0 at arms' length and 1
    /// by the chest.
    func pressPalm(_ h: [String: V], _ s: String, _ m: Double, _ u: Double) -> (at: V, across: V, fingers: V)? {
        guard let shoulder = h["humerus.\(s)"], let rs = body.head["humerus.\(s)"], let re = body.head["ulna.\(s)"],
              let rw = body.head["hand.\(s)"], let k2 = body.head["f2a.\(s)"], let k5 = body.head["f5a.\(s)"] else { return nil }
        let t = tilt * .pi / 180
        let press = V(0, -cos(t), sin(t))
        // By the chest the fingers tip up about 30° from the press line; at arms' length they
        // point along it.
        let up = t + 30 * u * .pi / 180
        let fingers = V(0, -cos(up), sin(up))
        var across = V(m, 0, 0).cross(fingers).unit
        if across.z > 0 { across = across * -1 }
        // The bones of each hand run in toward the middle line while the palms lie flat on it.
        let inward = Self.palmInward * .pi / 180
        let palm = V(m, 0, 0)
        let bones = (fingers * cos(inward) + palm * sin(inward)).unit
        let medial = (palm * cos(inward) - fingers * sin(inward)).unit
        // The knuckle line sits a palm's half-thickness from the middle line.
        let knuckle = ((k2 + k5) * 0.5 - rw).length
        let x = -m * 0.013
        let span = Body3D.span((re - rs).length, (rw - re).length, bend: 8)
        let aside = x - shoulder.x
        let wristOut = V(x, shoulder.y, shoulder.z) + press * max(0.05, span * span - aside * aside).squareRoot()
        let outside = wristOut + press * knuckle
        let z = shoulder.z - 0.1 + sin(t) * 0.08
        let inside = V(x, min(CableKit.front(h, at: z), shoulder.y) - 0.12, z)
        let k = mix(outside, inside, u)
        let at = k + medial * (BenchStagings.openHand + 0.02) - bones * 0.018
        return (at, across, bones)
    }

    /// The body for one pose, where each hand is and the way its handle runs.
    func solve(_ pose: JointPose) -> (frame: BodyFrame, holds: [(at: V, across: V)]) {
        var (g, h) = posed(pose)
        let u = progress(pose)
        let thorax = g["thorax"] ?? .identity
        func flare(_ s: String) -> Double {
            // Arms that work in turn each say how far their own elbow is out.
            let abd = (s == "l" ? pose.angles["shoulderAbdL"] : nil) ?? pose.angles["shoulderAbd"] ?? 40
            return min(palms ? 125 : 85, max(15, abd + (palms ? 35 : neutral ? -15 : 5))) * .pi / 180
        }
        var holds: [(at: V, across: V)] = []
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let grip = grips[s] else { continue }
            if oneArm, s == "l" { continue }
            // Pushing and pulling against each other: the left hand comes in as the right goes out.
            let own = opposed && s == "l" ? 1 - u : u
            let a = line(h, s, m)
            var at = mix(a.outside, a.inside, own)
            if load == .straps, let tie = wheels[s] {
                // The hand goes where its strap, at its fixed length, meets the press line.
                var lo = -0.6, hi = 1.4
                for _ in 0..<40 {
                    let k = (lo + hi) / 2
                    if (a.inside + (a.outside - a.inside) * k - tie).length < strapLength { lo = k } else { hi = k }
                }
                at = a.inside + (a.outside - a.inside) * ((lo + hi) / 2)
            }
            if load == .landmine, let pivot {
                // Both hands on the sleeve's end, which swings about the pivot.
                let from = V(0, at.y, at.z) - pivot
                at = pivot + from.unit * Self.mineLength + V(at.x, 0, 0)
            }
            if load == .lever, let pivot {
                let from = V(0, at.y, at.z) - pivot
                at = pivot + from.unit * leverRadius + V(at.x, 0, 0)
            }
            let across: V
            if load == .landmine, let pivot {
                across = (V(0, at.y, at.z) - pivot).unit
            } else if neutral {
                across = V(0, 0, -1)
            } else {
                across = V(under ? m : -m, 0, 0)
            }
            // The elbows of the landmine press stay in front of the ribs, a little out: the forearms then
            // come up to the chest from in front of it and do not cross it.
            let pole = load == .landmine ? thorax * V(-m * sin(flare(s) + Self.mineFlare), -0.2, -cos(flare(s) + Self.mineFlare))
                : thorax * V(-m * sin(flare(s)), 0.25, -cos(flare(s)))
            if palms, let p = pressPalm(h, s, m, own) {
                // The wrist bends back as far as keeps the fingers pointing along the press
                // (and tipped up by the chest), so the two palms stay flat against each other.
                var flat = grip
                flat.turns = flatFingers[s] ?? grip.turns
                // The thumbs lie along the first fingers, not wrapped round the bar.
                for bone in ["f1a", "f1b", "f1c"] { flat.turns["\(bone).\(s)"] = .identity }
                let sign = grip.across.cross(grip.along).dot(grip.palm) > 0 ? -1.0 : 1.0
                for _ in 0..<4 {
                    body.hold(s, flat, at: p.at, across: p.across, pole: pole, &g, h)
                    let hand = g["hand.\(s)"] ?? .identity
                    let now = hand * grip.along
                    let a = p.across.unit
                    let miss = atan2(now.cross(p.fingers).dot(a), now.dot(p.fingers)) * 180 / .pi
                    flat.wristBack += sign * miss
                }
                body.hold(s, flat, at: p.at, across: p.across, pole: pole, &g, h)
                holds.append((p.at, p.across))
                continue
            }
            var held = grip
            if load == .hands, let flat = flatFingers[s] {
                // Empty hands (push and pull) stay open with the wrist straight, not curled
                // round a handle.
                held.turns = flat
                held.wristBack = 0
                for bone in ["f1a", "f1b", "f1c"] { held.turns["\(bone).\(s)"] = .identity }
            }
            if under || load == .straps {
                // A strap's handle turns with the hand too, but its pull keeps it near square.
                holds.append((at, body.holdFree(s, held, at: at, across: across, pole: pole, most: under ? 20 : 12, &g, h)))
                continue
            }
            body.hold(s, held, at: at, across: across, pole: pole, &g, h)
            holds.append((at, across))
        }
        h = body.place(g, root: h["pelvis"] ?? V(0, 0, 0))
        return (body.made(g, h, floor: 0), holds)
    }

    /// How deep in the arm a straight cable must be before it is drawn round the arm.
    static let inArm = 0.01

    /// A cable, a band or a strap from a hand to its anchor. It runs straight, but round an arm that a
    /// lifted elbow puts in its way.
    func line(from a: V, to b: V, _ s: String, _ f: BodyFrame, _ radius: Double, _ finish: PropPiece.Finish) -> [PropPiece] {
        let h = f.heads.mapValues { V($0) }, rods = BandKit.arm(s, h)
        guard let elbow = h["ulna.\(s)"], BandKit.room(a, b, rods) < -Self.inArm else { return [Plan.rod(a, b, radius, finish)] }
        let share = Body3D.nearest(elbow, elbow, a, b).1, under = mix(a, b, share).z < elbow.z
        let way = BandKit.route(from: a, to: b, round: rods, out: V(0, 0, under ? -1 : 1))
        return zip(way, way.dropFirst()).map { Plan.rod($0, $1, radius, finish) }
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, holds) = solve(pose)
        var p: [PropPiece] = []
        switch load {
        case .cable:
            for (i, hold) in holds.enumerated() {
                guard let wheel = wheels[i == 0 ? "r" : "l"] else { continue }
                // A stirrup's grip across the palm, its cable back to the wheel.
                let rim = CableKit.rim(wheel, axis: V(0, 1, 0), from: hold.at, side: V(wheel.x > 0 ? -1 : 1, 0, 0))
                p.append(Plan.rod(hold.at - hold.across * 0.06, hold.at + hold.across * 0.06, CableHandlesStaging.gripRadius, .dark))
                p += line(from: hold.at, to: rim, i == 0 ? "r" : "l", frame, CableKit.cable, .cable)
            }
        case .lever:
            guard let pivot else { break }
            // The machine is rigid: its arms and grips keep their place and length in every frame.
            let x = leverHalf
            for hold in holds {
                // Each arm runs from the axle down to its handle, the plates on a horn by the handle.
                let side: Double = hold.at.x < 0 ? -1 : 1
                let hinge = pivot + V(side * x, 0, 0), end = V(side * x, hold.at.y, hold.at.z)
                p.append(Plan.rod(hinge, end, 0.025, .metal))
                p.append(Plan.rod(end, end - V(side * Self.leverGrip, 0, 0), BenchStagings.dumbbellHandle, .dark))
                let horn = hinge + (end - hinge) * 0.4
                p.append(Plan.rod(horn, horn + V(side * 0.12, 0, 0), 0.02, .metal))
                p.append(Plan.disc(horn + V(side * 0.08, 0, 0), axis: V(1, 0, 0), radius: 0.2, thickness: 0.04, .dark))
            }
        case .landmine:
            guard let pivot, let hold = holds.first else { break }
            let end = V(0, hold.at.y, hold.at.z) + hold.across * 0.06
            let dir = (end - pivot).unit
            p.append(Plan.rod(pivot, end - dir * 0.45, 0.014, .metal))
            p.append(Plan.rod(end - dir * 0.45, end, 0.025, .metal))
            p.append(Plan.disc(end - dir * 0.35, axis: dir, radius: Self.minePlate, thickness: 0.04, .dark))
        case .band, .straps:
            for (i, hold) in holds.enumerated() {
                guard let tie = wheels[i == 0 ? "r" : "l"] else { continue }
                // A handle across the palm, the band (or strap) back to its anchor.
                p.append(Plan.rod(hold.at - hold.across * 0.06, hold.at + hold.across * 0.06, CableHandlesStaging.gripRadius, .dark))
                p += line(from: hold.at, to: tie, i == 0 ? "r" : "l", frame, load == .band ? 0.008 : 0.012, load == .band ? .accent : .dark)
            }
        case .dumbbells:
            for hold in holds { p += BenchStagings.dumbbell(hold.at, axis: hold.across) }
        case .hands:
            break
        }
        return (frame, p)
    }
}

import Foundation

// MARK: - Bent-over row with any load

/// The bent-over row of the family's own keyframes (and of its alternating and bent-over
/// shoulder-blade subtypes) with whatever the name says is lifted: a barbell, an EZ bar, a
/// trap bar, a dumbbell or kettlebell or water bottle in each hand, one plate held by its rim,
/// a sandbag, a band or a towel under the feet, a cable from a low pulley in front, straps to a
/// weight sled, or a T-bar anchored on the floor behind the heels.
///
/// The body stands on two planted feet with the trunk at the keyframes' lean, balanced over the
/// feet with the load. Each hand travels from hanging under its shoulder to beside the lower
/// ribs (a bar: to the lower ribs), as far along as its own elbow is bent, so in the alternating
/// rows one arm rows while the other holds its weight long.
struct BentRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Load: Sendable, Equatable {
        case barbell, ezBar, trapBar, dumbbells, kettlebells, bottles, plate, sandbag, band, towel, cable, sled, tBar
    }
    /// Palms down, palms up, palms facing, or turning from down at the reach to facing at the top.
    enum Hand: Sendable, Equatable { case over, under, neutral, turning }

    static let mass = 0.5
    /// Where a single bar touches the front of the body at the squeeze (as the barbell row).
    static let atRibs = FreeWeightRowStaging.atRibs
    /// Where each hand finishes beside the lower ribs, in the rib cage's axes, for the right
    /// hand; the left is its mirror. The armpit row comes higher, beside the chest.
    static let besideRibs = V(-0.2, -0.04, -0.08), besideChest = V(-0.19, -0.06, 0.06)

    let lifter: FreeWeightLifter
    let load: Load
    let hand: Hand
    let rope: Bool
    let armpit: Bool
    let wide: Bool
    let progress: [String: FreeWeightRange]
    let lean: Double?
    /// The alternating twist row turns the chest open toward the rowing arm.
    let twist: Bool
    let kinds: [PropKind]
    let fixed: [PropPiece]
    /// The cable's pulley, the sled's ring or the T-bar's pivot.
    let anchor: V

    /// The loads whose two hands are on one rigid thing.
    var together: Bool { [.barbell, .ezBar, .trapBar, .plate, .sandbag, .tBar].contains(load) || (load == .cable && !rope) }

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let sub = guide.subtypeID
        guard sub == nil || sub == "alternating" || sub == "scapular-bent", let hip = body.head["femur.l"] else { return nil }
        let words = LegLoad.words(guide)
        guard words.contains("row") || words.contains("batwing") else { return nil }
        // Other pictures: on a bench, a machine seat, the floor, a plank, one arm.
        guard words.isDisjoint(with: ["seated", "sitting", "lying", "incline", "bench", "chest", "smith", "landmine",
                                      "renegade", "plank", "inverted", "one", "single", "kneeling", "standing", "upright"])
        else { return nil }
        // The barbell bent-over rows of the family's own names keep their own staging.
        if sub == nil, FreeWeightRowStaging(guide, body) != nil { return nil }
        let load: Load
        switch guide.equipment {
        case "barbell": load = words.contains("lever") ? .tBar : .barbell
        case "ez-bar": load = .ezBar
        case "trap-bar": load = .trapBar
        case "dumbbell": load = .dumbbells
        case "kettlebell": load = .kettlebells
        case "plate": load = .plate
        case "sandbag": load = .sandbag
        case "weighted": load = words.contains("bottle") ? .bottles : .dumbbells
        case "band": load = .band
        case "cable-stack": load = .cable
        case "machine": guard words.contains("sled") else { return nil }; load = .sled
        case nil: guard words.contains("towel") else { return nil }; load = .towel
        default: return nil
        }
        self.load = load
        // A cable row whose palms turn holds two handles, as a rope's two ends.
        rope = words.contains("rope") || (load == .cable && words.contains("rotational"))
        armpit = words.contains("armpit")
        wide = words.contains("wide") || words.contains("batwing")
        let under = words.contains("reverse") || words.contains("underhand") || words.contains("supinated")
        let close = words.contains("close") || words.contains("narrow")
        if words.contains("rotational") || (words.contains("pronated") && words.contains("neutral")) {
            hand = .turning
        } else if under {
            hand = .under
        } else if words.contains("pronated") || wide {
            hand = .over
        } else {
            switch load {
            case .barbell, .ezBar, .plate, .sandbag: hand = .over
            case .cable: hand = rope ? .neutral : .over
            default: hand = .neutral
            }
        }
        let half: Double
        switch load {
        case .barbell, .ezBar: half = wide ? 0.42 : close ? 0.16 : under ? 0.22 : 0.3
        case .trapBar: half = 0.29
        case .plate: half = 0.12
        case .sandbag: half = 0.2
        case .tBar: half = 0.06
        case .cable: half = rope ? 0.08 : wide ? 0.36 : close ? 0.12 : 0.22
        default: half = wide ? 0.3 : close ? 0.13 : 0.2
        }
        let tool: FreeWeightTool = [.barbell, .ezBar, .trapBar, .plate].contains(load) ? .barbell : .dumbbells
        guard let lifter = FreeWeightLifter(body, tool, stance: hip.x + (load == .tBar || words.contains("gorilla") ? 0.12 : 0.03),
                                            turnout: 12, grip: half) else { return nil }
        self.lifter = lifter
        progress = ["r": FreeWeightRange(guide.keyframes, "elbowFlex"),
                    "l": FreeWeightRange(guide.keyframes, sub == "alternating" ? "elbowFlexL" : "elbowFlex")]
        // The Pendlay row is done with the chest level with the floor.
        lean = words.contains("pendlay") ? 84 : nil
        twist = words.contains("twist") && sub == "alternating"

        var kinds: [PropKind]
        switch load {
        case .barbell, .tBar: kinds = [.barbell]
        case .ezBar: kinds = [.ezBar]
        case .trapBar: kinds = [.trapBar]
        case .dumbbells, .bottles: kinds = [.dumbbell]
        case .kettlebells: kinds = [.kettlebell]
        case .plate: kinds = [.plate]
        case .sandbag: kinds = [.sandbag]
        case .band, .towel: kinds = [.band]
        case .cable: kinds = [.cable]
        case .sled: kinds = [.sled]
        }
        self.kinds = kinds

        // The fixed pieces, from where the weight hangs at the reach.
        var p: [PropPiece] = []
        var anchor = V(0, 0, 0)
        let toes = lifter.feet.map(\.toe.y).min() ?? -0.2
        if let first = guide.keyframes.first?.pose {
            let start = Self.solve(lifter, Self.leaning(first, lean), together: true, half: half, progress: progress,
                                   armpit: armpit, tBarPivot: nil)
            let bar = start.centre
            switch load {
            case .cable:
                anchor = V(0, toes - 0.75, 0.2)
                p += CableKit.mastStation(pulley: anchor, top: 2.2).pieces
            case .sled:
                anchor = V(0, toes - 0.95, 0.3)
                p += CardioSledStaging.sled(at: V(0, anchor.y - 0.4, 0), half: 0.4, posts: nil, eye: anchor)
            case .tBar:
                // The T-bar's end sits in a pivot on the floor behind the heels; the bar runs
                // between the legs to the handle.
                anchor = V(0, 1.25, 0.06)
                p.append(Plan.box(V(0, anchor.y + 0.05, 0.02), (0.3, 0.3, 0.04), .metal))
                p.append(Plan.rod(V(0, anchor.y, 0.04), anchor + V(0, 0, 0.06), 0.035, .dark))
            default:
                break
            }
            if words.contains("deadstop") || (words.contains("rack") && load == .barbell) {
                // Safety arms of a rack under the bar where it rests at the bottom of each rep.
                let top = bar.z - LegWeights.barRadius
                for x in [-0.56, 0.56] {
                    p.append(Plan.box(V(x, bar.y, top - 0.025), (0.06, 0.7, 0.05), .metal))
                    p.append(Plan.box(V(x, bar.y + 0.3, (top + 0.9) / 2), (0.06, 0.06, top + 0.9), .metal))
                    p.append(Plan.box(V(x, bar.y + 0.3, 0.02), (0.08, 0.7, 0.04), .metal))
                }
            }
            if words.contains("head"), words.contains("supported"), let at = start.h["head"], let rest = body.head["head"],
               let tip = body.tail["head"] {
                // The forehead rests on a small pad on a post (the top of an upright bench back).
                let turn = start.g["head"] ?? .identity
                let face = turn * Body3D.forward
                let forehead = at + turn * ((tip - rest) * 0.62) + face * 0.095
                let pad = forehead + face * 0.035
                p.append(Plan.box(pad, (0.2, 0.14, 0.05), x: V(1, 0, 0), z: face * -1, .pad))
                let foot = V(pad.x, pad.y, 0)
                p.append(Plan.rod(foot, pad + face * 0.03, 0.03, .metal))
                p.append(Plan.box(foot + V(0, 0, 0.02), (0.4, 0.4, 0.04), .metal))
            }
            if words.contains("wall") {
                // A wall the seat rests against, behind the hips.
                let back = start.frame.heads["pelvis"].map { V($0) }?.y ?? 0.3
                p.append(Plan.box(V(0, back + 0.16 + 0.05, 0.8), (1.4, 0.1, 1.6), .pad))
            }
        }
        self.anchor = anchor
        fixed = p
    }

    static func leaning(_ pose: JointPose, _ lean: Double?) -> JointPose {
        guard let lean else { return pose }
        var pose = pose
        let extra = lean - (pose.angles["trunk"] ?? lean)
        pose.angles["trunk"] = lean
        pose.angles["hipFlex"] = (pose.angles["hipFlex"] ?? 90) + extra
        return pose
    }

    struct Solved {
        var frame: BodyFrame
        var hands: [String: V]
        var across: [String: V]
        var centre: V
        var g: [String: M]
        var h: [String: V]
    }

    /// The body and where each hand goes. `together` keeps both hands on one bar's line.
    static func solve(_ lifter: FreeWeightLifter, _ pose: JointPose, together: Bool, half: Double,
                      progress: [String: FreeWeightRange], armpit: Bool, tBarPivot: (V, Double)?,
                      hand: Hand = .over, flare: Double = 0.3) -> Solved {
        let body = lifter.body
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let (mid, reach) = lifter.shoulders(rel)
        var h = body.stand(&g, on: lifter.feet, knee: pose.angles["kneeFlex"] ?? 0, kneeTurn: lifter.kneeTurn,
                           load: (mid + V(0, 0, -0.7 * reach), mass), sitBack: 0.5)
        let root = h["pelvis"] ?? V(0, 0, 0)
        let thorax = g["thorax"] ?? .identity
        let low = lifter.hang(g, h, back: 0)
        var hands: [String: V] = [:], across: [String: V] = [:]
        var centre = low
        if together {
            var high = low
            if let ribs = h["thorax"], let rest = body.head["thorax"] { high = ribs + thorax * (atRibs - rest) }
            high.x = 0
            centre = mix(low, high, progress["r"]?(pose) ?? 0)
            centre.z = max(centre.z, lifter.tool.lowest)
            if let (pivot, length) = tBarPivot {
                // On the T-bar's arc about its pivot.
                let dz = centre.z - pivot.z
                centre.y = pivot.y - max(0.05, length * length - dz * dz).squareRoot()
            }
            for (s, m) in FreeWeightLifter.sides { hands[s] = centre + V(-m * half, 0, 0) }
        } else {
            for (s, m) in FreeWeightLifter.sides {
                var beside = armpit ? besideChest : besideRibs
                beside.x *= m
                var high = low + V(-m * half, 0, 0)
                if let ribs = h["thorax"] { high = ribs + thorax * beside }
                hands[s] = mix(low + V(-m * half, 0, 0), high, progress[s]?(pose) ?? 0)
            }
        }
        for (s, m) in FreeWeightLifter.sides {
            let u = progress[s]?(pose) ?? 0
            let line: V
            switch hand {
            case .over: line = V(-m, 0, 0)
            case .under: line = V(m, 0, 0)
            case .neutral: line = V(0, 1, 0)
            case .turning: line = (V(-m, 0, 0) * (1 - u) + V(0, 1, 0) * u).unit
            }
            across[s] = line
            guard let grip = lifter.grips[s], let at = hands[s] else { continue }
            let out = hand == .under ? 0.2 : together && hand == .over ? 0.8 : flare
            body.hold(s, grip, at: at, across: line, pole: thorax * V(-m * out, 1, -0.2), &g, h)
        }
        h = body.place(g, root: root)
        return Solved(frame: body.made(g, h, floor: 0), hands: hands, across: across, centre: centre, g: g, h: h)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = Self.leaning(pose, lean)
        if twist {
            // The rowing side's shoulder turns up and back, up to 25 degrees.
            pose.angles["trunkRot"] = -25 * ((progress["r"]?(pose) ?? 0) - (progress["l"]?(pose) ?? 0))
        }
        let half = lifter.half
        let pivot: (V, Double)? = load == .tBar ? (anchor, Self.tBarLength) : nil
        let s = Self.solve(lifter, pose, together: together, half: half, progress: progress, armpit: armpit,
                           tBarPivot: pivot, hand: hand, flare: wide ? 0.9 : 0.3)
        return (s.frame, props(s))
    }

    static let tBarLength = 1.55

    func props(_ s: Solved) -> [PropPiece] {
        var p: [PropPiece] = []
        let c = s.centre
        switch load {
        case .barbell:
            p += LegWeights.barbell(c)
        case .ezBar:
            // A short bar with its grips kinked: straight ends, two bends either side of the middle.
            p.append(Plan.rod(c - V(0.08, 0, 0), c + V(0.08, 0, 0), LegWeights.barRadius, .metal))
            for m in [-1.0, 1.0] {
                p.append(Plan.rod(c + V(m * 0.08, 0, 0), c + V(m * 0.2, -0.025, 0), LegWeights.barRadius, .metal))
                p.append(Plan.rod(c + V(m * 0.2, -0.025, 0), c + V(m * 0.32, 0, 0), LegWeights.barRadius, .metal))
                p.append(Plan.rod(c + V(m * 0.32, 0, 0), c + V(m * 0.62, 0, 0), 0.025, .metal))
                p.append(Plan.disc(c + V(m * 0.5, 0, 0), axis: V(1, 0, 0), radius: 0.2, thickness: 0.05, .plate))
            }
        case .trapBar:
            // A hexagon round the body with a handle inside each long side, and the sleeves.
            let pts = [V(-0.42, 0, 0), V(-0.28, -0.45, 0), V(0.28, -0.45, 0), V(0.42, 0, 0), V(0.28, 0.45, 0), V(-0.28, 0.45, 0)]
            for k in 0..<6 { p.append(Plan.rod(c + pts[k], c + pts[(k + 1) % 6], 0.016, .metal)) }
            for m in [-1.0, 1.0] {
                let x = m * lifter.half
                p.append(Plan.rod(c + V(x, -0.08, 0), c + V(x, 0.08, 0), LegWeights.barRadius + 0.002, .dark))
                p.append(Plan.rod(c + V(x, -0.08, 0), c + V(m * 0.36, -0.12, 0), 0.012, .metal))
                p.append(Plan.rod(c + V(x, 0.08, 0), c + V(m * 0.36, 0.12, 0), 0.012, .metal))
                p.append(Plan.rod(c + V(m * 0.42, 0, 0), c + V(m * 0.85, 0, 0), 0.025, .metal))
                p.append(Plan.disc(c + V(m * 0.72, 0, 0), axis: V(1, 0, 0), radius: LegWeights.plateRadius, thickness: 0.06, .plate))
            }
        case .dumbbells:
            for (side, at) in s.hands { p += LegWeights.dumbbell(at, along: s.across[side] ?? V(1, 0, 0)) }
        case .kettlebells:
            for at in s.hands.values { p += LegWeights.kettlebell(handle: at, halfHorns: 0.065, radius: 0.012) }
        case .bottles:
            // A water bottle in each fist, lying through it.
            for (side, at) in s.hands {
                let a = s.across[side] ?? V(1, 0, 0)
                p.append(Plan.rod(at - a * 0.1, at + a * 0.14, 0.038, .accent))
                p.append(Plan.rod(at + a * 0.14, at + a * 0.17, 0.014, .dark))
            }
        case .plate:
            // Held by the top of its rim; the plate hangs face forward below the hands.
            p.append(Plan.disc(c - V(0, 0, 0.12), axis: V(0, 1, 0), radius: 0.16, thickness: 0.035, .plate))
        case .sandbag:
            p.append(Plan.rod(c - V(0.32, 0, 0.13), c + V(0.32, 0, -0.13), 0.13, .dark))
            for at in s.hands.values { p.append(Plan.rod(at - V(0.06, 0, 0), at + V(0.06, 0, 0), 0.016, .dark)) }
        case .band, .towel:
            // Stood on under the middle of each foot; each end comes up to a hand.
            for f in lifter.feet {
                guard let at = s.hands[f.side] else { continue }
                let under = V(f.ankle.x, f.ankle.y - 0.05, 0.012)
                if load == .band {
                    let line = s.across[f.side] ?? V(1, 0, 0)
                    p.append(Plan.rod(at - line * 0.065, at + line * 0.065, 0.015, .dark))
                    p.append(Plan.rod(at, under, 0.007, .accent))
                } else {
                    p.append(Plan.rod(at + V(0, 0, 0.05), under, 0.018, .accent))
                }
            }
            if let r = lifter.feet.first, let l = lifter.feet.last {
                p.append(Plan.rod(V(r.ankle.x, r.ankle.y - 0.05, 0.012), V(l.ankle.x, l.ankle.y - 0.05, 0.012),
                                  load == .band ? 0.007 : 0.018, .accent))
            }
        case .cable:
            let rim = CableKit.rim(anchor, from: c, side: V(0, 0, 1))
            let eye = c + (rim - c).unit * 0.12
            if rope {
                for at in s.hands.values {
                    p.append(Plan.rod(eye, at + (at - eye).unit * 0.05, CableKit.rope, .dark))
                }
            } else {
                let end = V(max(0.25, lifter.half + 0.12), 0, 0)
                p.append(Plan.rod(c - end, c + end, SeatedRowGripStaging.barRadius, .metal))
                p += CableKit.swivel(from: c, eye: eye)
            }
            p.append(Plan.ball(eye, 0.014, .metal))
            p.append(Plan.rod(eye, rim, CableKit.cable, .cable))
        case .sled:
            for (side, at) in s.hands {
                let line = s.across[side] ?? V(0, 1, 0)
                p.append(Plan.rod(at - line * 0.065, at + line * 0.065, CardioSledStaging.handleRadius, .dark))
                p.append(Plan.rod(at, anchor, 0.008, .dark))
            }
        case .tBar:
            // The bar from its pivot to just past the handle, a plate on its end, and the
            // V-handle hooked under it.
            let dir = (c - anchor).unit
            let tip = anchor + dir * (Self.tBarLength + 0.25)
            let onBar = anchor + dir * Self.tBarLength + V(0, 0, 0.06)
            p.append(Plan.rod(anchor, tip, 0.025, .metal))
            p.append(Plan.disc(anchor + dir * (Self.tBarLength + 0.12), axis: dir, radius: 0.16, thickness: 0.05, .plate))
            for at in s.hands.values {
                p.append(Plan.rod(at - V(0, 0.06, 0), at + V(0, 0.06, 0), 0.015, .dark))
                p.append(Plan.rod(at, onBar, 0.012, .metal))
            }
        }
        return p
    }
}

// MARK: - Seated cable rows by name

/// The seated cable rows whose names the cable group leaves to the plain picture: a handle and
/// a pulley read from each name, on the starter row's bench (or the knees), as SeatedRowGripStaging
/// draws them.
enum RowCableSeats {
    static func make(_ guide: HowToGuide, _ body: Body3D) -> (any BodyStaging)? {
        guard guide.equipment == "cable-stack" else { return nil }
        switch (guide.subtypeID, guide.exerciseName) {
        case ("seated", "cable front seated row"):
            return SeatedRowGripStaging(guide, body, handle: .close)
        case ("seated", "cable decline seated wide-grip row"):
            return SeatedRowGripStaging(guide, body, handle: .barOver, halfGrip: 0.36)
        case ("seated", "cable rope crossover seated row"), ("seated", "cable low row with rope attachment"):
            return SeatedRowGripStaging(guide, body, handle: .rope)
        case ("seated", "cable elevated row"):
            // As the rope elevated seated row: the handle from a pulley above the hips.
            return SeatedRowGripStaging(guide, body, handle: .close, from: .high)
        case ("seated", "cable upper row"):
            // A wide bar from a high pulley to the top of the chest, the elbows out.
            return SeatedRowGripStaging(guide, body, handle: .barOver, halfGrip: 0.3, from: .high)
        case ("seated", "cable thibaudeau kayak row"):
            return SeatedRowGripStaging(guide, body, handle: .barOver, halfGrip: 0.36, from: .overhead)
        case ("seated", "cable seated one arm alternate row"), ("seated-twist", _):
            return SeatedRowGripStaging(guide, body, handle: .single)
        default:
            return nil
        }
    }
}

// MARK: - Seated band row

/// Sitting on the floor with the legs out and a little bent, a band looped round the soles of
/// the feet (or a towel, held taut), a handle on each end. The body and the hands are the
/// floor-seated cable row's; the band runs from each handle to the sole of its foot.
struct SeatedBandRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    let inner: SeatedRowGripStaging
    let towel: Bool
    /// The middle of each sole, where the band goes round it.
    let soles: [String: V]
    let kinds: [PropKind]
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let sub = guide.subtypeID
        guard sub == "seated" || sub == "seated-twist" || sub == "seated-one-arm" else { return nil }
        let words = LegLoad.words(guide)
        towel = guide.equipment == nil && words.contains("towel")
        guard guide.equipment == "band" || towel, words.contains("row"),
              words.isDisjoint(with: ["kneeling", "standing", "bench", "chair", "lying"]),
              words.isSubset(of: ["band", "resistance", "seated", "row", "straight", "back", "wide", "narrow", "grip", "high",
                                  "underhand", "one", "arm", "twisting", "alternate", "low", "with", "twist", "towel", "close"])
        else { return nil }
        let one = sub != "seated"
        let handle: SeatedRowGripStaging.Handle
        var half = 0.0
        if one {
            handle = .single
        } else if words.contains("underhand") {
            (handle, half) = (.barUnder, 0.19)
        } else if words.contains("wide") {
            (handle, half) = (.barOver, 0.32)
        } else if towel {
            (handle, half) = (.barOver, 0.2)
        } else {
            handle = .close
        }
        let from: SeatedRowGripStaging.Pulley = words.contains("high") ? .high : .low
        guard let inner = SeatedRowGripStaging(guide, body, handle: handle, halfGrip: half, seat: .floor, from: from),
              let rAnkle = body.head["foot.r"], let rToe = body.tail["toes.r"] else { return nil }
        self.inner = inner
        // Halfway down the sole, just outside it.
        let sole = V(0, -0.06, -(rAnkle.z - rToe.z) - 0.025)
        var soles: [String: V] = [:]
        for (s, at) in inner.ankles { soles[s] = at + inner.foot * sole }
        self.soles = soles
        kinds = towel ? [] : [.band]
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let at = inner.layout(pose)
        var p: [PropPiece] = []
        let sides = inner.handle == .single ? ["r"] : ["r", "l"]
        if towel, let r = at.hands["r"], let l = at.hands["l"], let sr = soles["r"], let sl = soles["l"] {
            // A rolled towel round the soles, its ends in the fists.
            p.append(Plan.rod(r - V(0.08, 0, 0), l + V(0.08, 0, 0), 0.022, .accent))
            p.append(Plan.rod(r, sr, 0.02, .accent))
            p.append(Plan.rod(l, sl, 0.02, .accent))
            p.append(Plan.rod(sr, sl, 0.02, .accent))
        } else {
            for s in sides {
                guard let hand = at.hands[s], let sole = soles[s] else { continue }
                let line = at.across[s] ?? V(0, 0, 1)
                p.append(Plan.rod(hand - line * 0.065, hand + line * 0.065, 0.015, .dark))
                p.append(Plan.rod(hand, sole, 0.008, .accent))
            }
            // The band's loop across both soles (round the right foot alone for one arm).
            if let sr = soles["r"], let sl = soles["l"] {
                p.append(Plan.rod(sr, inner.handle == .single ? sr + V(0.06, 0, 0) : sl, 0.008, .accent))
            }
        }
        return (at.frame, p)
    }
}

// MARK: - One-arm and chest-supported rows on other equipment

/// A row that is another staged row's movement with different equipment in the hand: the body
/// is staged as that row (by its name), and what that row's hand holds is replaced. A barbell
/// held at its middle in one hand; a machine's lever turning on an axle in front; a Smith bar
/// on its two rails; a stirrup on a cable from a high pulley in front; or bands from a T-bar
/// lever's handles down to the floor.
struct RowProxyStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Load: Sendable { case same, barbell, lever, smith, cable, bands }
    /// What the stand-in row's hand holds.
    enum Held: Sendable { case kettlebell, dumbbell, none }

    let inner: any BodyStaging
    let load: Load
    let held: Held
    let wide: Bool
    /// The pulley (or the lever's axle) for each hand; the band's floor anchor for each hand.
    let anchors: [String: V]
    let kinds: [PropKind]
    let fixed: [PropPiece]

    static let leverAhead = 0.9

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let one = "kettlebell one arm row", chestOne = "dumbbell single arm chest supported row"
        let plan: (name: String, equipment: String, load: Load, held: Held)
        switch guide.exerciseName {
        case "barbell one arm bent over row": plan = (one, "kettlebell", .barbell, .kettlebell)
        case "lever one arm bent over row": plan = ("landmine one arm bent over row", "landmine", .same, .none)
        case "lever bent over single arm lats focused row": plan = (one, "kettlebell", .lever, .kettlebell)
        case "smith one arm row", "smith single arm bent over row": plan = (one, "kettlebell", .smith, .kettlebell)
        case "lever bent over single arm neutral grip row (with chest support)",
             "lever bent over single arm wide grip row (with chest support)": plan = (chestOne, "dumbbell", .lever, .dumbbell)
        case "cable single arm high row with chest support": plan = (chestOne, "dumbbell", .cable, .dumbbell)
        case "cable high row with chest support": plan = ("dumbbell chest supported row", "dumbbell", .cable, .dumbbell)
        case "lever lying banded t bar row": plan = ("lever lying t bar row", "machine", .bands, .none)
        // A seated lever row with the handles pulled down and back, palms up: the reverse-grip
        // high row machine.
        case "lever reverse grip vertical row": plan = ("lever reverse grip high row (plate loaded)", "machine", .same, .none)
        default: return nil
        }
        var stand = guide
        stand.exerciseName = plan.name
        stand.equipment = plan.equipment
        guard let inner = Stagings.make(stand, body), !(inner is RowProxyStaging) else { return nil }
        self.inner = inner
        load = plan.load
        held = plan.held
        wide = guide.exerciseName.contains("wide")

        // Where each hand goes through the loop.
        var path: [String: [V]] = [:]
        for k in 0...24 {
            let made = inner.frame(Figure.smooth(guide.keyframes, at: Double(k) / 24))
            for (s, at) in Self.hands(made, held: plan.held) { path[s, default: []].append(at) }
        }
        guard !path.isEmpty || plan.load == .same else { return nil }
        var anchors: [String: V] = [:]
        var p = inner.fixed
        var kinds = inner.kinds.filter { ![PropKind.dumbbell, .kettlebell].contains($0) }
        for (s, points) in path {
            guard let front = points.map(\.y).min(), let low = points.map(\.z).min(), let high = points.map(\.z).max(),
                  let x = points.first?.x else { continue }
            switch plan.load {
            case .lever:
                // The axle in front, level with the middle of the hand's travel, on two posts.
                let axle = V(x, front - Self.leverAhead, max(0.3, (low + high) / 2))
                anchors[s] = axle
                for dx in [-0.12, 0.12] {
                    p.append(Plan.box(V(x + dx, axle.y, (axle.z + 0.05) / 2), (0.06, 0.06, axle.z + 0.05), .metal))
                }
                p.append(Plan.rod(axle - V(0.14, 0, 0), axle + V(0.14, 0, 0), 0.025, .metal))
                p.append(Plan.box(V(x, axle.y + 0.2, 0.025), (0.4, 0.8, 0.05), .metal))
            case .cable:
                // A pulley in front, a little above the middle of the hand's travel: the hand
                // pulls back and a little down from it.
                let pulley = V(x, front - 1.0, (low + high) / 2 + 0.15)
                anchors[s] = pulley
                p += CableKit.mastStation(pulley: pulley, top: max(2.2, pulley.z + 0.3)).pieces
            case .bands:
                anchors[s] = V(x * 1.3, points[0].y, 0.02)
                p.append(Plan.box(V(x * 1.3, points[0].y, 0.02), (0.1, 0.1, 0.04), .metal))
            case .smith:
                // The rails where the hand is at the top of the row, as a Smith row's.
                let top = points.max { $0.z < $1.z } ?? points[0]
                anchors[s] = top
                p += MachineSmithStaging.rails(x: 0.6, y: top.y)
            case .barbell, .same:
                break
            }
        }
        self.anchors = anchors
        switch plan.load {
        case .barbell: kinds.append(.barbell)
        case .lever: kinds.append(.machine)
        case .smith: kinds.append(.smith)
        case .cable: kinds.append(.cable)
        case .bands: kinds.append(.band)
        case .same: break
        }
        self.kinds = kinds
        fixed = p
    }

    /// The middle of what each hand holds in the stand-in row's frame, right hand first.
    static func hands(_ made: (body: BodyFrame, props: [PropPiece]), held: Held) -> [String: V] {
        var found: [V] = []
        switch held {
        case .kettlebell:
            for piece in made.props where piece.shape == .sphere && abs(piece.size[0] - 0.2) < 0.01 {
                found.append(V(piece.center) + V(0, 0, 0.14))
            }
        case .dumbbell:
            for piece in made.props where piece.shape == .cylinder && abs(piece.size[0] - 2 * LegWeights.dumbbellGrip) < 0.002
                && abs(piece.size[2] - 0.26) < 0.01 {
                found.append(V(piece.center))
            }
        case .none:
            for s in ["r", "l"] { if let at = made.body.heads["hand.\(s)"] { found.append(V(at)) } }
        }
        // The right hand is on the -x side.
        found.sort { $0.x < $1.x }
        if found.count == 1 { return ["r": found[0]] }
        if found.count >= 2 { return ["r": found[0], "l": found[found.count - 1]] }
        return [:]
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let made = inner.frame(pose)
        guard load != .same else { return made }
        let hands = Self.hands(made, held: held)
        // What the stand-in row held goes.
        var p = made.props.filter { piece in !hands.values.contains { (V(piece.center) - $0).length < 0.32 } }
        if held == .none { p = made.props }
        for (s, at) in hands {
            switch load {
            case .barbell:
                // Held at its middle, the bar along the body's line, front to back.
                p += LegWeights.barbell(at, along: V(0, 1, 0))
            case .lever:
                guard let axle = anchors[s] else { continue }
                let grip = wide ? V(1, 0, 0) : V(0, 1, 0)
                p.append(Plan.rod(at - grip * 0.07, at + grip * 0.07, 0.017, .dark))
                let end = at + V(0, 0, 0.06)
                p.append(Plan.rod(end, axle, 0.024, .metal))
                p.append(Plan.rod(at, end, 0.02, .metal))
                let peg = end + (axle - end).unit * 0.3
                // The plate's peg points out, away from the body's middle.
                let out = at.x < 0 ? -1.0 : 1.0
                p.append(Plan.rod(peg, peg + V(out * 0.13, 0, 0), 0.02, .metal))
                p.append(Plan.disc(peg + V(out * 0.08, 0, 0), axis: V(1, 0, 0), radius: min(0.17, max(0.06, peg.z - 0.01)),
                                   thickness: 0.05, .plate))
            case .smith:
                guard let rail = anchors[s] else { continue }
                // The bar on the rails' line, at the hand's height.
                let bar = V(0, rail.y, at.z)
                p.append(Plan.rod(bar - V(1.0, 0, 0), bar + V(1.0, 0, 0), LegWeights.barRadius, .metal))
                for m in [-1.0, 1.0] {
                    p.append(Plan.box(bar + V(m * 0.6, 0, 0), (0.08, 0.06, 0.1), .metal))
                    p.append(Plan.disc(bar + V(m * 0.78, 0, 0), axis: V(1, 0, 0), radius: 0.2, thickness: 0.05, .plate))
                }
            case .cable:
                guard let pulley = anchors[s] else { continue }
                let rim = CableKit.rim(pulley, from: at, side: V(0, 1, -1).unit)
                let line = (rim - at).unit
                let across = (V(0, 0, 1) - line * line.z).unit
                let a = at - across * 0.065, b = at + across * 0.065
                p.append(Plan.rod(a, b, 0.015, .dark))
                let eye = at + line * 0.1
                for e in [a, b] { p.append(Plan.rod(e, eye, 0.005, .metal)) }
                p.append(Plan.ball(eye, 0.014, .metal))
                p.append(Plan.rod(eye, rim, CableKit.cable, .cable))
            case .bands:
                guard let anchor = anchors[s] else { continue }
                p.append(Plan.rod(at, anchor, 0.009, .accent))
            case .same:
                break
            }
        }
        return (made.body, p)
    }
}

// MARK: - Supine floor row

/// Lying face up on the floor, knees bent and feet flat, upper arms on the floor by the sides
/// and the elbows bent with the forearms up: pressing the elbows down lifts the upper back off
/// the floor, the hips staying down. The keyframes lift the trunk; the arm turns back until the
/// elbow stays on the floor.
struct SupineFloorRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// How far the middle of the elbow sits above the floor it rests on.
    static let elbowPad = 0.045

    let body: Body3D
    let ankles: [String: V]
    let kinds: [PropKind] = []
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "floor-supine", guide.equipment == nil, let first = guide.keyframes.first?.pose else { return nil }
        self.body = body
        let (_, h) = Self.lie(body, first)
        var ankles: [String: V] = [:]
        for s in ["r", "l"] { if let a = h["foot.\(s)"] { ankles[s] = V(a.x, a.y, body.ankleHeight) } }
        self.ankles = ankles
    }

    /// The posed body put down with the back of the pelvis on the floor: the hip joints are
    /// the skin's depth behind the back above it.
    static func lie(_ body: Body3D, _ pose: JointPose) -> (g: [String: M], h: [String: V]) {
        let g = body.rotations(pose)
        var h = body.place(g, root: V(0, 0, 0))
        let hips = ((h["femur.r"] ?? V(0, 0, 0)) + (h["femur.l"] ?? V(0, 0, 0))) * 0.5
        h = body.place(g, root: V(0, 0, MachineFit.back - hips.z))
        return (g, h)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        // Turn the upper arms back until the elbows are down on the floor.
        func elbows(_ extra: Double) -> Double {
            var p = pose
            for k in ["shoulderFlex", "shoulderFlexL"] { p.angles[k] = (pose.angles[k] ?? pose.angles["shoulderFlex"] ?? 0) - extra }
            let h = Self.lie(body, p).h
            return min(h["ulna.r"]?.z ?? 0, h["ulna.l"]?.z ?? 0)
        }
        var less = -10.0, more = 60.0
        for _ in 0..<24 {
            let mid = (less + more) / 2
            if elbows(mid) > Self.elbowPad { less = mid } else { more = mid }
        }
        var posed = pose
        for k in ["shoulderFlex", "shoulderFlexL"] { posed.angles[k] = (pose.angles[k] ?? pose.angles["shoulderFlex"] ?? 0) - less }
        var (g, h) = Self.lie(body, posed)
        let root = h["pelvis"] ?? V(0, 0, 0)
        for s in ["r", "l"] {
            guard let ankle = ankles[s] else { continue }
            body.plant(s, ankle: ankle, foot: .identity, pole: V(0, 0, 1), &g, h)
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), [])
    }
}

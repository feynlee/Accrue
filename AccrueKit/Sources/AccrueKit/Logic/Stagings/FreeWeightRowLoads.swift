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
        rope = words.contains("rope")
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

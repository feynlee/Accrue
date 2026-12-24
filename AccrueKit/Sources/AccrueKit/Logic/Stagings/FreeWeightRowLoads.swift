import Foundation

// MARK: - Bent-over row with any load

/// The weight stack of a row on a cable: its plates rest at the reach, when the cable is
/// drawn out least, and rise as far as the pull draws the cable out.
struct RowStack: Sendable {
    /// Where the stack stands and how tall its frame is.
    let x, y, height: Double
    /// The cable drawn out at the reach.
    let slack: Double

    /// `pieces` gives what the staging draws for a posture.
    init(x: Double = 0, y: Double, height: Double = 2.2, _ keys: [Keyframe], _ pieces: (JointPose) -> [PropPiece]) {
        (self.x, self.y, self.height) = (x, y, height)
        slack = keys.map { Self.drawn(pieces($0.pose), x) }.min() ?? 0
    }

    /// The longest cable from a handle, of those nearest to the stack.
    static func drawn(_ p: [PropPiece], _ x: Double) -> Double {
        let cables = p.filter { $0.finish == .cable }
        let near = cables.map { abs($0.center[0] - x) }.min() ?? 0
        return cables.filter { abs($0.center[0] - x) < near + 0.15 }.map { $0.size[2] }.max() ?? 0
    }

    func plates(_ p: [PropPiece]) -> [PropPiece] {
        CableKit.moved(liftedPlates(y: y, height: height, travel: max(0, Self.drawn(p, x) - slack)), turn: .identity, by: Body3D.V(x, 0, 0))
    }
}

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
    static let besideRibs = V(-0.21, -0.08, 0.02), besideChest = V(-0.2, -0.07, 0.06)
    /// A kettlebell hangs below the hand, so it finishes a little higher and further out, clear of
    /// the hip and the thigh.
    static let bellBesideRibs = V(-0.26, -0.06, 0.0)
    /// The gorilla row's thighs are out to the sides: the bell comes up in front of the hip.
    static let gorillaBesideRibs = V(-0.32, -0.13, 0.04)
    /// Two band handles held close together finish in front of the belly.
    static let beforeBelly = V(-0.13, -0.21, -0.02)
    /// A rope's end sticks out behind the hand, so it finishes a little further out and forward.
    static let ropeBesideRibs = V(-0.25, -0.16, 0.08)
    /// Dumbbells held across the body come up in front of the lower ribs, like a bar in two parts:
    /// the hands out past the waist, the heads just off the belly.
    static let acrossRibs = V(-0.27, -0.235, 0.0)
    /// A sandbag is thick: it stops higher up the trunk than a bar, in front of the ribs and clear
    /// of the thighs.
    static let bagHigher = V(0, -0.02, 0.06)
    /// The hands are close together on a plate's rim: it stops a little off the belly, so that the
    /// forearms stay in front of it.
    static let plateOff = V(0, -0.035, 0)
    /// The straight arms on a cable, from straight down (degrees, forward is negative), and the
    /// height of the low pulley they point at.
    static let alongCable = -52.0, pulleyHeight = 0.2
    /// The T-bar's handle meets the top of the belly.
    static let atBelly = V(0, -0.235, -0.035)

    let lifter: FreeWeightLifter
    let load: Load
    let hand: Hand
    let rope: Bool
    /// A rope with a knob at each end, not two handles.
    let twoEnds: Bool
    /// Where each hand finishes, from the joint at the bottom of the rib cage, for the right hand.
    let beside: V
    /// How far the straight arms slant back at the reach, in degrees: less for separate weights,
    /// which hang free and must clear the shins, and for a thick sandbag.
    let drawn: Double
    let wide: Bool
    let progress: [String: FreeWeightRange]
    /// The weight that must go round the legs (the rows whose weight comes close to them).
    let gear: Gear?
    /// How much further the trunk is bowed than in the keyframes, in degrees.
    let lean: Double?
    /// The gorilla row's weights stand on the floor (dumbbells on low blocks) at each reach:
    /// the height of the hands on their handles there.
    let rest: Double?
    /// The gorilla row's shoulder blade over the hand that presses down: as far forward as at the set.
    let planted: Double
    /// Where each hand holds its standing weight at the set.
    private(set) var stands: [String: V] = [:]
    let kinds: [PropKind]
    let fixed: [PropPiece]
    /// The cable's pulley, the sled's ring (at the reach) or the T-bar's pivot.
    let anchor: V
    /// The forehead on its pad, and the way the face points there.
    let brow: (at: V, face: V)?
    private(set) var stack: RowStack?
    /// The sled straps' length, from the hand to the ring.
    let strap: Double
    /// Each strand of a rope attachment, from the eye to the hand.
    static let ropeStrand = 0.34

    /// The loads whose two hands are on one rigid thing.
    var together: Bool { [.barbell, .ezBar, .trapBar, .plate, .sandbag, .tBar].contains(load) || (load == .cable && !rope) }

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let sub = guide.subtypeID
        guard sub == nil || ["bent-over-weights", "bent-over-cable", "head-supported", "t-bar", "alternating", "alternating-twist", "gorilla", "scapular-bent"].contains(sub),
              let hip = body.head["femur.l"] else { return nil }
        let words = LegLoad.words(guide)
        guard words.contains("row") || words.contains("batwing") else { return nil }
        // Other pictures: on a bench, a machine seat, the floor, a plank, one arm.
        guard words.isDisjoint(with: ["seated", "sitting", "lying", "incline", "bench", "chest", "smith", "landmine",
                                      "renegade", "plank", "inverted", "one", "single", "kneeling", "standing", "upright"])
            || sub == "head-supported" else { return nil }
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
        case "machine":
            // A sled pulled by straps, or a plate-loaded T-bar lever whose axle is behind the heels.
            if words.contains("sled") {
                load = .sled
            } else if words.contains("lever"), !words.isDisjoint(with: ["t", "bent"]),
                      words.isSubset(of: ["lever", "t", "bar", "row", "close", "grip", "plate", "loaded", "reverse", "bent",
                                          "over", "with", "v", "wide"]) {
                load = .tBar
            } else {
                return nil
            }
        case nil: guard words.contains("towel") else { return nil }; load = .towel
        default: return nil
        }
        self.load = load
        // A cable row whose palms turn holds two handles, as a rope's two ends.
        rope = words.contains("rope") || (load == .cable && words.contains("rotational"))
        twoEnds = load == .cable && words.contains("rope")
        let armpit = words.contains("armpit")
        wide = words.contains("wide") || words.contains("batwing")
        let under = words.contains("reverse") || words.contains("underhand") || words.contains("supinated")
        let close = words.contains("close") || words.contains("narrow")
        let gorilla = sub == "gorilla"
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
        let across = hand == .over || hand == .under
        beside = armpit ? Self.besideChest : close && load == .band ? Self.beforeBelly : rope ? Self.ropeBesideRibs
            : gorilla && load == .kettlebells ? Self.gorillaBesideRibs : load == .kettlebells ? Self.bellBesideRibs
            : across && (load == .dumbbells || load == .bottles) ? Self.acrossRibs : Self.besideRibs
        switch load {
        case .dumbbells, .bottles, .kettlebells: drawn = 8
        case .sandbag: drawn = 3
        // The cable pulls the long arms forward and down, toward its low pulley in front.
        case .cable: drawn = Self.alongCable
        default: drawn = FreeWeightRowStaging.drawnIn
        }
        let half: Double
        switch load {
        case .barbell, .ezBar: half = wide ? 0.42 : close ? 0.16 : under ? 0.22 : 0.3
        case .trapBar: half = 0.29
        case .plate: half = 0.12
        case .sandbag: half = 0.2
        case .tBar: half = wide ? 0.27 : under ? 0.2 : 0.07
        case .cable: half = rope ? 0.08 : wide ? 0.36 : close ? 0.12 : 0.22
        default: half = wide ? 0.3 : close || gorilla ? 0.13 : 0.23
        }
        let tool: FreeWeightTool = [.barbell, .ezBar, .trapBar, .plate].contains(load) ? .barbell : .dumbbells
        // The gorilla row stands with the feet wider than the two weights, toes and knees out.
        guard let lifter = FreeWeightLifter(body, tool, stance: hip.x + (gorilla ? 0.2 : load == .tBar ? 0.12 : 0.03),
                                            turnout: gorilla ? 25 : 12, grip: half,
                                            square: hand == .neutral && !rope && load != .bottles ? OneArmRowStaging.square : nil) else { return nil }
        self.lifter = lifter
        progress = ["r": FreeWeightRange(guide.keyframes, "elbowFlex"),
                    "l": FreeWeightRange(guide.keyframes, sub?.hasPrefix("alternating") == true || sub == "gorilla"
                                         ? "elbowFlexL" : "elbowFlex")]
        // The Pendlay row is done with the chest level with the floor, low enough for the plates
        // to rest on it between the pulls.
        // A mistake that swings the trunk up keeps its swing.
        lean = words.contains("pendlay") ? 87 - (guide.keyframes.first?.pose.angles["trunk"] ?? 72) : nil
        // Each bell stands on the floor under its handle; dumbbells stand on blocks as high.
        rest = gorilla ? RenegadeRowStaging.bellHandle : nil
        gear = gorilla || load == .sandbag || words.contains("pendlay") || (close && load == .band) ? Gear(load) : nil
        planted = guide.keyframes.first?.pose.scapula?.protraction ?? 0

        var kinds: [PropKind]
        switch load {
        case .barbell: kinds = [.barbell]
        case .tBar: kinds = guide.equipment == "machine" ? [.machine] : [.barbell]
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
        var strap = 1.7
        var column = 0.0
        var brow: (at: V, face: V)?
        let toes = lifter.feet.map(\.toe.y).min() ?? -0.2
        if let first = guide.keyframes.first?.pose {
            let start = Self.solve(lifter, Self.leaning(first, lean), together: true, half: half, progress: progress,
                                   beside: beside, drawn: drawn, sandbag: load == .sandbag, tBar: load == .tBar)
            if let rest {
                stands = Self.solve(lifter, first, together: false, half: half, progress: progress, beside: beside, drawn: drawn,
                                    rest: rest).hands
            }
            if let rest, load != .kettlebells {
                // A low block under each dumbbell's heads (radius 0.06), or each bottle (radius
                // 0.038), where it rests between rows.
                let block = rest - (load == .bottles ? 0.038 : 0.06)
                for at in stands.values {
                    p.append(Plan.box(V(at.x, at.y, block / 2), (0.16, 0.3, block), .pad))
                }
            }
            let bar = start.centre
            switch load {
            case .cable:
                // The pulley stands where the long arms point.
                let (mid, _) = lifter.shoulders(start.h)
                let line = (bar - mid).unit
                anchor = bar + line * ((bar.z - Self.pulleyHeight) / -line.z)
                let station = CableKit.mastStation(pulley: anchor, top: 2.2)
                p += station.pieces
                column = station.column
            case .sled:
                // The sled moves: its ring is only where it sits at the reach.
                anchor = V(0, toes - 0.95, 0.3)
                if let hand = start.hands["r"] { strap = (anchor - hand).length }
            case .tBar:
                // The T-bar's end sits in a pivot on the floor behind the heels; the bar runs
                // between the legs to the handle.
                let top = guide.keyframes.max { ($0.pose.angles["elbowFlex"] ?? 0) < ($1.pose.angles["elbowFlex"] ?? 0) }?.pose ?? first
                let belly = Self.solve(lifter, Self.leaning(top, lean), together: true, half: half, progress: progress,
                                       tBar: true).centre
                let up = belly.z - 0.06
                anchor = V(0, belly.y + (Self.tBarLength * Self.tBarLength - up * up).squareRoot(), 0.06)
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
                brow = (forehead, face)
                let pad = forehead + face * 0.065
                p.append(Plan.box(pad, (0.2, 0.14, 0.05), x: V(1, 0, 0), z: face * -1, .pad))
                if words.contains("incline") {
                    // The top of an incline bench's back: the back slopes down between the arms to
                    // the seat between the feet.
                    let top = pad + face * 0.03, hinge = V(0, -0.12, 0.42)
                    let along = (top - hinge).unit
                    let normal = V(0, along.z, -along.y)
                    p.append(Plan.box((top + hinge) * 0.5 - normal * 0.035, (0.26, (top - hinge).length, 0.06),
                                      x: V(1, 0, 0), z: normal, .pad))
                    p.append(Plan.box(hinge + V(0, 0.16, -0.035), (0.12, 0.3, 0.07), .pad))
                    p.append(Plan.rod(V(0, top.y + 0.12, 0.03), hinge + along * 0.35 - normal * 0.07, 0.025, .metal))
                    p.append(Plan.rod(V(0, hinge.y + 0.1, 0.03), hinge + V(0, 0.1, -0.07), 0.03, .metal))
                    p.append(Plan.box(V(0, (top.y + 0.12 + hinge.y + 0.1) / 2, 0.025), (0.06, abs(top.y - hinge.y) + 0.1, 0.05), .metal))
                } else {
                    let foot = V(pad.x, pad.y, 0)
                    p.append(Plan.rod(foot, pad + face * 0.03, 0.03, .metal))
                    p.append(Plan.box(foot + V(0, 0, 0.02), (0.4, 0.4, 0.04), .metal))
                }
            }
            if words.contains("wall") {
                // A wall the seat rests against, behind the hips.
                let back = start.frame.heads["pelvis"].map { V($0) }?.y ?? 0.3
                p.append(Plan.box(V(0, back + 0.16 + 0.05, 0.8), (1.4, 0.1, 1.6), .pad))
            }
        }
        self.anchor = anchor
        self.brow = brow
        self.strap = strap
        fixed = p
        if load == .cable { stack = RowStack(y: column, guide.keyframes) { frame($0).props } }
    }

    /// How much more the knees bend with the lean above, in degrees, so that the plates reach the floor.
    static let deeper = 6.0
    static func leaning(_ pose: JointPose, _ lean: Double?) -> JointPose {
        guard let lean else { return pose }
        var pose = pose
        pose.angles["trunk"] = (pose.angles["trunk"] ?? 72) + lean
        pose.angles["kneeFlex"] = (pose.angles["kneeFlex"] ?? 0) + deeper
        pose.angles["hipFlex"] = (pose.angles["hipFlex"] ?? 90) + lean
        return pose
    }

    /// The part of a weight that can come against the legs: a rod or a ball, measured from the
    /// hand (or from the middle of a bar).
    struct Gear {
        var from: V, to: V, radius: Double

        init?(_ load: Load) {
            switch load {
            case .barbell: (from, to, radius) = (V(-0.4, 0, 0), V(0.4, 0, 0), LegWeights.barRadius)
            case .sandbag: (from, to, radius) = (V(-0.32, 0, -0.13), V(0.32, 0, -0.13), 0.13)
            case .kettlebells: (from, to, radius) = (V(0, 0, -0.14), V(0, 0, -0.14), 0.1)
            case .bottles: (from, to, radius) = (V(0, -0.1, 0), V(0, 0.17, 0), 0.038)
            case .band: (from, to, radius) = (V(0, -0.065, 0), V(0, 0.065, 0), 0.015)
            default: return nil
            }
        }

        /// How far forward the weight at `at` must go so that it only touches the legs, in metres.
        func ahead(_ at: V, legs h: [String: V]) -> Double {
            func clear(_ move: Double) -> Bool {
                let a = at + from - V(0, move, 0), b = at + to - V(0, move, 0) + V(0.0001, 0, 0)
                for side in ["l", "r"] {
                    guard let hip = h["femur.\(side)"], let knee = h["shin.\(side)"], let ankle = h["foot.\(side)"] else { continue }
                    // Half the thickness of the leg at the two ends of the thigh and of the shin.
                    for (p, q, thick, thin) in [(hip, knee, 0.085, 0.07), (knee, ankle, 0.07, 0.045)] {
                        let (u, v) = Body3D.nearest(a, b, p, q)
                        if ((a + (b - a) * u) - (p + (q - p) * v)).length < radius + thick + (thin - thick) * v { return false }
                    }
                }
                return true
            }
            if clear(0) { return 0 }
            var least = 0.0, most = 0.3
            for _ in 0..<14 {
                let mid = (least + most) / 2
                if clear(mid) { most = mid } else { least = mid }
            }
            return most
        }
    }

    struct Solved {
        var frame: BodyFrame
        var hands: [String: V]
        var across: [String: V]
        var centre: V
        var g: [String: M]
        var h: [String: V]
        /// The rope's way through each fist and its swivel.
        var run: [String: V] = [:]
        var eye: V?
    }

    /// The body and where each hand goes. `together` keeps both hands on one bar's line. `pulley` is where the cable
    /// of a rope comes from.
    static func solve(_ lifter: FreeWeightLifter, _ pose: JointPose, together: Bool, half: Double,
                      progress: [String: FreeWeightRange], beside: V = besideRibs, drawn: Double = FreeWeightRowStaging.drawnIn,
                      sandbag: Bool = false, plate: Bool = false, tBar: Bool = false, tBarPivot: V? = nil,
                      hand: Hand = .over, flare: Double = 0.3, rest: Double? = nil, stands: [String: V] = [:],
                      pulley: V? = nil, gear: Gear? = nil) -> Solved {
        let body = lifter.body
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let (mid, reach) = lifter.shoulders(rel)
        var h = body.stand(&g, on: lifter.feet, knee: pose.angles["kneeFlex"] ?? 0, kneeTurn: lifter.kneeTurn,
                           load: (FreeWeightRowStaging.hanging(mid, reach, max(0, drawn)), mass),
                           over: lifter.middle + (drawn < FreeWeightRowStaging.drawnIn ? 0 : FreeWeightRowStaging.hipsBack), sitBack: 0.5)
        let root = h["pelvis"] ?? V(0, 0, 0)
        let thorax = g["thorax"] ?? .identity
        let low = lifter.hang(g, h, back: drawn)
        // On a cable the hand's straight way passes near the shoulder: the elbow bends most in its
        // first part, so half a bend is less than half the way.
        let way = drawn < 0 ? 1.5 : 1.0
        var hands: [String: V] = [:], across: [String: V] = [:]
        var centre = low
        if together {
            var high = low
            if let ribs = h["thorax"], let rest = body.head["thorax"] {
                high = ribs + thorax * (tBar ? atBelly : atRibs - rest + (sandbag ? bagHigher : plate ? plateOff : V(0, 0, 0)))
            }
            high.x = 0
            let u = pow(progress["r"]?(pose) ?? 0, way)
            centre = mix(low, high, u)
            centre.z = max(centre.z, lifter.tool.lowest)
            if let pivot = tBarPivot {
                // On the T-bar's arc about its pivot: from where the straight arms reach it to
                // the belly, evenly in height.
                func onArc(_ z: Double) -> V {
                    let dz = z - pivot.z
                    return V(0, pivot.y - max(0.05, tBarLength * tBarLength - dz * dz).squareRoot(), z)
                }
                let (mid, reach) = lifter.shoulders(h)
                var least = 0.1, most = high.z
                for _ in 0..<30 {
                    let z = (least + most) / 2
                    if (onArc(z) - mid).length > reach { least = z } else { most = z }
                }
                centre = onArc(most + (high.z - most) * u)
            }
            for (s, m) in FreeWeightLifter.sides { hands[s] = centre + V(-m * half, 0, 0) }
        } else {
            for (s, m) in FreeWeightLifter.sides {
                var beside = beside
                beside.x *= m
                var start = low + V(-m * half, 0, 0)
                // When the chest turns, each weight hangs from its own shoulder.
                if pose.angles["trunkRot"] ?? 0 != 0, let own = h["humerus.\(s)"] {
                    start.z += own.z - lifter.shoulders(h).0.z
                }
                if let rest { start.z = rest }
                // A weight that stands on the floor does not move with the trunk.
                if let at = stands[s] { start = at }
                var high = start
                if let ribs = h["thorax"] { high = ribs + thorax * beside }
                hands[s] = mix(start, high, pow(progress[s]?(pose) ?? 0, way))
            }
        }
        if let gear {
            // The weight goes round the front of the legs, not through them.
            if together {
                centre.y -= gear.ahead(centre, legs: h)
                for (s, m) in FreeWeightLifter.sides { hands[s] = centre + V(-m * half, 0, 0) }
            } else {
                for (s, at) in hands { hands[s] = at - V(0, gear.ahead(at, legs: h), 0) }
            }
        }
        if let pulley {
            // Both fists on a rope, palms facing. It runs through each fist to its knob on the little finger's side,
            // toward the hips, as near square to the forearm as the wrist needs.
            var poles: [String: V] = [:]
            for (s, m) in FreeWeightLifter.sides { poles[s] = thorax * V(-m * 0.2, 0.6, -1) }
            let from = (pulley - centre).unit, back = (V(0, 1, 0) - from * from.y).unit
            let held = CableKit.holdRope(body, lifter.grips, hands: hands, poles: poles, pulley: pulley, side: V(0, 0, 1),
                                         lean: back * 3, most: 20, &g, h, root: root)
            h = body.place(g, root: root)
            return Solved(frame: body.made(g, h, floor: 0), hands: hands, across: held.across, centre: centre, g: g, h: h, run: held.run, eye: held.eye)
        }
        for (s, m) in FreeWeightLifter.sides {
            let u = progress[s]?(pose) ?? 0
            let line: V
            switch hand {
            case .over: line = V(-m, 0, 0)
            case .under: line = V(m, 0, 0)
            case .neutral: line = V(0, 1, 0)
            case .turning:
                // On a cable the hands turn late, once the elbows bend: turned on long arms they kink the wrists.
                let turned = drawn < 0 ? pow(u, 4) : u
                line = (V(-m, 0, 0) * (1 - turned) + V(0, 1, 0) * turned).unit
            }
            across[s] = line
            guard let grip = lifter.grips[s], let at = hands[s] else { continue }
            let out = hand == .under ? 0.2 : hand == .over && (together || beside == acrossRibs) ? 0.8 : flare
            // On a cable the hands pass near the shoulders: the elbows point down toward the hips.
            let pole = drawn < 0 ? V(-m * out * 0.5, 0.6, -1) : V(-m * out, 1, -0.2)
            body.hold(s, grip, at: at, across: line, pole: thorax * pole, &g, h)
        }
        h = body.place(g, root: root)
        return Solved(frame: body.made(g, h, floor: 0), hands: hands, across: across, centre: centre, g: g, h: h)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = Self.leaning(pose, lean)
        if rest != nil, let blade = pose.scapula?.protraction {
            // Only the rowing arm's shoulder blade goes back; the other arm keeps its hand down.
            let (r, l) = (progress["r"]?(pose) ?? 0, progress["l"]?(pose) ?? 0)
            pose.angles["scapProtractionL"] = l >= r ? blade : planted
            if l > r { pose.scapula?.protraction = planted }
        }
        if let brow, let rest = lifter.body.head["head"], let tip = lifter.body.tail["head"] {
            // A back that rounds takes the head down, but the pad holds the forehead: the neck bends back.
            for _ in 0..<14 {
                let now = Self.solve(lifter, pose, together: together, half: lifter.half, progress: progress, beside: beside, drawn: drawn)
                guard let at = now.h["head"], let turn = now.g["head"] else { break }
                let forehead = at + turn * ((tip - rest) * 0.62 + Body3D.forward * 0.095)
                guard (forehead - brow.at).dot(brow.face) > 0.005 else { break }
                pose.angles["neck"] = (pose.angles["neck"] ?? 0) - 3
            }
        }
        let half = lifter.half
        let s = Self.solve(lifter, pose, together: together, half: half, progress: progress, beside: beside, drawn: drawn,
                           sandbag: load == .sandbag, plate: load == .plate, tBar: load == .tBar, tBarPivot: load == .tBar ? anchor : nil, hand: hand, flare: wide ? 0.9 : load == .tBar ? 0.7 : 0.3, rest: rest, stands: stands, pulley: twoEnds ? anchor : nil, gear: gear)
        return (s.frame, props(s))
    }

    /// From the T-bar's pivot to the middle of the hands: a 2.2 m bar less one sleeve.
    static let tBarLength = 1.75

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
                let under = V(f.ankle.x, f.ankle.y - 0.05, load == .band ? 0.012 : 0.019)
                if load == .band {
                    let line = s.across[f.side] ?? V(1, 0, 0)
                    p.append(Plan.rod(at - line * 0.065, at + line * 0.065, 0.015, .dark))
                    p.append(Plan.rod(at, under, 0.007, .accent))
                } else {
                    p.append(Plan.rod(at + V(0, 0, 0.05), under, 0.018, .accent))
                }
            }
            if let r = lifter.feet.first, let l = lifter.feet.last {
                let z = load == .band ? 0.012 : 0.019
                p.append(Plan.rod(V(r.ankle.x, r.ankle.y - 0.05, z), V(l.ankle.x, l.ankle.y - 0.05, z),
                                  load == .band ? 0.007 : 0.018, .accent))
            }
        case .cable:
            var rim = CableKit.rim(anchor, from: c, side: V(0, 0, 1))
            var eye = c + (rim - c).unit * 0.12
            if let end = s.eye {
                eye = end
                rim = CableKit.rim(anchor, from: eye, side: V(0, 0, 1))
                p += CableKit.ropePieces(eye: eye, hands: s.hands, run: s.run)
            } else if rope, let r = s.hands["r"], let l = s.hands["l"] {
                // Two strands of a fixed length: the eye sits toward the pulley from between the
                // hands, as far as the strands reach.
                let mid = (r + l) * 0.5, apart = (r - l).length / 2
                let toward = (anchor - mid).unit
                eye = mid + toward * max(0.05, Self.ropeStrand * Self.ropeStrand - apart * apart).squareRoot()
                rim = CableKit.rim(anchor, from: eye, side: V(0, 0, 1))
                for at in [r, l] { p.append(Plan.rod(eye, at, CableKit.rope, .dark)) }
            } else {
                let end = V(max(0.25, lifter.half + 0.12), 0, 0)
                p.append(Plan.rod(c - end, c + end, SeatedRowGripStaging.barRadius, .metal))
                p += CableKit.swivel(from: c, eye: eye)
            }
            p.append(Plan.ball(eye, 0.014, .metal))
            p.append(Plan.rod(eye, rim, CableKit.cable, .cable))
            p += stack?.plates(p) ?? []
        case .sled:
            // Straps of a fixed length from the hands to the sled's ring; each row drags the
            // sled toward the lifter, so the sled goes where the straps reach.
            let hands = s.hands.values.map { $0 }
            let mid = hands.reduce(V(0, 0, 0), +) * (1 / Double(max(1, hands.count)))
            let side = hands.map { abs($0.x) }.max() ?? 0
            let dz = mid.z - anchor.z
            let ring = V(0, mid.y - max(0.01, strap * strap - side * side - dz * dz).squareRoot(), anchor.z)
            for (hs, at) in s.hands {
                let line = s.across[hs] ?? V(0, 1, 0)
                p.append(Plan.rod(at - line * 0.065, at + line * 0.065, CardioSledStaging.handleRadius, .dark))
                p.append(Plan.rod(at, ring, 0.008, .dark))
            }
            p += CardioSledStaging.sled(at: V(0, ring.y - 0.4, 0), half: 0.4, posts: nil, eye: ring)
        case .tBar:
            // The bar from its pivot to past the handle, small plates on its sleeve in front of the
            // hands, and the V-handle hooked under it: the grips are a little above the bar.
            let dir = (c - anchor).unit
            let under = V(0, dir.z, -dir.y).unit * (dir.y < 0 ? -0.05 : 0.05)
            let onBar = c + under
            let base = anchor + under
            let tip = onBar + dir * 0.36
            p.append(Plan.rod(base, onBar + dir * 0.12, 0.016, .metal))
            p.append(Plan.rod(onBar + dir * 0.12, tip, 0.025, .metal))
            p.append(Plan.disc(onBar + dir * 0.22, axis: dir, radius: 0.115, thickness: 0.09, .plate))
            if lifter.half > 0.1 {
                // A straight handle bar across, hooked under the lever at its middle.
                p.append(Plan.rod(c - V(lifter.half + 0.08, 0, 0), c + V(lifter.half + 0.08, 0, 0), 0.015, .dark))
                p.append(Plan.rod(c, onBar, 0.012, .metal))
            } else {
                for at in s.hands.values {
                    p.append(Plan.rod(at - V(0, 0.06, 0), at + V(0, 0.06, 0), 0.015, .dark))
                    p.append(Plan.rod(at, onBar, 0.012, .metal))
                }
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
        case ("high-row", "cable upper row"):
            // A wide bar from a high pulley to the top of the chest, the elbows out.
            return SeatedRowGripStaging(guide, body, handle: .barOver, halfGrip: 0.3, from: .high)
        case ("seated-twist", _):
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
        guard sub == "seated" || sub == "seated-band" || sub == "seated-twist" || sub == "seated-one-arm" else { return nil }
        let words = LegLoad.words(guide)
        towel = guide.equipment == nil && words.contains("towel")
        guard guide.equipment == "band" || towel, words.contains("row"),
              words.isDisjoint(with: ["kneeling", "standing", "bench", "chair", "lying"]),
              words.isSubset(of: ["band", "resistance", "seated", "row", "straight", "back", "wide", "narrow", "grip", "high",
                                  "underhand", "one", "arm", "twisting", "alternate", "low", "with", "twist", "towel", "close"])
        else { return nil }
        let one = sub != "seated" && sub != "seated-band"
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
        guard var inner = SeatedRowGripStaging(guide, body, handle: handle, halfGrip: half, seat: .floor, from: from),
              let rAnkle = body.head["foot.r"], let rToe = body.tail["toes.r"] else { return nil }
        // Halfway down the sole, just outside it.
        let sole = V(0, -0.06, -(rAnkle.z - rToe.z) - 0.025)
        var soles: [String: V] = [:]
        for (s, at) in inner.ankles { soles[s] = at + inner.foot * sole }
        self.soles = soles
        // The arms reach along the band, toward the feet.
        if from == .low { inner.ties = soles }
        self.inner = inner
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

// MARK: - Rows staged as another row

/// A row that is another staged row's movement with different equipment in the hand: the body
/// is staged as that row (by its name). The lever one-arm row is the landmine row; the
/// reverse-grip vertical row is the reverse-grip high row machine. (The one-arm barbell row is
/// left to the shared hand hold, which holds the bar at its middle with the free hand on the
/// thigh.)
struct RowProxyStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    let inner: any BodyStaging
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let plan: (name: String, equipment: String)
        switch guide.exerciseName {
        case "lever one arm bent over row": plan = ("landmine one arm bent over row", "landmine")
        // A seated lever row with the handles pulled down and back, palms up: the reverse-grip
        // high row machine.
        case "lever reverse grip vertical row": plan = ("lever reverse grip high row (plate loaded)", "machine")
        default: return nil
        }
        var stand = guide
        stand.exerciseName = plan.name
        stand.equipment = plan.equipment
        guard let inner = Stagings.make(stand, body), !(inner is RowProxyStaging) else { return nil }
        self.inner = inner
        kinds = inner.kinds
        fixed = inner.fixed
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) { inner.frame(pose) }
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
    /// How far the middle of the finger joints sits above the floor the fingers rest on.
    static let fingerPad = 0.01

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
        // The forearms stay on the floor: the elbows bend until the fingers are just on it.
        func fingers(_ bend: Double) -> Double {
            var p = posed
            p.angles["elbowFlex"] = bend
            p.angles["elbowFlexL"] = bend
            let h = Self.lie(body, p).h
            return h.filter { $0.key.count <= 5 && $0.key.first == "f" && $0.key.dropFirst().first?.isNumber == true }
                .map(\.value.z).min() ?? 1
        }
        if fingers(0) < Self.fingerPad {
            var low = 0.0, high = 130.0
            for _ in 0..<24 {
                let mid = (low + high) / 2
                if fingers(mid) < Self.fingerPad { low = mid } else { high = mid }
            }
            posed.angles["elbowFlex"] = high
            posed.angles["elbowFlexL"] = high
        }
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

// MARK: - Seated rows that take turns side to side

/// Seated rows whose two hands do different things: a handle in each hand rowed one side at a
/// time (on the cable row's bench, or on the floor with a band round the feet), or the kayak
/// row, a long bar pulled down from a high pulley to one hip and then the other. The seat, the
/// feet and the pulley are SeatedRowGripStaging's; each hand goes from the arm's long reach
/// toward its anchor to beside the waist, as far as its own elbow is bent.
struct SeatedSidesRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Mode: Sendable { case cable, band, kayak }

    /// The kayak bar's half length between the hands, how far in front of the feet its high pulley
    /// is and how high, and the width of the stance.
    static let kayakHalf = 0.4, kayakPulley = V(0, -0.85, 2.3), kayakStance = 0.13

    let body: Body3D
    let seat: SeatedRowGripStaging
    let mode: Mode
    let grips: [String: HandGrip]
    let progress: [String: FreeWeightRange]
    /// Where the band goes round each sole.
    let soles: [String: V]
    /// How far forward the shoulder blade of a long arm is.
    let planted: Double
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let mode: Mode
        switch (guide.subtypeID, guide.equipment) {
        case ("seated-alternating", "cable-stack"): mode = .cable
        case ("seated-alternating-twist", "band"): mode = .band
        case ("kayak", "cable-stack"): mode = .kayak
        default: return nil
        }
        self.mode = mode
        let handle: SeatedRowGripStaging.Handle = mode == .kayak ? .barOver : .single
        guard let seat = SeatedRowGripStaging(guide, body, handle: handle, halfGrip: Self.kayakHalf,
                                              seat: mode == .band ? .floor : .bench, from: mode == .kayak ? .overhead : .low),
              let r = body.grip("r", radius: mode == .kayak ? SeatedRowGripStaging.barRadius : SeatedRowStaging.gripRadius,
                                square: mode == .kayak ? 1.5 : 0.5),
              let l = body.grip("l", radius: mode == .kayak ? SeatedRowGripStaging.barRadius : SeatedRowStaging.gripRadius,
                                square: mode == .kayak ? 1.5 : 0.5),
              let rAnkle = body.head["foot.r"], let rToe = body.tail["toes.r"] else { return nil }
        self.body = body
        self.seat = seat
        grips = ["r": r, "l": l]
        planted = guide.keyframes.first?.pose.scapula?.protraction ?? 0
        progress = ["r": FreeWeightRange(guide.keyframes, "elbowFlex"), "l": FreeWeightRange(guide.keyframes, "elbowFlexL")]
        let sole = V(0, -0.06, -(rAnkle.z - rToe.z) - 0.025)
        var soles: [String: V] = [:]
        for (s, at) in seat.ankles { soles[s] = at + seat.foot * sole }
        self.soles = soles
        kinds = mode == .band ? [.band] : mode == .kayak ? [.cable] : seat.kinds
        if mode == .kayak {
            // Standing in front of a high pulley, the knees soft.
            let station = CableKit.mastStation(pulley: Self.kayakPulley, top: 2.5)
            fixed = station.pieces
        } else {
            fixed = mode == .band ? [] : seat.fixed
        }
        if mode != .band {
            let column = mode == .kayak ? CableKit.mastStation(pulley: Self.kayakPulley, top: 2.5).column : seat.column
            stack = RowStack(y: column, height: mode == .kayak ? 2.5 : seat.stackTop, guide.keyframes) { frame($0).props }
        }
    }

    private(set) var stack: RowStack?

    func place(_ pose: JointPose) -> (g: [String: M], h: [String: V], root: V) {
        if mode == .kayak {
            let ankles = ["r": V(-Self.kayakStance, 0, body.ankleHeight), "l": V(Self.kayakStance, 0, body.ankleHeight)]
            return StandingRowStaging.stand(pose, body: body, ankles: ankles)
        }
        if let posture = seat.posture { return posture.settle(pose) }
        var g = body.rotations(pose)
        var h = body.place(g, root: seat.hip)
        for s in ["r", "l"] {
            guard let ankle = seat.ankles[s] else { continue }
            body.plant(s, ankle: ankle, foot: seat.foot, pole: V(0, -0.2, 1), &g, h)
        }
        h = body.place(g, root: seat.hip)
        return (g, h, seat.hip)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = pose
        if mode != .kayak, let blade = pose.scapula?.protraction {
            // The blade of the long arm stays forward while the other arm rows.
            let (r, l) = (progress["r"]?(pose) ?? 0, progress["l"]?(pose) ?? 0)
            pose.angles["scapProtractionL"] = l > r ? blade : planted
            if l > r { pose.scapula?.protraction = planted }
        }
        var (g, h, root) = place(pose)
        let thorax = g["thorax"] ?? .identity, lumbar = g["lumbar"] ?? .identity
        let waist = h["thorax"] ?? root
        let aim = mode == .cable ? seat.wheel + V(0, 0, CableKit.wheel) : mode == .kayak ? Self.kayakPulley : seat.wheel
        var hands: [String: V] = [:], across: [String: V] = [:], poles: [String: V] = [:]
        var p: [PropPiece] = []
        let u = ["r": progress["r"]?(pose) ?? 0, "l": progress["l"]?(pose) ?? 0]
        if mode == .kayak {
            // Both hands on one bar of fixed length. At the reach both arms are long, up toward the
            // high pulley, the bar level. The working hand then pulls its end down and back to
            // beside the chest, the elbow down close to the side; the other arm stays long and
            // comes down only as far as the bar's length makes it, so the bar tilts like a paddle.
            let side = (u["r"] ?? 0) >= (u["l"] ?? 0) ? "r" : "l"
            let other = side == "r" ? "l" : "r"
            let m = side == "r" ? 1.0 : -1.0
            let k = max(u["r"] ?? 0, u["l"] ?? 0)
            guard let sw = h["humerus.\(side)"], let so = h["humerus.\(other)"], let go = grips[other] else {
                return (body.made(g, h, floor: 0), p)
            }
            let length = 2 * Self.kayakHalf
            let centre = (sw + so) * 0.5
            let reach = body.reach(other, go, bend: 6)
            let lateral = max(0, Self.kayakHalf - abs(so.x - sw.x) / 2)
            // The long arm keeps a soft elbow, pointed out, so that its forearm stays nearer square to the bar.
            let soft = body.reach(other, go, bend: 6 + 28 * k)
            let far = centre + (aim - centre).unit * max(0.1, reach * reach - lateral * lateral).squareRoot()
            let start = far + V(-m * Self.kayakHalf, 0, 0)
            let target = mix(start, sw + thorax * V(-m * 0.18, -0.25, -0.35), k)
            // The long arm's height at which the two hands are a bar's length apart.
            let dir = (far + V(m * Self.kayakHalf, 0, 0) - so).unit
            let level = V(dir.x, -hypot(dir.y, dir.z), 0)
            let most = atan2(dir.z, -dir.y)
            func long(_ a: Double) -> V { so + V(level.x, level.y * cos(a), -level.y * sin(a)).unit * soft }
            var under = -0.3, over = most
            if (long(most) - target).length > length {
                for _ in 0..<30 {
                    let a = (under + over) / 2
                    if (long(a) - target).length > length { over = a } else { under = a }
                }
            } else {
                under = most
            }
            let otherHand = long(under)
            let working = otherHand + (target - otherHand).unit * length
            hands = [side: working, other: otherHand]
            let tilt = (otherHand - working).unit
            for (s, mm) in FreeWeightLifter.sides {
                across[s] = tilt * (-m * mm)
            }
            poles[side] = thorax * V(-m * 0.15, 0.8, -1)
            poles[other] = thorax * V(m * (0.4 + 2 * k), 0.3, -1)
            let mid = (working + otherHand) * 0.5
            let rim = CableKit.rim(Self.kayakPulley, from: mid, side: V(0, 1, -1))
            let eye = mid + (rim - mid).unit * 0.075
            p.append(Plan.rod(working - tilt * 0.12, otherHand + tilt * 0.12, SeatedRowGripStaging.barRadius, .metal))
            p += CableKit.swivel(from: mid, eye: eye)
            p.append(Plan.rod(eye, rim, CableKit.cable, .cable))
        } else {
            for (s, m) in FreeWeightLifter.sides {
                guard let shoulder = h["humerus.\(s)"], let grip = grips[s] else { continue }
                let anchor = mode == .band ? (soles[s] ?? aim) : aim
                let far = shoulder + (anchor - shoulder).unit * body.reach(s, grip, bend: 8)
                let near = waist + lumbar * V(-m * SeatedRowGripStaging.beside, -0.13, 0.02)
                let at = mix(far, near, u[s] ?? 0)
                hands[s] = at
                let line = (anchor - at).unit
                let pole = thorax * V(-m * 0.45, 1, -0.6)
                let upright = body.holdFree(s, grip, at: at, across: (V(0, 0, -1) + line * line.z).unit, pole: pole, most: 15, &g, h)
                across[s] = upright
                poles[s] = pole
                let a = at - upright * 0.065, b = at + upright * 0.065
                p.append(Plan.rod(a, b, SeatedRowStaging.gripRadius, .dark))
                if mode == .band {
                    p.append(Plan.rod(at, anchor, 0.008, .accent))
                } else {
                    let eye = CableKit.ring(at, across: upright, line: line, SeatedRowGripStaging.ring)
                    for e in [a, b] { p.append(Plan.rod(e, eye, 0.006, .metal)) }
                    p.append(Plan.ball(eye, 0.014, .metal))
                    p.append(Plan.rod(eye, CableKit.rim(seat.wheel, from: eye, side: seat.leaves), CableKit.cable, .cable))
                }
            }
            if mode == .band, let sr = soles["r"], let sl = soles["l"] { p.append(Plan.rod(sr, sl, 0.008, .accent)) }
        }
        for s in ["r", "l"] {
            guard let grip = grips[s], let at = hands[s], let line = across[s], let pole = poles[s] else { continue }
            body.hold(s, grip, at: at, across: line, pole: pole, &g, h)
        }
        p += stack?.plates(p) ?? []
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), p)
    }
}

// MARK: - Chest-supported cable and one-arm dumbbell row

/// Chest on an incline pad. Facing a cable station, a stirrup in each hand (or the right hand
/// alone) on cables from pulleys in front at shoulder height: at the reach the arms point along
/// the cables, and the high row brings each hand back to beside the chest with the elbows out
/// wide, about level with the shoulders. With one dumbbell, the right arm hangs it straight
/// under the shoulder and rows it to beside the lower ribs. In the one-arm rows the left hand
/// holds a grip on a post under the left shoulder and stays still.
struct ChestCableRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// How far in front of the shoulders the pulleys are.
    static let ahead = 1.25
    /// Where the hand ends in the high row, from the shoulder joint, for the right hand: right in
    /// front of the shoulder along the level cable (ACE high row). The elbow is then out to the
    /// side level with the shoulder, and the forearm points on along the cable to the pulley.
    static let highHand = V(-0.1, -0.24, -0.01)

    let body: Body3D
    let posture: PostureStaging
    let grips: [String: HandGrip]
    let progress: [String: FreeWeightRange]
    let oneArm: Bool
    /// One dumbbell instead of cables; palms forward when the name says reverse grip.
    let dumbbell: Bool
    let palmsForward: Bool
    /// The one-arm lever machine: the handle on a rigid lever turning on an axle low behind.
    let lever: Bool
    let wide: Bool
    /// The lever's axle, and the handle's distance from it.
    let axle: V?
    let leverLength: Double
    let pulleys: [String: V]
    /// The fixed grip the free hand holds, and how far forward that arm's shoulder blade stays.
    let rest: V?
    let planted: Double, raised: Double
    let kinds: [PropKind]
    let fixed: [PropPiece]

    /// Where the one hand finishes beside the lower ribs, as `OneArmRowStaging.besideRibs`; the trunk is less bowed here.
    static let besideRibs = V(-0.2, -0.06, -0.02)
    /// How far outside the shoulder a wide handle is.
    static let wideOut = 0.14

    /// The hand of a straight arm hanging from `shoulder`, `out` to its side.
    static func hang(_ shoulder: V, reach: Double, out: Double, m: Double) -> V {
        V(shoulder.x - m * out, shoulder.y, shoulder.z - (reach * reach - out * out).squareRoot())
    }

    init?(_ guide: HowToGuide, _ body: Body3D) {
        switch (guide.subtypeID, guide.equipment) {
        case ("chest-supported-cable", "cable-stack"), ("chest-supported-cable-one-arm", "cable-stack"): dumbbell = false
        case ("chest-supported-db-one-arm", "dumbbell"), ("chest-supported-one-arm", "machine"): dumbbell = true
        default: return nil
        }
        lever = guide.equipment == "machine"
        wide = LegLoad.words(guide).contains("wide")
        oneArm = guide.subtypeID != "chest-supported-cable"
        palmsForward = dumbbell && LegLoad.words(guide).contains("reverse")
        var pad = guide
        pad.equipment = nil
        let lean = guide.keyframes.first?.pose.angles["trunk"] ?? 50
        let radius = dumbbell ? LegWeights.dumbbellGrip : SeatedRowStaging.gripRadius
        guard let posture = PostureStaging(pad, body, .prone(lean: min(60, max(45, lean)))),
              let first = guide.keyframes.first?.pose,
              let r = body.grip("r", radius: radius, square: OneArmRowStaging.square), let l = body.grip("l", radius: SeatedRowStaging.gripRadius)
        else { return nil }
        self.body = body
        self.posture = posture
        grips = ["r": r, "l": l]
        planted = first.scapula?.protraction ?? 0
        raised = first.scapula?.elevation ?? 0
        // Both arms row together unless the keyframes give the left elbow its own angle.
        let leftKey = guide.keyframes.contains { $0.pose.angles["elbowFlexL"] != nil } ? "elbowFlexL" : "elbowFlex"
        progress = ["r": FreeWeightRange(guide.keyframes, "elbowFlex"), "l": FreeWeightRange(guide.keyframes, leftKey)]
        kinds = lever ? [.machine, .bench] : dumbbell ? [.dumbbell, .bench] : [.cable, .bench]
        let h = posture.settle(first).h
        var pulleys: [String: V] = [:]
        var p = posture.fixed
        for (s, _) in FreeWeightLifter.sides where !dumbbell {
            guard let shoulder = h["humerus.\(s)"], !(oneArm && s == "l") else { continue }
            let pulley = V(shoulder.x * 1.4, shoulder.y - Self.ahead, shoulder.z)
            pulleys[s] = pulley
            let station = CableKit.mastStation(pulley: V(0, pulley.y, pulley.z), top: 2.2)
            p += CableKit.moved(station.pieces, turn: .identity, by: V(pulley.x, 0, 0))
        }
        self.pulleys = pulleys
        if oneArm, let shoulder = h["humerus.l"] {
            // A grip on a post under the left shoulder. The elbow is bent, so the hand stays on
            // the grip as the shoulder blades move and when the chest comes off the pad.
            let at = shoulder + V(0.02, 0, -body.reach("l", l, bend: 94))
            rest = at
            p.append(Plan.rod(at - V(0, 0.07, 0), at + V(0, 0.07, 0), 0.016, .dark))
            p.append(Plan.rod(at + V(0.03, 0, 0), V(at.x + 0.03, at.y, 0), 0.02, .metal))
            p.append(Plan.box(V(at.x + 0.03, at.y, 0.02), (0.2, 0.3, 0.04), .metal))
        } else {
            rest = nil
        }
        if lever, let shoulder = h["humerus.r"],
           let top = guide.keyframes.max(by: { ($0.pose.angles["elbowFlex"] ?? 0) < ($1.pose.angles["elbowFlex"] ?? 0) }) {
            // The axle low behind, as far from the hanging hand as from the hand at the ribs.
            let low = Self.hang(shoulder, reach: body.reach("r", r, bend: 4), out: wide ? Self.wideOut : 0.01, m: 1)
            let (tg, th, _) = posture.settle(top.pose)
            let ribs = th["thorax"] ?? low
            let high = ribs + (tg["thorax"] ?? .identity) * Self.besideRibs
            let z = InclineRowStaging.axleHeight
            let dy = high.y - low.y
            let y = abs(dy) < 1e-6 ? high.y + 0.8
                : ((high.y * high.y - low.y * low.y) + (high.z - z) * (high.z - z) - (low.z - z) * (low.z - z)) / (2 * dy)
            let a = V(low.x - 0.04, y, z)
            axle = a
            leverLength = (V(a.x, low.y, low.z) - a).length
            for dx in [-0.1, 0.1] { p.append(Plan.box(V(a.x + dx, y, (z + 0.04) / 2), (0.05, 0.08, z + 0.04), .metal)) }
            p.append(Plan.rod(a - V(0.12, 0, 0), a + V(0.12, 0, 0), 0.025, .metal))
            p.append(Plan.box(V(a.x, y, 0.02), (0.35, 0.12, 0.04), .metal))
        } else {
            axle = nil
            leverLength = 0
        }
        fixed = p
        stacks = pulleys.values.sorted { $0.x < $1.x }.map { pulley in
            RowStack(x: pulley.x, y: CableKit.mastStation(pulley: V(0, pulley.y, pulley.z), top: 2.2).column, guide.keyframes) { frame($0).props }
        }
    }

    private(set) var stacks: [RowStack] = []

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = pose
        // The arm that holds the post does not row, so its shoulder blade stays forward.
        if rest != nil {
            pose.angles["scapProtractionL"] = planted
            pose.angles["scapElevationL"] = raised
        }
        var (g, h, root) = posture.settle(pose)
        let thorax = g["thorax"] ?? .identity
        var p: [PropPiece] = []
        for (s, m) in FreeWeightLifter.sides {
            guard let grip = grips[s], let shoulder = h["humerus.\(s)"] else { continue }
            if let rest, s == "l" {
                body.hold("l", grip, at: rest, across: V(0, 1, 0), pole: V(1, 0.3, 0), &g, h)
                continue
            }
            guard let ribs = h["thorax"] else { continue }
            let u = progress[s]?(pose) ?? 0
            if dumbbell {
                // Hanging straight under the shoulder, then beside the lower ribs, elbow close.
                let low = Self.hang(shoulder, reach: body.reach(s, grip, bend: 4), out: lever && wide ? Self.wideOut : 0.01, m: m)
                var beside = Self.besideRibs
                // Palm up, the dumbbell is turned half across the body and finishes clear of the
                // ribs; a wide handle finishes further out, the elbow with it.
                if palmsForward { beside.x = -0.31 }
                if lever && wide { beside.x = -0.3 }
                beside.x *= m
                var at = mix(low, ribs + thorax * beside, u)
                let along = lever && wide ? V(-m, 0, 0) : palmsForward ? V(m, 1, 0).unit : V(0, 1, 0)
                if let axle {
                    // On the lever's arc about its axle, at the height the straight line gives.
                    let dz = at.z - axle.z
                    at = V(axle.x + 0.04, axle.y - max(0.0025, leverLength * leverLength - dz * dz).squareRoot(), at.z)
                }
                body.hold(s, grip, at: at, across: along, pole: thorax * V(-m * (lever && wide ? 0.6 : 0.15), 1, -0.25), &g, h)
                if let axle {
                    // The handle, a stem down to the beam and the beam to the axle; a plate on a
                    // peg out to the side.
                    let pin = V(axle.x, axle.y, axle.z)
                    let dir = (V(pin.x, at.y, at.z) - pin).unit
                    var away = V(0, -dir.z, dir.y)
                    if away.z > 0 { away = away * -1 }
                    let hub = V(pin.x, at.y, at.z)
                    let foot = hub + away * InclineRowStaging.stem
                    p.append(Plan.rod(at - along * 0.07, at + along * 0.07, 0.017, .dark))
                    p.append(Plan.rod(at - along * 0.07, hub, 0.016, .metal))
                    p.append(Plan.rod(hub, foot, 0.02, .metal))
                    p.append(Plan.rod(pin, foot, 0.028, .metal))
                    p.append(Plan.rod(foot, foot + V(-0.22, 0, 0), 0.02, .metal))
                    p.append(Plan.disc(foot + V(-0.17, 0, 0), axis: V(1, 0, 0), radius: 0.13, thickness: 0.05, .plate))
                } else {
                    p += LegWeights.dumbbell(at, along: along)
                }
                continue
            }
            guard let pulley = pulleys[s] else { continue }
            let far = shoulder + (pulley - shoulder).unit * body.reach(s, grip, bend: 8)
            var beside = Self.highHand
            beside.x *= m
            // The hand turns from the long reach toward its end beside the shoulder while its
            // distance from the shoulder shrinks evenly, so the elbow bends steadily.
            let near = shoulder + beside
            let r0 = far - shoulder, r1 = near - shoulder
            let dir = (r0.unit * (1 - u) + r1.unit * u).unit
            let at = shoulder + dir * (r0.length + (r1.length - r0.length) * u)
            let rim = CableKit.rim(pulley, from: at, side: V(0, 0, 1))
            let line = (rim - at).unit
            let across = (V(0, 0, -1) + line * line.z).unit
            // The elbows go out to the sides, about level with the shoulders.
            body.hold(s, grip, at: at, across: across, pole: V(-m * 1.0, 0.25, 0), &g, h)
            let a = at - across * 0.065, b = at + across * 0.065, eye = at + line * 0.1
            p.append(Plan.rod(a, b, SeatedRowStaging.gripRadius, .dark))
            for e in [a, b] { p.append(Plan.rod(e, eye, 0.005, .metal)) }
            p.append(Plan.ball(eye, 0.014, .metal))
            p.append(Plan.rod(eye, rim, CableKit.cable, .cable))
        }
        p += stacks.flatMap { $0.plates(p) }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), p)
    }
}

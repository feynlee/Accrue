import Foundation

// MARK: - What a squat is done with

/// Everything a squat's name says about how it is done: what the lifter holds, what the feet
/// stand on, what is fitted to the bar, and what the hips sit down to. A name with a word this
/// does not know the meaning of is not staged.
struct SquatSetup: Sendable {
    typealias V = Body3D.V

    /// What the feet stand on when they are raised: one platform under both, or a support
    /// under each with a gap between them for a weight that hangs down.
    struct Deficit: Sendable, Equatable {
        enum Support: Sendable, Equatable { case platform, steps, benches }
        let height: Double
        let support: Support
    }

    /// What hangs from or pulls on a bar: chains from its ends to the floor, bands from its
    /// ends to the floor, or a kettlebell on a band from each end.
    enum BarExtra: Sendable, Equatable {
        case chains, bands, hangingBells
        var kinds: [PropKind] {
            switch self {
            case .chains: return []
            case .bands: return [.band]
            case .hangingBells: return [.band, .kettlebell]
            }
        }
    }

    enum Seat: Sendable, Equatable { case box, bench }

    var carry: LegLoad
    var heels = false
    var deficit: Deficit?
    var pins = false
    var bar: BarExtra?
    var seat: Seat?

    init(carry: LegLoad) { self.carry = carry }

    /// The squat a guide is, or nil for one this staging does not show honestly.
    init?(_ guide: HowToGuide) {
        var words = LegLoad.words(guide)
        let subtype = guide.subtypeID
        guard [nil, "sumo", "box", "front", "overhead"].contains(subtype) else { return nil }
        func take(_ all: String...) -> Bool {
            guard Set(all).isSubset(of: words) else { return false }
            words.subtract(all)
            return true
        }
        // What the feet stand on.
        let heels = take("elevated", "heel") || take("heel", "elevated")
        var deficit: Deficit?
        if take("from", "deficit") || take("deficit") { deficit = Deficit(height: 0.1, support: .platform) }
        if take("off", "benches") { deficit = Deficit(height: SquatGear.benchTop, support: .benches) }
        // What is done to the bar.
        let pins = take("pin") || take("anderson")
        var bar: BarExtra?
        if take("with", "chains") || take("chains") { bar = .chains }
        if take("with", "hanging", "band", "technique") { bar = .hangingBells }
        if guide.equipment == "barbell", take("banded") || take("with", "resistance", "band") { bar = .bands }

        guard let carry = Self.carry(guide, words) else { return nil }
        self.carry = carry
        self.heels = heels
        self.pins = pins
        self.bar = bar
        // A weight that hangs between the legs goes down between two supports.
        if var d = deficit {
            if case .hang = carry, d.support == .platform { d = Deficit(height: 0.15, support: .steps) }
            deficit = d
        }
        self.deficit = deficit
        // A box or bench to sit to: the box squat's own, or a low box under a full squat.
        if subtype == "box" || words.contains("box") || words.contains("bench") {
            seat = words.contains("bench") ? .bench : .box
        }
        // Only a bar has ends to load with chains or bands, or to rest on pins.
        if bar != nil || pins, !carry.barbell { return nil }
        if heels, deficit != nil { return nil }
    }

    /// What the lifter holds, from the rest of the name's words.
    private static func carry(_ guide: HowToGuide, _ words: Set<String>) -> LegLoad? {
        let subtype = guide.subtypeID
        if subtype == "overhead" {
            // Arms locked overhead the whole way down and up, with or without a weight in the hands.
            switch guide.equipment {
            case "barbell": return words == ["barbell", "overhead", "squat"] ? .overhead(.bar) : nil
            case "dumbbell":
                if words == ["single", "arm", "overhead", "dumbbell", "squat"] { return .overhead(.one(kettlebell: false)) }
                return words == ["dumbbell", "overhead", "squat"] ? .overhead(.dumbbells) : nil
            case "kettlebell":
                return words.isSubset(of: ["kettlebell", "one", "arm", "overhead", "squat", "thighs"])
                    && words.isSuperset(of: ["one", "arm"]) ? .overhead(.one(kettlebell: true)) : nil
            case nil: return words.isSubset(of: ["bodyweight", "overhead", "squat", "arms"]) ? .overhead(.hands) : nil
            default: return nil
            }
        }
        // A box or bench is only drawn under the box squat's own, shallower movement, or as a
        // low box under a goblet squat.
        if subtype != "box", words.contains("bench") { return nil }
        if subtype != "box", words.contains("box"), !(guide.equipment == "dumbbell" && words.contains("goblet")) { return nil }
        let front = subtype == "front", sumo = subtype == "sumo"
        let plain: Set<String> = ["squat", "squats", "full", "narrow", "stance", "wide", "sumo", "box", "bench", "quarter",
                                  "pulse", "pause", "v", "version", "2", "sec", "hold"]
        func only(_ more: String...) -> Bool { words.isSubset(of: plain.union(more)) }
        switch guide.equipment {
        case "barbell":
            // A safety squat bar: on the upper back, held by its handles in front. ("Front" in
            // a name of one is not a front squat: the bar cannot be held on the front.)
            if words.isSuperset(of: ["safety", "bar"]) { return only("barbell", "safety", "bar", "front") ? .safetyBar : nil }
            if words.contains("zercher") { return only("barbell", "zercher") ? .zercher : nil }
            if words.subtracting(["barbell"]) == ["frankenstein", "squat"] { return .frankenstein }
            if front {
                return words.contains("front") && only("barbell", "front", "clean", "grip", "chest", "weighted") ? .front : nil
            }
            return only("barbell", "speed", "olympic", "high", "low", "bar", "with", "rack", "back", "side", "pov", "form",
                        "check", "knees", "hips", "end", "middle", "position") ? .back : nil
        case "dumbbell":
            if words.contains("goblet") { return only("dumbbell", "goblet") ? .goblet(kettlebell: false) : nil }
            if front { return only("dumbbell", "front") && words.contains("front") ? .racked(kettlebell: false, single: false) : nil }
            if sumo { return only("dumbbell", "dumbbells", "bar", "grip") ? .hang(kettlebell: false) : nil }
            return only("dumbbell", "dumbbells") ? .sides : nil
        case "kettlebell":
            if words.contains("goblet") { return only("kettlebell", "goblet") ? .goblet(kettlebell: true) : nil }
            if front {
                guard only("kettlebell", "front", "single"), words.contains("front") else { return nil }
                return .racked(kettlebell: true, single: words.contains("single"))
            }
            if sumo { return only("kettlebell") ? .hang(kettlebell: true) : nil }
            // A kettlebell box squat holds the bell at the chest.
            if subtype == "box" { return only("kettlebell") ? .goblet(kettlebell: true) : nil }
            if words == ["kettlebell", "squat"] { return .goblet(kettlebell: true) }
            // From a deficit the bell hangs down between the feet.
            return words == ["kettlebell", "full", "squat"] ? .hang(kettlebell: true) : nil
        case "band":
            return only("band", "resistance", "with") ? .band : nil
        case "weighted":
            // A weight plate: at the chest, or held out in front as a counterweight.
            if words == ["weighted", "counterbalanced", "squat"] { return .plate(reach: true) }
            return only("weighted") && !front && !sumo ? .plate(reach: false) : nil
        case "landmine":
            return only("landmine", "front") ? .landmine : nil
        case "trap-bar":
            return words == ["trap", "bar", "squat"] ? .trapBar : nil
        case nil:
            if words == ["prisoner", "squat"] { return .prisoner }
            // Without a weight a front squat holds the arms out in front, as a plain squat does.
            return only("air", "bodyweight", "deep", "knee", "bend", "slow", "to", "explosive", "front")
                && (!front || words.contains("front")) ? .free : nil
        default: return nil
        }
    }
}

// MARK: - The squat's other holds

extension LegLoad {
    /// A bar that rests on the shoulders, which a loaded bar's weight keeps over the middle of the feet.
    var barbell: Bool {
        switch self {
        case .back, .front, .frankenstein, .safetyBar: return true
        default: return false
        }
    }

    /// Where a zercher bar lies, and where the hands are clasped, from the joint at the base of
    /// the neck in the rib cage's axes: the bar low in front of the ribs, the fists at the chest.
    static let zercherBar = V(0, -0.27, -0.36), zercherFists = V(0, -0.3, -0.08)
    /// A plate held to the chest: its middle from the base of the neck, and its radius.
    static let plateAtChest = V(0, -0.29, -0.2), plateRadius = 0.16

    /// A safety squat bar in the rib cage's axes from the base of the neck: the straight yoke
    /// behind the neck (`ssbYoke` either side of the middle), cambered ends that drop forward
    /// and down to the sleeves, and a handle from each side of the pad forward over the
    /// shoulder to the hand.
    static let ssbYoke = 0.27, ssbDrop = V(0, -0.07, -0.2), ssbSleeve = 0.45
    static func ssbHandle(_ neck: V, _ thorax: M, _ m: Double) -> (start: V, end: V) {
        (neck + thorax * (Self.onBack + V(-m * 0.1, 0, 0.03)), neck + thorax * V(-m * 0.15, -0.32, -0.14))
    }
    static func ssbHandleAlong(_ m: Double) -> V { V(-m * 0.05, -0.32 - 0.079, -0.17).unit }
    static func safetyBarPieces(neck: V, x: V, y: V, z: V) -> [PropPiece] {
        func at(_ p: V) -> V { neck + x * p.x + y * p.y + z * p.z }
        let mid = Self.onBack
        var p = [PropPlan.rod(at(mid - V(ssbYoke, 0, 0)), at(mid + V(ssbYoke, 0, 0)), LegWeights.barRadius + 0.003, .metal),
                 // The pad over the yoke, round the back of the neck.
                 PropPlan.rod(at(mid + V(-0.13, 0.01, 0.02)), at(mid + V(0.13, 0.01, 0.02)), 0.05, .pad)]
        for m in [1.0, -1.0] {
            let corner = mid + V(-m * ssbYoke, 0, 0), sleeve = corner + ssbDrop + V(-m * 0.05, 0, 0)
            p.append(PropPlan.rod(at(corner), at(sleeve), LegWeights.barRadius + 0.003, .metal))
            p.append(PropPlan.rod(at(sleeve), at(sleeve + V(-m * ssbSleeve, 0, 0)), 0.025, .metal))
            p.append(PropPlan.disc(at(sleeve + V(-m * 0.3, 0, 0)), axis: x, radius: LegWeights.plateRadius, thickness: 0.07, .plate))
            let handle = (start: mid + V(-m * 0.1, 0, 0.03), end: V(-m * 0.15, -0.32, -0.14))
            p.append(PropPlan.rod(at(handle.start), at(handle.end), 0.017, .dark))
        }
        return p
    }

    /// How much of a back squat's trunk lean a squat with the weight in front keeps: the
    /// front squat's 25 degrees at the bottom against the back squat's 37.
    static let uprightTrunk = 25.0 / 37.0

    /// A weight carried in front of the trunk, which keeps the trunk as upright as a front
    /// squat does when a plain squat's keyframes are used for it.
    var inFront: Bool {
        switch self {
        case .goblet, .frankenstein, .landmine, .plate(reach: false), .racked: return true
        default: return false
        }
    }

    var squatKinds: [PropKind] {
        switch self {
        case .zercher, .frankenstein, .safetyBar: return [.barbell]
        case .racked(let kettlebell, _), .hang(let kettlebell): return [kettlebell ? .kettlebell : .dumbbell]
        case .plate: return [.plate]
        case .band: return [.band]
        case .landmine: return [.landmine]
        case .trapBar: return [.trapBar]
        default: return []
        }
    }

    var squatGrip: (radius: Double, square: Double) {
        switch self {
        case .hang(let kettlebell): return (kettlebell ? LegLoad.hornRadius : LegLoad.headRadius, 0)
        case .racked(let kettlebell, _): return (kettlebell ? LegLoad.hornRadius : LegWeights.dumbbellGrip, 0)
        case .landmine: return (0.025, 0)
        case .safetyBar: return (0.017, 0)
        case .trapBar: return (0.015, 0)
        default: return (LegWeights.dumbbellGrip, 0)
        }
    }

    func squatReady(_ pose: inout JointPose) {
        let trunk = pose.angles["trunk"] ?? 0
        switch self {
        case .frankenstein:
            // Arms straight out in front, level with the floor however far the trunk leans,
            // the shoulders pushed forward under the bar.
            pose.scapula = Scapula(protraction: 0.8, elevation: 0.3, upRot: 10)
            // Palms down, the wrists straight in line with the forearms.
            pose.angles.merge(["shoulderFlex": 90 + trunk, "shoulderAbd": 6, "shoulderRot": 0, "elbowFlex": 0,
                               "forearm": 90, "wristExt": 15]) { $1 }
        case .racked(_, let single):
            pose.scapula = nil
            if single {
                // The free arm hangs a little out to the side.
                pose.angles.merge(["shoulderFlexL": 0.9 * trunk, "shoulderAbdL": 18, "shoulderRotL": 0, "elbowFlexL": 12,
                                   "forearmL": 0]) { $1 }
            }
        case .prisoner: pose.scapula = Scapula(protraction: -0.5, elevation: 0.1, upRot: 25)
        case .zercher, .plate, .band, .landmine, .hang, .trapBar, .safetyBar: pose.scapula = nil
        default: break
        }
    }

    func squatLoad(_ g: [String: M], _ rel: [String: V]) -> (at: V, mass: Double)? {
        let thorax = g["thorax"] ?? .identity
        let neck = rel["neck"] ?? V(0, 0, 0.6)
        let shoulders = ((rel["humerus.r"] ?? neck) + (rel["humerus.l"] ?? neck)) * 0.5
        switch self {
        case .zercher: return (neck + thorax * Self.zercherBar, 1.0)
        case .frankenstein: return (neck + thorax * Self.onFront, 0.8)
        case .racked(_, let single): return (neck + thorax * V(0, -0.13, -0.02), single ? 0.15 : 0.3)
        case .hang: return (shoulders + V(0, 0, -0.6), 0.4)
        case .plate(let reach):
            return reach ? (shoulders + V(0, -0.6, -0.04), 0.2) : (neck + thorax * Self.plateAtChest, 0.25)
        case .landmine: return (neck + thorax * Self.headAtChest, 0.25)
        case .safetyBar: return (neck + thorax * Self.onBack, 1.0)
        case .trapBar: return (shoulders + V(0, 0, -0.6), 1.0)
        default: return nil
        }
    }

    /// Fits the hands to a squat-only hold and returns where its weight is, or nil for the
    /// holds `take` fits itself.
    func squatTake(_ body: Body3D, _ grips: [String: HandGrip], at: V, _ g: inout [String: M], _ h: [String: V]) -> [V]? {
        let thorax = g["thorax"] ?? .identity
        let sides: [(String, Double)] = [("r", 1.0), ("l", -1.0)]
        guard let neck = h["neck"], let rs = h["humerus.r"], let ls = h["humerus.l"] else { return nil }
        let shoulders = (rs + ls) * 0.5
        switch self {
        case .zercher:
            // Fists together in front of the chest, the elbows bent hard below them; the bar
            // lies in the crooks of the elbows.
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                body.hold(s, grip, at: neck + thorax * (Self.zercherFists + V(-m * 0.05, 0, 0)), across: thorax * V(0, 0, 1),
                          pole: thorax * V(-m * 0.2, -0.3, -1), &g, h)
            }
            let p = body.place(g, root: h["pelvis"] ?? V(0, 0, 0))
            var crooks: [V] = []
            for s in ["r", "l"] {
                guard let shoulder = p["humerus.\(s)"], let elbow = p["ulna.\(s)"], let wrist = p["hand.\(s)"] else { continue }
                let inside = ((shoulder - elbow).unit + (wrist - elbow).unit).unit
                crooks.append(elbow + inside * 0.055)
            }
            guard crooks.count == 2 else { return [at] }
            let mid = (crooks[0] + crooks[1]) * 0.5
            return [V(h["pelvis"]?.x ?? 0, mid.y, mid.z)]
        case .frankenstein:
            return [at]
        case .safetyBar:
            // The yoke lies where a back squat's bar does; its handles come forward over the
            // shoulders and the hands hold their ends in front of the chest, elbows down.
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                let (_, end) = Self.ssbHandle(neck, thorax, m)
                body.hold(s, grip, at: end, across: thorax * Self.ssbHandleAlong(m), pole: thorax * V(-m * 0.25, 0.1, -1), &g, h)
            }
            return [neck, thorax * V(1, 0, 0), thorax * V(0, 1, 0), thorax * V(0, 0, 1)]
        case .racked(let kettlebell, let single):
            // For each weight: its handle, a point along the handle, and (a kettlebell) the
            // way from the handle to the bell.
            var held: [V] = []
            for (s, m) in sides {
                guard let grip = grips[s], let shoulder = h["humerus.\(s)"], !(single && s == "l") else { continue }
                if kettlebell {
                    // The handle in a fist in front of the collarbone, the forearm upright, the
                    // elbow in at the ribs; the bell rests on the outside of the forearm.
                    let point = neck + thorax * V(-m * 0.1, -0.2, -0.1)
                    let along = thorax * V(-m, -0.6, -0.4).unit
                    body.hold(s, grip, at: point, across: along, pole: thorax * V(-m * 0.15, -0.3, -1), &g, h)
                    held += [point, point + along, point + thorax * V(-m * 0.8, 0.45, -0.4).unit]
                } else {
                    // The handle in front of the shoulder, its back head resting on the top of it,
                    // the elbows pointing ahead at about shoulder height.
                    let point = shoulder + thorax * V(m * 0.06, -0.1, 0.08)
                    let along = thorax * V(0, -1, 0)
                    body.hold(s, grip, at: point, across: along, pole: thorax * V(m * 0.15, -1, 0.05), &g, h)
                    held += [point, point + along]
                }
            }
            return held
        case .hang(let kettlebell):
            // One weight on long arms between the legs: the hands together on a kettlebell's
            // handle, or round the top end of a dumbbell standing on end.
            let apart = kettlebell ? 0.045 : 0.0
            var low = Double.infinity
            for (s, m) in sides {
                guard let grip = grips[s], let shoulder = h["humerus.\(s)"] else { continue }
                let reach = body.reach(s, grip, bend: 5), dx = shoulder.x - (shoulders.x - m * apart)
                low = min(low, shoulder.z - max(0.04, reach * reach - dx * dx).squareRoot())
            }
            let top = V(shoulders.x, shoulders.y, low)
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                if kettlebell {
                    body.hold(s, grip, at: top + V(-m * apart, 0, 0), across: V(1, 0, 0), pole: V(-m, 0.4, 0), &g, h)
                } else {
                    body.clasp(s, grip, at: top, across: V(0, 1, 0), fingers: V(0, 0, -1), pole: V(-m, 0.4, 0), &g, h)
                }
            }
            return [top]
        case .plate(let reach):
            let mid: V, across: V
            if reach {
                // Held out level with straight arms, the plate standing on edge.
                var far = Double.infinity
                for (s, m) in sides {
                    guard let grip = grips[s], let shoulder = h["humerus.\(s)"] else { continue }
                    let r = body.reach(s, grip, bend: 6), dx = shoulder.x - (shoulders.x - m * Self.plateRadius)
                    far = min(far, max(0.04, r * r - dx * dx - 0.04 * 0.04).squareRoot())
                }
                mid = shoulders + V(0, -far, -0.04)
                across = V(0, 0, 1)
            } else {
                mid = neck + thorax * Self.plateAtChest
                across = thorax * V(0, 0, 1)
            }
            // A hand on each side of the rim; the plate faces forward.
            let face = reach ? V(0, -1, 0) : thorax * V(0, -1, 0), left = reach ? V(1, 0, 0) : thorax * V(1, 0, 0)
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                body.hold(s, grip, at: mid - left * (m * Self.plateRadius), across: across,
                          pole: reach ? V(-m, 0.2, -0.5) : thorax * V(-m * 0.5, 0.2, -1), &g, h)
            }
            return [mid, mid + face]
        case .band:
            // The band's handles at the front of the shoulders, palms forward, elbows down.
            var held: [V] = []
            for (s, m) in sides {
                guard let grip = grips[s], let shoulder = h["humerus.\(s)"] else { continue }
                let point = shoulder + thorax * V(m * 0.01, -0.17, -0.02)
                body.hold(s, grip, at: point, across: thorax * V(1, 0, 0), pole: thorax * V(-m * 0.3, -0.2, -1), &g, h)
                held.append(point)
            }
            return held
        case .prisoner:
            // Fingers laced on the back of the head, elbows out wide and back.
            guard let head = h["head"] else { return [] }
            let turn = g["head"] ?? thorax
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                body.hold(s, grip, at: head + turn * V(-m * 0.045, 0.1, 0.09), across: turn * V(0, 0.2, 1).unit,
                          pole: thorax * V(-m, -0.1, 0.25), &g, h)
                // Open hands.
                if let hand = g["hand.\(s)"] { for (bone, _) in grip.turns { g[bone] = hand } }
            }
            return []
        case .landmine:
            // Both hands cupped round the end of the bar at the chest.
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                body.clasp(s, grip, at: at + V(-m * 0.03, 0, 0), across: V(0, 0, -1), fingers: V(m * 0.3, -1, 0.3).unit,
                           pole: V(-m * 0.45, 0.1, -1), &g, h)
            }
            return [at]
        case .trapBar:
            // A handle at each side, the frame round the legs, on long arms.
            let half = CarryStaging.trapHalf
            var low = Double.infinity
            for (s, m) in sides {
                guard let grip = grips[s], let shoulder = h["humerus.\(s)"] else { continue }
                let reach = body.reach(s, grip, bend: 5), dx = shoulder.x - (shoulders.x - m * half)
                low = min(low, shoulder.z - max(0.04, reach * reach - dx * dx).squareRoot())
            }
            let mid = V(shoulders.x, shoulders.y, low)
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                body.hold(s, grip, at: V(mid.x - m * half, mid.y, mid.z), across: V(0, 1, 0), pole: V(-m * 0.3, 1, 0), &g, h)
            }
            return [mid]
        default: return nil
        }
    }

    func squatProps(_ held: [V]) -> [PropPiece] {
        switch self {
        case .zercher, .frankenstein: return held.first.map { LegWeights.barbell($0) } ?? []
        case .racked(let kettlebell, _):
            let n = kettlebell ? 3 : 2
            return stride(from: 0, to: held.count - n + 1, by: n).flatMap { i -> [PropPiece] in
                let p = held[i], along = held[i + 1] - p
                // Each bell hangs behind its fist, on the outside of the forearm.
                return kettlebell ? PropPlan.kettlebell(handle: p, across: along, half: 0.06, toward: held[i + 2] - p)
                    : LegWeights.dumbbell(p, along: along)
            }
        case .hang(let kettlebell):
            guard let top = held.first else { return [] }
            return kettlebell ? LegWeights.kettlebell(handle: top - V(0, 0, 0.055), halfHorns: Self.halfHorns, radius: Self.hornRadius)
                : LegWeights.dumbbell(top - V(0, 0, 0.1), along: V(0, 0, 1))
        case .plate:
            guard held.count == 2 else { return [] }
            let axis = held[1] - held[0]
            return [PropPlan.disc(held[0], axis: axis, radius: Self.plateRadius, thickness: 0.03, .plate),
                    PropPlan.disc(held[0], axis: axis, radius: 0.03, thickness: 0.04, .metal)]
        case .band:
            return held.map { PropPlan.rod($0 - V(0.06, 0, 0), $0 + V(0.06, 0, 0), 0.014, .dark) }
        case .trapBar: return held.first.map { CarryStaging.trapBar($0) } ?? []
        case .safetyBar:
            guard held.count == 4 else { return [] }
            return Self.safetyBarPieces(neck: held[0], x: held[1], y: held[2], z: held[3])
        default: return []
        }
    }
}

// MARK: - The squat's equipment

/// The pieces a squat is set up with besides what it holds.
enum SquatGear {
    typealias V = Body3D.V
    typealias Plan = PropPlan

    static let benchTop = 0.42, pinRadius = 0.016
    /// The length of a band from under the foot to the hand at which it starts to go slack.
    static let bandRest = 1.25
    /// The small plates under raised heels: their thickness and radius.
    static let heelPlate = 0.025, heelPlateRadius = 0.06
    /// How far in front of the back of the heel the heel rests on its plate's front edge.
    static let heelOnPlate = 0.05

    /// From the back of the heel to the ball of the foot, along the floor.
    static func heelToBall(_ body: Body3D) -> Double {
        guard let a = body.head["foot.r"], let b = body.head["toes.r"] else { return 0.19 }
        return (b - a).flat.length + 0.055
    }

    /// The foot's tilt, in degrees, when its heel rests on a small plate and the ball on the floor.
    static func heelTilt(_ body: Body3D) -> Double {
        asin(heelPlate / (heelToBall(body) - heelOnPlate)) * 180 / .pi
    }

    /// A small plate under each heel, its front edge where the sole rests on it.
    static func heelPlates(_ body: Body3D, _ feet: [LegFootprint]) -> [PropPiece] {
        let reach = heelToBall(body) - heelOnPlate
        return feet.map { f in
            // The plate reaches a little past where the sole rests on it, under the heel's pad.
            let edge = f.ball - f.toe * (reach - 0.04)
            let c = edge - f.toe * heelPlateRadius
            return Plan.disc(V(c.x, c.y, heelPlate / 2), axis: V(0, 0, 1), radius: heelPlateRadius, thickness: heelPlate, .plate)
        }
    }

    /// What the feet stand on, and its kinds.
    static func platform(_ feet: [LegFootprint], _ d: SquatSetup.Deficit) -> ([PropPiece], [PropKind]) {
        let toe = feet.map { $0.ball.y }.min() ?? -0.15
        let heel = feet.map { $0.ankle.y }.max() ?? 0
        let front = toe - 0.12, back = heel + 0.12
        switch d.support {
        case .platform:
            let wide = 2 * (feet.map { abs($0.ankle.x) }.max() ?? 0.2) + 0.4
            return ([Plan.box(V(0, (front + back) / 2, d.height / 2), (wide, back - front, d.height), .wood)], [.step])
        case .steps:
            return (feet.map { f in Plan.box(V(f.ankle.x, (front + back) / 2, d.height / 2), (0.3, back - front, d.height), .wood) },
                    [.step])
        case .benches:
            var p: [PropPiece] = []
            for f in feet {
                p.append(Plan.box(V(f.ankle.x, (front + back) / 2 + 0.2, d.height - 0.04), (0.28, back - front + 0.9, 0.08), .pad))
                for y in [front + 0.12, back + 0.68] {
                    p.append(Plan.box(V(f.ankle.x, y, (d.height - 0.08) / 2), (0.22, 0.05, d.height - 0.08), .metal))
                }
            }
            return (p, [.bench])
        }
    }

    /// A power rack round the lifter: four uprights outside the hands and inside the plates,
    /// joined at the top, with a safety pin along each side at `pins`.
    static func powerRack(front: Double, back: Double, pins: Double) -> [PropPiece] {
        var p: [PropPiece] = []
        let top = 2.2
        for x in [-0.56, 0.56] {
            for y in [front, back] { p.append(Plan.box(V(x, y, top / 2), (0.06, 0.06, top), .metal)) }
            p.append(Plan.box(V(x, (front + back) / 2, 0.02), (0.08, back - front + 0.06, 0.04), .metal))
            p.append(Plan.box(V(x, (front + back) / 2, top - 0.03), (0.06, back - front, 0.06), .metal))
            p.append(Plan.rod(V(x, front - 0.06, pins), V(x, back + 0.06, pins), pinRadius, .metal))
        }
        for y in [front, back] { p.append(Plan.box(V(0, y, top - 0.03), (1.12, 0.06, 0.06), .metal)) }
        return p
    }

    /// A landmine bar from its pivot to the hands: a 2.2 m bar, held just in from its end.
    static let landmineLength = 2.15
    /// How far ahead of the middle of the feet the lifter may lean into the bar at the top.
    static let landmineLean = 0.16
    /// The floor end of a landmine bar, in front on the floor, one bar length from `low`: where
    /// the hands hold the bar end at the chest at the bottom of the squat.
    static func pivot(_ low: V) -> (at: V, length: Double) {
        let l = landmineLength, rise = low.z - 0.05
        return (V(low.x, low.y - max(0.5, l * l - rise * rise).squareRoot(), 0.05), l)
    }

    /// The landmine's base on the floor, with its sleeve the bar turns in.
    static func landmineBase(_ at: V) -> [PropPiece] {
        [Plan.box(V(at.x, at.y, 0.01), (0.3, 0.3, 0.02), .metal), Plan.ball(at, 0.045, .metal)]
    }

    /// The pieces that move with the lift: a landmine bar, the band from under the feet to the
    /// hands, and chains, bands or hanging bells on the bar's ends.
    static func moving(_ setup: SquatSetup, _ lifter: SquatStaging.Lifter, _ frame: BodyFrame, _ held: [V]) -> [PropPiece] {
        var p: [PropPiece] = []
        if lifter.carry == .landmine, let pivot = lifter.pivot, let end = held.first {
            // The bar from the pivot to just past the hands, a plate on it below them.
            let along = (end - pivot.at).unit
            p.append(Plan.rod(pivot.at, end + along * 0.04, LegWeights.barRadius + 0.011, .metal))
            p.append(Plan.disc(end - along * 0.3, axis: along, radius: LegWeights.plateRadius, thickness: 0.06, .plate))
        }
        if lifter.carry == .band {
            // From under the middle of each foot, round the outside of the knee, to the hand.
            for (f, hand) in zip(lifter.feet, held) {
                let m = f.side == "r" ? 1.0 : -1.0
                let under = f.ankle + f.toe * 0.06
                let floor = V(under.x, under.y, (f.ankle.z - lifter.body.ankleHeight) + 0.005)
                var path = [floor]
                if let k = frame.heads["shin.\(f.side)"] {
                    let knee = V(k[0], k[1], k[2])
                    path.append(knee + V(-m * 0.08, 0, 0))
                }
                path.append(hand)
                // Low in the squat the band is shorter than its resting length and hangs slack
                // from the knee to the hand, bowing out and down.
                let length = zip(path, path.dropFirst()).map { ($1 - $0).length }.reduce(0, +)
                if let a = path.dropLast().last, length < Self.bandRest {
                    let d = (hand - a).length, sag = (3 * d * (Self.bandRest - length) / 8).squareRoot()
                    path.insert((a + hand) * 0.5 + V(-m * 0.6, 0, -0.8).unit * sag, at: path.count - 1)
                }
                for (a, b) in zip(path, path.dropFirst()) { p.append(Plan.rod(a, b, 0.008, .accent)) }
            }
        }
        guard let extra = setup.bar, let bar = held.first else { return p }
        for side in [-1.0, 1.0] {
            let end = bar + V(side * 0.9, 0, 0)
            switch extra {
            case .chains:
                // Links from the sleeve down to the floor, the rest of the chain lying there.
                let n = Int((end.z - 0.016) / 0.035)
                for i in 0...max(0, n) { p.append(Plan.ball(V(end.x, end.y, end.z - Double(i) * 0.035), 0.016, .metal)) }
                for i in 1...8 { p.append(Plan.ball(V(end.x + side * 0.03, end.y - Double(i) * 0.035, 0.016), 0.016, .metal)) }
            case .bands:
                // A band from the sleeve down to a peg on the floor under it.
                p.append(Plan.rod(end, V(end.x, end.y + 0.05, 0.04), 0.009, .accent))
                p.append(Plan.box(V(end.x, end.y + 0.05, 0.02), (0.08, 0.08, 0.04), .metal))
            case .hangingBells:
                // A kettlebell hangs on a band from each end, clear of the floor.
                let handle = V(end.x + side * 0.05, end.y, max(0.27, end.z - 0.5))
                p.append(Plan.rod(end + V(side * 0.05, 0, 0), handle, 0.009, .accent))
                p += PropPlan.kettlebell(handle: handle, across: V(0, 1, 0), half: 0.06, toward: V(0, 0, -1))
            }
        }
        return p
    }
}

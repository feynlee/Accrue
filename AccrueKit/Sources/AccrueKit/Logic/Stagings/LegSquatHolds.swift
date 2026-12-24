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
        enum Support: Sendable, Equatable { case platform, steps, benches, bosu }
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
    /// A low cable pulley (or a band tied low) in front, pulling on what the hands hold.
    var cable = false
    /// A band from under each foot straight up to the hand.
    var bandUnder = false
    /// The low pull is a band tied to a post, not a cable.
    var bandTied = false
    /// Up on the balls of the feet, heels high.
    var tiptoe = false
    /// A loop band round the thighs just above the knees.
    var kneeBand = false
    /// A band from under each foot up to a kettlebell's handle.
    var bellBand = false

    init(carry: LegLoad) { self.carry = carry }

    /// Subtypes that do the same movement with the same hold as another one, and differ in what
    /// they stand on, hold or time, or only in their text: each is staged as the one it names
    /// (an empty name is the plain squat).
    static let sameAs: [String: String] = [
        "bosu": "", "deficit": "", "deficit-hang": "", "deficit-band": "", "deficit-narrow": "", "heels": "", "band": "",
        "band-low": "", "bar-bands": "", "bar-chains": "", "bar-bells": "", "pause": "", "speed": "", "slow-explosive": "",
        "suspension": "", "plate-side-up": "", "safety-bar-heels": "",
        "front-core": "front", "front-heels": "front", "front-heels-body": "front", "goblet-box": "front", "goblet-pause": "front", "clock": "front",
        "chair": "box",
        "suspension-sumo": "sumo", "sumo-bench": "sumo", "sumo-raised": "sumo", "band-sumo": "sumo",
        "row-towel": "row", "step-from-squat": "lateral-step",
        "ball-wall-sumo": "ball-wall", "wall-sit-band": "wall-sit", "wall-sit-raised": "wall-sit",
    ]
    /// The subtype a guide is staged as.
    static func base(_ subtype: String?) -> String? {
        guard let subtype, let same = sameAs[subtype] else { return subtype }
        return same.isEmpty ? nil : same
    }

    /// The subtypes whose weight is in front of the shoulders or at the chest.
    static let fronts: Set<String> = ["front", "front-box", "pin-front", "zercher-hold"]

    /// The squat a guide is, or nil for one this staging does not show honestly.
    init?(_ guide: HowToGuide) {
        var words = LegLoad.words(guide)
        let subtype = Self.base(guide.subtypeID)
        guard [nil, "sumo", "box", "front-box", "pin", "pin-front", "zercher-hold", "hack", "bear-hug", "front", "overhead", "low-bar", "quarter", "press", "curl", "reach", "reach-twist", "hold", "supported", "half", "tiptoe",
               "row", "row-single", "upright-row", "goblet-curl", "swing-clean", "swing-clean-press", "landmine-press", "twist",
               "band-twist", "side-reach", "floor-touch", "pulse", "frog", "waves", "extension", "explosive",
               "kneel-stand", "kneel", "deck", "duck-walk", "side-to-wide", "step-out", "lateral-step", "side-bench", "power-pull"]
            .contains(subtype) else { return nil }
        func take(_ all: String...) -> Bool {
            guard Set(all).isSubset(of: words) else { return false }
            words.subtract(all)
            return true
        }
        // What the feet stand on.
        // (A hack squat with free weights raises the heels to reach level thighs.)
        let heels = take("elevated", "heel") || take("heel", "elevated") || take("elevated") || subtype == "hack"
        var deficit: Deficit?
        if take("from", "deficit") || take("deficit") || take("with", "platform") { deficit = Deficit(height: 0.1, support: .platform) }
        if take("off", "benches") { deficit = Deficit(height: SquatGear.benchTop, support: .benches) }
        if take("off", "stepbox") { deficit = Deficit(height: 0.3, support: .steps) }
        // A BOSU with its flat side on the floor: both feet on the dome. The maker does not recommend
        // standing on the flat side.
        if guide.equipment == "bosu" {
            words.subtract(["bosu", "ball", "on"])
            deficit = Deficit(height: SquatGear.bosuTop, support: .bosu)
        }
        // What is done to the bar.
        let pins = take("pin") || take("anderson") || take("from", "blocks")
        tiptoe = subtype == "tiptoe" && take("tip", "toe")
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
        if subtype == "box" || words.contains("box") || (words.contains("bench") && subtype != "side-bench") || words == ["sit", "squat"] {
            seat = words.contains("bench") ? .bench : .box
        }
        // Only a bar has ends to load with chains or bands, or to rest on pins.
        if bar != nil || pins, !carry.barbell { return nil }
        if heels, deficit != nil { return nil }
        cable = guide.equipment == "cable-stack" || (guide.equipment == "band" && words.contains("cable"))
        bandUnder = guide.equipment == "band" && carry == .overhead(.hands)
        bandTied = cable && guide.equipment == "band"
        kneeBand = guide.equipment == "band" && ["step-out", "lateral-step"].contains(subtype)
        bellBand = guide.equipment == "kettlebell" && carry == .hang(kettlebell: true) && words.isSuperset(of: ["resistance", "band"])
        if case .keyframed(let hands) = carry, hands.line, guide.equipment == "band" { bandTied = true }
    }

    /// What the lifter holds, from the rest of the name's words.
    private static func carry(_ guide: HowToGuide, _ words: Set<String>) -> LegLoad? {
        let subtype = base(guide.subtypeID)
        func exactly(_ all: String...) -> Bool { words.isSubset(of: Set(all)) }
        switch subtype {
        // Arms that press, curl or reach as the keyframes move them.
        case "press":
            switch guide.equipment {
            case "dumbbell": return exactly("dumbbell", "squat", "to", "overhead", "press", "thighs") ? .keyframed(.dumbbells) : nil
            // A barbell from the front of the shoulders round the face to overhead.
            case "barbell": return exactly("barbell", "squat", "to", "shoulder", "press") ? .path(.barPress) : nil
            // The weight is not named: a plate in both hands, from the chest to overhead.
            case "weighted": return exactly("weighted", "full", "squat", "with", "overhead", "press") ? .path(.platePress) : nil
            case nil: return exactly("bodyweight", "full", "squat", "with", "overhead", "press", "version", "2") ? .keyframed(.empty) : nil
            default: return nil
            }
        // A row as you stand up: a band's two handles or one, a rope from a cable at waist
        // height, or a towel round a post.
        case "row", "row-single":
            switch guide.equipment {
            case "band": return exactly("band", "resistance", "squat", "row", "with", "single", "arm") ? .keyframed(.handles(single: subtype == "row-single")) : nil
            case "cable-stack": return exactly("cable", "squat", "row", "with", "rope", "attachment") ? .keyframed(.rope) : nil
            case nil: return exactly("bodyweight", "squatting", "row", "with", "towel") ? .straps(.towel) : nil
            default: return nil
            }
        case "upright-row":
            return guide.equipment == "barbell" && exactly("barbell", "squat", "to", "upright", "row", "thighs") ? .path(.uprightRow) : nil
        case "goblet-curl":
            return guide.equipment == "dumbbell" && exactly("dumbbell", "goblet", "squat", "and", "biceps", "curl") ? .path(.gobletCurl) : nil
        case "swing-clean", "swing-clean-press":
            return guide.equipment == "kettlebell" && exactly("kettlebell", "swing", "clean", "grip", "front", "squat", "overhead", "press", "v", "2")
                ? .path(.swingClean(press: subtype == "swing-clean-press")) : nil
        case "landmine-press":
            return guide.equipment == "landmine" && exactly("landmine", "squat", "and", "press") ? .landmine : nil
        // Bodyweight squats with their own arm and trunk movement in the keyframes.
        case "twist", "side-reach", "floor-touch", "pulse", "frog", "extension", "explosive":
            return guide.equipment == nil ? .keyframed(.empty) : nil
        // Both hands on one band handle, the band tied at the side at chest height.
        case "band-twist":
            return guide.equipment == "band" && exactly("band", "squat", "twist") ? .keyframed(.handles(single: false)) : nil
        // Kneeling, sitting down and rolling back, or stepping: the feet and knees move as the
        // keyframes say (LegSquatMoves.swift).
        case "kneel":
            if guide.equipment == "barbell" { return exactly("barbell", "squat", "on", "knees") ? .back : nil }
            return guide.equipment == "weighted" && exactly("bottle", "weighted", "kneeling", "squat") ? .bottle(hang: false) : nil
        case "kneel-stand":
            return guide.equipment == nil && exactly("kneeling", "to", "standing", "squat") ? .keyframed(.empty) : nil
        case "deck":
            return guide.equipment == "kettlebell" && exactly("kettlebell", "deck", "squat") ? .path(.deck) : nil
        case "duck-walk":
            return guide.equipment == nil && exactly("duck", "walk") ? .free : nil
        case "side-to-wide", "step-out", "lateral-step":
            guard guide.equipment == nil || guide.equipment == "band" else { return nil }
            return exactly("side", "to", "wide", "squat", "resistance", "band", "step", "out", "lateral", "and", "from") ? .free : nil
        case "side-bench":
            if guide.equipment == "dumbbell" { return exactly("dumbbell", "side", "bench", "squat") ? .goblet(kettlebell: false) : nil }
            return guide.equipment == nil && exactly("side", "bench", "squat") ? .free : nil
        case "waves":
            return guide.equipment == "weighted" && exactly("bottle", "weighted", "squatting", "alternate", "waves") ? .keyframed(.bottles) : nil
        case "curl":
            return guide.equipment == "dumbbell" && exactly("dumbbell", "biceps", "curl", "squat") ? .keyframed(.dumbbells) : nil
        case "reach", "reach-twist":
            return guide.equipment == nil && exactly("squat", "to", "overhead", "reach", "with", "twist") ? .keyframed(.empty) : nil
        // A deep squat held still, arms out in front, or holding a support.
        case "hold":
            guard guide.equipment == nil else { return nil }
            if exactly("potty", "squat", "with", "support"), words.contains("support") { return .support }
            return exactly("potty", "holding", "squat") ? .keyframed(.empty) : nil
        case "supported":
            // The dumbbell's part in a supported squat is not clear: a dumbbell at each side.
            if guide.equipment == "dumbbell" { return exactly("dumbbell", "supported", "squat") ? .sides : nil }
            return guide.equipment == nil && exactly("bodyweight", "supported", "squat") ? .support : nil
        case "half":
            return guide.equipment == nil && exactly("half", "knee", "bends", "male") ? .free : nil
        default: break
        }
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
            // The hands hold the ends of a band that runs up from under the feet.
            case "band": return words.isSubset(of: ["resistance", "band", "overhead", "squat"]) ? .overhead(.hands) : nil
            // Suspension straps held overhead.
            case "suspension": return words == ["suspender", "squat", "arms", "overhead"] ? .straps(.overhead) : nil
            default: return nil
            }
        }
        // A box or bench is only drawn under the box squat's own, shallower movement, or as a
        // low box under a goblet squat.
        if subtype != "box", subtype != "sumo", words.contains("bench"), !(subtype == "front-box" && guide.equipment == "barbell") { return nil }
        if subtype != "box", words.contains("box"), !(guide.equipment == "dumbbell" && words.contains("goblet")) { return nil }
        let front = Self.fronts.contains(subtype ?? ""), sumo = subtype == "sumo"
        let plain: Set<String> = ["squat", "squats", "full", "narrow", "stance", "wide", "sumo", "box", "bench", "quarter",
                                  "pulse", "pause", "v", "version", "2", "sec", "hold"]
        func only(_ more: String...) -> Bool { words.isSubset(of: plain.union(more)) }
        switch guide.equipment {
        case "barbell":
            // A safety squat bar: on the upper back, held by its handles in front. (The safety bar
            // front squat waits on the pending list: no source shows where the hands go when the
            // bar is turned round.)
            if words.isSuperset(of: ["safety", "bar"]) { return only("barbell", "safety", "bar", "front") ? .safetyBar : nil }
            if words.contains("zercher") { return only("barbell", "zercher") ? .zercher : nil }
            // A hack squat with a free bar: held behind the legs on straight arms.
            if words.contains("hack") { return only("barbell", "hack") ? .path(.behind(bar: true)) : nil }
            if words.subtracting(["barbell"]) == ["frankenstein", "squat"] { return .frankenstein }
            if front {
                let named = words.contains("front") || words.contains("core") || words.isSuperset(of: ["clean", "grip"])
                return named && only("barbell", "front", "clean", "grip", "chest", "weighted", "core") ? .front : nil
            }
            return only("barbell", "speed", "olympic", "high", "low", "bar", "with", "rack", "back", "side", "pov", "form", "core",
                        "check", "knees", "hips", "end", "middle", "position") ? .back : nil
        case "dumbbell":
            if words.contains("goblet") { return only("dumbbell", "goblet", "clock") ? .goblet(kettlebell: false) : nil }
            if front { return only("dumbbell", "front") && words.contains("front") ? .racked(kettlebell: false, single: false) : nil }
            if sumo { return only("dumbbell", "dumbbells", "bar", "grip") ? .hang(kettlebell: false) : nil }
            // A dumbbell in each hand, held behind the legs: a hack squat with free weights.
            if words.contains("hack") { return only("dumbbell", "hack") ? .path(.behind(bar: false)) : nil }
            return only("dumbbell", "dumbbells") ? .sides : nil
        case "kettlebell":
            if words == ["kettlebell", "back", "squat"] { return .path(.bellBehind) }
            // A kettlebell hanging between the feet from a band under them.
            if words.isSuperset(of: ["resistance", "band"]) { return only("kettlebell", "resistance", "band") ? .hang(kettlebell: true) : nil }
            if words.contains("goblet") { return only("kettlebell", "goblet") ? .goblet(kettlebell: true) : nil }
            if front {
                guard only("kettlebell", "front", "single"), words.contains("front") else { return nil }
                return .racked(kettlebell: true, single: words.contains("single"))
            }
            if sumo { return only("kettlebell", "dumbbell") ? .hang(kettlebell: true) : nil }
            // A kettlebell box squat holds the bell at the chest.
            if subtype == "box" { return only("kettlebell") ? .goblet(kettlebell: true) : nil }
            if words == ["kettlebell", "squat"] { return .goblet(kettlebell: true) }
            // From a deficit the bell hangs down between the feet.
            return words == ["kettlebell", "full", "squat"] ? .hang(kettlebell: true) : nil
        case "band":
            // A band tied low in front, its handle at the chest like a cable's.
            if words.contains("cable") { return only("band", "resistance", "cable") ? .cable(zercher: false) : nil }
            return only("band", "resistance", "with") ? .band : nil
        case "weighted" where words.contains("bottle"):
            // A full water bottle: at the chest, or hanging between the legs in a sumo squat.
            if front { return only("bottle", "weighted", "front") ? .bottle(hang: false) : nil }
            if sumo { return only("bottle", "weighted") ? .bottle(hang: true) : nil }
            return nil
        case "plate":
            // A plate on straight arms between the legs, swept up over one shoulder.
            if guide.subtypeID == "plate-side-up" { return words.isSubset(of: ["weighted", "plate", "side", "up", "squat"]) ? .path(.plateSide) : nil }
            // A plate hugged to the chest.
            if !front { return words.isSubset(of: ["strongman", "squats", "squat", "weighted", "plate"]) ? .plate(reach: false) : nil }
            return front && words.isSubset(of: ["strongman", "front", "chest", "squat", "plate"]) ? .plate(reach: false) : nil
        case "sandbag":
            // A sandbag hugged in the crooks of the elbows.
            return only("weighted", "sandbag") ? .sandbag : nil
        case "cable-stack":
            // A handle from a low pulley held at the chest, or a bar in the crooks of the elbows.
            if words.contains("zercher") { return only("cable", "zercher") ? .cable(zercher: true) : nil }
            return only("cable", "front", "goblet", "with", "v", "bar", "chair", "stand", "up") ? .cable(zercher: false) : nil
        case "bosu":
            return only("air", "bodyweight") ? .free : nil
        case "weighted":
            // A weight plate: at the chest, or held out in front as a counterweight.
            if words == ["weighted", "counterbalanced", "squat"] { return .plate(reach: true) }
            // "Weighted squat" alone is the plain loaded squat, a bar on the upper back (the
            // shared default); a plate at the chest is only for names that say so.
            if words == ["weighted", "squat"] { return .back }
            return only("weighted") && !front && !sumo ? .plate(reach: false) : nil
        case "landmine":
            return only("landmine", "front") ? .landmine : nil
        case "macebell":
            return words.isSubset(of: ["steel", "mace", "squat", "weighted"]) ? .path(.mace) : nil
        case "trap-bar":
            return words == ["trap", "bar", "squat"] ? .trapBar : nil
        case "suspension":
            // Both straps' handles held in front, the straps taking a little of the weight.
            if subtype == "power-pull" { return only("suspension", "trainer", "power", "pull") ? .straps(.pull) : nil }
            return only("suspender", "suspension") ? .straps(.both) : nil
        case nil:
            if words == ["prisoner", "squat"] { return .prisoner }
            if words == ["sit", "squat"] || words == ["quads"] { return .free }
            // Without a weight a front squat holds the arms out in front, as a plain squat does.
            return only("air", "bodyweight", "deep", "knee", "bend", "slow", "to", "explosive", "front", "position")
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
        case .back, .front, .frankenstein, .safetyBar, .path(.barPress): return true
        default: return false
        }
    }

    /// A bar that is taken off a rack at the height it is carried.
    var offRack: Bool { barbell || self == .zercher }

    /// Where a zercher bar lies, and where the hands are clasped, from the joint at the base of
    /// the neck in the rib cage's axes: the bar low in front of the ribs, the fists at the chest.
    static let zercherBar = V(0, -0.27, -0.36), zercherFists = V(0, -0.39, -0.08)
    /// A sandbag hugged upright against the chest: its middle from the base of the neck in the rib
    /// cage's axes, its radius and half its length.
    static let bagAtChest = V(0, -0.275, -0.2), bagRadius = 0.115, bagHalf = 0.27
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
                 PropPlan.rod(at(mid + V(-0.13, 0.03, 0.02)), at(mid + V(0.13, 0.03, 0.02)), 0.05, .pad)]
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
    /// A water bottle's radius.
    static let bottleRadius = 0.045

    /// A weight carried in front of the trunk, which keeps the trunk as upright as a front
    /// squat does when a plain squat's keyframes are used for it.
    var inFront: Bool {
        switch self {
        case .goblet, .frankenstein, .landmine, .plate(reach: false), .racked, .bottle(hang: false), .sandbag, .cable: return true
        default: return false
        }
    }

    /// The hold whose arms a proxy hold borrows.
    var proxy: LegLoad? {
        switch self {
        case .bottle(let hang): return hang ? .hang(kettlebell: false) : .goblet(kettlebell: false)
        case .cable(zercher: true): return .zercher
        case .cable(zercher: false): return .goblet(kettlebell: false)
        default: return nil
        }
    }

    var squatKinds: [PropKind] {
        switch self {
        case .sandbag: return [.sandbag]
        case .keyframed(let what):
            switch what {
            case .dumbbells: return [.dumbbell]
            case .handles: return [.band]
            case .rope: return [.cable]
            default: return []
            }
        case .path(let path): return path.kinds
        case .straps(let strap): return strap == .towel ? [] : [.suspension]
        case .cable: return [.cable]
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
        case .bottle: return (Self.bottleRadius, 0)
        case .cable(zercher: false): return (Self.headRadius, 0)
        case .hang(let kettlebell): return (kettlebell ? LegLoad.hornRadius : LegLoad.headRadius, 0)
        case .racked(let kettlebell, _): return (kettlebell ? LegLoad.hornRadius : LegWeights.dumbbellGrip, 0)
        case .landmine: return (0.025, 0)
        case .safetyBar: return (0.017, 1.5)
        case .support: return (SquatGear.postRadius, 1.2)
        case .path(let path): return path.grip
        case .keyframed(.handles), .keyframed(.rope): return (0.016, 0.6)
        case .straps: return (0.016, 0)
        case .keyframed(.bottles): return (Self.bottleRadius * 0.75, 0)
        case .trapBar: return (0.015, 0)
        case .plate: return (0.02, 1)
        default: return (LegWeights.dumbbellGrip, 0)
        }
    }

    func squatReady(_ pose: inout JointPose) {
        if let proxy { return proxy.ready(&pose) }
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
                pose.angles.merge(["shoulderFlexL": 0.9 * trunk, "shoulderAbdL": 26, "shoulderRotL": 0, "elbowFlexL": 12,
                                   "forearmL": 0]) { $1 }
            }
        case .straps(let strap) where strap != .towel && strap != .pull:
            // The arms point up the straps: forward and up, or overhead; the free arm hangs.
            pose.scapula = nil
            let long = strap == .both ? min(1, max(0, LegMoves.value(pose, "taut"))) : 1
            let flex = strap == .overhead ? 150 + 0.5 * trunk : 10 + 60 * long + trunk
            pose.angles.merge(["shoulderFlex": flex, "shoulderAbd": 8, "shoulderRot": 0, "elbowFlex": 8 + 82 * (1 - long), "forearm": 0]) { $1 }
            if strap == .single {
                pose.angles.merge(["shoulderFlexL": 0.9 * trunk, "shoulderAbdL": 12, "shoulderRotL": 0, "elbowFlexL": 10,
                                   "forearmL": 0]) { $1 }
            }
        case .keyframed(.empty):
            // Empty hands pressed overhead go up beside the head: the elbows go out to the sides on the way, so the
            // forearms do not cross in front of the face.
            let k = min(1, max(0, pose.angles["path"] ?? 0)), way = 4 * k * (1 - k)
            guard way > 0 else { break }
            pose.angles["shoulderAbd"] = (pose.angles["shoulderAbd"] ?? 0) + 50 * way
        case .prisoner: pose.scapula = Scapula(protraction: -0.5, elevation: 0.1, upRot: 25)
        case .sandbag: pose.scapula = Scapula(protraction: 1, elevation: 0.1, upRot: 10)
        case .zercher, .plate, .band, .landmine, .hang, .trapBar, .safetyBar, .support, .path, .straps: pose.scapula = nil
        default: break
        }
    }

    func squatLoad(_ g: [String: M], _ rel: [String: V]) -> (at: V, mass: Double)? {
        if let proxy { return proxy.load(g, rel) }
        let thorax = g["thorax"] ?? .identity
        let neck = rel["neck"] ?? V(0, 0, 0.6)
        let shoulders = ((rel["humerus.r"] ?? neck) + (rel["humerus.l"] ?? neck)) * 0.5
        switch self {
        case .zercher: return (neck + thorax * Self.zercherBar, 1.0)
        case .sandbag: return (neck + thorax * Self.bagAtChest, 0.4)
        case .frankenstein: return (neck + thorax * Self.onFront, 0.8)
        case .racked(_, let single): return (neck + thorax * V(0, -0.13, -0.02), single ? 0.15 : 0.3)
        case .hang: return (shoulders + V(0, 0, -0.6), 0.4)
        case .plate(let reach):
            return reach ? (shoulders + V(0, -0.6, -0.04), 0.2) : (neck + thorax * Self.plateAtChest, 0.25)
        case .landmine: return (neck + thorax * Self.headAtChest, 0.25)
        case .safetyBar: return (neck + thorax * Self.onBack, 1.0)
        case .trapBar: return (shoulders + V(0, 0, -0.6), 1.0)
        case .keyframed(.dumbbells), .keyframed(.bottles):
            guard let r = rel["hand.r"], let l = rel["hand.l"] else { return nil }
            return ((r + l) * 0.5, self == .keyframed(.dumbbells) ? 0.2 : 0.06)
        default: return nil
        }
    }

    /// How much shorter an arm bent about 10 degrees is than one bent 5 (metres).
    static let softer = 0.004
    /// The bend of the elbows that carry a weight in front of the hips, both hands round its top end.
    static let softElbow = 12.0

    /// Both hands on the rim of a plate, at its left and right, the palms facing each other and the thumbs on top. The hands
    /// stay at these two places. The plate turns with the forearms about the line between the hands: its top edge
    /// goes back by up to `back` degrees as the arms go up, and forward by up to `out` degrees as they hang. `frame` is the
    /// upright plate's own. Returns the way its front face points.
    static func holdPlate(_ body: Body3D, _ grips: [String: HandGrip], at mid: V, _ frame: M, back: Double, out: Double,
                          _ g: inout [String: M], _ h: [String: V], pole: (Double) -> V) -> V {
        let line: V = frame * V(1, 0, 0)
        var turned = 0.0
        for _ in 0..<8 {
            let across: V = M.axis(line, turned) * (frame * V(0, 0, -1))
            var bend = 0.0
            for (s, m) in [("r", 1.0), ("l", -1.0)] {
                guard let grip = grips[s] else { continue }
                let point: V = mid - line * (m * plateRadius)
                let way = body.clearPole(s, at: point, pole: pole(m), g, h) {
                    body.hold(s, grip, at: point, across: across, pole: $0, &$1, h)
                }
                body.hold(s, grip, at: point, across: across, pole: way, &g, h)
                bend += body.sideBend(s, grip, at: point, g, h).degrees / 2
            }
            let next = min(out, max(-back, turned + bend - min(plateBend.upperBound, max(plateBend.lowerBound, bend))))
            guard abs(next - turned) > 0.05 else { break }
            turned = next
        }
        return M.axis(line, turned) * (frame * V(0, -1, 0))
    }
    /// The side bend (degrees) that the wrists keep on a plate's rim.
    static let plateBend: ClosedRange<Double> = -18...18

    /// Fits the hands to a squat-only hold and returns where its weight is, or nil for the
    /// holds `take` fits itself.
    func squatTake(_ body: Body3D, _ grips: [String: HandGrip], at: V, _ g: inout [String: M], _ h: [String: V]) -> [V]? {
        if let proxy { return proxy.take(body, grips, at: at, &g, h) }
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
                // Elbows that would go into the thighs (a trunk that folds over, a mistake) go out past them, and
                // the fists a little up.
                func close(_ k: Double, _ g: inout [String: M]) {
                    body.holdFree(s, grip, at: neck + thorax * (Self.zercherFists + V(-m * 0.05, 0, 0)) + V(0, 0, 0.05 * k), across: thorax * V(0, -1, 0),
                              pole: mix(thorax * V(-m * 0.2, -0.3, -1), V(-m, -0.3, -1), k), most: 90, &g, h)
                }
                var trial = g
                close(0, &trial)
                let k = body.armInBody(s, trial, h) > 0.002 ? 1.0 : 0
                close(k, &g)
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
        case .sandbag:
            // A bear hug: both arms round the bag, one hand over the other on its far side.
            // A back that rounds folds over the bag: the bag moves forward, off the belly.
            let hugged = neck + thorax * Self.bagAtChest
            let along = [-1, -0.75, -0.5, 0, 0.5].map { thorax * V(0, 0, $0 * Self.bagHalf) }
            let mid = hugged + body.offTrunk(along.map { hugged + $0 }, Self.bagRadius - 0.015, toward: thorax * V(0, -1, 0), g, h)
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                let point = mid + thorax * V(-m * 0.045, -Self.bagRadius - 0.012, m * 0.035 - 0.02)
                body.clasp(s, grip, at: point, across: thorax * V(0, 0, -1), fingers: thorax * V(m, 0.12, 0).unit,
                           pole: thorax * V(-m, 0.15, -0.55), &g, h)
                // Open hands, flat on the bag.
                if let hand = g["hand.\(s)"] { for (bone, _) in grip.turns { g[bone] = hand } }
            }
            return [mid, mid + thorax * V(0, 0, 1)]
        case .frankenstein:
            return [at]
        case .keyframed(let what):
            // The arms are where the keyframes put them; the hands close on what they hold. A free arm hangs
            // beside the thigh, not in it.
            if what == .empty { for s in ["r", "l"] { body.clearArm(s, &g, h) } }
            if case .handles(single: true) = what { body.clearArm("l", &g, h) }
            return keyframedTake(what, grips, &g, h)
        case .straps(let strap):
            return strapTake(strap, body, grips, at: at, &g, h)
        case .support:
            // A hand round each side of the frame, thumbs up, elbows down and a little out.
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                body.hold(s, grip, at: at + V(-m * SquatGear.frameHalf, 0, 0), across: V(0, 0, -1), pole: V(-m, 0.2, -1), &g, h)
            }
            return []
        case .safetyBar:
            // The yoke lies where a back squat's bar does; its handles come forward over the
            // shoulders and the hands hold their ends in front of the chest, elbows down.
            for (s, m) in sides {
                guard let grip = grips[s] else { continue }
                let (_, end) = Self.ssbHandle(neck, thorax, m)
                body.hold(s, grip, at: end, across: thorax * Self.ssbHandleAlong(m), pole: thorax * V(-m * 0.6, 0, -1), &g, h)
            }
            return [neck, thorax * V(1, 0, 0), thorax * V(0, 1, 0), thorax * V(0, 0, 1)]
        case .racked(let kettlebell, let single):
            // For each weight: its handle, a point along the handle, and (a kettlebell) the
            // way from the handle to the bell.
            var held: [V] = []
            if single { body.clearArm("l", &g, h) }
            for (s, m) in sides {
                guard let grip = grips[s], let shoulder = h["humerus.\(s)"], !(single && s == "l") else { continue }
                if kettlebell {
                    // The fist in front of the collarbone, the wrist straight, the elbow in at the
                    // ribs; the bell lies on the back of the forearm (KettlebellHold).
                    // However far the trunk leans, the forearm stays upright, so the bell stays on it.
                    // Here the outside of the forearm is clear of the upper arm at every lean, so the
                    // bell stays at one place on the arm for the whole rep.
                    let point = neck + V(-m * 0.1, -0.2, -0.03)
                    guard let bell = KettlebellHold(body, bottomsUp: false)?
                        .hold(s, body, at: point, pole: V(m * 0.1, -0.7, -1), &g, h) else { continue }
                    held += [bell.grip.point, bell.grip.point + bell.grip.across, bell.grip.point + bell.toward]
                } else {
                    // The handle in front of the shoulder, its back head just above the top of it,
                    // the elbows ahead, the front head tipped up so that the wrist stays straight.
                    let point = shoulder + thorax * V(-m * 0.05, -0.08, 0.12)
                    let along = body.holdFree(s, grip, at: point, across: thorax * V(0, -1, 0), pole: thorax * V(-m * 0.28, -1, -0.12),
                                              most: 45, &g, h)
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
            var top = V(shoulders.x, shoulders.y, low)
            // Standing tall it hangs just in front of the hips, not in them.
            if let r = h["femur.r"], let l = h["femur.l"] {
                let clear = (r.y + l.y) / 2 - (kettlebell ? 0.21 : 0.17)
                if top.y > clear {
                    let d = shoulders.z - low, out = shoulders.y - clear
                    top = V(top.x, clear, shoulders.z - max(0.04, d * d - out * out).squareRoot())
                }
            }
            func close(_ top: V, _ g: inout [String: M]) {
                for (s, m) in sides {
                    guard let grip = grips[s] else { continue }
                    if kettlebell {
                        body.hold(s, grip, at: top + V(-m * apart, 0, 0), across: V(-m, 0, 0), pole: V(-m, 0.4, 0), &g, h)
                    } else {
                        body.clasp(s, grip, at: top, across: V(0, 1, 0), fingers: V(0, 0, -1), pole: V(-m, 0.4, 0), &g, h)
                    }
                }
            }
            // The forearms lie on the front of the hips, not in it: the hands go as far forward as that takes,
            // on soft elbows that point out to the sides.
            func carried(_ out: Double) -> V {
                guard out > 0 else { return top }
                let soft: Double = min(1, out / 0.03)
                let d: Double = shoulders.z - low - Self.softer * soft, y: Double = top.y - out, dy: Double = shoulders.y - y
                var at = V(top.x, y, shoulders.z - max(0.04, d * d - dy * dy).squareRoot())
                guard !kettlebell else { return at }
                var high = at.z
                for (s, _) in sides {
                    guard let grip = grips[s], let shoulder = h["humerus.\(s)"], let a = body.head["humerus.\(s)"],
                          let b = body.head["ulna.\(s)"], let c = body.head["hand.\(s)"] else { continue }
                    let wrist: V = at - Body3D.frameMap(grip.across, grip.along, to: V(0, 1, 0), V(0, 0, -1)) * grip.centre
                    let r: Double = Body3D.span((b - a).length, (c - b).length, bend: Self.softElbow)
                    let dx: Double = wrist.x - shoulder.x, dy: Double = wrist.y - shoulder.y
                    high = max(high, shoulder.z - max(0.04, r * r - dx * dx - dy * dy).squareRoot() + at.z - wrist.z)
                }
                at.z += (high - at.z) * soft
                return at
            }
            let out = LimbSkin.least(0.16, limit: 0, from: 0.008) { out in
                var t = g
                close(carried(out), &t)
                // A kettlebell's ball is wide, so its hands are in front of the thighs already: the forearms
                // may touch the hips. A dumbbell or a bottle is thin, and its forearms stay off the skin.
                let rest = kettlebell ? 0 : 0.016
                return max(body.armInBody("r", rest: rest, t, h), body.armInBody("l", rest: rest, t, h))
            }
            top = carried(out)
            close(top, &g)
            return [top]
        case .plate(let reach):
            let mid: V
            if reach {
                // Held out level with straight arms, the plate standing on edge.
                var far = Double.infinity
                for (s, m) in sides {
                    guard let grip = grips[s], let shoulder = h["humerus.\(s)"] else { continue }
                    let r = body.reach(s, grip, bend: 6), dx = shoulder.x - (shoulders.x - m * Self.plateRadius)
                    far = min(far, max(0.04, r * r - dx * dx - 0.04 * 0.04).squareRoot())
                }
                mid = shoulders + V(0, -far, -0.04)
            } else {
                mid = neck + thorax * Self.plateAtChest
            }
            // A hand on each side of the rim, thumbs up; the plate faces forward.
            let frame: M = reach ? .identity : thorax
            let face = Self.holdPlate(body, grips, at: mid, frame, back: 0, out: 0, &g, h) { m in
                reach ? V(-m, 0.2, -0.5) : thorax * V(-m * 0.8, 0.2, -1)
            }
            return [mid, mid + face]
        case .band:
            // The band's handles at the front of the shoulders, palms forward, elbows down.
            var held: [V] = []
            for (s, m) in sides {
                guard let grip = grips[s], let shoulder = h["humerus.\(s)"] else { continue }
                let point = shoulder + thorax * V(m * 0.01, -0.17, -0.02)
                body.hold(s, grip, at: point, across: thorax * V(-m, 0, 0), pole: thorax * V(-m * 0.3, -0.2, -1), &g, h)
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
            var mid = V(shoulders.x, shoulders.y, low)
            // When the hips go up first, the back of the frame meets the thighs: the arms slope back a little.
            let back = CarryStaging.behindThighs(mid, h)
            if back > 0 {
                let drop = shoulders.z - low
                mid = V(mid.x, mid.y + back, shoulders.z - max(0.04, drop * drop - back * back).squareRoot())
            }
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
        case .bottle(let hang):
            guard let at = held.first else { return [] }
            // A 1.5 litre bottle: held round its middle at the chest, or by the neck hanging.
            let mid = hang ? at - V(0, 0, 0.12) : at
            return [PropPlan.rod(mid - V(0, 0, 0.15), mid + V(0, 0, 0.11), Self.bottleRadius, .accent),
                    PropPlan.rod(mid + V(0, 0, 0.11), mid + V(0, 0, 0.16), 0.016, .accent)]
        case .sandbag:
            guard held.count == 2 else { return [] }
            let up = held[1] - held[0]
            return [PropPlan.rod(held[0] - up * Self.bagHalf, held[0] + up * Self.bagHalf, Self.bagRadius, .dark)]
        case .cable(let zercher):
            guard let at = held.first else { return [] }
            return zercher ? [PropPlan.rod(at - V(0.3, 0, 0), at + V(0.3, 0, 0), LegWeights.barRadius, .metal)]
                : [PropPlan.rod(at - V(0.07, 0, 0), at + V(0.07, 0, 0), 0.016, .dark)]
        case .zercher, .frankenstein: return held.first.map { LegWeights.barbell($0) } ?? []
        case .keyframed(let what): return keyframedProps(what, held)
        case .path(let path): return path.props(held)
        case .straps(let strap): return strapProps(strap, held)
        case .racked(let kettlebell, _):
            let n = kettlebell ? 3 : 2
            return stride(from: 0, to: held.count - n + 1, by: n).flatMap { i -> [PropPiece] in
                let p = held[i], along = held[i + 1] - p
                // Each bell lies on the back of its forearm.
                return kettlebell ? PropPlan.kettlebell(handle: p, across: along, half: KettlebellHold.half, toward: held[i + 2] - p,
                                                         ball: KettlebellHold.ball, drop: KettlebellHold.drop)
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
    /// Half the stance (between the ankles) of a squat that shifts from side to side.
    static let clockHalf = 0.467
    /// Two uprights in front to hold for balance (a narrow door frame or a rack's uprights):
    /// half the gap between them, their radius, and the middle between the hands on them, at
    /// about chest height (Liftosaur; Hinge Health), an arm's length in front of the feet.
    /// A deep squat held still holds them lower, at the height of its chest.
    static let frameHalf = 0.3, postRadius = 0.025, supportGrip = V(0, -0.56, 1.04), lowGrip = 0.7
    /// The foot's tilt on tiptoe, in degrees.
    static let tiptoe = 32.0
    /// Where the hands hold the two ends of a towel looped round a post in front, from the
    /// middle of the feet: at the height of the navel, just in front of the stomach when the lifter
    /// stands tall at the end of the row, a long arm in front of the shoulders at the bottom.
    static let towelGrip = V(0, -0.2, 1.05)

    static func uprights() -> [PropPiece] {
        let y = supportGrip.y
        var p: [PropPiece] = []
        for x in [-frameHalf, frameHalf] { p.append(Plan.rod(V(x, y, 0), V(x, y, 2.0), postRadius, .metal)) }
        return p
    }
    /// A BOSU, dome up: how high the soles are on the dome under the weight of the lifter, the
    /// height of the dome between the feet, and the radius of its platform.
    static let bosuTop = 0.2, bosuDome = 0.22, bosuRadius = 0.32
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
            return (feet.map { f in Plan.box(V(f.ankle.x, (front + back) / 2, d.height / 2), (0.28, back - front, d.height), .wood) },
                    [.step])
        case .bosu:
            // The flat platform on the floor, the dome on top, the middle of the feet over its middle.
            let c = V(0, (feet.map(\.ankle.y).reduce(0, +) / Double(max(1, feet.count))) - 0.055, 0)
            return ([Plan.ball(V(c.x, c.y, 0.025), bosuRadius - 0.01, .rubber, squash: (bosuDome - 0.025) / (bosuRadius - 0.01)),
                     Plan.disc(V(c.x, c.y, 0.015), axis: V(0, 0, 1), radius: bosuRadius, thickness: 0.03, .dark)], [.bosu])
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
    /// Where a low pulley is: on the floor in front of the hands, 1.1 m ahead of them.
    static func pulley(in hands: V) -> V { V(0, hands.y - 1.1, 0.12) }

    /// A cable tower (or, for a band, a short post) behind the low pulley.
    /// The post or tower stands just beyond the pulley, away from the lifter.
    static func tower(_ pulley: V, band: Bool) -> [PropPiece] {
        let away = V(pulley.x, pulley.y, 0).unit
        if band {
            let post = pulley + away * 0.05, high = max(0.6, pulley.z + 0.1)
            return [Plan.box(V(post.x, post.y, high / 2), (0.08, 0.08, high), .metal)]
        }
        let post = pulley + away * 0.12, foot = pulley + away * 0.12
        let wide = abs(away.x) > 0.7 ? (0.18, 0.25) : (0.25, 0.18)
        return [Plan.box(V(post.x, post.y, 1.1), (wide.0, wide.1, 2.2), .metal),
                Plan.box(V(foot.x, foot.y, 0.02), (0.6, 0.5, 0.04), .metal),
                Plan.disc(pulley, axis: V(away.y, -away.x, 0), radius: 0.05, thickness: 0.03, .dark)]
    }

    /// A low pulley line to keyframed handles: the waist-high anchor for a row in front, or
    /// beside the lifter at chest height for a twist.
    static func line(_ subtype: String?, top: V) -> V {
        subtype == "band-twist" ? V(-1.25, top.y, top.z) : V(0, top.y - 1.3, 0.95)
    }

    /// A frame the suspension straps hang from: two uprights and a bar across at the anchor.
    static func strapFrame(_ strap: LegStrap) -> [PropPiece] {
        let a = strap.anchor.at
        if strap == .towel { return [Plan.rod(V(a.x, a.y, 0), V(a.x, a.y, 2.0), 0.03, .metal)] }
        var p = [Plan.rod(V(-0.6, a.y, a.z + 0.03), V(0.6, a.y, a.z + 0.03), 0.025, .metal)]
        for x in [-0.6, 0.6] { p.append(Plan.rod(V(x, a.y, 0), V(x, a.y, a.z + 0.05), 0.03, .metal)) }
        return p
    }

    static func moving(_ setup: SquatSetup, _ lifter: SquatStaging.Lifter, _ frame: BodyFrame, _ held: [V]) -> [PropPiece] {
        var p: [PropPiece] = []
        if let pulley = lifter.pulley, let at = held.first {
            switch lifter.carry {
            case .keyframed(.handles):
                // A line to each handle (one band through both, or one cable split in two).
                let band = setup.bandTied
                for i in stride(from: 0, to: held.count - 1, by: 2) {
                    p.append(Plan.rod(pulley, held[i], band ? 0.008 : 0.005, band ? .accent : .cable))
                }
            case .keyframed(.rope):
                // The cable to the rope's knot, between the fists.
                // Each arm of the rope keeps its length.
                let mid = held.count == 2 ? (held[0] + held[1]) * 0.5 : at
                let spread = held.count == 2 ? (held[1] - held[0]).length / 2 : 0
                let knot = mid + (pulley - mid).unit * max(0.0004, 0.16 * 0.16 - spread * spread).squareRoot()
                p.append(Plan.rod(pulley, knot, 0.005, .cable))
                for h in held { p.append(Plan.rod(knot, h, 0.012, .dark)) }
            default:
                p.append(Plan.rod(pulley, at, setup.bandTied ? 0.008 : 0.005, setup.bandTied ? .accent : .cable))
            }
        }
        let g = frame.rotations.mapValues { Body3D.M($0) }, h = frame.heads.mapValues { V($0) }
        if setup.kneeBand {
            // A loop band round both thighs a hand's width above the knees.
            let ring = lifter.body.thighLoop(g, h)
            for i in ring.indices { p.append(Plan.rod(ring[i], ring[(i + 1) % ring.count], 0.009, .accent)) }
        }
        if setup.bellBand, let handle = held.first {
            // A band from under the middle of each foot up to the bell's handle.
            for f in lifter.feet {
                let under = f.ankle + f.toe * 0.06
                p.append(Plan.rod(V(under.x, under.y, f.ankle.z - lifter.body.ankleHeight + 0.005), handle, 0.008, .accent))
            }
        }
        if setup.bandUnder {
            // A band from under each foot up to the hand above it, round the outside of a leg that is in its way.
            for f in lifter.feet {
                guard let hand = frame.heads["hand.\(f.side)"] else { continue }
                let under = f.ankle + f.toe * 0.06
                let low = V(under.x, under.y, f.ankle.z - lifter.body.ankleHeight + 0.005), out = V(f.side == "r" ? -1 : 1, 0, 0)
                let path = lifter.body.roundLeg(f.side, from: low, to: V(hand[0], hand[1], hand[2]), out: out, g, h)
                for (a, b) in zip(path, path.dropFirst()) { p.append(Plan.rod(a, b, 0.008, .accent)) }
            }
        }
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
                // Round the outside of a knee or a shin that is in its way; the band stays tight at the bottom too.
                let out = V(-m, 0, -0.5)
                let path = lifter.body.roundLeg(f.side, from: floor, to: hand, out: out, parts: 32, clear: 0.025, g, h)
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

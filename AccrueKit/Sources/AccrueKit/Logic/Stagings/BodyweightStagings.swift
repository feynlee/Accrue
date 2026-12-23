import Foundation

/// The body on fixed bars or the floor: dip, push-up, plank, hanging leg raise, and the rest of the pull-up family.
/// Each exercise is staged as BodyStaging describes: the equipment first, the body fitted to it.
enum BodyweightStagings {
    static func make(_ guide: HowToGuide, _ body: Body3D) -> (any BodyStaging)? {
        let name = guide.exerciseName
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        /// Nothing but the body, or the body with a weight hung on it.
        let plain = guide.equipment == nil || guide.equipment == "weighted"

        switch guide.familyID {
        case "dip":
            guard plain || guide.equipment == "dumbbell" && guide.subtypeID == "bench" else { return nil }
            switch guide.subtypeID {
            case nil, "hold", "scapula":
                // Two hands on two parallel bars, the right way up.
                if has("one arm", "straight bar", "ring", "elbow", "impossible", "korean", "planche", "push up",
                       "inverted", "assisted", "ball") { return nil }
                return DipStaging(guide, body)
            case "bench":
                // Hands on one bench behind the hips; off the floor or between chairs is another picture.
                if !has("bench") || has("floor", "chair", "ball") { return nil }
                let raised = has("between", "legs on bench", "bench leg", "legs elevated", "three bench")
                return BenchDipStaging(guide, body, feet: raised ? .raised : has("knees bent") ? .flat : .heels)
            default:
                return nil
            }
        case "push-up":
            // Only the names that say nothing more than how the hands and feet are set: every
            // other word (a ball, a clap, one arm, a twist) is a different picture.
            guard plain else { return nil }
            let said = words(name)
            var setup = PushUpStaging.Setup()
            var known: Set<String> = ["push", "up", "close", "grip", "narrow", "diamond", "wide", "hand", "male"]
            switch guide.subtypeID {
            case nil:
                known.formUnion(["decline", "start", "end", "position", "form", "check", "plus", "negative", "isometric",
                                 "hold", "weighted", "with", "vest", "plate"])
            case "knee":
                known.formUnion(["on", "knees", "kneeling"])
                setup.onKnees = true
            case "incline":
                known.formUnion(["incline", "on", "box", "bench"])
                setup.handsOnBench = true
                setup.handsOnBox = said.contains("box")
            default:
                return nil
            }
            guard said.isSubset(of: known) else { return nil }
            setup.feetOnBench = said.contains("decline")
            setup.plate = said.contains("plate")
            if said.contains("close") || said.contains("narrow") { (setup.halfHands, setup.flare) = (0.13, 0.35) }
            if said.contains("wide") { (setup.halfHands, setup.flare) = (0.4, 1.3) }
            if said.contains("diamond") { (setup.halfHands, setup.turnedIn, setup.flare) = (0.075, 40, 0.9) }
            return PushUpStaging(guide, body, setup)
        case "plank":
            // The forearm plank held still; the moving and one-limb planks are other pictures.
            guard plain, guide.subtypeID == nil else { return nil }
            let said = words(name)
            guard said.isSubset(of: ["front", "plank", "weighted", "kneeling"]) else { return nil }
            return PlankStaging(guide, body, onKnees: said.contains("kneeling"), plate: said.contains("weighted"))
        case "pull-up":
            // Both hands on one fixed bar (or two rings), pulling straight up: the grips a name
            // can ask for, and nothing else (no ropes, machines, one arm, swinging or jumping).
            // A band looped over the bar may carry the feet or a knee.
            let band = guide.equipment == "band" || guide.equipment == "assisted" && name.contains("band")
            // Rings only when the name says so; other suspension trainers have handles.
            let rings = guide.equipment == "suspension" && name.contains("ring")
            if let sub = guide.subtypeID, sub.hasSuffix("muscle-up") {
                // Over a fixed bar; a band from the bar may carry the feet.
                guard plain || band, words(name).isSubset(of: ["muscle", "up", "kipping", "weighted", "on", "bar",
                                                                "vertical", "bodyweight", "v", "2", "band", "assisted"])
                else { return nil }
                return OverBarStaging(guide, body, band: band ? .feet : nil)
            }
            if let staged = unevenHands(guide, body, name: name, plain: plain) { return staged }
            if let staged = ropesAndMore(guide, body, name: name, plain: plain) { return staged }
            guard plain || band || rings else { return nil }
            let said = words(name)
            let grips: Set<String> = ["grip", "wide", "close", "narrow", "reverse", "supinated", "biceps", "neutral",
                                      "parallel", "hammer", "shoulder", "width", "chin", "chins", "mixed"]
            var known: Set<String> = ["pull", "up", "ups"]
            switch guide.subtypeID {
            case nil, "rings", "rings-wide", "chin-up", "chin-up-close", "close", "shoulder-width", "neutral", "neutral-close", "mixed",
                 "wide", "wide-chin-up", "weighted", "weighted-chin-up", "weighted-chin-up-close", "weighted-neutral":
                known.formUnion(["weighted", "hang", "on", "dip", "cage", "ring"])
            case "negative", "negative-hold", "top-hold", "top-half":
                known.formUnion(["negative", "isometric", "and", "hold", "top", "half", "bent", "arms", "eccentric"])
            case "band-assisted", "band-knee", "band-chin-up":
                guard band else { return nil }
                known.formUnion(["band", "assisted", "from", "knee", "resistance", "v", "3"])
            case "band-resisted":
                // Bands from the floor to a belt: they add load.
                guard guide.equipment == "band" else { return nil }
                known.formUnion(["band", "resisted"])
            case "l-sit":
                known.formUnion(["l", "sit"])
            case "scapular":
                known.formUnion(["scapular", "hanging", "shrug", "v", "2"])
            case "hang":
                known = ["hanging", "dead", "hang"]
            default:
                return nil
            }
            guard said.isSubset(of: known.union(grips)) else { return nil }
            // Rings take only plain, wide and chin-up pulls; a band only the plain lift.
            if rings && guide.subtypeID != nil && guide.subtypeID?.hasPrefix("rings") != true { return nil }
            if guide.subtypeID?.hasPrefix("rings") == true && !rings { return nil }
            let resisted = guide.subtypeID == "band-resisted"
            if band && !resisted && guide.subtypeID?.hasPrefix("band-") != true { return nil }
            let under = !said.isDisjoint(with: ["chin", "chins", "reverse", "supinated", "biceps"])
            let neutral = !said.isDisjoint(with: ["neutral", "parallel", "hammer"])
            let narrow = !said.isDisjoint(with: ["close", "narrow"])
            let shoulder = said.contains("shoulder")
            // Half the hand spacing, metres. This body is about 37 cm across the shoulder bones
            // (biacromial) and 45 cm across the deltoids. Plain: a little wider than the shoulders
            // (60 cm, about 1.6x biacromial). Wide: about 1.5x the deltoids, 2x biacromial (72 cm).
            // Chin-up and "shoulder width": 40 cm. Close: 20 cm. Neutral handles: 52 cm, close 24.
            let half = neutral ? (narrow ? 0.12 : shoulder ? 0.2 : 0.26)
                : said.contains("wide") ? 0.36 : narrow ? 0.1 : under || shoulder || said.contains("mixed") ? 0.2 : 0.3
            if rings {
                // Rings let the hands turn: palms face each other.
                return BarHangStaging(guide, body, grip: .neutral, halfGrip: said.contains("wide") ? 0.36 : under ? 0.2 : 0.25,
                                      gear: .rings)
            }
            if said.contains("mixed") {
                // Right palm toward the face, left away; switch sides between sets.
                return BarHangStaging(guide, body, grip: .under, halfGrip: half, left: .over)
            }
            return BarHangStaging(guide, body, grip: neutral ? .neutral : under ? .under : .over, halfGrip: half,
                                  band: band && !resisted ? (said.contains("knee") ? .knee : .feet) : nil, resisted: resisted)
        case "row":
            // Face up under a bar in a rack, heels on the floor; or sitting on a bench to squeeze
            // the shoulder blades with empty hands.
            return InvertedRowStaging(guide, body) ?? ScapularSqueezeStaging(guide, body) ?? SupineFloorRowStaging(guide, body)
        case "hanging-leg-raise":
            // Hanging from the bar by both hands and lifting both legs together.
            guard guide.equipment == nil, guide.subtypeID == nil,
                  words(name).isSubset(of: ["hanging", "leg", "hip", "raise", "knee", "straight"]) else { return nil }
            return BarHangStaging(guide, body, grip: .over, halfGrip: 0.28)
        case "overhead-press":
            // A handstand held on flat hands, with the chest to the wall or free, and a wall walk.
            if let hold = HandstandStaging(guide, body) { return hold }
            // A press or handstand with nothing in the hands: no bar is drawn. On the hands for
            // a handstand, on the feet for the rest. Between benches and seated are staged elsewhere.
            guard guide.equipment == nil, guide.subtypeID == nil || guide.subtypeID == "handstand" || guide.subtypeID == "bodyweight",
                  !has("bench", "chair", "lying", "suspender") else { return nil }
            return EmptyHandsStaging(body, contacts: guide.subtypeID == "handstand" ? ["hands"] : ["feet"])
        default:
            return nil
        }
    }

    /// The pull-up subtypes whose hands do not do the same (one arm, archer, side to side, a
    /// towel, a commando bar), and the hangs that change hands or hang from a finger board.
    /// Nil for the other subtypes, and for a name that asks for more than these show.
    static func unevenHands(_ guide: HowToGuide, _ body: Body3D, name: String, plain: Bool) -> (any BodyStaging)? {
        let said = words(name)
        let ring = guide.equipment == "suspension" && said.contains("ring")
        func only(_ extra: Set<String>) -> Bool { said.isSubset(of: extra.union(["pull", "up", "ups", "chin"])) }
        switch guide.subtypeID {
        case "one-arm", "one-arm-negative", "ring-one-arm", "band-one-arm", "ring-band-one-arm", "weighted-one-arm":
            // One hand on the bar or a ring; a band from the bar may carry the feet; the free
            // hand may hold the working wrist or a towel (the variations).
            let banded = said.contains("band")
            guard plain || ring || guide.equipment == "band",
                  only(["one", "arm", "hand", "single", "weighted", "ring", "resistance", "band", "assisted", "v", "2",
                        "eccentric", "negative", "wrist", "towel"]) else { return nil }
            let hands: HangHoldStaging.Hands = ring ? .right : said.contains("wrist") ? .wrist
                : said.contains("towel") ? .towel : .right
            return HangHoldStaging(guide, body, gear: ring ? .rings : .bar, hands: hands,
                                   grip: said.contains("chin") ? .under : .over, halfGrip: 0.25,
                                   band: banded ? .feet : nil)
        case "archer", "ring-archer":
            // Hands about twice shoulder width (80 cm on the bar, 70 cm between rings).
            guard plain || ring, only(["archer", "ring"]) else { return nil }
            return HangHoldStaging(guide, body, gear: ring ? .rings : .bar, hands: .both, halfGrip: ring ? 0.45 : 0.5)
        case "side-to-side":
            guard plain, only(["side", "to"]) else { return nil }
            return HangHoldStaging(guide, body, hands: .both, halfGrip: 0.36, sideways: true)
        case "uneven":
            guard plain, only(["uneven"]) else { return nil }
            return HangHoldStaging(guide, body, hands: .towel)
        case "one-hand-hang":
            guard plain, only(["one", "handed", "hand", "arm", "hang"]) else { return nil }
            return HangHoldStaging(guide, body, hands: .right)
        case "alternating-hang":
            guard plain, only(["alternating", "dead", "hang"]) else { return nil }
            return HangHoldStaging(guide, body, hands: .either, halfGrip: 0.25)
        case "board-hang":
            guard plain, only(["handboard", "hangboard", "slope", "hang"]) else { return nil }
            return HangHoldStaging(guide, body, gear: .board(radius: 0.035), hands: .both, halfGrip: 0.2)
        case "board-90", "board-135":
            guard plain, only(["handboard", "hangboard", "hang", "with", "90", "135", "degree", "elbow"]) else { return nil }
            return HangHoldStaging(guide, body, gear: .board(radius: 0.012), hands: .both, halfGrip: 0.2)
        case "seated", "seated-commando", "seated-hold", "seated-raised":
            // On the floor under a low bar; the heels up on a box with the legs elevated.
            guard plain, only(["seated", "narrow", "wide", "low", "bar", "position", "legs", "elevated", "commando",
                               "isometric", "hold"]) else { return nil }
            let narrow = said.contains("narrow"), wide = said.contains("wide")
            if said.contains("commando") {
                return FeetDownStaging(guide, body, feet: .seated, grip: .neutral, halfGrip: 0.05, lengthwise: true)
            }
            let under = said.contains("chin")
            return FeetDownStaging(guide, body, feet: said.contains("elevated") ? .raised : .seated,
                                   grip: under ? .under : .over,
                                   halfGrip: wide ? 0.36 : narrow ? 0.12 : under ? 0.2 : 0.3)
        case "squat-supported":
            guard plain || guide.equipment == "assisted",
                  only(["assisted", "in", "squatting", "squat", "position", "low", "bar"]) else { return nil }
            return FeetDownStaging(guide, body, feet: .squat, grip: said.contains("chin") ? .under : .over,
                                   halfGrip: said.contains("chin") ? 0.2 : 0.3)
        case "box-assisted", "box-single":
            guard plain, only(["box", "assisted", "single", "leg"]) else { return nil }
            return FeetDownStaging(guide, body, feet: said.contains("single") ? .boxOneLeg : .box)
        case "jumping":
            guard plain, only(["jumping"]) else { return nil }
            return FeetDownStaging(guide, body, feet: .jump)
        case "commando":
            // The seated and assisted ones keep the feet down: another picture.
            guard plain, only(["commando"]) else { return nil }
            return HangHoldStaging(guide, body, gear: .lengthwise, hands: .both, grip: .neutral, halfGrip: 0.05)
        default:
            return nil
        }
    }

    /// A plate hung from the hips for the weighted dips and pull-ups: a belt's straps from the
    /// hips to a ring in front, and the plate on its chain straight under the ring.
    static func beltPlate(_ g: [String: Body3D.M], _ h: [String: Body3D.V]) -> [PropPiece] {
        typealias V = Body3D.V
        guard let pelvis = h["pelvis"] else { return [] }
        let turn = g["pelvis"] ?? .identity
        let ring = pelvis + turn * V(0, -0.125, 0.0)
        let plate = V(0, ring.y - 0.015, ring.z - 0.3)
        var p = [-0.165, 0.165].map { PropPlan.rod(pelvis + turn * V($0, -0.02, 0.05), ring, 0.012, .dark) }
        p.append(PropPlan.rod(ring, plate, 0.005, .metal))
        p.append(PropPlan.disc(plate, axis: V(0, 1, 0), radius: 0.15, thickness: 0.04, .plate))
        return p
    }

    /// The words of an exercise name: "push-up (on knees)" is push, up, on, knees.
    /// Ropes, suspension handles, a bar on two chairs, floor bands that add load, the leaning,
    /// knees-up and behind-the-neck pulls, and the assisted machine where the catalog says only
    /// "assisted". Nil for anything else.
    static func ropesAndMore(_ guide: HowToGuide, _ body: Body3D, name: String, plain: Bool) -> (any BodyStaging)? {
        let said = words(name)
        func only(_ extra: Set<String>) -> Bool { said.isSubset(of: extra.union(["pull", "up", "ups", "chin"])) }
        let chin = said.contains("chin")
        switch guide.subtypeID {
        case "rope-climb":
            guard only(["rope", "climb"]) else { return nil }
            return RopeClimbStaging(guide, body, ropes: 1, legs: .lock)
        case "l-sit-rope-climb":
            guard only(["l", "sit", "rope", "climb"]) else { return nil }
            return RopeClimbStaging(guide, body, ropes: 1, legs: .lSit)
        case "two-rope-climb":
            guard only(["two", "ropes", "rope", "climb"]) else { return nil }
            return RopeClimbStaging(guide, body, ropes: 2, legs: .hang)
        case "monkey-bars":
            guard only(["climbing", "monkey", "bars"]) else { return nil }
            return MonkeyBarsStaging(guide, body)
        case "rope-pull-up":
            guard only(["bodyweight", "rope"]) else { return nil }
            return HangHoldStaging(guide, body, gear: .rope, hands: .both, grip: .neutral)
        case "suspension":
            // Handles on straps from one anchor, the arms in a V; legs crossed off the floor.
            guard only(["suspension", "suspender", "v", "2"]) else { return nil }
            return HangHoldStaging(guide, body, gear: .handles, hands: .both, grip: chin ? .under : .over,
                                   halfGrip: chin ? 0.2 : 0.3)
        case "suspension-assisted":
            guard only(["suspension", "self", "assisted"]) else { return nil }
            return FeetDownStaging(guide, body, feet: .bent, grip: .neutral, halfGrip: 0.3, rig: .handles)
        case "ring-leg-assisted":
            guard only(["leg", "assisted", "ring"]) else { return nil }
            return FeetDownStaging(guide, body, feet: .squat, grip: .neutral, halfGrip: 0.25, rig: .rings)
        case "gironda":
            guard plain, only(["gironda", "sternum"]) else { return nil }
            return HangHoldStaging(guide, body, hands: .both, grip: .under, halfGrip: 0.2, chest: true)
        case "gorilla":
            guard plain, only(["gorilla"]) else { return nil }
            return HangHoldStaging(guide, body, hands: .both, grip: .under, halfGrip: 0.2)
        case "behind-neck":
            guard plain, only(["rear", "wide", "grip", "behind", "the", "neck"]) else { return nil }
            return HangHoldStaging(guide, body, hands: .both, halfGrip: said.contains("wide") ? 0.4 : 0.36, neck: .behind)
        case "rocky":
            let ring = guide.equipment == "suspension" && said.contains("ring")
            guard plain || ring, only(["rocky", "pulldown", "ring"]) else { return nil }
            return HangHoldStaging(guide, body, gear: ring ? .rings : .bar, hands: .both, grip: ring ? .neutral : .over,
                                   halfGrip: ring ? 0.3 : 0.36, neck: .either)
        case "chairs-seated":
            guard only(["seated", "between", "chairs"]) else { return nil }
            return FeetDownStaging(guide, body, feet: .seated, rig: .chairs)
        case "chairs-bent-knee":
            guard only(["with", "bent", "knee", "between", "chairs"]) else { return nil }
            return FeetDownStaging(guide, body, feet: .bent, rig: .chairs)
        case "partner":
            // The partner is not drawn: the knees bend back where the partner holds the feet.
            guard only(["partner", "assisted"]) else { return nil }
            return HangHoldStaging(guide, body, hands: .both, halfGrip: 0.3)
        case "assisted":
            // "Assisted" alone (no band) names the assisted machine, kneeling on its pad.
            guard guide.equipment == "assisted" || said.contains("kneeling"), !said.contains("band"),
                  only(["assisted", "close", "grip", "underhand", "kneeling", "sliding"]) else { return nil }
            var machine = guide
            machine.equipment = "machine"
            machine.exerciseName = said.contains("close") ? "assisted close grip chin-up" : "assisted chin-up"
            return MachineAssistStaging(machine, body)
        default:
            return nil
        }
    }

    static func words(_ name: String) -> Set<String> {
        Set(name.split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }
}

/// The body alone, on its hands or feet, with nothing to hold or stand on.
struct EmptyHandsStaging: BodyStaging {
    let body: Body3D
    let contacts: [String]
    let kinds: [PropKind] = []
    let fixed: [PropPiece] = []

    init(_ body: Body3D, contacts: [String]) {
        self.body = body
        self.contacts = contacts
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        (body.frame(pose, contacts: contacts), [])
    }
}

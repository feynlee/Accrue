import Foundation

/// Which picture each plank gets. Every subtype has its own support and equipment, and a list of the
/// words that its picture shows. A name with a word that is not in the list gets no staging, and its
/// demo must then be pending (PlankStagingTests checks this).
enum PlankStagings {
    typealias Setup = PushUpStaging.Setup

    /// The most that one subtype needs to make its picture.
    struct Form {
        var setup = Setup()
        var extras: [PlankLineStaging.Extra] = []
        var kinds: [PropKind] = []
        var words: Set<String>
        /// The equipment that the exercise must have; nil is none.
        var gear: String?
        var other: Other = .none
    }

    /// Pictures that `PlankLineStaging` does not make.
    enum Other { case none, reverse, reverseForearms, supineStraps, benches, hollow, hang }

    static func make(_ guide: HowToGuide, _ body: Body3D) -> (any BodyStaging)? {
        let said = BodyweightStagings.words(guide.exerciseName)
        guard let form = form(guide.subtypeID, said), guide.equipment == form.gear,
              said.isSubset(of: form.words.union(["front", "plank", "male", "v", "2"])) else { return nil }
        switch form.other {
        case .none: return PlankLineStaging(guide, body, form.setup, extras: form.extras, kinds: form.kinds)
        case .reverse: return PlankSupineStaging(guide, body, arms: .hands)
        case .reverseForearms: return PlankSupineStaging(guide, body, arms: .forearms)
        case .supineStraps: return PlankSupineStaging(guide, body, arms: .hands, feet: .straps)
        case .benches: return PlankSupineStaging(guide, body, arms: .back, feet: .bench)
        case .hollow: return PlankHollowStaging(guide, body)
        case .hang: return BarHangStaging(guide, body, grip: .over, halfGrip: 0.24)
        }
    }

    static func form(_ subtype: String?, _ said: Set<String>) -> Form? {
        switch subtype {
        case nil:
            // The variations of the plank add these words.
            var form = Form(words: ["on", "knees"])
            if said.contains("knees") { form.setup.base = .knees }
            return form
        case "weighted":
            var form = Form(words: ["weighted"], gear: "weighted")
            (form.setup.gear, form.setup.kinds) = ([.plate], [.plate])
            return form
        case "platform":
            return Form(extras: [.platform(0.16)], words: ["vibrate", "plate"], gear: "weighted")
        case "knees":
            return Form(setup: Setup(base: .knees), words: ["kneeling", "bridge", "on", "knees"])
        case "ball":
            return Form(extras: [.foreBall(0.275)], kinds: [.stabilityBall], words: ["stability", "ball"], gear: "stability-ball")
        case "wall":
            return Form(setup: Setup(base: .flat), extras: [.foreWall], words: ["wall"])
        case "suspension", "suspension-one-leg", "suspension-one-leg-high", "suspension-pendulum":
            return Form(setup: Setup(base: .insteps, feetHeight: PlankLineStaging.strapHeight), 
                        extras: [.footStraps(post: subtype == "suspension-pendulum" ? 1.35 : 0.92)], kinds: [.suspension],
                        words: ["suspension", "trainer", "suspender", "single", "leg", "straight", "arm", "pendulum"], gear: "suspension")
        case "leg-lift", "arm-lift", "hip-twist", "hip-roll", "hips-up", "knee-tap", "up-down", "leg-abduction":
            return Form(words: ["leg", "lift", "lifts", "arm", "with", "twist", "hip", "roll", "butt", "ups", "knee", "tap",
                                "walk", "up", "to", "push", "elbow", "and", "down", "dynamic", "side", "step"])
        case "high", "one-arm", "shoulder-tap", "arm-lift-high", "arm-leg-lift", "leg-lift-high", "lateral-raise", "knee-to-elbow",
             "toe-tap", "walkout", "wide-hands", "bear", "bear-kickback":
            return Form(words: ["bridge", "straight", "on", "hands", "one", "arm", "shoulder", "tap", "with", "lift", "push", "up",
                                "position", "and", "leg", "bird", "dog", "extension", "lateral", "raise", "spider", "to", "toe",
                                "walkout", "iron", "cross", "bear", "kickback"])
        case "shoulder-tap-knees":
            return Form(setup: Setup(base: .knees), words: ["kneeling", "tap", "shoulder"])
        case "shoulder-tap-incline":
            return Form(setup: Setup(handHeight: PushUpStaging.benchTop, gear: [.handBench], kinds: [.bench]), words: ["incline", "shoulder", "tap"])
        case "shoulder-tap-decline":
            return Form(setup: Setup(feetHeight: PushUpStaging.benchTop, gear: [.footBench], kinds: [.bench]), words: ["decline", "shoulder", "tap"])
        case "lateral-raise-dumbbell", "arm-raise-dumbbell", "arm-leg-raise-dumbbell":
            return Form(setup: Setup(hand: .along, handHeight: PushUpStaging.dumbbellHeight, gear: [.dumbbells], kinds: [.dumbbell]),
                        words: ["dumbbell", "lateral", "raise", "arm", "leg"], gear: "dumbbell")
        case "pass-dumbbell":
            return Form(extras: [.passDumbbell], kinds: [.dumbbell], words: ["dumbbell", "pass", "through"], gear: "dumbbell")
        case "pass-kettlebell":
            return Form(extras: [.passKettlebell], kinds: [.kettlebell], words: ["kettlebell", "pass", "through"], gear: "kettlebell")
        case "band-leg-lift":
            return Form(extras: [.kneeLoop], kinds: [.band], words: ["resistance", "band", "with", "kicked", "leg"], gear: "band")
        case "band-march":
            return Form(extras: [.footLoop], kinds: [.band], words: ["resistance", "band", "march"], gear: "band")
        case "band-pulldown", "band-pulldown-high":
            return Form(extras: [.pullBand], kinds: [.band], words: ["resistance", "band", "with", "single", "arm", "pulldown"], gear: "band")
        case "reverse", "reverse-leg-lift":
            return Form(words: ["reverse", "with", "leg", "lift"], other: .reverse)
        case "reverse-elbows":
            return Form(words: ["reverse", "on", "elbows"], other: .reverseForearms)
        case "suspension-supine":
            return Form(words: ["suspender", "supine"], gear: "suspension", other: .supineStraps)
        case "benches":
            return Form(words: ["chinese"], other: .benches)
        case "hollow", "hollow-rock":
            return Form(words: ["hollow", "hold", "dish", "rock"], other: .hollow)
        case "hollow-hang":
            return Form(words: ["hanging", "hollow", "hold"], other: .hang)
        default:
            return nil
        }
    }
}

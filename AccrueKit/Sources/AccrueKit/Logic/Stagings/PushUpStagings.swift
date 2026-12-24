import Foundation

/// Which picture each push-up gets. Every subtype has its own equipment and hands, and a list of
/// the words that its picture shows. A name with a word that is not in the list gets no staging,
/// and its demo must then be pending (PushUpStagingTests checks this).
enum PushUpStagings {
    typealias Setup = PushUpStaging.Setup

    static func make(_ guide: HowToGuide, _ body: Body3D) -> (any BodyStaging)? {
        guard let (setup, extra) = form(guide) else { return nil }
        let said = BodyweightStagings.words(guide.exerciseName)
        guard said.isSubset(of: extra.union(["push", "up", "male", "v", "2"])) else { return nil }
        return PushUpStaging(guide, body, setup)
    }

    /// The setup of a subtype and the words it shows.
    static func form(_ guide: HowToGuide) -> (Setup, Set<String>)? {
        let said = BodyweightStagings.words(guide.exerciseName)
        let gear = guide.equipment
        let plain = gear == nil || gear == "weighted"
        var s = Setup()

        /// A bench under the hands.
        func bench() { (s.handHeight, s.gear, s.kinds) = (PushUpStaging.benchTop, [.handBench], [.bench]) }
        func knees() { s.base = .knees }

        switch guide.subtypeID {
        case nil:
            guard plain else { return nil }
            // The variations of the push-up add these words.
            if said.contains("knees") { knees() }
            if said.contains("incline") { bench() }
            if said.contains("decline") { (s.feetHeight, s.gear, s.kinds) = (PushUpStaging.benchTop, [.footBench], [.bench]) }
            return (s, ["on", "knees", "incline", "decline", "wide", "close", "hand"])
        case "weighted":
            guard plain else { return nil }
            (s.gear, s.kinds) = ([.plate], [.plate])
            return (s, ["weighted", "plate"])
        case "plus", "negative", "close", "wide", "diamond", "start", "wide-narrow":
            guard plain else { return nil }
            return (s, ["plus", "negative", "close", "grip", "wide", "hand", "diamond", "start", "position", "form", "check",
                        "to", "narrow"])
        case "hold", "hold-wide":
            guard plain else { return nil }
            return (s, ["isometric", "hold", "wide", "hand"])
        case "decline", "decline-diamond":
            guard plain else { return nil }
            (s.feetHeight, s.gear, s.kinds) = (PushUpStaging.benchTop, [.footBench], [.bench])
            return (s, ["decline", "diamond"])
        case "knee", "knee-close", "knee-wide", "knee-diamond", "staggered-knee", "scapular-knee", "one-arm-knee",
             "shoulder-tap-knee", "plyo-knee", "rotation-knee":
            guard plain else { return nil }
            knees()
            return (s, ["on", "knees", "kneeling", "close", "grip", "wide", "hand", "diamond", "staggered", "scapular", "single",
                        "arm", "shoulder", "tap", "plyo", "rotational", "rotate"])
        case "incline", "incline-close", "scapular-incline":
            guard plain else { return nil }
            bench()
            if said.contains("box") { (s.gear, s.kinds) = ([.handBox], [.box]) }
            return (s, ["incline", "on", "bench", "box", "close", "grip", "scapula"])
        case "incline-chair":
            guard plain else { return nil }
            (s.handHeight, s.gear) = (PushUpStaging.chairHeight, [.chair])
            return (s, ["incline", "close", "grip", "with", "chair", "against", "wall"])
        case "incline-bar":
            guard plain else { return nil }
            (s.hand, s.handHeight) = (.across, PushUpStaging.barHeight)
            s.gear = [said.contains("smith") ? .smithBar : .bar]
            s.kinds = said.contains("smith") ? [.smith] : []
            return (s, ["incline", "high", "bar", "on", "a", "smith"])
        case "decline-wall":
            guard plain else { return nil }
            (s.base, s.feetHeight, s.gear) = (.wallSoles, 0.42, [.footWall])
            return (s, ["decline", "against", "wall"])
        case "wall", "wall-wide", "one-arm-wall":
            guard plain else { return nil }
            (s.base, s.hand, s.gear) = (.flat, .wall, [.wall])
            return (s, guide.subtypeID == "one-arm-wall" ? ["single", "arm", "wall", "supported"] : ["wall", "wide"])
        case "scapular", "archer", "archer-one-side", "one-arm", "clap", "plyo", "rotation", "shoulder-tap", "one-leg",
             "arm-raise", "bird-dog", "spiderman", "knee-drive", "knee-tuck", "superman", "dive-bomber", "pseudo-planche",
             "hand-release", "forearm", "pike", "lateral-walk":
            guard plain else { return nil }
            return (s, ["scapula", "archer", "one", "side", "single", "arm", "clap", "plyo", "explosive", "rotational", "shoulder",
                        "tap", "raise", "leg", "bird", "dog", "spider", "crawl", "with", "knee", "drive", "tuck", "superman",
                        "pike", "to", "cobra", "modified", "hindu", "pseudo", "planche", "hands", "release", "on", "lower", "arms",
                        "elbow", "lateral", "walk"])
        case "one-arm-ball":
            guard gear == "medicine-ball" else { return nil }
            // The ball rolls from hand to hand, so `handUp` gives the height of each hand.
            (s.gear, s.kinds) = ([.rollingBall(PushUpStaging.rollingRadius)], [.medicineBall])
            return (s, ["single", "arm", "on", "medicine", "ball"])
        case "medicine-ball":
            guard gear == "medicine-ball" else { return nil }
            s.hand = .ball(radius: PushUpStaging.ballRadius, tilt: 52)
            (s.gear, s.kinds) = ([.ball(PushUpStaging.ballRadius)], [.medicineBall])
            return (s, ["medicine", "ball", "close", "grip"])
        case "ball-hands", "ball-hands-close":
            guard gear == "stability-ball" else { return nil }
            s.hand = .ball(radius: PushUpStaging.handBallRadius, tilt: guide.subtypeID == "ball-hands" ? 36 : 22)
            (s.gear, s.kinds) = ([.ball(PushUpStaging.handBallRadius)], [.stabilityBall])
            return (s, ["on", "stability", "ball", "narrow", "exercise"])
        case "pike-ball":
            guard gear == "stability-ball" else { return nil }
            // The toes are on the top of the ball.
            s.feetHeight = 2 * PushUpStaging.footBallRadius - 0.012
            (s.gear, s.kinds) = ([.footBall(PushUpStaging.footBallRadius)], [.stabilityBall])
            return (s, ["exercise", "ball", "pike"])
        case "ball-feet":
            guard gear == "stability-ball" else { return nil }
            (s.base, s.feetHeight) = (.insteps, 2 * PushUpStaging.footBallRadius)
            (s.gear, s.kinds) = ([.footBall(PushUpStaging.footBallRadius)], [.stabilityBall])
            return (s, ["decline", "on", "stability", "ball"])
        case "bosu":
            guard gear == "bosu" else { return nil }
            (s.hand, s.gear, s.kinds) = (.dome, [.dome], [.bosu])
            return (s, ["bosu", "ball", "on"])
        case "handles":
            (s.hand, s.handHeight, s.gear) = (.along, PushUpStaging.handleHeight, [.handles])
            s.kinds = [.parallettes]
            return (s, ["with", "handles"])
        case "deep-dumbbells", "renegade":
            guard gear == "dumbbell" else { return nil }
            (s.hand, s.handHeight, s.gear, s.kinds) = (.along, PushUpStaging.dumbbellHeight, [.dumbbells], [.dumbbell])
            return (s, ["deep", "dumbbell", "and", "renegade", "row"])
        case "deep-kettlebells":
            guard gear == "kettlebell" else { return nil }
            (s.hand, s.handHeight, s.gear, s.kinds) = (.along, PushUpStaging.bellHeight, [.kettlebells], [.kettlebell])
            return (s, ["kettlebell", "deep", "press"])
        case "deep-bars":
            guard plain else { return nil }
            (s.hand, s.handHeight, s.gear, s.kinds) = (.along, PushUpStaging.lowBarHeight, [.lowBars], [.dipBars])
            return (s, ["deep", "on", "parallel", "bars"])
        case "pike-bench":
            guard plain else { return nil }
            (s.feetHeight, s.gear, s.kinds) = (PushUpStaging.benchTop, [.footBench], [.bench])
            return (s, ["pike", "on", "bench"])
        case "pike-between":
            guard plain else { return nil }
            (s.handHeight, s.gear, s.kinds) = (PushUpStaging.benchTop, [.sideBenches], [.bench])
            return (s, ["pike", "between", "benches"])
        case "handstand":
            guard plain else { return nil }
            (s.base, s.gear) = (.wallHeels, [.heelWall])
            return (s, ["handstand", "kipping"])
        case "planche":
            guard plain else { return nil }
            s.base = .hands
            return (s, ["full", "planche"])
        case "knuckle":
            guard plain else { return nil }
            s.hand = .fist
            return (s, ["knuckle"])
        case "fingertip":
            guard plain else { return nil }
            s.hand = .tips
            return (s, ["finger"])
        case "band", "band-close", "plyo-band":
            guard gear == "band" else { return nil }
            (s.gear, s.kinds) = ([.band], [.band])
            return (s, ["band", "resistance", "close", "grip", "explosive"])
        case "suspension", "suspension-incline":
            guard plain || gear == "suspension" else { return nil }
            s.hand = .across
            s.handHeight = guide.subtypeID == "suspension-incline" ? 0.7 : PushUpStaging.strapHeight
            s.strapsBehind = guide.subtypeID == "suspension-incline"
            (s.gear, s.kinds) = ([.straps], [.suspension])
            return (s, ["suspended", "suspender", "incline"])
        default:
            return nil
        }
    }
}

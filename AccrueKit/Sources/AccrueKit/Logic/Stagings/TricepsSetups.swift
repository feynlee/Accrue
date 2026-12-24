import Foundation

extension TricepsStaging {
    /// The setup of a subtype. A variation can name another one with "setup:<id>" in its `stage`.
    static func setup(_ guide: HowToGuide) -> Setup? {
        let named = guide.exerciseName.split(separator: " ").last { $0.hasPrefix("setup:") }.map { String($0.dropFirst(6)) }
        guard let id = named ?? guide.subtypeID else { return nil }
        return setups[id]
    }

    /// Pulleys, from the shoulders: high in front, high behind, low behind, low in front.
    static let highFront = Source(y: -0.52, z: 2.0), highBack = Source(y: 1.5, z: 2.05), lowBack = Source(y: 0.95, z: 0.3)
    static let lowFront = Source(y: -0.75, z: 0.45)
    /// Behind the head of a body that lies on a bench or on the floor.
    static let behindBench = Source(y: 0.95, z: 0.4), behindFloor = Source(y: 0.95, z: 0.2)

    static let setups: [String: Setup] = [
        // Pushdowns.
        "pushdown-bar": Setup(base: .stand, load: .cable(.bar, highFront), half: 0.17),
        "pushdown-rope": Setup(base: .stand, load: .cable(.rope, highFront)),
        "pushdown-ez": Setup(base: .stand, load: .cable(.ezBar, highFront), half: 0.145),
        "pushdown-vbar": Setup(base: .stand, load: .cable(.vBar, highFront), half: 0.094),
        "pushdown-under-bar": Setup(base: .stand, load: .cable(.bar, highFront), half: 0.17, under: true),
        "pushdown-under-ez": Setup(base: .stand, load: .cable(.ezBar, highFront), half: 0.145, under: true),
        "pushdown-vbar-blaster": Setup(base: .stand, load: .cable(.vBar, highFront), half: 0.094, blaster: true),
        "pushdown-under-ez-blaster": Setup(base: .stand, load: .cable(.ezBar, highFront), half: 0.145, under: true, blaster: true),
        "pushdown-one": Setup(base: .stand, load: .cable(.stirrup, highFront), sides: ["r"], idle: .hip),
        "pushdown-one-under": Setup(base: .stand, load: .cable(.stirrup, highFront), sides: ["r"], idle: .hip),
        "pushdown-one-rope": Setup(base: .stand, load: .cable(.oneRope, highFront), sides: ["r"], idle: .hip),
        "pushdown-band": Setup(base: .stand, load: .band(Source(y: -0.42, z: 2.05))),

        // Overhead, from a cable.
        "overhead-high-bar": Setup(base: .split(length: 0.6), load: .cable(.bar, highBack), half: 0.17),
        "overhead-high-rope": Setup(base: .split(length: 0.6), load: .cable(.rope, highBack)),
        "overhead-high-one": Setup(base: .handOnThigh, load: .cable(.stirrup, highBack), sides: ["r"]),
        "overhead-low-rope": Setup(base: .split(length: 0.5), load: .cable(.rope, lowBack)),
        "overhead-low-bar": Setup(base: .split(length: 0.5), load: .cable(.bar, lowBack), half: 0.17),
        "overhead-low-one-rope": Setup(base: .split(length: 0.5), load: .cable(.oneRope, lowBack), sides: ["r"], idle: .hip),
        "overhead-low-one-under": Setup(base: .split(length: 0.5), load: .cable(.stirrup, lowBack), sides: ["r"], idle: .hip),
        "cross-high": Setup(base: .stand, load: .cable(.stirrup, Source(x: 0.75, y: -0.3, z: 2.0, each: true, crossed: true))),

        // On a bench or the floor, from a cable.
        "incline-cable-rope": Setup(base: .supine(tilt: 30), load: .cable(.rope, behindBench)),
        "incline-cable-bar": Setup(base: .supine(tilt: 30), load: .cable(.bar, behindBench), half: 0.12),
        "incline-high-bar": Setup(base: .supine(tilt: 45), load: .cable(.bar, Source(y: 0.95, z: 2.1)), half: 0.12),
        "kneel-bench-bar": Setup(base: .kneelAtBench, load: .cable(.bar, Source(y: 1.1, z: 2.1)), half: 0.12),
        "lying-cable-bar": Setup(base: .supine(tilt: 0), load: .cable(.bar, behindBench), half: 0.12),
        "lying-cable-rope": Setup(base: .supine(tilt: 0), load: .cable(.rope, behindBench)),
        "floor-cable-rope": Setup(base: .floor, load: .cable(.rope, behindFloor)),

        // Overhead, free weights.
        "overhead-dumbbell-seated": Setup(base: .seat(back: true), load: .oneDumbbell),
        "overhead-dumbbell-standing": Setup(base: .stand, load: .oneDumbbell),
        "overhead-dumbbells-seated": Setup(base: .seat(back: true), load: .dumbbells),
        "overhead-alternate": Setup(base: .seat(back: true), load: .dumbbells),
        "overhead-one-standing": Setup(base: .stand, load: .dumbbells, sides: ["r"], idle: .hip),
        "overhead-one-bench": Setup(base: .seat(back: false), load: .dumbbells, sides: ["r"], idle: .lap),
        "overhead-one-seated": Setup(base: .seat(back: true), load: .dumbbells, sides: ["r"], idle: .lap),
        "overhead-one-left": Setup(base: .seat(back: true), load: .dumbbells, sides: ["l"], idle: .lap),
        "overhead-one-under": Setup(base: .seat(back: true), load: .dumbbells, sides: ["r"], idle: .lap),
        "overhead-one-ball": Setup(base: .ballSeat, load: .dumbbells, sides: ["r"], idle: .lap),
        "overhead-one-kettlebell": Setup(base: .stand, load: .kettlebell, sides: ["r"], idle: .hip),
        "overhead-bar-seated": Setup(base: .seat(back: true), load: .bar(plates: 0.16), half: 0.18),
        "overhead-bar-seated-close": Setup(base: .seat(back: true), load: .bar(plates: 0.16), half: 0.1),
        "overhead-bar-standing": Setup(base: .stand, load: .bar(plates: 0.16), half: 0.18),
        "overhead-ez-standing": Setup(base: .stand, load: .ezBar, half: 0.145),
        "overhead-ez-seated": Setup(base: .seat(back: true), load: .ezBar, half: 0.145),
        "overhead-ez-ball": Setup(base: .ballSeat, load: .ezBar, half: 0.145),
        "overhead-kettlebell": Setup(base: .stand, load: .oneKettlebell),
        "overhead-bottle": Setup(base: .stand, load: .oneBottle),
        "overhead-plate-seated": Setup(base: .seat(back: true), load: .plate),
        "overhead-hands": Setup(base: .stand, load: .none),
        "machine-pad": Setup(base: .seat(back: true), load: .lever, half: 0.17, pads: true),
        "machine-overhead": Setup(base: .seat(back: true), load: .lever, half: 0.17),
        "overhead-band": Setup(base: .stand, load: .band(nil)),
        "overhead-band-one": Setup(base: .stand, load: .band(nil), sides: ["r"], idle: .hip),

        // Lying, free weights.
        "lying-bar": Setup(base: .supine(tilt: 0), load: .bar(plates: 0.16), half: 0.18),
        "lying-bar-behind": Setup(base: .supine(tilt: 0), load: .bar(plates: 0.16), half: 0.18),
        "california": Setup(base: .supine(tilt: 0), load: .ezBar, half: 0.145),
        "lying-bar-close": Setup(base: .supine(tilt: 0), load: .bar(plates: 0.16), half: 0.1),
        "lying-bar-under": Setup(base: .supine(tilt: 0), load: .bar(plates: 0.16), half: 0.18, under: true),
        "incline-bar": Setup(base: .supine(tilt: 30), load: .bar(plates: 0.16), half: 0.18),
        "decline-press-skull": Setup(base: .supine(tilt: -15), load: .bar(plates: 0.16), half: 0.14),
        "lying-ez": Setup(base: .supine(tilt: 0), load: .ezBar, half: 0.145),
        "lying-ez-behind": Setup(base: .supine(tilt: 0), load: .ezBar, half: 0.0625),
        "incline-ez": Setup(base: .supine(tilt: 30), load: .ezBar, half: 0.145),
        "decline-ez": Setup(base: .supine(tilt: -15), load: .ezBar, half: 0.145),
        "decline-ez-close": Setup(base: .supine(tilt: -15), load: .ezBar, half: 0.0625),
        "lying-dumbbells": Setup(base: .supine(tilt: 0), load: .dumbbells),
        "floor-dumbbells": Setup(base: .floor, load: .dumbbells),
        "incline-dumbbells": Setup(base: .supine(tilt: 30), load: .dumbbells),
        "decline-dumbbells": Setup(base: .supine(tilt: -15), load: .dumbbells),
        "ball-dumbbells": Setup(base: .backOnBall, load: .dumbbells),
        "lying-dumbbells-over": Setup(base: .supine(tilt: 0), load: .dumbbells),
        "lying-alternate": Setup(base: .supine(tilt: 0), load: .dumbbells),
        "lying-one-over": Setup(base: .supine(tilt: 0), load: .dumbbells, sides: ["r"], idle: .belly),
        "lying-one-under": Setup(base: .supine(tilt: 0), load: .dumbbells, sides: ["r"], idle: .belly),
        "lying-one": Setup(base: .supine(tilt: 0), load: .dumbbells, sides: ["r"], idle: .belly),
        "lying-kettlebells": Setup(base: .supine(tilt: 0), load: .oneKettlebell),
        "lying-band": Setup(base: .supine(tilt: 0), load: .band(Source(x: 0.17, y: 0.95, z: 0.2, each: true))),

        // Kickbacks.
        "kickback-one": Setup(base: .handOnThigh, load: .dumbbells, sides: ["r"]),
        "kickback-bench": Setup(base: .kneeOnBench, load: .dumbbells, sides: ["r"]),
        "kickback-two": Setup(base: .stand, load: .dumbbells),
        "kickback-alternate": Setup(base: .stand, load: .dumbbells),
        "kickback-seated-alternate": Setup(base: .seat(back: false), load: .dumbbells),
        "kickback-bottle-one": Setup(base: .handOnThigh, load: .bottles, sides: ["r"]),
        "kickback-bottle-two": Setup(base: .stand, load: .bottles),
        "kickback-seated-two": Setup(base: .seat(back: false), load: .dumbbells),
        "kickback-seated-one": Setup(base: .seat(back: false), load: .dumbbells, sides: ["r"], idle: .hip),
        "kickback-incline": Setup(base: .prone(lean: 60), load: .dumbbells),
        "kickback-prone": Setup(base: .prone(lean: 90), load: .dumbbells),
        "kickback-ball": Setup(base: .bellyOnBall, load: .dumbbells),
        "kickback-stork": Setup(base: .stork, load: .dumbbells),
        "kickback-cable-one": Setup(base: .handOnThigh, load: .cable(.stirrup, lowFront), sides: ["r"]),
        "kickback-cable-one-rope": Setup(base: .handOnThigh, load: .cable(.oneRope, lowFront), sides: ["r"]),
        "kickback-cable-two": Setup(base: .stand, load: .cable(.stirrup, Source(x: 0.2, y: -0.95, z: 0.45, each: true))),
        "kickback-band": Setup(base: .stand, load: .band(nil)),

        // Across the body, elbow at shoulder height.
        "rear-drive": Setup(base: .stand, load: .cable(.oneRope, Source(x: -1.3, y: -0.5, z: 1.4)), sides: ["r"], idle: .hip),
        "tate": Setup(base: .supine(tilt: 0), load: .dumbbells),
        "concentration": Setup(base: .kneel(half: true), load: .cable(.stirrup, Source(y: -0.8, z: 2.0)), sides: ["l"], idle: .hip),
    ]
}

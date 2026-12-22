import Foundation

// MARK: - Standing barbell press

/// A strict standing press. The lifter stands balanced on flat feet under the bar. The bar
/// starts at the top of the chest, under the chin, in hands just outside the shoulders with
/// the elbows under it; it goes up close in front of the face, and once it is over the head
/// it comes back to finish on long arms above the shoulders. How far it has gone is how far
/// the keyframes have straightened the elbows.
struct FreeWeightPressStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// The bar's middle at the start, from the joint at the base of the neck, in the rib
    /// cage's own axes: high on the front of the deltoids at the top of the chest, under the
    /// chin. High enough that the elbows come under the bar or a little in front of it.
    static let onChest = V(0, -0.09, 0.0)
    /// How near the bar may come to the face and the head.
    static let clear = 0.03
    /// How near the bar may come to the rods of the shoulders where it rests on them.
    static let rest = -0.01
    /// The bar's weight next to the body's, for the balance.
    static let mass = 0.5
    /// Behind the neck: the bar's middle at the start, on the upper trapezius at the base of
    /// the neck, from the same joint.
    static let onNeck = V(0, 0.075, 0.015)

    let lifter: FreeWeightLifter
    /// Pressed from behind the neck: the bar starts on the upper back and passes behind the head.
    let behind: Bool
    let progress: PullProgress
    let course: FreeWeightCourse
    let kinds: [PropKind] = [.barbell]
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == nil || guide.subtypeID == "behind-neck", guide.equipment == "barbell",
              let hip = body.head["femur.l"] else { return nil }
        // Every word of the name must be one this staging knows the meaning of.
        let words = LegLoad.words(guide)
        // A military press is a standing press; the hanging-band version hangs weights from the
        // bar on bands and is drawn with the plain bar.
        guard words.contains("standing") || words.contains("military"), words.contains("press"),
              words.isSubset(of: ["barbell", "standing", "military", "press", "shoulder", "shoulders", "overhead", "front",
                                  "without", "rack", "wide", "close", "grip", "behind", "neck", "head",
                                  "with", "hanging", "band", "technique"])
        else { return nil }
        // The behind-the-neck subtype has its own keyframes: head a little forward, trunk upright.
        behind = guide.subtypeID == "behind-neck"
        guard behind == words.contains("behind") else { return nil }
        // Hands just outside the shoulders. Behind the neck the grip is wider, so the forearms
        // stay upright with the elbows out to the sides.
        let grip = words.contains("wide") || behind ? 0.40 : words.contains("close") ? 0.22 : 0.27
        guard let lifter = FreeWeightLifter(body, .barbell, stance: hip.x + 0.03, turnout: 12, grip: grip) else { return nil }
        self.lifter = lifter
        progress = PullProgress(guide.keyframes)
        course = FreeWeightCourse(guide.keyframes, drivers: ["elbowFlex"])
    }

    /// The frame, and where the bar is.
    func solve(_ given: JointPose) -> (frame: BodyFrame, bar: V) {
        let body = lifter.body
        var g = body.rotations(given)
        let rel = body.place(g, root: V(0, 0, 0))
        let thorax = g["thorax"] ?? .identity
        let (mid, reach) = lifter.shoulders(rel)
        let neck = rel["neck"] ?? mid
        let up = 1 - progress(given)

        // From the chest to straight above the shoulders. A press that stops short leaves the
        // bar out in front, as far as the keyframes leave the arms short of upright.
        let short = min(45, max(0, -course.off("shoulderFlex", given)))
        let rack = neck + thorax * (behind ? Self.onNeck : Self.onChest)
        let top = mid + thorax * (M.x(short) * V(0, 0, reach))
        var bar = mix(rack, top, up)
        bar.x = 0
        // The straight way there goes through the face: the bar stays in front of the chest,
        // the face and the head, and comes back over the top of the head. Behind the neck it
        // stays behind the head instead.
        let rods = lifter.rods(g, rel)
        // On the shoulders it rests on the front of the deltoids: the rods there are a little
        // fuller than the skin, so it may touch them. Off the shoulders it keeps clear.
        let clear = Self.rest + (Self.clear - Self.rest) * min(1, up / 0.15)
        if lifter.room(bar, rods) < clear {
            let away = behind ? 1.0 : -1.0
            var inside = 0.0, out = 0.4
            for _ in 0..<10 {
                let between = (inside + out) / 2
                if lifter.room(bar + V(0, away * between, 0), rods) < clear { inside = between } else { out = between }
            }
            bar = bar + V(0, away * out, 0)
        }

        // Knees just off locked: a leg at its full length is past what a planted foot can
        // reach exactly, and the feet would creep.
        let knee = max(3, given.angles["kneeFlex"] ?? 0)
        var h = body.stand(&g, on: lifter.feet, knee: knee, kneeTurn: lifter.kneeTurn, load: (bar, Self.mass), sitBack: 0.1)
        // The bar stays over the middle of the foot all the way up: where the weight of body
        // and bar together would leave it in front, the lifter stands back under it, with the
        // weight between the middle of the foot and the ankle. A press left out in front (a
        // mistake) keeps the plain balance, so the bar shows in front.
        let feet = lifter.feet.map { $0.ankle.y - 0.055 * abs($0.toe.y) }
        let middle = feet.reduce(0, +) / Double(max(1, feet.count))
        let ankle = lifter.feet.map(\.ankle.y).reduce(0, +) / Double(max(1, feet.count))
        if !behind, let pelvis = h["pelvis"] {
            let shift = max(0, middle - (pelvis + bar).y) * max(0, 1 - short / 10)
            if shift > 0 {
                h = body.stand(&g, on: lifter.feet, knee: knee, kneeTurn: lifter.kneeTurn, load: (bar, Self.mass),
                               over: min(ankle, middle + shift), sitBack: 0.1)
            }
        }
        let root = h["pelvis"] ?? V(0, 0, 0)
        bar = root + bar
        // Elbows under the bar and a little in front of it, pointing out to the sides; behind
        // the neck they point out to the sides, under the bar.
        // Mistakes the keyframes add on top of the clean loop: elbows flared out to the sides
        // and behind the bar, and wrists bent back under it.
        let flare = min(1, max(0, course.off("shoulderAbd", given)) / 25)
        let bend = max(0, course.off("wristExt", given))
        for (s, m) in FreeWeightLifter.sides {
            guard var grip = lifter.grips[s] else { continue }
            grip.wristBack += bend
            let clean = thorax * (behind ? V(-m, 0.1, -0.6) : V(-m * 0.6, -0.9, -1))
            let flared = thorax * V(-m, 0.1, -0.35)
            body.hold(s, grip, at: bar + V(-m * lifter.half, 0, 0), across: V(-m, 0, 0), pole: clean + (flared - clean) * flare, &g, h)
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), bar)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, bar) = solve(pose)
        return (frame, lifter.tool.props(bar, half: lifter.half))
    }
}

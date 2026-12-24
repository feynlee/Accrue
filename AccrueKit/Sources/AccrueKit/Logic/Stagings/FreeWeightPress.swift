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
    /// cage's own axes: on the collarbones and the front of the deltoids, under the chin (NSCA:
    /// the bar touches "the clavicles and anterior deltoids").
    static let onChest = V(0, -0.093, 0.01)
    /// A grip closer than shoulder width (an EZ bar) folds the elbows more: for each metre that
    /// the hands are closer than that, the bar starts this much further forward.
    static let narrower = 0.15
    /// How near the bar may come to the face and the head.
    static let clear = 0.022
    /// How many degrees out to the side the keyframes add in the mistake of flared elbows.
    static let flared = 13.0
    /// How near the bar may come to the rods of the shoulders where it rests on them. The rods
    /// are fuller than the skin there.
    static let rest = -0.05
    /// The bar's weight next to the body's, for the balance.
    static let mass = 0.5
    /// Behind the neck: the bar's middle at the start, on the upper trapezius at the base of
    /// the neck, from the same joint.
    static let onNeck = V(0, 0.075, 0.015)

    let lifter: FreeWeightLifter
    /// Pressed from behind the neck: the bar starts on the upper back and passes behind the head.
    let behind: Bool
    /// With wide hands the forearms lean out at the top and on the shoulders: the bar lies this much more
    /// aslant in the palms (degrees), so that the wrists stay straight.
    static let wideSlant = 9.0
    /// An EZ bar: each hand on the slope it holds, turned in a little.
    let ez: Bool
    /// Someone standing. On a seat or on the knees the trunk leans a little on its support, and
    /// the bar still finishes straight above the shoulders.
    let stands: Bool
    let progress: PullProgress
    let course: FreeWeightCourse
    let kinds: [PropKind]
    let fixed: [PropPiece] = []
    /// How far each held posture turns the right elbow from its usual way out to the one that
    /// stands the forearm up (degrees), by how far the press has gone (0-1), lowest first.
    private var turns: [(up: Double, turn: Double)] = []

    /// The subtypes that stand with one bar; "" is the family's own.
    static let subtypes: Set<String> = ["", "hanging-band", "behind-neck", "close-grip", "wide-grip", "ez-bar"]
    /// Half the hands' distance apart: just outside the shoulders; close, at shoulder width;
    /// wide, as far as the forearms stay near vertical with the bar on the shoulders; behind the
    /// neck; and on the outer slopes of an EZ bar.
    static let normalGrip = 0.255, closeGrip = 0.225, wideGrip = 0.31, neckGrip = 0.33, ezGrip = 0.165
    /// How far the search for the most upright forearm aims to lean it back, in degrees: at the
    /// start, for elbows a little in front of the bar; and off the shoulders. There the short
    /// upper arm pulls the elbow forward, so the aim is past the upright.
    static let elbowLead = (rack: 9.0, press: -4.0)
    /// The elbow leads as on the shoulders until this part of the press.
    static let lift = 0.15

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard Self.subtypes.contains(guide.subtypeID ?? ""), guide.equipment == "barbell" || guide.equipment == "ez-bar",
              let hip = body.head["femur.l"] else { return nil }
        // Every word of the name must be one this staging knows the meaning of.
        let words = LegLoad.words(guide)
        // A military press is a standing press; the hanging-band version hangs weights from the
        // bar on bands and is drawn with the plain bar.
        guard words.contains("standing") || words.contains("military"), words.contains("press"),
              words.isSubset(of: ["barbell", "ez", "standing", "military", "press", "shoulder", "shoulders", "overhead", "front",
                                  "without", "rack", "wide", "close", "grip", "behind", "neck", "head",
                                  "with", "hanging", "band", "technique"])
        else { return nil }
        // The behind-the-neck subtype has its own keyframes: head a little forward, trunk upright.
        behind = guide.subtypeID == "behind-neck"
        guard behind == words.contains("behind") else { return nil }
        // Hands just outside the shoulders. Behind the neck the grip is wider, so the forearms
        // stay upright with the elbows out to the sides.
        ez = guide.equipment == "ez-bar"
        guard !(ez && behind) else { return nil }
        stands = true
        kinds = ez ? [.ezBar] : [.barbell]
        let grip = ez ? Self.ezGrip : behind ? Self.neckGrip : words.contains("wide") ? Self.wideGrip
            : words.contains("close") ? Self.closeGrip : Self.normalGrip
        guard let lifter = FreeWeightLifter(body, .barbell, stance: hip.x + 0.03, turnout: 12, grip: grip,
                                              square: behind || words.contains("wide") ? body.slant(Self.wideSlant, from: 0.5) : nil) else { return nil }
        self.lifter = lifter
        progress = PullProgress(guide.keyframes)
        course = FreeWeightCourse(guide.keyframes, drivers: ["elbowFlex"])
        turns = learned(guide.keyframes) { solve($0, search: true).turn }
    }

    /// The same press by someone sitting or kneeling: `settle` puts the trunk and the legs of a
    /// pose on their support.
    init?(on settle: (JointPose) -> (g: [String: M], h: [String: V]), _ guide: HowToGuide, _ body: Body3D) {
        guard guide.familyID == "overhead-press", guide.equipment == "barbell", ["seated", "kneeling", "behind-neck-seated"].contains(guide.subtypeID),
              let hip = body.head["femur.l"] else { return nil }
        behind = guide.subtypeID == "behind-neck-seated"
        guard let lifter = FreeWeightLifter(body, .barbell, stance: hip.x + 0.03, turnout: 12, grip: behind ? Self.neckGrip : Self.normalGrip,
                                              square: behind ? body.slant(Self.wideSlant, from: 0.5) : nil)
        else { return nil }
        self.lifter = lifter
        (ez, stands, kinds) = (false, false, [.barbell])
        progress = PullProgress(guide.keyframes)
        course = FreeWeightCourse(guide.keyframes, drivers: ["elbowFlex"])
        turns = learned(guide.keyframes) { pose in
            var (g, h) = settle(pose)
            return arms(pose, bar: bar(pose, g, h), &g, h, search: true)
        }
    }

    /// The turns that stand the forearm up in each posture.
    private func learned(_ keys: [Keyframe], turn: (JointPose) -> Double) -> [(up: Double, turn: Double)] {
        // The most upright forearm is looked for in the postures only. Between them the elbow
        // turns over evenly: a search on the way could jump from in front to out to the side.
        var found: [(up: Double, turn: Double)] = []
        for key in keys {
            let up = 1 - progress(key.pose)
            if !found.contains(where: { abs($0.up - up) < 0.02 }) { found.append((up, turn(key.pose))) }
        }
        return found.sorted { $0.up < $1.up }
    }

    /// The turn of the right elbow `up` the press.
    private func turn(_ up: Double) -> Double {
        guard let next = turns.firstIndex(where: { $0.up >= up }) else { return turns.last?.turn ?? 0 }
        guard next > 0 else { return turns[0].turn }
        let a = turns[next - 1], b = turns[next]
        return a.turn + (b.turn - a.turn) * (up - a.up) / (b.up - a.up)
    }

    /// The frame, and where the bar is. With `search`, the turn of the right elbow that stands
    /// the forearm up is looked for and handed back.
    func solve(_ given: JointPose, search: Bool = false) -> (frame: BodyFrame, bar: V, turn: Double) {
        let body = lifter.body
        var g = body.rotations(given)
        let rel = body.place(g, root: V(0, 0, 0))
        let short = short(given)

        var bar = bar(given, g, rel)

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
        let turn = arms(given, bar: bar, &g, h, search: search)
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), bar, turn)
    }

    /// How far a press stops short of straight up, in degrees: a mistake.
    private func short(_ given: JointPose) -> Double { min(45, max(0, -course.off("shoulderFlex", given))) }

    /// Where the middle of the bar is, for a trunk posed by `g` with its joints at `rel`.
    func bar(_ given: JointPose, _ g: [String: M], _ rel: [String: V]) -> V {
        let thorax = g["thorax"] ?? .identity
        let (mid, reach) = lifter.shoulders(rel)
        let neck = rel["neck"] ?? mid
        let up = 1 - progress(given)
        // From the chest to straight above the shoulders. A press that stops short leaves the
        // bar out in front, as far as the keyframes leave the arms short of upright.
        let short = short(given)
        let rack = neck + thorax * (behind ? Self.onNeck : Self.onChest - V(0, max(0, Self.closeGrip - lifter.half) * Self.narrower, 0))
        let top = mid + (stands ? thorax : .identity) * (M.x(short) * V(0, 0, reach))
        var bar = mix(rack, top, up)
        bar.x = 0
        // The straight way there goes through the face: the bar stays in front of the chest,
        // the face and the head, and comes back over the top of the head. Behind the neck it
        // stays behind the head instead.
        let rods = lifter.rods(g, rel)
        // On the shoulders it rests on the front of the deltoids: the rods there are a little
        // fuller than the skin, so it may touch them. Off the shoulders it keeps clear.
        let clear = Self.rest + (Self.clear - Self.rest) * min(1, up / Self.lift)
        if lifter.room(bar, rods) < clear {
            let away = behind ? 1.0 : -1.0
            var inside = 0.0, out = 0.4
            for _ in 0..<10 {
                let between = (inside + out) / 2
                if lifter.room(bar + V(0, away * between, 0), rods) < clear { inside = between } else { out = between }
            }
            bar = bar + V(0, away * out, 0)
        }
        return bar
    }

    /// Both arms fitted to the bar. With `search`, the turn of the right elbow that stands the
    /// forearm up is looked for. Returns the turn that is used.
    @discardableResult
    func arms(_ given: JointPose, bar: V, _ g: inout [String: M], _ h: [String: V], search: Bool = false) -> Double {
        let body = lifter.body, thorax = g["thorax"] ?? .identity, up = 1 - progress(given)
        // Elbows under the bar and a little in front of it, pointing out to the sides; behind
        // the neck they point out to the sides, under the bar.
        // Mistakes the keyframes add on top of the clean loop: elbows flared out to the sides
        // and behind the bar, and wrists bent back under it.
        let flare = min(1, max(0, course.off("shoulderAbd", given)) / Self.flared)
        let bend = max(0, course.off("wristExt", given))
        var turn = turn(up)
        for (s, m) in FreeWeightLifter.sides {
            guard var grip = lifter.grips[s] else { continue }
            grip.wristBack += bend
            let at = hand(m, bar), across = across(m)
            var clean = (thorax * (behind ? V(-m, 0.1, -0.6) : V(-m * 0.6, -0.9, -1))).unit
            if search, s == "r" { turn = under(s, grip, at: at, across: across, pole: clean, up: up, g, h) }
            clean = turned(clean, by: m * turn, s, at, h)
            let flared = (thorax * V(-m, 0.1, -0.35)).unit
            body.hold(s, grip, at: at, across: across, pole: clean + (flared - clean) * flare, &g, h)
        }
        return turn
    }

    /// The EZ bar held along the line through `mid`. Its slopes lie level: going outward, the one a hand
    /// holds comes forward, so the palms turn in a little and the wrists stay straight.
    func bent(_ mid: V) -> FreeWeightEZStaging.Bar {
        let axis = V(1, 0, 0), bend = Body3D.forward
        // The hands stay on the line `mid` runs along; the bar's own line passes through them.
        return FreeWeightEZStaging.Bar(mid: mid - bend * FreeWeightEZStaging.off(lifter.half), axis: axis, bend: bend,
                                       at: ["r": -lifter.half, "l": lifter.half])
    }

    /// The middle of the grip of the hand of side `m`, on a bar whose middle is at `bar`.
    func hand(_ m: Double, _ bar: V) -> V { bar + V(-m * lifter.half, 0, 0) }

    /// The way the bar runs through that hand, from the thumb to the little finger.
    func across(_ m: Double) -> V {
        guard ez else { return V(-m, 0, 0) }
        let bends = FreeWeightEZStaging.bends, from = bends[FreeWeightEZStaging.outer], to = bends[FreeWeightEZStaging.outer + 1]
        return V(-m * (to.along - from.along), from.off - to.off, 0).unit
    }

    /// The elbow's way out, `pole`, turned about the line from the shoulder to the hand.
    func turned(_ pole: V, by degrees: Double, _ s: String, _ at: V, _ h: [String: V]) -> V {
        guard let shoulder = h["humerus.\(s)"] else { return pole }
        let line = (at - shoulder).unit
        return (M.axis(line, degrees) * (pole - line * pole.dot(line))).unit
    }

    /// How far to turn the elbow from `pole` so that the forearm is nearest to vertical, seen
    /// from the front and from the side: the elbow is under the bar, a little in front of it.
    /// Nearly straight arms have no say in it.
    func under(_ s: String, _ grip: HandGrip, at: V, across: V, pole: V, up: Double, _ g: [String: M], _ h: [String: V]) -> Double {
        guard let root = h["pelvis"], let shoulder = h["humerus.\(s)"] else { return 0 }
        let aim = behind ? 0 : Self.elbowLead.rack + (Self.elbowLead.press - Self.elbowLead.rack) * min(1, up / Self.lift)
        func lean(_ turn: Double) -> Double {
            var held = g
            lifter.body.hold(s, grip, at: at, across: across, pole: turned(pole, by: turn, s, at, h), &held, h)
            let heads = lifter.body.place(held, root: root)
            guard let elbow = heads["ulna.\(s)"], let wrist = heads["hand.\(s)"] else { return .infinity }
            guard (elbow - shoulder).unit.dot((wrist - elbow).unit) < 0.9 else { return 0 }
            let rise = wrist - elbow
            guard rise.z > 0.02 else { return .infinity }
            let side = atan2(rise.x, rise.z) * 180 / .pi, back = atan2(rise.y, rise.z) * 180 / .pi - aim
            return side * side + back * back
        }
        guard lean(0) > 0 else { return 0 }
        // Every 5 degrees up to a right angle to each side, then closer round the best one.
        var turn = (-18...18).map { Double($0) * 5 }.min { lean($0) < lean($1) } ?? 0, step = 2.5
        while step > 0.1 {
            turn = [turn - step, turn, turn + step].min { lean($0) < lean($1) } ?? turn
            step /= 2
        }
        return turn
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, bar, _) = solve(pose)
        if ez { return (frame, FreeWeightEZStaging.pieces(bent(bar))) }
        return (frame, lifter.tool.props(bar, half: lifter.half))
    }
}

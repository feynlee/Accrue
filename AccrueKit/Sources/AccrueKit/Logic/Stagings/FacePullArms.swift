import Foundation

/// The arms of every face pull: the way of the fists, the height of the elbows, and how each
/// fist lies round what it holds. The rope, the band, the straps and the dumbbells share them.
///
/// The fists come from the long arm straight to the face. They end beside the temples, about
/// 44 cm apart, with the elbows level with the shoulders (Gravitus, Breaking Muscle). The palms
/// face each other and the thumbs point back at the end. Overhand, the palms end facing
/// forward; underhand, they end facing back.
struct FacePullArms: Sendable {
    typealias V = Body3D.V
    typealias M = Body3D.M

    enum Grip: Sendable {
        /// Palms facing each other. At the face the thumbs point back.
        case neutral
        /// Palms down, thumbs in.
        case overhand
        /// Palms up, thumbs out.
        case underhand
    }

    enum Load: Sendable { case line, strap, dumbbell }

    /// Half the distance between the fists at arm's length and at the face.
    static let together = 0.08, apart = 0.22
    /// The fists' end on straps and rings, which part freely: the forearms upright over the
    /// elbows, the elbows bent about 90 degrees (Motra, Calixpert, Calisthenics.com).
    static let strapsApart = 0.39, strapsAhead = 0.09, strapsAbove = 0.25
    /// Where the fists start to part, as a part of the way.
    static let part = 0.4
    /// The fists at the face, from the joint at the base of the neck: ahead of it and above it.
    static let ahead = 0.09, above = 0.19
    /// How far the wrist may bend toward the thumb and toward the little finger, in degrees.
    static let toThumb = 10.0, toLittle = 12.0
    /// The halfway posture, as a part of the pull (elbows 70 degrees bent of 5 to 95).
    static let halfway = 0.72
    /// How much of the way the fists have come there.
    static let halfReach = 0.55

    let body: Body3D
    let grips: [String: HandGrip]
    let grip: Grip
    let load: Load
    let course: FacePullCourse
    /// The angle between the line in the fist and the hand's own length, for a straight wrist.
    let square: [String: Double]

    init?(_ keys: [Keyframe], _ body: Body3D, grip: Grip, load: Load, radius: Double) {
        guard let r = body.grip("r", radius: radius), let l = body.grip("l", radius: radius) else { return nil }
        self.body = body
        self.grip = grip
        self.load = load
        grips = ["r": r, "l": l]
        course = FacePullCourse(keys)
        var square: [String: Double] = [:]
        for (s, g) in ["r": r, "l": l] {
            guard let wrist = body.head["hand.\(s)"], let knuckle = body.head["f3a.\(s)"] else { return nil }
            square[s] = Self.degrees(g.across, knuckle - wrist)
        }
        self.square = square
    }

    static func degrees(_ a: V, _ b: V) -> Double { acos(min(1, max(-1, a.unit.dot(b.unit)))) * 180 / .pi }
    static func ease(_ x: Double) -> Double {
        let x = min(1, max(0, x))
        return x * x * (3 - 2 * x)
    }

    // MARK: The way of the fists

    /// Where the fist of side `s` is, `u` of the way from `start` (the long arm) to the face.
    /// All in the axes of the rib cage `thorax`, from the base of the neck.
    func fist(_ s: String, _ u: Double, from start: V, neck: V, thorax: M, fault: FacePullCourse.Fault) -> V {
        let m = s == "r" ? 1.0 : -1.0
        let a = thorax.t * (start - neck), wide = abs(a.x)
        let straps = load == .strap
        let apart = straps ? Self.strapsApart : Self.apart
        let ahead = straps ? Self.strapsAhead : Self.ahead, above = straps ? Self.strapsAbove : Self.above
        var p: V
        if load == .dumbbell {
            // Straight up to the elbow's height, the forearm hanging. Then the forearm turns up
            // about the elbow until the fist is beside the temple.
            let hang = V(-m * Self.hanging.x, Self.hanging.y, Self.hanging.z)
            let end = V(-m * apart, -Self.ahead, Self.above)
            if u <= Self.halfway {
                p = mix(a, hang, u / Self.halfway)
            } else {
                let w = (u - Self.halfway) / (1 - Self.halfway)
                let bulge = V(-m * 0.05, -0.05, 0.05) * (4 * w * (1 - w))
                p = mix(hang, end, w) + bulge
            }
        } else {
            let way = u < Self.halfway ? Self.halfReach * u / Self.halfway
                : Self.halfReach + (1 - Self.halfReach) * (u - Self.halfway) / (1 - Self.halfway)
            let spread = wide + (apart - wide) * Self.ease((way - Self.part) / (1 - Self.part))
            p = V(-m * spread, a.y + (-ahead - a.y) * way, a.z + (above - a.z) * way)
        }
        // The mistakes: a pull to the chest with the elbows down, and a stop in front of the face.
        if fault.low > 0 {
            let chest = straps ? V(-m * 0.17, -0.33, -0.05)
                : load == .dumbbell ? V(-m * 0.30, -0.18, -0.36) : V(-m * 0.15, -0.24, -0.17)
            p = mix(p, chest, fault.low * u)
        }
        if fault.short > 0, load != .dumbbell { p = mix(p, V(-m * 0.12, -0.36, 0.08), fault.short * u) }
        if fault.short > 0, load == .dumbbell { p = mix(p, V(-m * Self.hanging.x, Self.hanging.y, Self.hanging.z), fault.short * Self.ease(u)) }
        return neck + thorax * p
    }

    /// A dumbbell's fist at the elbow's height: out from the middle, ahead of and below the neck.
    static let hanging = V(0.42, -0.30, -0.06)

    /// How far above the shoulder joint the elbow is, along the trunk.
    func height(_ u: Double, _ fault: FacePullCourse.Fault) -> Double {
        fault.low * -0.25
    }

    /// The line in the fist, from the thumb to the little finger, before the wrist limits it.
    func line(_ s: String, _ u: Double, thorax: M, fault: FacePullCourse.Fault) -> V {
        let m = s == "r" ? 1.0 : -1.0
        switch grip {
        case .overhand: return thorax * V(-m, 0, 0)
        case .underhand: return thorax * V(m, 0, 0)
        case .neutral:
            // The thumb is up with the arm long, and turns back as the forearm comes up.
            let turned = load == .dumbbell ? Self.ease((u - Self.halfway) / (1 - Self.halfway)) : Self.ease(u)
            let back = turned * (1 - fault.short) * (1 - 0.6 * fault.low)
            return thorax * V(0, -(0.2 + 0.8 * back), -(1 - 0.95 * back)).unit
        }
    }

    // MARK: The arm

    /// Closes the hand of side `s` on a line through `at`, with the elbow at its height and the
    /// wrist nearly straight. Returns the line from the thumb to the little finger.
    @discardableResult
    func hold(_ s: String, at: V, u: Double, fault: FacePullCourse.Fault, _ g: inout [String: M], _ h: [String: V], root: V) -> V {
        guard let grip = grips[s], let shoulder = h["humerus.\(s)"], let square = square[s],
              let a = body.head["humerus.\(s)"], let b = body.head["ulna.\(s)"], let c = body.head["hand.\(s)"] else { return V(0, 0, -1) }
        let m = s == "r" ? 1.0 : -1.0
        let thorax = g["thorax"] ?? .identity
        let out = thorax * V(-m, 0, 0), up = thorax * V(0, 0, 1)
        let want = line(s, u, thorax: thorax, fault: fault)
        var across = want, pole = out
        for _ in 0..<5 {
            body.hold(s, grip, at: at, across: across, pole: pole, &g, h)
            let posed = body.place(g, root: root)
            guard let elbow = posed["ulna.\(s)"], let wrist = posed["hand.\(s)"] else { break }
            across = CableKit.keep(want, from: wrist - elbow, within: (square - Self.toThumb)...(square + Self.toLittle))
            let level = Self.level(shoulder, wrist, upper: (b - a).length, lower: (c - b).length, out: out, up: up, height: height(u, fault))
            pole = mix(out, level, Self.ease(u * 4))
        }
        body.hold(s, grip, at: at, across: across, pole: pole, &g, h)
        return across
    }

    /// Which way the elbow goes from the line between shoulder and wrist, so that it is `height`
    /// above the shoulder along `up`, as far `out` as that allows.
    static func level(_ shoulder: V, _ wrist: V, upper: Double, lower: Double, out: V, up: V, height: Double) -> V {
        let d = wrist - shoulder, dir = d.unit
        let reach = min(d.length, upper + lower - 1e-4)
        let along = (upper * upper - lower * lower + reach * reach) / (2 * reach)
        let radius = max(0, upper * upper - along * along).squareRoot()
        var e1 = out - dir * out.dot(dir)
        guard e1.length > 1e-6, radius > 1e-6 else { return out }
        e1 = e1.unit
        let e2 = dir.cross(e1)
        let x = radius * e1.dot(up), y = radius * e2.dot(up), k = height - along * dir.dot(up)
        let most = (x * x + y * y).squareRoot()
        guard most > 1e-6 else { return e1 }
        let middle = atan2(y, x), off = acos(min(1, max(-1, k / most)))
        let turn = [middle + off, middle - off].min { abs(atan2(sin($0), cos($0))) < abs(atan2(sin($1), cos($1))) } ?? 0
        return e1 * cos(turn) + e2 * sin(turn)
    }

    /// The rope, band or strap at each fist's little-finger or thumb side: the way it runs
    /// through the fist toward its free end.
    func run(_ across: V) -> V { grip == .overhand ? across : across * -1 }
}

/// What a face pull's keyframes say: how far each arm has pulled, whether it holds the load or
/// hangs, and how far a pose is from the clean pull at the same moment (the mistakes).
struct FacePullCourse: Sendable {
    struct Fault: Sendable {
        /// Elbows down and the hands to the chest; hands that stop in front of the face without
        /// the turn; hips that sag. 0 is clean, 1 is the whole mistake.
        var low = 0.0, short = 0.0, sag = 0.0
    }

    /// The elbow bends, upper arms out to the side and turns of the clean pull, in the order of the pull.
    private let clean: [(bend: Double, abd: Double, turn: Double, hip: Double)]
    let least: Double, most: Double
    let oneArm: Bool

    init(_ keys: [Keyframe]) {
        func value(_ k: Keyframe, _ key: String) -> Double { k.pose.angles[key] ?? 0 }
        let working = keys.filter { Self.raised($0.pose, "r") > 0.99 }
        oneArm = keys.contains { $0.pose.angles["elbowFlexL"] != nil }
        clean = working.map { k in
            (bend: value(k, "elbowFlex"), abd: value(k, "shoulderAbd"), turn: value(k, "shoulderRot"), hip: value(k, "hipFlex"))
        }.sorted { $0.bend < $1.bend }
        least = clean.first?.bend ?? 5
        most = max(clean.last?.bend ?? 95, least + 1)
    }

    static func angle(_ pose: JointPose, _ key: String, _ s: String) -> Double {
        (s == "l" ? pose.angles[key + "L"] : nil) ?? pose.angles[key] ?? 0
    }

    /// 1 when the arm is up in the pull, 0 when it hangs at the side.
    static func raised(_ pose: JointPose, _ s: String) -> Double {
        let f = angle(pose, "shoulderFlex", s) * .pi / 180, a = angle(pose, "shoulderAbd", s) * .pi / 180
        let lift = acos(min(1, max(-1, cos(f) * cos(a)))) * 180 / .pi
        return min(1, max(0, (lift - 12) / 65))
    }

    /// How much the arm holds the load. An arm with a bent elbow is in the pull, also in a mistake
    /// that drops the elbow. When the arms change, the arm that comes up takes its end of the rope
    /// before the other lets go, so the rope never hangs in the air.
    func holds(_ pose: JointPose, _ s: String) -> Double {
        oneArm ? max(min(1, Self.raised(pose, s) / 0.5), min(1, progress(pose, s) / 0.3)) : 1
    }

    func progress(_ pose: JointPose, _ s: String) -> Double {
        min(1, max(0, (Self.angle(pose, "elbowFlex", s) - least) / (most - least)))
    }

    func fault(_ pose: JointPose, _ s: String) -> Fault {
        let bend = Self.angle(pose, "elbowFlex", s)
        guard let after = clean.first(where: { $0.bend >= bend }) ?? clean.last else { return Fault() }
        let before = clean.last { $0.bend <= bend } ?? after
        let share = after.bend > before.bend ? (bend - before.bend) / (after.bend - before.bend) : 0
        func off(_ key: String, _ a: Double, _ b: Double, _ whole: Double) -> Double {
            min(1, max(0, (a + (b - a) * share - Self.angle(pose, key, s)) / whole))
        }
        var fault = Fault()
        fault.low = off("shoulderAbd", before.abd, after.abd, 55)
        fault.short = off("shoulderRot", before.turn, after.turn, 60)
        fault.sag = min(1, max(0, (Self.angle(pose, "hipFlex", s) - before.hip) / 30))
        return fault
    }
}

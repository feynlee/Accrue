import Foundation

// MARK: - Landmine press

/// A landmine press. One end of the bar sits in a pivot on the floor in front of the lifter;
/// the hands hold the other end, the sleeve with its plate, in front of the upper chest, and
/// press it up and forward along the arc the pivot allows until the arm is long. The body
/// half-kneels, or stands in a short split stance when the name does not say kneeling. It leans
/// into the bar as the bar goes up, so that the back foot or the down knee, the hip, the shoulder
/// and the hand end near one straight line (Baechle and Earle, "Weight Training"). The hands
/// close on the sleeve, one above the other, or the right hand alone in a one-arm press with the
/// free arm down by the side.
struct FreeWeightLandmineStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// From the hands to the end of the sleeve, and from the hands to the plate.
    static let pastHand = 0.07, toPlate = 0.3
    static let plate = 0.17, shaft = 0.014, sleeve = 0.025
    /// From the pivot to the hands: an Olympic bar is 2.2 m, held a little in from its end.
    static let length = 2.0
    /// Where the hands start, from the middle of the shoulder joints: at shoulder height, about a
    /// fist in front of the upper chest.
    static let start = V(0, -0.165, 0.01)
    /// One hand starts this far out toward its shoulder joint, so that the end of the bar passes
    /// beside the neck.
    static let overShoulder = 0.85
    /// Two hands start this much farther forward, so that the end of the bar stays in front of
    /// the chin.
    static let clearChin = 0.03
    /// The trunk's lean of the pose that sets the feet.
    static let stance = 10.0
    /// How far the line from the back foot to the hips leans forward at the start and at the end
    /// of a standing press, and the bend of the back knee, in degrees. In a half-kneel the thigh
    /// of the down leg leans as the trunk does.
    static let legLean = (start: 14.0, end: 24.0), backKnee = (start: 36.0, end: 7.0)
    /// The pelvis leans about this much more than the line from the hips to the neck.
    static let pelvisLead = 3.0
    /// How long the arm is at the end of the press, as a part of its full reach.
    static let straight = 0.98

    let body: Body3D
    let oneArm: Bool
    let standing: Bool
    /// A band looped over the sleeve and stood on (a banded landmine press).
    let banded: Bool
    let grips: [String: HandGrip]
    /// The arm's full reach from the shoulder to the middle of the grip.
    let reach: Double
    /// How the keyframes' elbow bend runs from the start (0) to the straight arm (1).
    let bent: Double, long: Double
    /// The trunk's lean in the clean loop at the start and at the end.
    let lean: (start: Double, end: Double)
    /// The pivot on the floor, and the angle of the bar above the floor at the start.
    let pivot: V
    let rise: Double
    let kinds: [PropKind] = [.landmine]
    let fixed: [PropPiece]

    /// How late the body leans in with two hands: the power of the part of the press that is done.
    static let late = 3.0
    /// How far the head first moves back out of the bar's way, as a part of the whole lean.
    static let away = 0.15

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "landmine", guide.equipment == "landmine", let first = guide.keyframes.first,
              let r = body.grip("r", radius: Self.sleeve), let l = body.grip("l", radius: Self.sleeve) else { return nil }
        let words = LegLoad.words(guide)
        guard words.contains("press") else { return nil }
        self.body = body
        oneArm = !words.isDisjoint(with: ["one", "single"])
        standing = !words.contains("kneeling")
        banded = !words.isDisjoint(with: ["band", "banded"])
        grips = ["r": r, "l": l]
        reach = body.reach("r", r, bend: 0)
        let elbows = guide.keyframes.map { $0.pose.angles["elbowFlex"] ?? 0 }
        bent = elbows.max() ?? 90
        long = elbows.min() ?? 0
        let leans = guide.keyframes.map { $0.pose.angles["trunk"] ?? 0 }
        lean = (leans.first ?? 0, leans.max() ?? 0)
        // The pivot lies on the floor straight ahead of where the hands start, a bar's length away.
        let p = Self.posed(body, first.pose, oneArm: oneArm, standing: standing, lean: lean, u: 0)
        let s = Self.startPoint(p.h, oneArm: oneArm)
        let ahead = (Self.length * Self.length - s.z * s.z).squareRoot()
        pivot = V(s.x, s.y - ahead, 0)
        rise = atan2(s.z, ahead)
        fixed = [PropPlan.box(pivot + V(0, 0, 0.03), (0.22, 0.22, 0.06), .dark),
                 PropPlan.rod(pivot + V(0, 0, 0.03), pivot + V(0, 0, 0.1), 0.035, .metal)]
    }

    /// The pose as staged and placed on the floor: in a short split stance unless kneeling, with
    /// the free arm down by the side for a one-arm press. Kneeling, the down knee rests on the
    /// floor and not under it. The feet and the down knee stay where they are, and the hips go
    /// forward as the press goes from the start (`u` 0) to the long arm (1).
    static func posed(_ body: Body3D, _ given: JointPose, oneArm: Bool, standing: Bool, lean: (start: Double, end: Double), u: Double)
        -> (g: [String: M], h: [String: V], floor: Double?) {
        var pose = given
        if standing {
            for (k, v) in [("hipFlex", -8.0), ("kneeFlex", 8.0), ("hipFlexL", 15.0), ("kneeFlexL", 18.0)] { pose.angles[k] = v }
        }
        if oneArm {
            for (k, v) in [("shoulderFlexL", 5.0), ("shoulderAbdL", standing ? 8.0 : 24.0), ("shoulderRotL", 0.0), ("elbowFlexL", 10.0), ("forearmL", 0.0)] {
                pose.angles[k] = v
            }
        }
        // The feet are set once, by a pose that does not change.
        var set = pose
        set.angles["trunk"] = stance
        set.angles["lumbar"] = 0
        var p = body.posed(set, contacts: ["feet"])
        let knees = ["shin.r", "shin.l"].compactMap { p.h[$0]?.z }
        if let low = knees.min(), low < 0.05 { p.h = p.h.mapValues { $0 + V(0, 0, 0.05 - low) } }
        guard let hip = p.h["femur.r"], let root = p.h["pelvis"], let knee = p.h["shin.r"], let ankle = p.h["foot.r"] else { return p }
        // The hips over the back foot or the down knee, on a line that leans forward.
        let from = standing ? ankle : knee
        let length = standing ? Body3D.span((knee - hip).length, (ankle - knee).length, bend: backKnee.start + (backKnee.end - backKnee.start) * u) : (knee - hip).length
        let line = standing ? legLean : (start: lean.start - pelvisLead, end: lean.end - pelvisLead)
        let angle = (line.start + (line.end - line.start) * u) * .pi / 180
        let aside = hip.x - from.x, tall = (length * length - aside * aside).squareRoot()
        let at = V(hip.x, from.y - tall * sin(angle), from.z + tall * cos(angle))
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        let to = V(root.x, at.y - (rel["femur.r"]?.y ?? 0), at.z - (rel["femur.r"]?.z ?? 0))
        let h = body.place(g, root: to)
        for s in ["r", "l"] {
            guard let ankle = p.h["foot.\(s)"], let foot = p.g["foot.\(s)"], let was = p.h["shin.\(s)"], let top = p.h["femur.\(s)"] else { continue }
            let out = was - (top + ankle) * 0.5
            body.plant(s, ankle: ankle, foot: foot, pole: out.length > 0.02 ? out : V(0, -1, 0), &g, h)
            g["toes.\(s)"] = p.g["toes.\(s)"]
        }
        return (g, body.place(g, root: to), p.floor)
    }

    /// Where the hands hold the sleeve at the start: in front of the upper chest, in the
    /// middle, or in front of the pressing shoulder's side of the chest with one arm.
    static func startPoint(_ h: [String: V], oneArm: Bool) -> V {
        let r = h["humerus.r"] ?? V(-0.17, 0, 1.4), l = h["humerus.l"] ?? V(0.17, 0, 1.4)
        let mid = (r + l) * 0.5
        return V(oneArm ? r.x * overShoulder : mid.x, mid.y, mid.z) + start - V(0, oneArm ? 0 : clearChin, 0)
    }

    /// The end of the bar on its arc, `angle` (radians) above the floor.
    func end(_ angle: Double) -> V { pivot + V(0, Self.length * cos(angle), Self.length * sin(angle)) }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        // How far the press has gone, from the keyframes' elbows.
        let u = min(1, max(0, (bent - (pose.angles["elbowFlex"] ?? bent)) / max(1, bent - long)))
        // With two hands the bar is on the midline and goes up past the face. The body leans in
        // late, when the bar is above the head.
        var pose = pose
        let gone = oneArm ? u : pow(u, Self.late) - Self.away * sin(u * .pi)
        pose.angles["trunk", default: 0] -= (lean.end - lean.start) * (u - gone)
        var (g, h, floor) = Self.posed(body, pose, oneArm: oneArm, standing: standing, lean: lean, u: gone)
        let root = h["pelvis"] ?? V(0, 0, 0)
        // The arc angle the arm reaches when it is long: found by halving, out from the start.
        let shoulder = h["humerus.r"] ?? V(0, 0, 1.4)
        var low = rise, high = rise + 1.2
        for _ in 0..<30 {
            let a = (low + high) / 2
            if (end(a) - shoulder).length < reach * Self.straight { low = a } else { high = a }
        }
        let hand = end(rise + (low - rise) * u)
        let axis = (hand - pivot).unit
        // Thumbs toward the end of the sleeve; the right hand above the left on two hands.
        let held: [(String, Double, V)] = oneArm ? [("r", 1, hand)] : [("r", 1, hand + axis * 0.03), ("l", -1, hand - axis * 0.03)]
        for (s, m, at) in held {
            guard let grip = grips[s] else { continue }
            body.hold(s, grip, at: at, across: axis * -1, pole: V(-m * 0.6, 0.2, -1), &g, h)
        }
        h = body.place(g, root: root)
        let tip = hand + axis * Self.pastHand
        let collar = hand - axis * (Self.toPlate + 0.05)
        // The shaft in two lengths that meet in the middle, so it is not taken for a free bar
        // whose sleeves would get bands of their own.
        // The shaft runs from the pivot along the bar, so its pieces keep their length.
        let base = pivot + axis * 0.08, middle = (base + collar) * 0.5
        var props = [PropPlan.rod(base, middle, Self.shaft, .metal), PropPlan.rod(middle, collar, Self.shaft, .metal),
                     PropPlan.rod(collar, tip, Self.sleeve, .metal),
                     PropPlan.disc(hand - axis * Self.toPlate, axis: axis, radius: Self.plate, thickness: 0.05, .plate)]
        if banded, let ankle = h["foot.r"], let toes = h["toes.r"] {
            // The band loops over the collar, by the plate, and runs down to under the middle of
            // the right foot, which stands on it.
            let on = hand - axis * (Self.toPlate + 0.08)
            let sole = (ankle + toes) * 0.5
            let under = V(sole.x, sole.y, max(0.005, (floor ?? 0) + 0.005))
            for dx in [-0.012, 0.012] {
                props.append(PropPlan.rod(on + V(dx, 0, 0), under + V(dx, 0, 0), 0.006, .accent))
            }
        }
        return (body.made(g, h, floor: floor), props)
    }
}

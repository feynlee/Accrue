import Foundation

/// Every exercise of the dip family: which equipment a name asks for, and the staging that
/// shows it. A name that no staging shows correctly gets nil, and its demo stays pending.
enum DipStagings {
    static func make(_ guide: HowToGuide, _ body: Body3D) -> (any BodyStaging)? {
        guard guide.familyID == "dip" else { return nil }
        let name = guide.exerciseName
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        // Other pictures: one arm, a planche, the forearms on the bars, two exercises in one.
        if has("one arm", "planche", "elbow dip", "impossible", "push up", "inverted") { return nil }
        switch guide.equipment {
        case "machine", "assisted":
            if name.contains("lever") { return DipMachineStaging(guide, body) }
            return MachineAssistStaging(guide, body)
        case "band":
            return DipStaging(guide, body, band: has("version 2") ? .foot : .shins)
        case "suspension":
            return DipRingStaging(guide, body, handles: .straps, feet: !has("self assisted") ? .free : has("triceps") ? .legsOut : .under)
        default: break
        }
        switch guide.subtypeID {
        case "ring": return DipRingStaging(guide, body, handles: .rings, feet: .free)
        case "straight-bar": return DipOverBarStaging(guide, body, behind: false)
        case "korean": return DipOverBarStaging(guide, body, behind: true)
        case "floor", "floor-single": return DipFloorStaging(guide, body)
        case "bench", "bench-raised", "bench-bent":
            if has("floor", "ball") { return nil }
            let raised = has("between benches", "legs on bench", "bench leg", "legs elevated", "three bench")
            return BenchDipStaging(guide, body, feet: raised ? .raised : has("knees bent") ? .flat : .heels,
                                   apart: has("three bench", "between chairs"), chairs: has("chair"))
        default:
            if has("bench", "floor", "chair", "ball", "ring", "straight bar", "korean", "suspen") { return nil }
            return DipStaging(guide, body, band: nil)
        }
    }
}

/// What the dips share: how the straight or bent arms carry the body over the hands, and the
/// belt with its plate.
enum DipKit {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// The body over its hands: `at` is each hand's bar centre and `across` its direction. The
    /// weight of the body (without the arms) goes over the hands, and the shoulders are as high
    /// over them as elbows bent by `bend` hold them, but never lower than `lowest`. With `over` the
    /// feet carry weight too, and the shoulders stay just in front of the hands.
    static func root(_ body: Body3D, _ g: [String: M], grips: [String: HandGrip], at: [String: V],
                     bend: Double, lowest: Double, back: Double = 0, over: Bool = false) -> V {
        let rel = body.place(g, root: V(0, 0, 0))
        let shoulders = ["r", "l"].compactMap { rel["humerus.\($0)"] }
        let mid = shoulders.reduce(V(0, 0, 0), +) * (1 / Double(max(1, shoulders.count)))
        // The arms are a tenth of the weight, halfway up.
        let weight = body.balance(g, rel)
        let y = over ? -mid.y - 0.03 - 0.0011 * bend : -(0.9 * weight.y + 0.05 * mid.y) / 0.95 + back
        var sum = 0.0, n = 0.0
        for s in ["r", "l"] {
            guard let shoulder = rel["humerus.\(s)"], let grip = grips[s], let hand = at[s] else { continue }
            let reach = body.reach(s, grip, bend: bend)
            let dx = hand.x - shoulder.x, dy = hand.y - shoulder.y - y
            sum += hand.z + max(lowest, max(0, reach * reach - dx * dx - dy * dy).squareRoot()) - shoulder.z
            n += 1
        }
        return V(0, y, n > 0 ? sum / n : 1)
    }

    /// Where the elbows go: back, and out as far as the keyframes hold the upper arms from the sides.
    static func pole(_ s: String, _ pose: JointPose) -> V {
        let m = s == "r" ? 1.0 : -1.0
        let flare = tan(min(60, max(0, pose.angles["shoulderAbd"] ?? 20)) * .pi / 180) * 0.8
        return V(-m * flare, 1, 0.15)
    }

    static func bend(_ pose: JointPose) -> Double { min(140, max(4, pose.angles["elbowFlex"] ?? 0)) }

    /// How far the skin of the hips is from the middle of the pelvis every 30 degrees, from the
    /// front to the back, at the height of the belt.
    static let hips = [0.107, 0.115, 0.15, 0.168, 0.168, 0.162, 0.132]
    static let beltUp = 0.05

    /// A plate on a dip belt: the belt lies on the skin round the hips, a chain runs from its
    /// front, and the plate hangs straight down, or rests on the thighs when they are in the way.
    static func beltPlate(_ body: Body3D, _ g: [String: M], _ h: [String: V]) -> [PropPiece] {
        guard let pelvis = h["pelvis"] else { return [] }
        let turn = g["pelvis"] ?? .identity
        let round = (hips + hips[1...5].reversed()).map { $0 + 0.009 }
        let points = round.enumerated().map { i, r -> V in
            let a = Double(i) * .pi / 6
            return pelvis + turn * V(r * sin(a), -0.005 - r * cos(a), beltUp)
        }
        var p = points.indices.map { PropPlan.rod(points[$0], points[($0 + 1) % points.count], 0.012, .dark) }
        let ring = pelvis + turn * V(0, -0.13, 0)
        let chain = 0.3, radius = 0.15, thick = 0.04
        let rods = body.bulk(g, h, walls: false)
        func inLegs(_ c: V) -> Bool {
            for i in 0...6 {
                for j in 0...6 {
                    let u = (Double(i) / 3 - 1) * radius, w = (Double(j) / 3 - 1) * radius
                    guard u * u + w * w <= radius * radius else { continue }
                    let q = c + V(u, thick / 2, w)
                    for rod in rods {
                        let t = Body3D.nearest(q, q, rod.a, rod.b).1
                        if (q - mix(rod.a, rod.b, t)).length < rod.ra + (rod.rb - rod.ra) * t { return true }
                    }
                }
            }
            return false
        }
        var angle = 0.0
        var plate = ring + V(0, -0.015, -chain)
        while angle < 80, inLegs(plate) {
            angle += 2
            plate = ring + V(0, -0.015 - chain * sin(angle * .pi / 180), -chain * cos(angle * .pi / 180))
        }
        p.append(PropPlan.rod(points[0], ring, 0.005, .metal))
        p.append(PropPlan.rod(ring, plate, 0.005, .metal))
        p.append(PropPlan.disc(plate, axis: V(0, 1, 0), radius: radius, thickness: thick, .plate))
        return p
    }
}

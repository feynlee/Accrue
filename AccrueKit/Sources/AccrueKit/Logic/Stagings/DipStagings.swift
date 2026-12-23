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
        case "straight-bar", "straight-bar-weighted": return DipOverBarStaging(guide, body, behind: false)
        case "korean": return DipOverBarStaging(guide, body, behind: true)
        case "floor", "floor-single": return DipFloorStaging(guide, body)
        case "bench", "bench-weighted", "bench-raised", "bench-raised-weighted", "bench-bent", "three-bench", "three-bench-weighted", "chairs":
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
    /// feet carry weight too, and the shoulders stay just in front of the hands. They start far enough in
    /// front for the hips to glide back as they sink, so that long legs stay long.
    static func root(_ body: Body3D, _ g: [String: M], grips: [String: HandGrip], at: [String: V],
                     bend: Double, lowest: Double, back: Double = 0, over: Bool = false) -> V {
        let rel = body.place(g, root: V(0, 0, 0))
        let shoulders = ["r", "l"].compactMap { rel["humerus.\($0)"] }
        let mid = shoulders.reduce(V(0, 0, 0), +) * (1 / Double(max(1, shoulders.count)))
        // The arms are a tenth of the weight, halfway up.
        let weight = body.balance(g, rel)
        let y = over ? -mid.y - 0.07 - 0.0007 * bend : -(0.9 * weight.y + 0.05 * mid.y) / 0.95 + back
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

    /// The belt on the skin round the hips, and the middle of its front.
    static func belt(_ pelvis: V, turn: M) -> (pieces: [PropPiece], front: V) {
        let round = (hips + hips[1...5].reversed()).map { $0 + 0.009 }
        let points = round.enumerated().map { i, r -> V in
            let a = Double(i) * .pi / 6
            return pelvis + turn * V(r * sin(a), -0.005 - r * cos(a), beltUp)
        }
        return (points.indices.map { PropPlan.rod(points[$0], points[($0 + 1) % points.count], 0.012, .dark) }, points[0])
    }

    /// A plate on a dip belt, held between the thighs: the chain runs down the front of the hips
    /// and between the legs, so nothing is in front of the body where a straight bar passes.
    static func thighPlate(_ g: [String: M], _ h: [String: V]) -> [PropPiece] {
        guard let pelvis = h["pelvis"], let r = h["femur.r"], let l = h["femur.l"], let rk = h["shin.r"], let lk = h["shin.l"]
        else { return [] }
        let turn = g["pelvis"] ?? .identity
        let belt = belt(pelvis, turn: turn)
        let hip = (r + l) * 0.5, line = ((rk + lk) * 0.5 - hip).unit
        // Out of the front of the thighs.
        let front = line.cross(V(1, 0, 0)).unit
        let plate = hip + line * 0.28 + front * 0.02
        let low = pelvis + turn * V(0, -0.113, -0.05), fork = hip + line * 0.12 + front * 0.06
        var p = belt.pieces
        for (a, b) in [(belt.front, low), (low, fork), (fork, plate)] { p.append(PropPlan.rod(a, b, 0.005, .metal)) }
        p.append(PropPlan.disc(plate, axis: V(1, 0, 0), radius: 0.115, thickness: 0.035, .plate))
        return p
    }

    /// A plate on a dip belt: the belt lies on the skin round the hips, a chain runs from its
    /// front, and the plate hangs straight down, or rests on the thighs when they are in the way.
    static func beltPlate(_ body: Body3D, _ g: [String: M], _ h: [String: V]) -> [PropPiece] {
        guard let pelvis = h["pelvis"] else { return [] }
        let turn = g["pelvis"] ?? .identity
        let belt = belt(pelvis, turn: turn)
        var p = belt.pieces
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
        var angle = 3.0
        func hung(_ angle: Double) -> V { ring + V(0, -chain * sin(angle * .pi / 180), -chain * cos(angle * .pi / 180)) }
        while angle < 80, inLegs(hung(angle)) { angle += 2 }
        let plate = hung(angle)
        p.append(PropPlan.rod(belt.front, ring, 0.005, .metal))
        p.append(PropPlan.rod(ring, plate, 0.005, .metal))
        p.append(PropPlan.disc(plate, axis: V(0, 1, 0), radius: radius, thickness: thick, .plate))
        return p
    }
}

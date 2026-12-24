import Foundation

/// A rigid bar that turns about a pivot on the floor behind the lifter, for one-arm landmine and
/// T-bar lever rows.
///
/// The lifter stands beside the bar and faces away from the anchor. One hand holds the bar at the
/// base of its far sleeve, and the plate sits on the sleeve in front of the hand (Fitbod, "Single
/// arm landmine row"). The hand moves on an arc about the pivot and ends beside the lower ribs.
/// The pivot is therefore placed from the top of the pull. The arm's straight reach then gives
/// the bottom, a little behind the shoulder.
struct LandmineArc: Sendable {
    typealias V = Body3D.V
    typealias Plan = PropPlan

    /// From the pivot to the hand: a 2.2 m bar less one sleeve.
    static let length = 1.73
    /// The pivot's height, the bar's half thickness in the hand, and the small plate: its
    /// radius, half its thickness, and how far in front of the hand its middle is. Coaches ask
    /// for small plates here, because a large one meets the chest before the pull ends.
    static let hinge = 0.05, shaft = 0.014
    static let plate = 0.115, plateHalf = 0.018, plateOn = 0.15

    let pivot: V
    /// The bar's slope with the hand at the top, in radians.
    let top: Double

    /// The arc whose top is at `high`; the pivot is straight behind it (+y) on the floor.
    init(high: V) {
        let rise = min(Self.length * 0.95, max(0, high.z - Self.hinge))
        top = asin(rise / Self.length)
        pivot = V(high.x, high.y + Self.length * cos(top), Self.hinge)
    }

    /// The hand with the bar at `slope`.
    func hand(_ slope: Double) -> V { pivot + V(0, -cos(slope), sin(slope)) * Self.length }

    /// The slope at which the hand is as far from `shoulder` as `reach`, below the top.
    func bottom(shoulder: V, reach: Double) -> Double {
        var high = top, low = asin(min(1, (Self.plate + 0.01 - Self.hinge) / Self.length))
        guard (hand(low) - shoulder).length > reach else { return low }
        guard (hand(high) - shoulder).length < reach else { return high }
        for _ in 0..<40 {
            let mid = (low + high) / 2
            if (hand(mid) - shoulder).length > reach { low = mid } else { high = mid }
        }
        return high
    }

    /// The bar's direction at `slope`, from the pivot to the hand.
    static func along(_ slope: Double) -> V { V(0, -cos(slope), sin(slope)) }

    /// The room between the plate and `rods`; less than nothing when it goes into one.
    static func plateRoom(hand: V, along: V, _ rods: [BulkRod]) -> Double {
        let c = hand + along * plateOn
        let u = V(1, 0, 0), v = along.cross(u).unit
        var room = Double.infinity
        for k in 0..<24 {
            let a = Double(k) * .pi / 12, rim = (u * cos(a) + v * sin(a)) * plate
            for rod in rods {
                for side in [-plateHalf, plateHalf] {
                    let (gap, t) = segment(c + along * side, c + along * side + rim, rod.a, rod.b)
                    room = min(room, gap - (rod.ra + (rod.rb - rod.ra) * t))
                }
            }
        }
        return room
    }

    /// The gap between two segments, and where along the second it is.
    static func segment(_ p: V, _ q: V, _ a: V, _ b: V) -> (Double, Double) {
        let (s, t) = Body3D.nearest(p, q, a, b)
        return ((mix(p, q, s) - mix(a, b, t)).length, t)
    }

    /// The bar, the plate and its collar, with the hand at `slope`.
    func bar(_ slope: Double) -> [PropPiece] {
        let at = hand(slope), a = Self.along(slope)
        return [Plan.rod(pivot, at + a * 0.055, Self.shaft, .metal),
                Plan.disc(at + a * 0.065, axis: a, radius: 0.03, thickness: 0.02, .metal),
                Plan.rod(at + a * 0.065, at + a * 0.45, 0.025, .metal),
                Plan.disc(at + a * Self.plateOn, axis: a, radius: Self.plate, thickness: Self.plateHalf * 2, .plate),
                Plan.disc(at + a * (Self.plateOn + 0.032), axis: a, radius: 0.04, thickness: 0.025, .metal)]
    }

    /// The anchor on the floor.
    var anchor: [PropPiece] {
        [Plan.box(V(pivot.x, pivot.y, 0.02), (0.25, 0.25, 0.04), .metal), Plan.ball(pivot, 0.04, .dark)]
    }
}

/// A one-arm landmine row (and the same row on a T-bar lever), bent over in a staggered stance
/// with the left foot forward, the right arm rowing. The free hand rests on the front thigh, or
/// flat on a bench in front. See `LandmineArc` for where the bar is.
struct OneArmLandmineRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// How far forward the left foot and back the right foot stand, and the back knee's bend.
    static let stance = (front: 0.22, back: 0.16, backKnee: 10.0)
    /// How far down the thigh the free hand rests, and the thigh's half thickness there.
    static let onThigh = 0.75, thighSkin = 0.085
    /// The hand's place beside the lower ribs, from the joint at the bottom of the rib cage in
    /// the rib cage's axes, and the most the upper arm goes behind the trunk's line.
    static let ribs = V(-0.2, -0.1, 0.05), behind = 58.0
    /// The elbow's bend with the arm hanging long.
    static let long = 4.0
    static let pole = V(-0.15, 1, -0.25)

    let body: Body3D
    let grip: HandGrip
    let palm: HandPress
    let progress: PullProgress
    let ankles: [String: V]
    let benchPalm: V?
    let arc: LandmineArc
    let kinds: [PropKind]
    let fixed: [PropPiece]

    static func make(_ guide: HowToGuide, _ body: Body3D) -> (any BodyStaging)? { OneArmLandmineRowStaging(guide, body) }

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let words = LegLoad.words(guide)
        guard guide.familyID == "row", words.contains("row"), !words.isDisjoint(with: ["one", "single"]),
              words.isSubset(of: ["landmine", "lever", "one", "single", "arm", "bent", "over", "row", "bench", "v", "2"]),
              guide.equipment == "landmine" || guide.exerciseName == "lever one arm bent over row",
              let first = guide.keyframes.first?.pose,
              let last = guide.keyframes.max(by: { ($0.pose.angles["elbowFlex"] ?? 0) < ($1.pose.angles["elbowFlex"] ?? 0) })?.pose,
              let grip = body.grip("r", radius: LandmineArc.shaft, square: 1.3), let palm = body.flatHand("l", spread: 1.0),
              let ar = body.head["foot.r"], let al = body.head["foot.l"] else { return nil }
        self.body = body
        self.grip = grip
        self.palm = palm
        progress = PullProgress(guide.keyframes)
        let ankles = ["r": V(ar.x, Self.stance.back, body.ankleHeight), "l": V(al.x, -Self.stance.front, body.ankleHeight)]
        self.ankles = ankles

        // The top of the pull: beside the lower ribs, or the nearest place to it that keeps the
        // plate off the chest and the arm, and the elbow within the shoulder's reach behind.
        let up = Self.stand(last, body: body, ankles: ankles)
        guard let joint = up.h["thorax"], let thorax = up.g["thorax"] else { return nil }
        let bulk = body.bulk(up.g, up.h, walls: false)
        var tries: [(cost: Double, at: V)] = []
        for x in stride(from: 0.0, through: 0.16, by: 0.02) {
            for y in stride(from: 0.0, through: 0.2, by: 0.02) {
                for z in stride(from: -0.08, through: 0.08, by: 0.04) {
                    tries.append((x * 0.8 + y + abs(z) * 0.7, joint + thorax * (Self.ribs + V(-x, -y, z))))
                }
            }
        }
        tries.sort { $0.cost < $1.cost }
        var best = LandmineArc(high: tries[0].at), worst = -Double.infinity
        for t in tries {
            let arc = LandmineArc(high: t.at), along = LandmineArc.along(arc.top)
            let trunk = LandmineArc.plateRoom(hand: t.at, along: along, bulk)
            if trunk < 0.005, trunk <= worst { continue }
            var (g, h) = (up.g, up.h)
            body.hold("r", grip, at: t.at, across: along * -1, pole: thorax * Self.pole, &g, h)
            h = body.place(g, root: up.root)
            let room = min(trunk, LandmineArc.plateRoom(hand: t.at, along: along, BandKit.arm("r", h)))
            let score = min(room - 0.005, (Self.behind - Self.extension(g, h)) / 200)
            if score > worst { (best, worst) = (arc, score) }
            if score >= 0 { break }
        }
        arc = best

        var p = best.anchor
        let start = Self.stand(first, body: body, ankles: ankles)
        if words.contains("bench"), let shoulder = start.h["humerus.l"] {
            // A flat bench in front of the left foot, the free hand flat on it under the
            // shoulder with the elbow a little soft.
            let top = shoulder.z - palm.wristLift - body.armSpan("l", bend: 30)
            let at = V(shoulder.x + 0.02, shoulder.y - 0.03, top)
            benchPalm = at
            let cy = at.y - 0.05, length = 0.9
            p.append(Plan.box(V(at.x + 0.02, cy, top - 0.035), (0.3, length, 0.07), .pad))
            for y in [cy - length / 2 + 0.1, cy + length / 2 - 0.1] {
                p.append(Plan.box(V(at.x + 0.02, y, (top - 0.07) / 2), (0.06, 0.06, top - 0.07), .metal))
                p.append(Plan.box(V(at.x + 0.02, y, 0.02), (0.36, 0.06, 0.04), .metal))
            }
            kinds = [.landmine, .bench]
        } else {
            benchPalm = nil
            kinds = [.landmine]
        }
        fixed = p
    }

    /// How far the right upper arm is behind the trunk's line, in degrees, seen from the side.
    static func `extension`(_ g: [String: M], _ h: [String: V]) -> Double {
        guard let a = h["humerus.r"], let b = h["ulna.r"], let t = g["thorax"] else { return 0 }
        let d = b - a, back = d.dot(t * V(0, 1, 0)), down = d.dot(t * V(0, 0, -1))
        return atan2(back, down) * 180 / .pi
    }

    /// The posed body over the middle of the stance, the hips as high as the back leg reaches
    /// with its knee just soft; the front knee bends as far as it must.
    static func stand(_ pose: JointPose, body: Body3D, ankles: [String: V]) -> (g: [String: M], h: [String: V], root: V) {
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        guard let back = ankles["r"], let front = ankles["l"], let hip = rel["femur.r"], let rHip = body.head["femur.r"],
              let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"] else { return (g, rel, V(0, 0, 0)) }
        let leg = Body3D.span((rKnee - rHip).length, (rAnkle - rKnee).length, bend: stance.backKnee)
        let y = (back.y + front.y) / 2
        let dx = back.x - hip.x, dy = back.y - (y + hip.y)
        let root = V(0, y, back.z + max(0.01, leg * leg - dx * dx - dy * dy).squareRoot() - hip.z)
        let h = body.place(g, root: root)
        for s in ["r", "l"] {
            guard let ankle = ankles[s] else { continue }
            body.plant(s, ankle: ankle, foot: .identity, pole: V(0, -1, 0.3), &g, h)
        }
        return (g, body.place(g, root: root), root)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var pose = pose
        // The shoulder of the arm that braces does not ride up with the working one: its hand is down.
        if let up = pose.scapula?.elevation, up > OneArmBentRowStaging.braced { pose.angles["scapElevationL"] = OneArmBentRowStaging.braced }
        var (g, h, root) = Self.stand(pose, body: body, ankles: ankles)
        if let benchPalm {
            body.press("l", palm, at: benchPalm, fingers: Body3D.forward, pole: V(0.5, 1, 0), &g, h)
        } else if let hip = h["femur.l"], let knee = h["shin.l"] {
            let axis = (knee - hip).unit, ahead = Body3D.forward
            let out = (ahead - axis * ahead.dot(axis)).unit
            body.press("l", palm, at: mix(hip, knee, Self.onThigh) + out * Self.thighSkin, fingers: axis, normal: out,
                       pole: V(1, 0.3, 0), &g, h)
        }
        // The thumb points forward, toward the plate, and the palm faces the body.
        // The hand from the arm's straight reach, along the arc, to beside the lower ribs.
        let low = arc.bottom(shoulder: h["humerus.r"] ?? root, reach: body.reach("r", grip, bend: Self.long))
        let slope = low + (arc.top - low) * progress(pose)
        body.hold("r", grip, at: arc.hand(slope), across: LandmineArc.along(slope) * -1,
                  pole: (g["thorax"] ?? .identity) * Self.pole, &g, h)
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), arc.bar(slope))
    }
}

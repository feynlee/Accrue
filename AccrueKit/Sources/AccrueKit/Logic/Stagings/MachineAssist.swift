import Foundation

/// A pull-up or a dip in an assisted machine: the same hang or dip as on the plain bars, but
/// kneeling on a pad (or standing on a step) that the weight stack pushes up under the body.
/// The pad is carried on two arms from a carriage that rides on the upright rails of the stack's
/// frame, so it goes straight up and down and never forward or back. The knees (or the feet)
/// stay on one place of it, and the thighs tilt as the hips move over them. The stack's top
/// plates rise as the body sinks.
struct MachineAssistStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// How far forward of straight down the thighs of the kneeling body point, in degrees.
    static let tilt = 18.0
    /// How high the middle of a knee is above the pad it kneels on, and the ankle of the foot
    /// lying behind it on its instep; and how far that foot is turned over (degrees).
    static let kneePad = 0.076, instep = 0.071, footOver = 144.0
    /// The stack stands behind the body, where it does not hide it from the front.
    static let stackY = 0.95, stackHeight = 1.9

    let body: Body3D
    /// The same lift on plain bars, as the bodyweight group stages it.
    let inner: any BodyStaging
    let kneeling: Bool
    let thigh, shin: Double
    /// Where on the floor plan the knees (or the ankles of a standing body) are through the loop.
    let place: Double
    /// The knee bend of a body that stands on the step, in degrees.
    static let standing = 6.0
    /// The lowest and highest the pad's top goes through the loop.
    let low, high: Double
    let kinds: [PropKind] = [.machine]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        let words = MachineStagings.words(guide)
        guard guide.equipment == "machine" || guide.equipment == "assisted", words.contains("assisted"),
              guide.familyID == "pull-up" || guide.familyID == "dip",
              words.isSubset(of: ["assisted", "lever", "pull", "up", "chin", "parallel", "close", "grip", "standing",
                                  "chest", "triceps", "dip", "kneeling", "wide"]),
              let rHip = body.head["femur.r"], let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"]
        else { return nil }
        var plain = guide
        plain.equipment = nil
        plain.subtypeID = nil
        plain.exerciseName = guide.exerciseName
            .replacingOccurrences(of: "lever ", with: "").replacingOccurrences(of: "assisted ", with: "")
            .replacingOccurrences(of: "standing ", with: "").replacingOccurrences(of: " (kneeling)", with: "")
        guard let inner = Stagings.make(plain, body), inner is BarHangStaging || inner is DipStaging else { return nil }
        self.body = body
        self.inner = inner
        let kneeling = !words.contains("standing"), thigh = (rKnee - rHip).length, shin = (rAnkle - rKnee).length
        self.kneeling = kneeling
        self.thigh = thigh
        self.shin = shin

        // The hips' path over the pad: the knees stand under its middle, a little in front.
        let steps = (0...24).map { inner.frame(Figure.smooth(guide.keyframes, at: Double($0) / 24)).body.heads.mapValues { V($0) } }
        let hips = steps.compactMap { h in h["femur.r"].flatMap { r in h["femur.l"].map { (r.y + $0.y) / 2 } } }
        guard let near = hips.min(), let far = hips.max() else { return nil }
        let place = (near + far) / 2 - (kneeling ? thigh * sin(Self.tilt * .pi / 180) : 0)
        self.place = place
        let leg = body.legSpan(bend: Self.standing)
        let tops = steps.compactMap { Self.rest($0, place: place, kneeling: kneeling, thigh: thigh, shin: shin, leg: leg, sole: body.ankleHeight)?.top.z }
        guard tops.count == steps.count else { return nil }
        guard let low = tops.min(), let high = tops.max(), low > 0.09, high < Self.stackHeight - 0.2, high - low > 0.1
        else { return nil }
        self.low = low
        self.high = high
        fixed = inner.fixed + stackFrame(y: Self.stackY, height: Self.stackHeight)
    }

    /// How thick the kneeling pad is, or the step.
    var thick: Double { kneeling ? 0.07 : 0.04 }

    /// Where the legs rest: the middle of the pad's top, and where each knee and ankle go. The
    /// pad is as high as the lower hip lets the knees (or the feet) come, `place` in the depth.
    static func rest(_ h: [String: V], place: Double, kneeling: Bool, thigh: Double, shin: Double, leg: Double, sole: Double)
        -> (top: V, knees: [String: V], ankles: [String: V])? {
        guard let r = h["femur.r"], let l = h["femur.l"] else { return nil }
        var knees: [String: V] = [:], ankles: [String: V] = [:]
        /// How far under both hips, which may not be level, a limb of `length` reaches there.
        func down(_ length: Double) -> Double {
            [r, l].map { $0.z - max(0, length * length - (place - $0.y) * (place - $0.y)).squareRoot() }.min() ?? 0
        }
        if kneeling {
            let z = down(thigh), drop = kneePad - instep
            for (s, hip) in [("r", r), ("l", l)] {
                let knee = V(hip.x, place, z)
                knees[s] = knee
                ankles[s] = knee + V(0, (shin * shin - drop * drop).squareRoot(), -drop)
            }
            return (V(0, place + shin * 0.5, z - kneePad), knees, ankles)
        }
        // Standing: the soles flat on the step, under the hips.
        let z = down(leg)
        for (s, hip) in [("r", r), ("l", l)] { ankles[s] = V(hip.x, place, z) }
        return (V(0, place - 0.06, z - sole), knees, ankles)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let plain = inner.frame(pose)
        var g = plain.body.rotations.mapValues { M($0) }
        var h = plain.body.heads.mapValues { V($0) }
        guard let root = h["pelvis"],
              let rest = Self.rest(h, place: place, kneeling: kneeling, thigh: thigh, shin: shin,
                                    leg: body.legSpan(bend: Self.standing), sole: body.ankleHeight) else { return plain }
        if kneeling {
            for s in ["r", "l"] {
                guard let ankle = rest.ankles[s] else { continue }
                body.plant(s, ankle: ankle, foot: M.x(Self.footOver), pole: V(0, -1, -1), &g, h)
            }
        } else {
            // Feet flat on the step, both at its height.
            for s in ["r", "l"] {
                guard let ankle = rest.ankles[s] else { continue }
                body.plant(s, ankle: ankle, foot: .identity, pole: V(0, -1, 0.2), &g, h)
            }
        }
        h = body.place(g, root: root)
        let top = rest.top
        var p = plain.props
        let depth = kneeling ? shin + 0.16 : 0.34
        let mid = top - V(0, 0, thick / 2)
        p.append(Plan.box(mid, (0.46, depth, thick), kneeling ? .pad : .dark))
        // The carriage on the stack's uprights, and the two arms that carry the pad.
        let ride = V(0, Self.stackY - 0.07, mid.z)
        p.append(Plan.box(ride, (0.54, 0.06, 0.1), .dark))
        for x in [-0.2, 0.2] {
            p.append(Plan.rod(V(x, ride.y, mid.z), V(x, mid.y + depth / 2 - 0.03, mid.z), 0.02, .metal))
        }
        // The stack helps: its plates are up when the body is down.
        p += liftedPlates(y: Self.stackY, height: Self.stackHeight, travel: high - top.z)
        return (body.made(g, h, floor: 0), p)
    }
}

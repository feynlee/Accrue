import Foundation

/// A standing overhead press on a band that the feet hold down. The arms and the body are posed
/// as for any press; this draws the band the way a tight band runs: under the feet, up from the
/// outer edge of the foot, and over the front of the thigh, the chest, the shoulder and the arm
/// to the handle, always on the outside of the skin.
struct BandPressStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// How far the band leaves the floor beside the middle of the foot: just clear of the sole.
    static let besideFoot = 0.062
    /// How far the point where the handle's straps meet stands off the straight band, away from
    /// the wrist.
    static let strapLift = 0.014
    /// Parts of the body farther than this from the straight line from hand to foot are left out.
    static let near = 0.08

    let plan: PropPlan
    let body: Body3D
    let sides: [String]
    let kinds: [PropKind] = [.band]
    let fixed: [PropPiece] = []

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.familyID == "overhead-press", guide.subtypeID == "band", guide.equipment == "band",
              LegLoad.words(guide).isDisjoint(with: ["seated", "sitting", "kneeling", "lying"]) else { return nil }
        let plan = PropPlan(guide: guide, body: body, plain: true)
        guard plan.hands != nil, plan.bandTo.isEmpty, !plan.bandBetween else { return nil }
        self.plan = plan
        self.body = body
        sides = plan.hands?.stance.oneArm.map { [$0] } ?? ["r", "l"]
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        guard let hands = plan.hands else { return (body.frame(pose, contacts: ["feet"]), []) }
        let (frame, held) = hands.frame(pose, at: 0)
        var props: [PropPiece] = []
        var inner: [V] = []
        for s in sides {
            guard let grip = held.grips[s], let ankle = frame.heads["foot.\(s)"], let toes = frame.heads["toes.\(s)"] else { continue }
            let m = s == "r" ? 1.0 : -1.0
            let sole = (V(ankle) + V(toes)) * 0.5
            let out = (V(toes) - V(ankle)).flat.unit.cross(V(0, 0, 1)) * m
            func edge(_ off: Double) -> V { sole.flat + out * off + V(0, 0, BandKit.radius) }
            props += strand(grip, s, to: edge(Self.besideFoot), frame)
            inner.append(edge(-Self.besideFoot))
            // One foot on the end of the band: a short tail shows on the other side.
            if sides.count == 1 { props += BandKit.pieces([edge(-Self.besideFoot), edge(-Self.besideFoot - 0.05)]) }
        }
        // The band between the two feet that stand on it.
        if inner.count == 2 { props += BandKit.pieces(inner) }
        return (frame, props)
    }

    /// The front of the body for a band to pass: the arm that holds it, the trunk and the legs.
    static func front(_ body: Body3D, _ f: BodyFrame, _ s: String) -> [BulkRod] {
        let h = f.heads.mapValues { V($0) }
        return BandKit.arm(s, h) + body.bulk(f.rotations.mapValues { M($0) }, h, walls: false)
    }

    private func strand(_ grip: PropPlan.Grip, _ s: String, to tie: V, _ f: BodyFrame) -> [PropPiece] {
        let forward = M(f.rotations["pelvis"] ?? .identity) * V(0, -1, 0)
        // Only the parts of the body near the straight line can be in the way.
        let near = Self.front(body, f, s).filter { BandKit.room(grip.point, tie, [$0], skip: 0) < Self.near }
        let way = BandKit.route(from: grip.point, to: tie, round: near, out: forward)
        // The straps of the handle meet a little away from the forearm.
        guard let wrist = f.heads["hand.\(s)"], let elbow = f.heads["ulna.\(s)"] else { return BandKit.handle(grip, along: way) }
        let along = (V(elbow) - V(wrist)).unit, off = grip.point - V(wrist)
        return BandKit.handle(grip, along: way, lift: (off - along * off.dot(along)).unit * Self.strapLift)
    }
}

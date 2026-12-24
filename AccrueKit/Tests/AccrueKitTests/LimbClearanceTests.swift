import Foundation
import Testing
@testable import AccrueKit

/// No arm goes through the body in a held posture or a mistake picture. The scan of the skin
/// (Body/anatomy/scan-poses.sh) is the full check; this one uses the skin tables of `LimbSkin`.
struct LimbClearanceTests {
    typealias M = Body3D.M
    typealias V = Body3D.V

    let body = Body3D(rig: try! BodyRig.bundled())
    let catalog = try! Catalog.bundled()

    /// The body in each held posture and each mistake picture of an exercise.
    private func shots(_ id: String) throws -> [(name: String, turns: [String: M], heads: [String: V])] {
        let ex = try #require(catalog.exercises.first { $0.id == id })
        let g = try #require(catalog.howTo(for: ex)).armsInTurn()
        let plan = PropPlan(guide: g, body: body), all = KeyPoses(g)
        var shots: [(name: String, t: Double, pose: JointPose)] = []
        for (i, shot) in all.shots.enumerated() {
            let end: Double = i + 1 < all.shots.count ? all.shots[i + 1].start : 1 + all.shots[0].start
            shots.append((shot.keyframe.phase ?? "-", (shot.start + end) / 2, shot.pose))
        }
        for m in g.steps.flatMap(\.mistakes) {
            guard let change = m.pose else { continue }
            let t: Double = g.hold(of: m.phase)?.lowerBound ?? g.middleHold
            shots.append(("mistake " + (m.phase ?? "-"), t, Figure.applying(change, to: all.pose(at: t))))
        }
        return shots.map { shot in
            let f = plan.frame(shot.pose, at: shot.t).body
            return (shot.name, f.rotations.mapValues { M($0) }, f.heads.mapValues { V($0) })
        }
    }

    /// The deepest arm of each held posture and each mistake picture of an exercise, in metres.
    private func arms(_ id: String) throws -> [(name: String, depth: Double)] {
        try shots(id).map { shot in
            (shot.name, max(body.armInBody("r", shot.turns, shot.heads), body.armInBody("l", shot.turns, shot.heads)))
        }
    }

    /// How far the wrist of side `s` bends to the thumb (more than 0) or to the little finger, in
    /// degrees from the open hand of the model at rest.
    private func sideBend(_ s: String, _ h: [String: V]) throws -> Double {
        func angle(_ h: [String: V]) throws -> Double {
            let wrist = try #require(h["hand.\(s)"]), elbow = try #require(h["ulna.\(s)"])
            let middle = try #require(h["f3a.\(s)"]), first = try #require(h["f2a.\(s)"]), last = try #require(h["f5a.\(s)"])
            let hand = (middle - wrist).unit, knuckles = first - last
            let toThumb = (knuckles - hand * knuckles.dot(hand)).unit
            return -asin(max(-1, min(1, (wrist - elbow).unit.dot(toThumb)))) * 180 / .pi
        }
        return try angle(h) - angle(body.head)
    }

    /// One exercise for each way to hold a weight, a bar or nothing that once put an arm in the body.
    @Test(arguments: [
        // Deadlift: kneeling and standing cable pull through, a bell or a plate in both hands.
        "3352", "7883", "4113", "0196", "2808", "3322", "3733",
        // Bench press: landmine.
        "5074",
        // Pull-up: one arm, assisted, chin up, alternating.
        "10660", "0638", "6961", "10438", "1357", "7228", "8189", "0140",
        // Squat: a hold by a wall, one weight at the side, a weight between the legs, combinations.
        "0734", "7557", "1685", "6006", "3770", "4123", "5304", "4738", "9878", "2753", "2751", "6045",
        "3707", "5335", "0624", "1541", "6044", "6051", "7563",
    ])
    func noArmGoesThroughTheBody(_ id: String) throws {
        for (name, depth) in try arms(id) {
            #expect(depth < 0.01, "\(id) \(name): \(Int(depth * 1000)) mm")
        }
    }

    /// The wrist stays near straight on its forearm: at most 20 degrees to the thumb and 30 to the little finger.
    @Test(arguments: [
        "0638", "10660", "10902", "3290", "6961", "0139", "1327", "5474", "1222", "2987", "9320", "0680", "10439",
        "10731", "7517", "3352", "5074", "1541", "7883", "4113", "8192", "2808", "5301",
    ])
    func wristsStayNearStraight(_ id: String) throws {
        for shot in try shots(id) {
            for s in ["r", "l"] {
                // A free arm hangs with an open hand.
                let bend = try sideBend(s, shot.heads)
                #expect(bend < 21 && bend > -31, "\(id) \(shot.name) \(s): \(Int(bend)) degrees")
            }
        }
    }

    /// In a close chin-up and a one-arm pull the elbow ends beside the ribs: well under the shoulder, not lifted across the chest.
    @Test(arguments: ["0638", "10660", "10902", "3290", "0139", "1327", "5474", "2987", "9320"])
    func elbowsEndBesideTheRibs(_ id: String) throws {
        let tops = try shots(id).filter { $0.name == "Top" || $0.name == "Hold" }
        #expect(!tops.isEmpty, "\(id) has a top")
        for shot in tops {
            let shoulder = try #require(shot.heads["humerus.r"]), elbow = try #require(shot.heads["ulna.r"])
            #expect(elbow.z < shoulder.z - 0.19, "\(id): elbow \(Int((shoulder.z - elbow.z) * 100)) cm under the shoulder")
            #expect(elbow.x > shoulder.x - 0.04, "\(id): elbow \(Int((shoulder.x - elbow.x) * 100)) cm out")
        }
    }

    /// Standing tall, a weight in both hands hangs from long arms close to the thighs.
    @Test(arguments: [("7883", "Lockout"), ("4113", "Top"), ("8192", "Lockout"), ("2808", "Lockout"), ("5301", "Top"), ("2753", "Top")])
    func theWeightStaysCloseAtTheTop(_ id: String, _ top: String) throws {
        let shot = try #require(try shots(id).first { $0.name == top })
        let hand = try #require(shot.heads["f3a.r"]), ankle = try #require(shot.heads["foot.r"])
        #expect(ankle.y - hand.y < 0.33, "\(id): hands \(Int((ankle.y - hand.y) * 100)) cm in front of the ankles")
        let shoulder = try #require(shot.heads["humerus.r"]), elbow = try #require(shot.heads["ulna.r"])
        let wrist = try #require(shot.heads["hand.r"])
        let bend = acos((elbow - shoulder).unit.dot((wrist - elbow).unit)) * 180 / .pi
        #expect(bend < 20, "\(id): elbow bent \(Int(bend)) degrees")
    }

    /// The foot lock of the rope climb: the left foot stands on the right one, with the rope between them.
    @Test func ropeClimbLocksTheRope() throws {
        for shot in try shots("0680") {
            let r = try #require(shot.heads["toes.r"]), l = try #require(shot.heads["toes.l"])
            #expect(hypot(r.x - l.x, r.y - l.y) < 0.06, "\(shot.name): the ball of the left foot is over the right one")
            #expect(l.z - r.z > 0.04 && l.z - r.z < 0.1, "\(shot.name): \(Int((l.z - r.z) * 100)) cm apart")
        }
    }
}

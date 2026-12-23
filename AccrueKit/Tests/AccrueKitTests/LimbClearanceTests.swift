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

    /// The deepest arm of each held posture and each mistake picture of an exercise, in metres.
    private func arms(_ id: String) throws -> [(name: String, depth: Double)] {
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
            let turns: [String: M] = f.rotations.mapValues { M($0) }, heads: [String: V] = f.heads.mapValues { V($0) }
            let depth: Double = max(body.armInBody("r", turns, heads), body.armInBody("l", turns, heads))
            return (shot.name, depth)
        }
    }

    /// One exercise for each way to hold a weight, a bar or nothing that once put an arm in the body.
    @Test(arguments: [
        // Deadlift: Jefferson, kneeling and standing cable pull through, a bell or a plate in both hands.
        "0051", "3352", "7883", "4113", "0196", "2808", "3322", "3733",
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
}

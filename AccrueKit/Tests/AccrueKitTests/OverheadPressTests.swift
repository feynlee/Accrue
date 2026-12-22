import Foundation
import Testing
@testable import AccrueKit

/// What the shown overhead presses must keep: where the weight rests, how the arms finish, and
/// that nothing passes through the body, in every held posture and in the moves between them.
struct OverheadPressTests {
    typealias V = Body3D.V

    let body = Body3D(rig: try! BodyRig.bundled())
    let catalog = try! Catalog.bundled()

    private func plan(_ id: String) throws -> PropPlan {
        let ex = try #require(catalog.exercises.first { $0.id == id }, "\(id)")
        return PropPlan(guide: try #require(catalog.howTo(for: ex)), body: body)
    }

    private func at(_ f: BodyFrame, _ bone: String) throws -> V { V(try #require(f.heads[bone], "\(bone)")) }

    /// The frames of one loop as the app plays it, held postures and moves.
    private func movie(_ p: PropPlan, _ count: Int = 96) -> [(t: Double, body: BodyFrame, props: [PropPiece])] {
        let motion = KeyPoses(p.guide)
        return (0..<count).map { i in
            let t = Double(i) / Double(count)
            let (f, props) = p.frame(motion.pose(at: t), at: t)
            return (t, f, props)
        }
    }

    /// The held postures by name.
    private func held(_ p: PropPlan, _ phase: String) throws -> (body: BodyFrame, props: [PropPiece]) {
        let shots: [KeyPoses.Shot] = KeyPoses(p.guide).shots
        let found = shots.filter { $0.keyframe.phase == phase }.first
        let shot = try #require(found, "\(phase)")
        return p.frame(shot.pose, at: shot.start)
    }

    private func degrees(_ a: V, _ b: V) -> Double { acos(min(1, max(-1, a.unit.dot(b.unit)))) * 180 / .pi }

    @Test func aBandUnderTheFeetStaysOutsideTheBody() throws {
        for id in ["0698", "0997", "2996", "5204", "5205"] {
            let p = try plan(id)
            #expect(p.staging is BandPressStaging, "\(id)")
            for (t, f, props) in movie(p, id == "0698" ? 48 : 8) {
                let band = props.filter { $0.finish == .accent && $0.shape == .cylinder && $0.size[0] / 2 > 0.006 }
                try #require(band.count >= 2, "\(id) \(t)")
                for piece in band {
                    let c = V(piece.center), axis = Body3D.M(piece.rotation) * V(0, 0, 1) * (piece.size[2] / 2)
                    for s in ["r", "l"] {
                        let room = BandKit.room(c - axis, c + axis, BandPressStaging.front(body, f, s), skip: 0)
                        #expect(room > -0.002, "\(id) \(t): band \(-room) m into the body")
                    }
                }
                // It ends on the floor beside the foot, not in it.
                let low = band.map { min($0.center[2], $0.center[2] - abs((Body3D.M($0.rotation) * V(0, 0, 1)).z) * $0.size[2] / 2) }.min() ?? 1
                #expect(low > 0 && low < 0.02, "\(id) \(t): band ends at \(low)")
            }
        }
    }
}

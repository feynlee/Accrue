import Foundation
import Testing
@testable import AccrueKit

@Suite struct KeyPosesTests {
    /// Reach, pull, finish held, pull again on the way back, reach (the loop's end).
    static func keys() throws -> [Keyframe] {
        let json = """
        [{"t": 0, "phase": "Reach", "elbowFlex": 5, "note": "Arms long"},
         {"t": 0.25, "phase": "Pull", "elbowFlex": 70},
         {"t": 0.5, "phase": "Finish", "elbowFlex": 100}, {"t": 0.6, "elbowFlex": 100},
         {"t": 0.75, "phase": "Return", "elbowFlex": 70}, {"t": 1, "elbowFlex": 5}]
        """
        return try JSONDecoder().decode([Keyframe].self, from: Data(json.utf8))
    }

    @Test func aNoteIsNotAnAngle() throws {
        let k = try Self.keys()[0]
        #expect(k.note == "Arms long")
        #expect(k.pose.angles.keys.sorted() == ["elbowFlex"])
    }

    @Test func aHoldAndTheLoopsLastKeyframeAddNoPosture() throws {
        let k = KeyPoses(try Self.keys(), blend: 0)
        #expect(k.shots.map { $0.pose.angles["elbowFlex"] } == [5, 70, 100, 70])
        #expect(k.shots.map(\.start) == [0, 0.25, 0.5, 0.75])
    }

    @Test func withNoBlendEachPostureHoldsUntilTheNext() throws {
        let k = KeyPoses(try Self.keys(), blend: 0)
        for (t, flex) in [(0.0, 5.0), (0.24, 5), (0.25, 70), (0.49, 70), (0.5, 100), (0.74, 100), (0.75, 70), (1, 70)] {
            #expect(k.pose(at: t).angles["elbowFlex"] == flex, "t \(t)")
        }
    }

    @Test func aQuickMoveLeadsIntoEachPosture() throws {
        let k = KeyPoses(try Self.keys(), blend: 0.05)
        let mid = try #require(k.pose(at: 0.275).angles["elbowFlex"])
        #expect(mid > 5 && mid < 70)
        #expect(k.pose(at: 0.3).angles["elbowFlex"] == 70)
        // The first posture comes from the last, so the loop closes.
        let wrap = try #require(k.pose(at: 0.01).angles["elbowFlex"])
        #expect(wrap > 5 && wrap < 70)
    }

    @Test func theAppMovesInAQuarterSecond() throws {
        var g = try #require(CatalogTests.catalog.exercises.first { $0.id == "5609" }.flatMap { CatalogTests.catalog.howTo(for: $0) })
        g.seconds = 4
        #expect(abs(KeyPoses(g).blend - 0.0625) < 1e-9)
    }
}

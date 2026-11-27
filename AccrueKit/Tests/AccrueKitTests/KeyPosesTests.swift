import Foundation
import Testing
@testable import AccrueKit

@Suite struct KeyPosesTests {
    /// The face pull keyframes: reach, pull, end, end again (a hold), back to reach.
    static func keys() throws -> [Keyframe] {
        let json = """
        [{"t": 0, "phase": "Reach", "elbowFlex": 5}, {"t": 0.2, "phase": "Pull", "elbowFlex": 80},
         {"t": 0.3, "phase": "Rotate", "elbowFlex": 100}, {"t": 0.55, "phase": "Rotate", "elbowFlex": 100},
         {"t": 1, "phase": "Return", "elbowFlex": 5}]
        """
        return try JSONDecoder().decode([Keyframe].self, from: Data(json.utf8))
    }

    @Test func aHoldAndTheLoopsLastKeyframeAddNoPose() throws {
        let k = KeyPoses(try Self.keys())
        #expect(k.shots.map { $0.pose.angles["elbowFlex"] } == [5, 80, 100])
        #expect(abs(k.shots.reduce(0) { $0 + $1.share } - 1) < 1e-9)
    }

    @Test func backShowsTheMiddlePosesOnTheWayBack() throws {
        let k = KeyPoses(try Self.keys(), back: true)
        #expect(k.shots.map { $0.pose.angles["elbowFlex"] } == [5, 80, 100, 80])
        #expect(k.shots.map(\.phase) == ["Reach", "Pull", "Rotate", "Pull"])
    }

    @Test func withNoBlendThePoseCutsAndHolds() throws {
        let k = KeyPoses(try Self.keys(), back: true)
        // Four shots, a quarter of the loop each.
        for (t, flex) in [(0.0, 5.0), (0.24, 5), (0.25, 80), (0.49, 80), (0.5, 100), (0.74, 100), (0.75, 80), (1, 80)] {
            #expect(k.pose(at: t).angles["elbowFlex"] == flex)
        }
    }

    @Test func aBlendMovesQuicklyFromThePoseBefore() throws {
        let k = KeyPoses(try Self.keys(), back: true, blend: 0.05)
        let mid = try #require(k.pose(at: 0.275).angles["elbowFlex"])
        #expect(mid > 5 && mid < 80)
        #expect(k.pose(at: 0.3).angles["elbowFlex"] == 80)
        // The first shot comes from the last, so the loop closes.
        let wrap = try #require(k.pose(at: 0.01).angles["elbowFlex"])
        #expect(wrap > 5 && wrap < 80)
    }
}

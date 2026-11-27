import Foundation

/// Key-pose playback ("quick move"). The demo shows the checked postures of the loop and
/// holds each one. It moves to the next posture in a short, fixed time. It does not show
/// the poses between two postures, which are not checked.
///
/// Each posture holds from its keyframe's `t` until the next keyframe that differs from it.
/// A keyframe that repeats the one before it only makes the hold longer. A rep that comes
/// back through a middle posture lists that posture again on the way back.
public struct KeyPoses: Hashable, Sendable {
    /// One posture, and when in the loop (0...1) it starts.
    public struct Shot: Hashable, Sendable {
        public var start: Double
        public var keyframe: Keyframe
        public var pose: JointPose { keyframe.pose }
    }

    public var shots: [Shot]
    /// The part of the loop that a move from one posture to the next takes. With 0, the pose cuts.
    public var blend: Double

    /// The time a move takes in the app, in seconds.
    public static let moveSeconds = 0.25

    public init(_ keys: [Keyframe], blend: Double) {
        var shots: [Shot] = []
        for k in keys.sorted(by: { $0.t < $1.t }) {
            if let last = shots.last, last.pose == k.pose { continue }
            shots.append(Shot(start: min(max(k.t, 0), 1), keyframe: k))
        }
        // The last keyframe of a loop repeats the first: it only closes the loop.
        if shots.count > 1, let first = shots.first, let last = shots.last, last.pose == first.pose {
            shots.removeLast()
        }
        self.shots = shots
        self.blend = max(0, blend)
    }

    /// The postures of a guide, with the move time of the app for its loop length.
    public init(_ guide: HowToGuide) {
        self.init(guide.keyframes, blend: guide.seconds > 0 ? Self.moveSeconds / guide.seconds : 0)
    }

    /// The posture that shows at `t` (0...1), and how far the move into it has come (0...1).
    public func index(at t: Double) -> (shot: Int, into: Double) {
        guard !shots.isEmpty else { return (0, 1) }
        let t = min(max(t, 0), 1)
        var i = 0
        while i + 1 < shots.count && shots[i + 1].start <= t { i += 1 }
        // Before the first posture's start, the loop is still on the last one.
        if t < shots[0].start { i = shots.count - 1 }
        let start = t < shots[0].start ? shots[i].start - 1 : shots[i].start
        let end = i + 1 < shots.count ? shots[i + 1].start : shots[0].start + 1
        let move = min(blend, max(0, end - start) * 0.5)
        let into = move > 0 ? min(1, (t - start) / move) : 1
        return (i, into)
    }

    /// The pose at `t`: the posture, or the quick move into it from the one before.
    public func pose(at t: Double) -> JointPose {
        guard !shots.isEmpty else { return JointPose() }
        let (i, into) = index(at: t)
        guard into < 1 else { return shots[i].pose }
        let before = shots[(i + shots.count - 1) % shots.count].pose
        let f = into * into * (3 - 2 * into)
        return Figure.blend(before, shots[i].pose, f)
    }
}

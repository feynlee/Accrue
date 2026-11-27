import Foundation

/// Key-pose playback. The demo shows a few checked poses of the rep (for example start, middle
/// and end) and jumps from one to the next. It does not move through the whole path, so a pose
/// between two keyframes never shows.
public struct KeyPoses: Hashable, Sendable {
    /// One pose in the order the demo shows it, and its share of the loop.
    public struct Shot: Hashable, Sendable {
        public var pose: JointPose
        public var phase: String?
        public var share: Double
    }

    public var shots: [Shot]
    /// The part of the loop that a change from one pose to the next takes. With 0, the pose cuts.
    public var blend: Double

    /// The distinct poses of the keyframes, in order. A keyframe that repeats the one before it
    /// is a hold, so it adds to that pose's share. The last keyframe of a loop repeats the first,
    /// so it is dropped. With `back`, the poses between the first and the last also show on
    /// the way back (start, middle, end, middle).
    public init(_ keys: [Keyframe], back: Bool = false, blend: Double = 0) {
        var shots: [Shot] = []
        var times: [Double] = []
        for k in keys.sorted(by: { $0.t < $1.t }) {
            if let last = shots.last, last.pose == k.pose { continue }
            shots.append(Shot(pose: k.pose, phase: k.phase, share: 1))
            times.append(k.t)
        }
        if shots.count > 1, shots.first?.pose == shots.last?.pose { shots.removeLast() }
        if back, shots.count > 2 {
            shots += shots[1..<(shots.count - 1)].reversed()
        }
        let total = shots.reduce(0) { $0 + $1.share }
        for i in shots.indices { shots[i].share /= max(1e-9, total) }
        self.shots = shots
        self.blend = max(0, blend)
    }

    /// The shot that shows at `t` (0...1), and how far the change into it has come (0...1).
    public func index(at t: Double) -> (shot: Int, into: Double) {
        guard !shots.isEmpty else { return (0, 1) }
        let t = min(max(t, 0), 1)
        var start = 0.0
        for (i, s) in shots.enumerated() {
            if t < start + s.share || i == shots.count - 1 {
                let into = blend > 0 ? min(1, (t - start) / min(blend, s.share)) : 1
                return (i, into)
            }
            start += s.share
        }
        return (shots.count - 1, 1)
    }

    /// The pose at `t`. The pose holds for its share of the loop. When `blend` is more than 0,
    /// the start of each share moves quickly from the pose before.
    public func pose(at t: Double) -> JointPose {
        guard !shots.isEmpty else { return JointPose() }
        let (i, into) = index(at: t)
        guard into < 1 else { return shots[i].pose }
        let before = shots[(i + shots.count - 1) % shots.count].pose
        let f = into * into * (3 - 2 * into)
        return Figure.blend(before, shots[i].pose, f)
    }
}

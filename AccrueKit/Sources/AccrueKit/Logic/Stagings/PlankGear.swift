import Foundation

/// The equipment of the planks that a push-up does not have.
extension PlankLineStaging {
    /// Equipment that never moves.
    func own(_ first: JointPose) -> [PropPiece] {
        let r = elbow("r", first), l = elbow("l", first)
        let middle = (r.at + l.at) * 0.5 + r.along * (fore * 0.55)
        var p: [PropPiece] = []
        for extra in extras {
            switch extra {
            case .platform(let high):
                // A vibration plate: a base, a rubber top and a post with a panel in front of the head.
                let c = V(0, middle.y, 0)
                p.append(Plan.box(c + V(0, 0, (high - 0.03) / 2), (0.7, 0.62, high - 0.03), .dark))
                p.append(Plan.box(c + V(0, 0, high - 0.015), (0.66, 0.58, 0.03), .rubber))
            case .foreBall(let radius):
                p.append(Plan.ball(V(0, middle.y, radius), radius, .accent))
            case .foreWall:
                p.append(Plan.box(V(0, wallY - 0.05, 1.1), (1.9, 0.1, 2.2), .pad))
            case .pullBand:
                let y = shoulderRef.y - Self.postAhead
                p.append(Plan.box(V(0, y - 0.03, 0.55), (0.06, 0.06, 1.1), .metal))
                p.append(Plan.box(V(0, y - 0.03, 0.01), (0.5, 0.4, 0.02), .dark))
                p.append(Plan.ball(V(0, y + 0.005, Self.postHeight), 0.02, .metal))
            case .footStraps(let post):
                let y = 0.02
                p += [Plan.rod(V(-0.6, y, Self.beam), V(post + 0.03, y, Self.beam), 0.03, .metal),
                      Plan.box(V(post, y, Self.beam / 2), (0.08, 0.08, Self.beam), .metal),
                      Plan.box(V(post, y, 0.02), (0.1, 1.0, 0.04), .metal)]
            case .passDumbbell, .passKettlebell, .footLoop, .kneeLoop:
                break
            }
        }
        return p
    }

    /// Equipment that moves with the body.
    func moving(_ pose: JointPose, _ g: [String: M], _ h: [String: V]) -> [PropPiece] {
        var p: [PropPiece] = []
        for extra in extras {
            switch extra {
            case .footStraps:
                for s in ["r", "l"] {
                    let m = s == "r" ? 1.0 : -1.0
                    if share(pose, "footUp", s) > 0.5 { continue }
                    guard let ankle = h["foot.\(s)"], let ball = h["toes.\(s)"], let turn = g["foot.\(s)"] else { continue }
                    p += Self.cradle(mix(ankle, ball, 0.5), turn, V(-m * 0.1, 0.02, Self.beam))
                }
            case .passDumbbell:
                p += PushUpStaging.dumbbell(load(pose), along: V(0, 1, 0))
            case .passKettlebell:
                p += Plan.kettlebell(handle: load(pose), across: V(0, 1, 0), half: 0.075, toward: V(0, 0, -1))
            case .footLoop:
                p += BandKit.pieces(footLoop(g, h))
            case .kneeLoop:
                let loop = body.thighLoop(g, h)
                if let first = loop.first { p += BandKit.pieces(loop + [first]) }
            case .pullBand:
                for s in ["r", "l"] where share(pose, "free", s) > 0.5 {
                    guard let grip = inner.grips[s], let wrist = h["hand.\(s)"], let hand = g["hand.\(s)"] else { continue }
                    let at = wrist + hand * grip.centre, axis = (hand * grip.across).unit
                    p.append(Plan.rod(at - axis * 0.06, at + axis * 0.06, PushUpStaging.gripRadius, .dark))
                    let tie = V(0, shoulderRef.y - Self.postAhead + 0.01, Self.postHeight)
                    let away = at + (tie - at).unit * 0.13
                    for m in [-1.0, 1.0] { p.append(Plan.rod(at + axis * (m * 0.06), away, 0.005, .dark)) }
                    p += BandKit.pieces([away, tie])
                }
            case .platform, .foreBall, .foreWall:
                break
            }
        }
        return p
    }

    /// A foot in the cradle of a strap: a loop round the middle of the foot, and the strap up to the beam.
    static func cradle(_ at: V, _ turn: M, _ anchor: V) -> [PropPiece] {
        let side = turn * V(1, 0, 0), up = turn * V(0, 0.55, 1), top = at + (anchor - at).unit * 0.2
        let corners = [at + side * 0.055 + up * 0.05, at + side * 0.055 - up * 0.05,
                       at - side * 0.055 - up * 0.05, at - side * 0.055 + up * 0.05]
        var p: [PropPiece] = []
        for (i, a) in corners.enumerated() { p.append(Plan.rod(a, corners[(i + 1) % 4], 0.009, .dark)) }
        for a in [mix(corners[0], corners[1], 0.5), mix(corners[2], corners[3], 0.5)] { p.append(Plan.rod(a, top, 0.006, .accent)) }
        p.append(Plan.ball(top, 0.012, .metal))
        p.append(Plan.rod(top, anchor, 0.008, .accent))
        return p
    }

    /// A loop band round the middle of both feet.
    func footLoop(_ g: [String: M], _ h: [String: V]) -> [V] {
        func round(_ s: String) -> [V] {
            let m = s == "r" ? 1.0 : -1.0
            guard let ankle = h["foot.\(s)"], let ball = h["toes.\(s)"], let turn = g["foot.\(s)"] else { return [] }
            let at = mix(ankle, ball, 0.55), side = turn * V(-m, 0, 0), up = (turn * V(0, -0.45, 1)).unit
            return [at + up * 0.045 + side * 0.01, at + up * 0.03 + side * 0.048, at - up * 0.03 + side * 0.052, at - up * 0.045 + side * 0.01]
        }
        let r = round("r"), l = round("l")
        guard let first = r.first else { return [] }
        return r + l.reversed() + [first]
    }
}

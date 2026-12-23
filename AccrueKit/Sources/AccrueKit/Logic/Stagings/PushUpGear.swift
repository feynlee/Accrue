import Foundation

/// The equipment of the push-ups: what the hands and the feet rest on, and what the body carries.
extension PushUpStaging {
    static let ballRadius = 0.12, footBallRadius = 0.275, handBallRadius = 0.3
    static let handleHeight = 0.12, dumbbellHeight = 0.075, bellHeight = 0.245, lowBarHeight = 0.3, strapHeight = 0.12
    static let barHeight = 0.85, chairHeight = 0.45
    /// How far the straps lean forward from the hands to the beam, and out to the side (metres).
    static let strapLean = 0.32, strapOut = 0.2

    /// Equipment that never moves.
    func gearFixed(_ first: JointPose) -> [PropPiece] {
        let r = spot("r", first), l = spot("l", first)
        let middle = (r.target + l.target) * 0.5
        // The wrist is behind the middle of the palm.
        let palmY = middle.y - 0.05
        var p: [PropPiece] = []
        for gear in setup.gear {
            switch gear {
            case .handBench:
                p += BenchDipStaging.bench(front: palmY - Self.benchDepth / 2)
            case .handBox:
                p.append(Plan.box(V(0, palmY - 0.03, Self.benchTop / 2), (0.75, 0.4, Self.benchTop), .wood))
            case .footBench:
                p += BenchDipStaging.bench(front: -0.12)
            case .chair:
                p += Self.chair(seatEdge: palmY + 0.12)
            case .wall:
                p.append(Plan.box(V(0, wallY - 0.05, 1.1), (1.9, 0.1, 2.2), .pad))
            case .heelWall:
                p.append(Plan.box(V(0, wallY - 0.05, 1.2), (1.5, 0.1, 2.4), .pad))
            case .bar, .smithBar:
                p += Self.fixedBar(middle, smith: gear == .smithBar)
            case .ball(let radius):
                let c = r.at - r.normal * radius
                p.append(Plan.ball(V(c.x, c.y, radius), radius, radius > 0.2 ? .accent : .rubber))
            case .footBall(let radius):
                p.append(Plan.ball(V(0, 0.02, radius), radius, .accent))
            case .dome:
                let a = PlainStance.domeBase, c = V(0, palmY + 0.02, 0)
                p.append(Plan.ball(c, a, .accent, squash: PlainStance.domeHeight / a))
                p.append(Plan.disc(c + V(0, 0, 0.015), axis: V(0, 0, 1), radius: a + 0.01, thickness: 0.03, .dark))
            case .handles:
                for one in [r, l] { p += Self.handle(one.at, along: Self.gripAxis(one)) }
            case .kettlebells:
                for one in [r, l] {
                    p += Plan.kettlebell(handle: one.at, across: Self.gripAxis(one), half: 0.075, toward: V(0, 0, -1))
                }
            case .lowBars:
                for one in [r, l] {
                    let a = one.at - V(0, 0.35, 0), b = one.at + V(0, 0.35, 0)
                    p.append(Plan.rod(a, b, Self.gripRadius, .metal))
                    for end in [a + V(0, 0.06, 0), b - V(0, 0.06, 0)] {
                        p.append(Plan.rod(V(end.x, end.y, 0.02), end, 0.015, .metal))
                        p.append(Plan.box(V(end.x, end.y, 0.01), (0.3, 0.05, 0.02), .dark))
                    }
                }
            case .sideBenches:
                for one in [r, l] {
                    let x = one.target.x + (one.target.x < 0 ? -0.06 : 0.06)
                    p.append(Plan.box(V(x, one.target.y + 0.12, setup.handHeight - 0.04), (0.28, 0.6, 0.08), .pad))
                    for y in [-0.1, 0.34] {
                        p.append(Plan.box(V(x, one.target.y + y, (setup.handHeight - 0.08) / 2), (0.22, 0.05, setup.handHeight - 0.08), .metal))
                    }
                }
            case .straps, .rings:
                p += straps([r, l], rings: gear == .rings)
            case .dumbbells, .band, .plate, .vest, .rollingBall:
                break
            }
        }
        return p
    }

    /// The line of a closed hand's grip.
    static func gripAxis(_ spot: Spot) -> V { spot.hand == .across ? V(1, 0, 0) : V(0, 1, 0) }

    static func dumbbell(_ c: V, along a: V) -> [PropPiece] {
        [Plan.rod(c - a * 0.065, c + a * 0.065, gripRadius, .metal)] + [-1.0, 1.0].map { (m: Double) -> PropPiece in
            Plan.disc(c + a * (m * 0.115), axis: a, radius: dumbbellHeight, thickness: 0.1, .dark)
        }
    }

    /// A push-up handle: a round grip on two feet.
    static func handle(_ at: V, along a: V) -> [PropPiece] {
        let side = a.cross(V(0, 0, 1))
        var p = [Plan.rod(at - a * 0.075, at + a * 0.075, gripRadius, .dark)]
        for m in [-1.0, 1.0] {
            let end = at + a * (m * 0.075)
            p.append(Plan.ball(end, gripRadius, .dark))
            p.append(Plan.rod(end, V(end.x, end.y, 0.012), 0.012, .metal))
            p.append(Plan.box(V(end.x, end.y, 0.01), (0.14, 0.04, 0.02), x: side, .dark))
        }
        return p
    }

    /// A chair whose back is against a wall. The hands are on the front half of its seat.
    static func chair(seatEdge: Double) -> [PropPiece] {
        let top = chairHeight, far = seatEdge - 0.42
        var p = [Plan.box(V(0, seatEdge - 0.21, top - 0.02), (0.46, 0.42, 0.04), .wood)]
        for x in [-0.2, 0.2] {
            p.append(Plan.box(V(x, seatEdge - 0.03, (top - 0.04) / 2), (0.04, 0.04, top - 0.04), .wood))
            p.append(Plan.box(V(x, far + 0.02, 0.45), (0.04, 0.04, 0.9), .wood))
        }
        p.append(Plan.box(V(0, far + 0.02, 0.76), (0.38, 0.03, 0.22), .wood))
        p.append(Plan.box(V(0, far - 0.05, 0.9), (1.5, 0.1, 1.8), .pad))
        return p
    }

    /// A bar in a rack or in a Smith machine. It does not move.
    static func fixedBar(_ at: V, smith: Bool) -> [PropPiece] {
        let y = at.y, z = at.z
        var p = [Plan.rod(V(-1.0, y, z), V(1.0, y, z), gripRadius, .metal)]
        for x in [-0.82, 0.82] {
            if smith {
                p.append(Plan.rod(V(x, y, 0), V(x, y, 2.1), 0.025, .metal))
                p.append(Plan.box(V(x, y, z), (0.07, 0.09, 0.09), .dark))
            } else {
                p.append(Plan.box(V(x, y - 0.05, 0.75), (0.06, 0.06, 1.5), .metal))
                p.append(Plan.box(V(x, y - 0.005, z - 0.03), (0.05, 0.09, 0.03), .dark))
            }
            p.append(Plan.box(V(x, y - 0.05, 0.025), (0.08, 1.0, 0.05), .metal))
        }
        if smith { p.append(Plan.rod(V(-0.85, y, 2.1), V(0.85, y, 2.1), 0.03, .metal)) }
        return p
    }

    /// Two straps from a beam. They lean forward and out, so they stay clear of the arms.
    func straps(_ spots: [Spot], rings: Bool) -> [PropPiece] {
        guard let first = spots.first else { return [] }
        let y = first.at.y - Self.strapLean
        var p = [Plan.rod(V(-0.95, y, Self.beam), V(0.95, y, Self.beam), 0.025, .metal)]
        for x in [-0.92, 0.92] {
            p.append(Plan.box(V(x, y, Self.beam / 2), (0.06, 0.06, Self.beam), .metal))
            p.append(Plan.box(V(x, y, 0.02), (0.08, 1.0, 0.04), .metal))
        }
        for one in spots {
            let m = one.at.x < 0 ? -1.0 : 1.0
            let anchor = V(one.at.x + m * Self.strapOut, y, Self.beam)
            let up = (anchor - one.at).unit, axis = Self.gripAxis(one)
            if rings {
                let radius = 0.104
                let centre = one.at + up * radius
                p += Plan.ring(centre, axis: axis.cross(up), radius: radius, .wood)
                p.append(Plan.rod(one.at + up * (2 * radius), anchor, 0.009, .dark))
            } else {
                let top = one.at + up * 0.22
                let a = one.at - axis * 0.07, b = one.at + axis * 0.07
                p.append(Plan.rod(a, b, Self.gripRadius, .dark))
                for end in [a, b] {
                    p.append(Plan.ball(end, 0.018, .dark))
                    p.append(Plan.rod(end, top, 0.006, .accent))
                }
                p.append(Plan.ball(top, 0.012, .metal))
                p.append(Plan.rod(top, anchor, 0.008, .accent))
            }
        }
        return p
    }

    // MARK: Equipment that moves with the body

    func moving(_ pose: JointPose, _ g: [String: M], _ h: [String: V]) -> [PropPiece] {
        guard let chest = h["thorax"], let turn = g["thorax"] else { return [] }
        var p: [PropPiece] = []
        for gear in setup.gear {
            switch gear {
            case .plate:
                // On the upper back, between the shoulder blades.
                p.append(Plan.disc(chest + turn * V(0, 0.112, 0.13), axis: turn * V(0, 1, 0), radius: 0.19, thickness: 0.035, .plate))
            case .vest:
                let side = turn * V(1, 0, 0), out = turn * V(0, 1, 0)
                p.append(Plan.box(chest + turn * V(0, 0.115, 0.1), (0.3, 0.34, 0.045), x: side, z: out, .dark))
                p.append(Plan.box(chest + turn * V(0, -0.118, 0.06), (0.28, 0.3, 0.045), x: side, z: turn * V(0, -1, 0.12), .dark))
                for m in [-1.0, 1.0] {
                    let over = chest + turn * V(m * 0.1, 0.03, 0.322)
                    p.append(Plan.rod(chest + turn * V(m * 0.1, 0.115, 0.26), over, 0.018, .dark))
                    p.append(Plan.rod(over, chest + turn * V(m * 0.1, -0.12, 0.2), 0.018, .dark))
                    p.append(Plan.rod(chest + turn * V(m * 0.14, 0.11, 0.0), chest + turn * V(m * 0.13, -0.11, 0.0), 0.02, .dark))
                }
            case .dumbbells:
                for s in ["r", "l"] {
                    let one = spot(s, pose)
                    if value(pose, "free", s, 0) < 0.001 {
                        p += Self.dumbbell(one.at, along: Self.gripAxis(one))
                    } else if let hold = grips[s], let wrist = h["hand.\(s)"], let hand = g["hand.\(s)"] {
                        p += Self.dumbbell(wrist + hand * hold.centre, along: (hand * hold.across).unit)
                    }
                }
            case .rollingBall(let radius):
                let y = (spot("r", pose).at.y + spot("l", pose).at.y) / 2
                p.append(Plan.ball(V((pose.angles["ballX"] ?? 0) / 100, y + 0.02, radius), radius, .rubber))
            case .band:
                p += band(g, h, chest, turn)
            default:
                break
            }
        }
        return p
    }

    /// A band from palm to palm over the backs of the upper arms and across the upper back.
    func band(_ g: [String: M], _ h: [String: V], _ chest: V, _ turn: M) -> [PropPiece] {
        var way: [V] = []
        func half(_ s: String) -> [V] {
            let m = s == "r" ? 1.0 : -1.0
            guard let shoulder = h["humerus.\(s)"], let elbow = h["ulna.\(s)"], let wrist = h["hand.\(s)"], let knuckle = h["f3a.\(s)"] else { return [] }
            let palm = mix(wrist, knuckle, 0.55) + V(-m * 0.045, 0, 0)
            let start = V(palm.x, palm.y, max(0.008, palm.z - 0.02))
            let behind = turn * V(0, 1, 0), aside = turn * V(-m, 0, 0)
            let end = shoulder + behind * 0.075 + aside * -0.02 + turn * V(0, 0, -0.045)
            let rods = [BulkRod(a: wrist, b: elbow, ra: 0.03, rb: 0.047), BulkRod(a: elbow, b: shoulder, ra: 0.05, rb: 0.06)]
            return BandKit.route(from: start, to: end, round: rods, out: aside + behind)
        }
        let r = half("r"), l = half("l")
        guard !r.isEmpty, !l.isEmpty else { return [] }
        way += r
        for x in [-0.09, 0.0, 0.09] { way.append(chest + turn * V(x, x == 0 ? 0.118 : 0.122, 0.17)) }
        way += l.reversed()
        return BandKit.pieces(way) + [r[0], l[0]].map { Plan.ball($0, BandKit.radius, .accent) }
    }
}

import Foundation

extension TricepsStaging {
    /// A cable station that faces the body: the wheel, and the stack behind it.
    struct Station: Sendable {
        let wheel: V
        let pieces: [PropPiece]
        private let turn: M, base: V, column: Double, toward: V
        /// The cable's length outside the station where the stack rests.
        var slack = 0.0

        static let top = 2.2

        init(wheel: V, toward: V) {
            self.wheel = wheel
            let way = toward.flat.length > 1e-6 ? toward.flat.unit : V(0, 1, 0)
            self.toward = way
            turn = M.z(atan2(-way.x, way.y) * 180 / .pi)
            base = wheel.flat
            let made = CableKit.mastStation(pulley: V(0, 0, wheel.z), top: Self.top)
            column = made.column
            pieces = CableKit.moved(made.pieces, turn: turn, by: base)
        }

        /// The cable from the wheel to `end`, and the plates it holds up.
        func cable(to end: V) -> [PropPiece] {
            let rim = CableKit.rim(wheel, axis: turn * V(1, 0, 0), from: end, side: toward + V(0, 0, -0.3))
            let plates = liftedPlates(y: column, height: Self.top, travel: max(0, (end - wheel).length - slack))
            return [Plan.rod(end, rim, CableKit.cable, .cable)] + CableKit.moved(plates, turn: turn, by: base)
        }
    }

    /// The equipment that is only in this family's pictures.
    enum Gear {
        static let vHand = 0.11, vLength = 0.2
        /// A 0.5 litre bottle: its radius, and its height without the cap.
        static let bottle = (radius: 0.032, height: 0.2)
        /// The heavy dumbbell that both hands hold by one end.
        static let heavy = (head: 0.06, thick: 0.075, apart: 0.105)
        /// A 10 kg plate held by its rim.
        static let disc = (radius: 0.15, thick: 0.03)

        /// Half the distance between two fists side by side on a bottle.
        static let bottleHalf = 0.046
        /// Half the distance between the hands on the lower edge of a plate, the bend of the fingers on its
        /// back, and the size of the grip that puts the thumb on its front.
        static let plateHalf = 0.075, plateCurl: [Double] = [3, 5, 4], plateThumb = 0.02

        /// Half the distance between the palms on a weight that both hands hold.
        static func claspHalf(_ load: Load) -> Double {
            switch load {
            case .oneKettlebell: return KettlebellHold.ball
            default: return 0.04
            }
        }

        /// How the fingers bend round it.
        static func claspCurl(_ load: Load) -> [Double] {
            switch load {
            case .oneKettlebell: return [20, 22, 14]
            default: return [12, 18, 12]
            }
        }

        static func shortBar(_ mid: V, half: Double) -> [PropPiece] {
            let left = V(1, 0, 0)
            return [Plan.rod(mid - left * half, mid + left * half, 0.013, .metal)]
                + [-1.0, 1.0].map { Plan.ball(mid + left * ($0 * half), 0.013, .metal) }
        }

        static func shortEZ(_ bar: FreeWeightEZStaging.Bar) -> [PropPiece] {
            typealias EZ = FreeWeightEZStaging
            var out: [PropPiece] = []
            for side in [-1.0, 1.0] {
                for (a, b) in zip(EZ.bends, EZ.bends.dropFirst()) {
                    out.append(Plan.rod(bar.point(side * a.along), bar.point(side * b.along), EZ.radius, .metal))
                    out.append(Plan.ball(bar.point(side * b.along), EZ.radius, .metal))
                }
                out.append(Plan.rod(bar.point(side * 0.235), bar.point(side * 0.3), EZ.radius, .metal))
                out.append(Plan.ball(bar.point(side * 0.3), EZ.radius, .metal))
            }
            return out
        }

        /// Where the two arms of the V bar meet.
        static func apex(_ mid: V, _ across: [String: V]) -> V {
            mid - ((across["r"] ?? V(0, 0, 0)) + (across["l"] ?? V(0, 0, 0))) * 0.5 * vHand
        }

        /// The V bar: each hand on an arm that slopes down from the middle.
        static func vBar(mid: V, eye: V, across: [String: V]) -> [PropPiece] {
            guard let r = across["r"], let l = across["l"] else { return [] }
            let apex = apex(mid, across)
            var p: [PropPiece] = [Plan.ball(apex, 0.012, .metal)]
            for way in [r, l] {
                p.append(Plan.rod(apex, apex + way * vLength, 0.012, .metal))
                p.append(Plan.rod(apex + way * 0.045, apex + way * vLength, 0.015, .dark))
                p.append(Plan.ball(apex + way * vLength, 0.015, .dark))
            }
            return p + CableKit.swivel(from: apex, eye: eye)
        }

        static func stirrup(_ fist: V, _ line: V, eye: V) -> [PropPiece] {
            let a = fist - line * 0.065, b = fist + line * 0.065
            var p = [Plan.rod(a, b, 0.015, .dark), Plan.ball(eye, 0.012, .metal)]
            for end in [a, b] { p += [Plan.rod(end, eye, 0.005, .metal), Plan.ball(end, 0.008, .metal)] }
            return p
        }

        /// One end of a rope in one hand, the other end hanging free from the swivel.
        static func oneRope(_ fist: V, _ line: V, eye: V) -> [PropPiece] {
            let edge = fist - line * CableKit.fist, end = fist + line * (CableKit.fist + 0.02), rope = CableKit.rope
            let free = eye + V(0.03, 0.02, -0.24)
            return [Plan.ball(eye, 0.016, .metal), Plan.rod(eye, edge, rope, .dark), Plan.ball(edge, rope, .dark),
                    Plan.rod(edge, end, rope, .dark), Plan.ball(end + line * 0.012, 0.024, .rubber),
                    Plan.rod(eye, free, rope, .dark), Plan.ball(free, 0.024, .rubber)]
        }

        /// A bottle with its cap toward `axis`.
        static func bottle(_ mid: V, axis: V) -> [PropPiece] {
            let a = axis.unit, half = bottle.height / 2
            return [Plan.disc(mid, axis: a, radius: bottle.radius, thickness: bottle.height, .accent),
                    Plan.disc(mid + a * (half + 0.012), axis: a, radius: 0.018, thickness: 0.024, .accent),
                    Plan.disc(mid + a * (half + 0.032), axis: a, radius: 0.016, thickness: 0.018, .rubber)]
        }

        /// The weight between both hands: `mid` is midway between the palms.
        static func held(_ load: Load, _ mid: V, fore: V, fold: V) -> [PropPiece] {
            let side = V(1, 0, 0), up = V(0, 0, 1)
            switch load {
            case .oneDumbbell:
                // It hangs by its upper head, which lies on both palms.
                let top = mid + up * (heavy.thick / 2 + 0.03) + V(0, 0.03, 0), low = top - up * (2 * heavy.apart)
                return [Plan.rod(low, top, 0.017, .metal)]
                    + [top, low].map { Plan.disc($0, axis: up, radius: heavy.head, thickness: heavy.thick, .dark) }
            case .plate:
                // Its lower edge is between the fingers and the thumbs.
                let deep = (disc.radius * disc.radius - plateHalf * plateHalf).squareRoot()
                let centre = mid + fore * deep - fold * (disc.thick / 2 + 0.001)
                return [Plan.disc(centre, axis: fold, radius: disc.radius, thickness: disc.thick, .plate),
                        Plan.disc(centre, axis: fold, radius: 0.026, thickness: disc.thick + 0.004, .metal)]
            case .oneBottle: return bottle(mid, axis: side)
            case .oneKettlebell:
                // Held by the sides of its ball, the handle beyond the hands.
                let a = mid - side * 0.055 + fore * 0.15, b = mid + side * 0.055 + fore * 0.15
                return [Plan.ball(mid, KettlebellHold.ball, .dark), Plan.rod(a, b, 0.0165, .dark), Plan.ball(a, 0.0165, .dark),
                        Plan.ball(b, 0.0165, .dark), Plan.rod(a, mid - side * 0.05 + fore * 0.06, 0.0165, .dark),
                        Plan.rod(b, mid + side * 0.05 + fore * 0.06, 0.0165, .dark)]
            default: return []
            }
        }

        /// How far the ring of a band's handle stays from the middle of the forearm.
        static let ringClear = 0.05

        /// A band's handle in the hand and the band to its tie, round the body on the side `away`.
        /// Where the band pulls back along the forearm, its ring goes past the wrist on that side.
        static func band(_ fist: V, _ line: V, tie: V, elbow: V, wrist: V, rods: [BulkRod], away: V) -> [PropPiece] {
            var way = tie - fist
            way = way - line * way.dot(line)
            var eye = fist + way.unit * 0.11
            let fore = (elbow - wrist).unit, along = (eye - wrist).dot(fore)
            if along > -0.02 {
                let off = eye - (wrist + fore * along), across = away - fore * away.dot(fore)
                let side = across.length > 0.3 ? across.unit : off.unit
                if off.length < ringClear { eye = eye + side * (ringClear - off.dot(side)) }
            }
            let a = fist - line * 0.06, b = fist + line * 0.06
            return [Plan.rod(a, b, 0.016, .dark), Plan.rod(a, eye, 0.005, .accent), Plan.rod(b, eye, 0.005, .accent),
                    Plan.ball(eye, 0.009, .metal)] + BandKit.pieces(BandKit.route(from: eye, to: tie, round: rods, out: away))
        }

        /// The post that a band is tied to.
        static func post(_ ties: [String: V], from shoulders: V) -> [PropPiece] {
            guard let any = ties.values.first else { return [] }
            return BandKit.posts(ties, forward: V(0, any.y > shoulders.y ? -1 : 1, 0), side: V(1, 0, 0))
        }

        /// Half the width of the lever machine's moving arm.
        static let leverHalf = 0.34

        /// The bar of a lever machine with its two arms and the plates. They turn together about the
        /// axle, and the plates go up as the arms straighten: they are beyond the axle where the bar is
        /// pushed down (`down`), and on the bar's own side where it is pushed up.
        static func lever(_ bar: V, axle: V, down: Bool) -> [PropPiece] {
            let side = V(1, 0, 0), way = (bar - axle).unit
            var p = [Plan.rod(bar - side * leverHalf, bar + side * leverHalf, 0.015, .dark)]
            for m in [-1.0, 1.0] {
                let hinge = axle + side * (m * leverHalf), end = bar + side * (m * leverHalf), peg = hinge + way * (down ? -0.22 : 0.2)
                p += [Plan.rod(hinge, end, 0.018, .metal), Plan.ball(end, 0.02, .metal), Plan.rod(hinge, peg, 0.018, .metal),
                      Plan.rod(hinge, hinge + side * (m * 0.08), 0.022, .metal),
                      Plan.disc(peg + side * (m * 0.045), axis: side, radius: 0.11, thickness: 0.05, .plate)]
            }
            return p
        }

        /// A pad under the lower half of each upper arm, on a post between the knees, in front of the belly.
        static func armPads(_ h: [String: V]) -> [PropPiece] {
            var p: [PropPiece] = [], mid = V(0, 0, 0)
            for s in ["r", "l"] {
                guard let shoulder = h["humerus.\(s)"], let elbow = h["ulna.\(s)"] else { return [] }
                let along = (elbow - shoulder).unit, under = (V(0, 0, -1) + along * along.z).unit
                let pad = mix(shoulder, elbow, 0.88) + under * 0.1 + V(s == "r" ? -0.02 : 0.02, 0, 0), beam = elbow + along * 0.02 + under * 0.17 + V(0, -0.08, 0)
                p.append(Plan.box(pad, (0.12, 0.12, 0.05), z: under, .pad))
                p.append(Plan.rod(pad + along * 0.03 + under * 0.03, beam, 0.015, .metal))
                mid = mid + beam * 0.5
            }
            mid.x = 0
            return p + [Plan.rod(mid - V(0.2, 0, 0), mid + V(0.2, 0, 0), 0.02, .metal), Plan.rod(mid, V(0, mid.y - 0.06, 0.04), 0.025, .metal)]
        }

        /// The two posts that carry the axle, outside the plates, and their feet.
        static func leverFrame(_ axle: V) -> [PropPiece] {
            var p: [PropPiece] = []
            for m in [-1.0, 1.0] {
                let x = m * (leverHalf + 0.11)
                p.append(Plan.box(V(x, axle.y, (axle.z + 0.04) / 2), (0.05, 0.06, axle.z + 0.04), .metal))
                p.append(Plan.box(V(x, axle.y + 0.1, 0.02), (0.06, 1.0, 0.04), .metal))
            }
            p.append(Plan.box(V(0, axle.y + 0.55, 0.02), (2 * leverHalf + 0.28, 0.06, 0.04), .metal))
            return p
        }

        /// Where the elbows of the correct posture rest on the plate of an arm blaster: the left elbow and the way
        /// up its upper arm, from the joint of the rib cage in the rib cage's own axes.
        struct BlasterRest: Sendable { var elbow, up: V }

        static func blasterRest(_ g: [String: M], _ h: [String: V]) -> BlasterRest? {
            guard let elbow = h["ulna.l"], let shoulder = h["humerus.l"], let chest = h["thorax"], let turn = g["thorax"] else { return nil }
            let up: V = turn.t * (shoulder - elbow)
            return BlasterRest(elbow: turn.t * (elbow - chest), up: V(0, up.y, up.z).unit)
        }

        /// An arm blaster: a curved plate across the belly that hangs from the neck. Each end lies behind an elbow,
        /// along the upper arm, which presses back on it. It stays on the trunk when a mistake takes the elbows off it.
        static func blaster(_ body: Body3D, _ g: [String: M], _ h: [String: V], at place: BlasterRest) -> [PropPiece] {
            guard let chest = h["thorax"], let turn = g["thorax"], let rest = body.head["thorax"] else { return [] }
            // The body's own places, carried by the rib cage.
            func at(_ x: Double, _ y: Double, _ z: Double) -> V { chest + turn * (V(x, y, z) - rest) }
            let up: V = turn * V(0, 0, 1), arm: V = turn * place.up
            let back: V = (V(0, 1, 0) - place.up * place.up.y).unit
            // The middle of the end's surface: just above the elbow, as far behind the bone as the arm is thick.
            let end: V = place.elbow + place.up * 0.01 + back * 0.062 + rest
            let front = -0.135, z = end.z - 0.01, half = 0.0375
            var p: [PropPiece] = [Plan.box(at(0, front, z), (0.13, 0.008, 2 * half), z: up, .metal)]
            for m in [-1.0, 1.0] {
                let inner = m * (end.x - 0.04), outer = m * (end.x + 0.08)
                p.append(Plan.box(at((inner + outer) / 2, end.y, end.z), (0.12, 0.008, 2 * half), x: turn * V(1, 0, 0), z: arm, .metal))
                // Between them the plate bends and twists in small steps.
                let a: V = at(m * 0.064, front, z), b: V = at(inner, end.y, end.z), steps = 5
                for i in 0..<steps {
                    let from: V = mix(a, b, Double(i) / Double(steps)), to: V = mix(a, b, Double(i + 1) / Double(steps))
                    let tilt: V = mix(up, arm, (Double(i) + 0.5) / Double(steps)).unit
                    p.append(Plan.box((from + to) * 0.5, ((to - from).length + 0.003, 0.008, 2 * half), x: (to - from).unit, z: tilt, .metal))
                }
            }
            // The strap goes up the chest and round the back of the neck.
            for m in [-1.0, 1.0] {
                let path: [V] = [at(m * 0.06, front - 0.004, z + half), at(m * 0.1, -0.155, 1.23), at(m * 0.11, -0.158, 1.29), at(m * 0.1, -0.098, 1.41), at(m * 0.092, -0.02, 1.475),
                            at(m * 0.08, 0.055, 1.49), at(m * 0.045, 0.1, 1.475), at(0, 0.112, 1.47)]
                for (a, b) in zip(path, path.dropFirst()) { p.append(Plan.rod(a, b, 0.007, .dark)) }
            }
            return p
        }
    }
}

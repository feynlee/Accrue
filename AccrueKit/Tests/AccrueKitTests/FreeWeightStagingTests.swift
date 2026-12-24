import Foundation
import Testing
@testable import AccrueKit

struct FreeWeightStagingTests {
    typealias V = Body3D.V

    let body = Body3D(rig: try! BodyRig.bundled())
    let catalog = try! Catalog.bundled()

    private func guide(_ id: String) throws -> HowToGuide {
        let ex = try #require(catalog.exercises.first { $0.id == id })
        return try #require(catalog.howTo(for: ex))
    }

    private func staged(_ id: String) throws -> PropPlan {
        let plan = PropPlan(guide: try guide(id), body: body)
        #expect(plan.staging != nil, "\(id)")
        return plan
    }

    private func at(_ frame: BodyFrame, _ bone: String) throws -> V {
        V(try #require(frame.heads[bone], "\(bone)"))
    }

    /// The loop sampled finely, with the pieces that move.
    private func loop(_ plan: PropPlan, steps: Int = 96) -> [(t: Double, body: BodyFrame, props: [PropPiece])] {
        (0...steps).map { i in
            let t = Double(i) / Double(steps)
            let (f, props) = plan.frame(at: t)
            return (t, f, Array(props.dropFirst(plan.fixed.count)))
        }
    }

    /// The feet stay where they are through the whole loop, flat on the floor, and nothing
    /// jumps: the fastest lift moves a hand or the head some 5 cm in a hundredth of its loop.
    private func planted(_ frames: [(t: Double, body: BodyFrame, props: [PropPiece])], jump: Double = 0.055) throws {
        let first = try #require(frames.first).body
        let ankle = try at(first, "foot.r")
        #expect(abs(ankle.z - body.ankleHeight) < 1e-6)
        for (i, f) in frames.enumerated() {
            for bone in ["foot.r", "foot.l", "toes.r", "toes.l"] {
                let a = try at(first, bone), b = try at(f.body, bone)
                #expect((a - b).length < 1e-6, "\(bone) at \(f.t)")
            }
            guard i > 0 else { continue }
            for bone in ["pelvis", "neck", "hand.r", "hand.l", "shin.r", "shin.l", "ulna.r", "ulna.l"] {
                let a = try at(frames[i - 1].body, bone), b = try at(f.body, bone)
                #expect((a - b).length < jump, "\(bone) jumps at \(f.t)")
            }
        }
    }

    /// How far the middle knuckle and the fingertip joint of each hand are from the line of `rod`.
    private func fingers(_ frame: BodyFrame, on rod: PropPiece) throws -> [Double] {
        let axis = Body3D.M(rod.rotation) * V(0, 0, 1)
        return try ["r", "l"].flatMap { s in
            try ["f3a", "f3c"].map { bone in
                let d = try at(frame, "\(bone).\(s)") - V(rod.center)
                return (d - axis * d.dot(axis)).length
            }
        }
    }

    /// The room between a level bar at `mid` and the legs, hips, trunk and head of the body in `frame`.
    private func room(_ mid: V, _ frame: BodyFrame, half: Double = 1, radius: Double = LegWeights.barRadius,
                      along: V = V(1, 0, 0)) -> Double {
        let g = frame.rotations.mapValues { Body3D.M($0) }, h = frame.heads.mapValues { V($0) }
        let p = mid - along * half, q = mid + along * half
        return body.bulk(g, h, walls: false).map { rod in
            let (s, t) = Body3D.nearest(p, q, rod.a, rod.b)
            return (mix(p, q, s) - mix(rod.a, rod.b, t)).length - (rod.ra + (rod.rb - rod.ra) * t) - radius
        }.min() ?? 1
    }

    /// Where the body's weight and the bar's (at `share` of the body's) come down, front to back.
    private func balance(_ frame: BodyFrame, bar: V, share: Double) -> Double {
        let g = frame.rotations.mapValues { Body3D.M($0) }, h = frame.heads.mapValues { V($0) }
        return (body.balance(g, h).y + bar.y * share) / (1 + share)
    }

    // MARK: Deadlift

    @Test func deadliftLiftsTheBarFromTheFloorUpTheLegs() throws {
        // Conventional, then sumo.
        for id in ["0032", "0117"] {
            let plan = try staged(id)
            #expect(plan.staging is FreeWeightDeadliftStaging)
            #expect(plan.kinds == [.barbell])
            let frames = loop(plan)
            try planted(frames)
            let line = try #require(frames.first?.props.first).center[1]
            let ankle = try at(frames[0].body, "foot.l")
            // The bar's line is over the middle of the feet, in front of the ankles and behind the toes.
            #expect(line < ankle.y - 0.05 && line > ankle.y - 0.13, "\(id) line \(line)")
            var heights: [Double] = []
            for f in frames {
                let bar = try #require(f.props.first)
                #expect(bar.shape == .cylinder && bar.size[2] > 1.9, "\(id)")
                // Level, across the body, and straight up and down its line.
                #expect(abs(bar.center[0]) < 1e-9 && abs(bar.center[1] - line) < 1e-6, "\(id) \(f.t)")
                #expect(abs((Body3D.M(bar.rotation) * V(0, 0, 1)).x) > 0.999999)
                // Both hands closed on it.
                for d in try fingers(f.body, on: bar) { #expect(d < 0.05, "\(id) fingers \(d) at \(f.t)") }
                // The plates never go into the floor.
                for plate in f.props.filter({ $0.finish == .plate }) {
                    #expect(plate.center[2] - plate.size[0] / 2 > -1e-6, "\(id) \(f.t)")
                }
                // The bar is against the legs or just in front of them, never in them: it may go
                // into the bulk rods only as far as they are fuller than the skin.
                let gap = room(V(bar.center), f.body)
                #expect(gap > FreeWeightDeadliftStaging.skin - 0.003 && gap < 0.06, "\(id) bar \(gap) from the body at \(f.t)")
                // The arms are long.
                for s in ["r", "l"] {
                    let upper = try at(f.body, "ulna.\(s)") - at(f.body, "humerus.\(s)")
                    let lower = try at(f.body, "hand.\(s)") - at(f.body, "ulna.\(s)")
                    #expect(upper.unit.dot(lower.unit) > 0.96, "\(id) elbow at \(f.t)")
                }
                // The lifter does not fall over: the weight comes down between heel and toes.
                let over = balance(f.body, bar: V(bar.center), share: 1)
                #expect(over < ankle.y + 0.04 && over > ankle.y - 0.14, "\(id) weight over \(over) at \(f.t)")
                heights.append(bar.center[2])
            }
            // The plates stand on the floor at the start and the end, and the bar rises to the top of the thighs.
            #expect(abs(heights[0] - LegWeights.plateRadius) < 1e-6 && abs(heights[96] - LegWeights.plateRadius) < 1e-6)
            #expect((heights.max() ?? 0) > 0.7)
            // At the floor the shoulders are just in front of the bar, a little above the hips (the
            // trunk some 10-20 degrees above level: escamilla2001, edington2018), and the hips are
            // well above the knees (sussex-deadlift): a hip hinge, not a squat.
            let start = frames[0].body
            let shoulder = try at(start, "humerus.r"), hip = try at(start, "femur.r"), knee = try at(start, "shin.r")
            #expect(shoulder.y < line && shoulder.y > line - 0.2, "\(id) shoulders \(line - shoulder.y)")
            #expect(shoulder.z > hip.z + 0.08 && hip.z > knee.z + 0.12, "\(id)")
            // At the top the lifter stands tall.
            let top = frames[44].body
            let stoodHip = try at(top, "femur.r"), stoodShoulder = try at(top, "humerus.r")
            #expect(stoodHip.z > 0.8 && abs(stoodShoulder.y - stoodHip.y) < 0.08, "\(id)")
        }
        // A sumo lifter's hands are inside the knees, a conventional lifter's outside.
        let sumo = try staged("0117").frame(at: 0).body, plain = try staged("0032").frame(at: 0).body
        let sumoHand = try at(sumo, "hand.l").x, sumoKnee = try at(sumo, "shin.l").x, sumoFoot = try at(sumo, "foot.l").x
        let plainHand = try at(plain, "hand.l").x, plainKnee = try at(plain, "shin.l").x, plainFoot = try at(plain, "foot.l").x
        #expect(sumoHand < sumoKnee - 0.08 && plainHand > plainKnee + 0.08)
        #expect(sumoFoot > plainFoot + 0.15)
    }

    @Test func deadliftMistakesShow() throws {
        let g = try guide("0032")
        let plan = PropPlan(guide: g, body: body)
        let mistakes = g.steps.flatMap(\.mistakes)
        let t = g.faultT
        let (good, props) = plan.frame(at: t)
        let bar = try #require(props.first)
        // A bar that drifts forward swings away from the legs in closed hands; the feet stay.
        let drift = try #require(mistakes.first { $0.id == "drift" }?.pose)
        let (drifted, moved) = plan.frame(at: t, fault: drift)
        let far = try #require(moved.first)
        #expect(far.center[1] < bar.center[1] - 0.08)
        for d in try fingers(drifted, on: far) { #expect(d < 0.05) }
        let toes = try at(good, "toes.r"), head = try at(good, "head")
        #expect((try at(drifted, "toes.r") - toes).length < 1e-6)
        // A rounded back and a lean back move the head; the hands stay on the bar.
        for id in ["round", "leanback", "hipsfirst"] {
            let fault = try #require(mistakes.first { $0.id == id }?.pose)
            let (bad, held) = plan.frame(at: t, fault: fault)
            #expect((try at(bad, "head") - head).length > 0.03, "\(id)")
            for d in try fingers(bad, on: try #require(held.first)) { #expect(d < 0.05, "\(id)") }
            #expect((try at(bad, "toes.r") - toes).length < 1e-6)
        }
    }

    @Test func romanianDeadliftSlidesTheBarDownTheLegs() throws {
        let plan = try staged("0085")
        #expect(plan.staging is FreeWeightHingeStaging)
        let frames = loop(plan)
        try planted(frames)
        var lowest = Double.infinity
        for f in frames {
            let bar = try #require(f.props.first)
            for d in try fingers(f.body, on: bar) { #expect(d < 0.05, "fingers \(d) at \(f.t)") }
            // Against the legs all the way (on the skin, a little into the fuller bulk rods),
            // and never down to the floor.
            let gap = room(V(bar.center), f.body)
            #expect(gap > -0.03 && gap < 0.03, "bar \(gap) from the legs at \(f.t)")
            #expect(bar.center[2] - LegWeights.plateRadius > 0.03, "\(f.t)")
            let ankle = try at(f.body, "foot.l")
            let over = balance(f.body, bar: V(bar.center), share: FreeWeightHingeStaging.mass)
            // Over the middle of the feet, standing a little back when tall (standBack).
            let off = over - (ankle.y - 0.055)
            #expect(off > -0.03 && off < 0.03 + FreeWeightHingeStaging.standBack, "weight over \(over) at \(f.t)")
            lowest = min(lowest, bar.center[2])
        }
        // From the top of the thighs to below the knees, with the knees soft and the hips back.
        let top = try #require(frames[0].props.first), bottom = frames[48].body
        let hip = try at(bottom, "femur.r"), knee = try at(bottom, "shin.r"), foot = try at(bottom, "foot.r")
        #expect(top.center[2] > 0.7 && lowest < knee.z - 0.03)
        #expect(hip.y > foot.y + 0.1 && hip.z > 0.75)
    }

    @Test func dumbbellDeadliftsHoldADumbbellInEachHand() throws {
        // A dumbbell Romanian deadlift holds them in front of the thighs; a dumbbell deadlift
        // from the floor holds them beside the feet (weightsAtTheSidesHangBesideTheLegs).
        for id in ["1459"] {
            let plan = try staged(id)
            #expect(plan.kinds == [.dumbbell])
            let frames = loop(plan)
            try planted(frames)
            for f in frames {
                let handles = f.props.filter { $0.shape == .cylinder && $0.finish == .metal }
                #expect(handles.count == 2)
                for (s, handle) in zip(["l", "r"], handles.sorted { $0.center[0] > $1.center[0] }) {
                    let d = try at(f.body, "f3a.\(s)") - V(handle.center)
                    #expect(V(0, d.y, d.z).length < 0.05 && abs(d.x) < 0.06, "\(id) \(s) at \(f.t)")
                }
                // Their heads stay off the floor and out of the legs (the rods are up to 3 cm fuller
                // than the skin, and a dumbbell's rounded end is less than the rod drawn here).
                for handle in handles {
                    let mid = V(handle.center)
                    #expect(mid.z - 0.06 > 0.02, "\(id) \(f.t)")
                    let gap = room(mid, f.body, half: 0.07, radius: 0.06, along: Body3D.M(handle.rotation) * V(0, 0, 1))
                    #expect(gap > -0.045, "\(id) \(gap) at \(f.t)")
                    // Close to the legs, never out in front of the toes.
                    #expect(mid.y > (try at(f.body, "foot.r")).y - 0.2, "\(id) at \(f.t)")
                }
            }
        }
    }

    @Test func onlyDeadliftsItKnowsAreStaged() throws {
        // "2 3 deadlift", Jefferson, deficit, kettlebell, one arm, band, a trap bar from a
        // deficit or with bands: left to the plain equipment.
        for id in ["11093", "5886", "10199", "5670", "4116", "5663"] {
            #expect(FreeWeightStagings.make(try guide(id), body) == nil, "\(id)")
        }
        for id in ["0966", "7237", "5577", "1543", "0116", "0432", "5119", "0074", "6034", "0811", "0196", "1206", "0991", "5837"] {
            #expect(FreeWeightStagings.make(try guide(id), body) != nil, "\(id)")
        }
    }

    @Test func trapBarDeadliftStandsInsideTheFrame() throws {
        let plan = try staged("0811")
        #expect(plan.staging is FreeWeightTrapBarStaging)
        let frames = loop(plan)
        try planted(frames)
        var lowest = Double.infinity, highest = -Double.infinity
        for f in frames {
            // The handles are the first piece of each side; the right hand holds the one at -x.
            let right = f.props[0], left = f.props[3]
            lowest = min(lowest, right.center[2])
            highest = max(highest, right.center[2])
            for (s, rod) in [("r", right), ("l", left)] {
                let axis = Body3D.M(rod.rotation) * V(0, 0, 1)
                for bone in ["f3a", "f3c"] {
                    let d = try at(f.body, "\(bone).\(s)") - V(rod.center)
                    #expect((d - axis * d.dot(axis)).length < 0.05, "\(s) \(bone) at \(f.t)")
                }
            }
            // The shoulders are over the handles or a little in front of them.
            let shoulders = (try at(f.body, "humerus.r") + at(f.body, "humerus.l")) * 0.5
            let ahead = right.center[1] - shoulders.y
            #expect(ahead > -0.03 && ahead < 0.2, "shoulders \(ahead) at \(f.t)")
        }
        // The plates stand on the floor at the start and leave it; the raised handles are above the frame.
        #expect(abs(lowest - LegWeights.plateRadius - FreeWeightTrapBarStaging.raised) < 1e-3)
        #expect(highest > 0.7)
        // More knee bend than with a straight bar (Swinton 2011: 79 +/- 11 degrees at the start), the
        // hips above the knees (sussex-trap-bar).
        let setup = frames[0].body
        let hip = try at(setup, "femur.r"), knee = try at(setup, "shin.r"), ankle = try at(setup, "foot.r")
        let bend = acos((knee - hip).unit.dot((ankle - knee).unit)) * 180 / .pi
        #expect(bend > 62 && bend < 90, "knee \(bend)")
        #expect(hip.z > knee.z + 0.1, "hips above the knees")
    }

    @Test func rackPullStartsOnThePinsJustBelowTheKnees() throws {
        for id in ["0074", "6034"] {
            let plan = try staged(id)
            #expect(!plan.fixed.isEmpty, "\(id)")
            let frames = loop(plan)
            try planted(frames)
            let knee = try at(frames[0].body, "shin.r")
            let low = frames.map { $0.props[0].center[2] }.min() ?? 0
            if id == "0074" {
                #expect(low < knee.z && low > knee.z - 0.06, "\(id) bar \(low)")
            } else {
                // From blocks: the plates sit on 10 cm blocks, the bar at mid-shin.
                #expect(abs(low - (LegWeights.plateRadius + 0.1)) < 1e-6, "\(id) bar \(low)")
            }
            // The bar rests on what is drawn under it: the pins, or the blocks under the plates.
            let rests = plan.fixed.map { $0.center[2] + $0.size[$0.shape == .cylinder ? 0 : 2] / 2 }
            let under = id == "0074" ? low - LegWeights.barRadius : low - LegWeights.plateRadius
            #expect(rests.contains { abs($0 - under) < 1e-6 }, "\(id)")
        }
    }

    @Test func pullThroughCableRunsBackBetweenTheLegs() throws {
        let plan = try staged("0196")
        #expect(plan.staging is CablePullThroughStaging)
        let frames = loop(plan)
        try planted(frames)
        for f in frames {
            let heel = try at(f.body, "foot.r").y + 0.07
            let cable = try #require(f.props.first { $0.finish == .cable })
            let axis = Body3D.M(cable.rotation) * V(0, 0, 1) * (cable.size[2] / 2)
            let ends = [V(cable.center) - axis, V(cable.center) + axis].sorted { $0.y < $1.y }
            // From the rope's swivel back to the low pulley behind the heels, down the middle.
            #expect(ends[1].y > heel + 0.8 && ends[1].z < 0.25, "pulley at \(f.t)")
            #expect(abs(ends[0].x) < 0.01 && abs(ends[1].x) < 0.01, "cable at \(f.t)")
        }
        // At the bottom the hands are drawn back between the knees and thighs.
        let bottom = try #require(frames.max { (try? at($0.body, "pelvis").y) ?? 0 < (try? at($1.body, "pelvis").y) ?? 0 }).body
        for s in ["r", "l"] {
            let hand = try at(bottom, "hand.\(s)"), knee = try at(bottom, "shin.\(s)")
            #expect(abs(hand.x) < abs(knee.x) && hand.z > knee.z - 0.05 && hand.z < knee.z + 0.25, "\(s) hand")
            #expect(hand.y > knee.y - 0.05, "\(s) hand behind the knee line")
        }
    }

    @Test func deficitStandsOnAPlatformWithThePlatesOnTheFloor() throws {
        for id in ["5702", "4864", "1532", "4105"] {
            let plan = try staged(id)
            let platform = try #require(plan.fixed.first { $0.finish == .wood }, "\(id)")
            let top = platform.center[2] + platform.size[2] / 2
            #expect(abs(top - DeadliftDress.deficit) < 1e-6, "\(id)")
            let frames = loop(plan, steps: 24)
            var lowest = Double.infinity
            for f in frames {
                // Feet on the platform, never through it.
                #expect(abs(try at(f.body, "foot.r").z - (body.ankleHeight + top)) < 1e-6, "\(id) at \(f.t)")
                for p in f.props where p.finish == .plate { lowest = min(lowest, p.center[2] - p.size[0] / 2) }
            }
            // The plates come down onto the floor beside the platform (the Romanian deadlift stops above it).
            if id != "1532" { #expect(abs(lowest) < 0.01, "\(id) plates \(lowest)") }
        }
    }

    @Test func chainsAndBandsHangFromTheSleeves() throws {
        for (id, finish) in [("4199", PropPiece.Finish.dark), ("5910", .dark), ("4203", .accent), ("4173", .accent), ("4842", .accent)] {
            let plan = try staged(id)
            for f in loop(plan, steps: 12) {
                #expect(f.props.filter { $0.finish == finish }.count >= 2, "\(id) at \(f.t)")
                for p in f.props { #expect(p.center[2] > -1e-6, "\(id) piece below the floor at \(f.t)") }
            }
        }
    }

    @Test func bandCableAndJugDeadliftsHoldTheirOwnEquipment() throws {
        for (id, kinds) in [("1009", [PropKind.band]), ("4618", [.band]), ("0157", [.cable]), ("6552", [.cable]),
                            ("5988", []), ("6041", []), ("6049", []), ("10383", [.sandbag]), ("10730", [.sandbag])] {
            let plan = try staged(id)
            #expect(plan.staging is DeadliftStandInStaging, "\(id)")
            #expect(plan.kinds == kinds, "\(id)")
            for f in loop(plan, steps: 12) {
                // No barbell or dumbbells in the hands: their own handles, close in each fist.
                #expect(!f.props.contains { $0.shape == .cylinder && ($0.finish == .plate || $0.size[2] > 1.2 && $0.size[0] > 0.02) },
                        "\(id) at \(f.t)")
                for s in ["r", "l"] {
                    let hand = try at(f.body, "f3a.\(s)")
                    let near = f.props.map { p -> Double in
                        guard p.shape == .cylinder else { return (V(p.center) - hand).length }
                        // The distance to the rod's middle line.
                        let axis = Body3D.M(p.rotation) * V(0, 0, 1), d = hand - V(p.center)
                        let along = max(-p.size[2] / 2, min(p.size[2] / 2, d.dot(axis)))
                        return (d - axis * along).length
                    }.min() ?? 9
                    #expect(near < 0.06, "\(id) \(s) hand \(near) at \(f.t)")
                }
            }
        }
    }

    @Test func oneWeightHangsBetweenTheLegs() throws {
        for id in ["3322", "4046", "8192", "2808", "4861", "3733", "4403", "8892"] {
            let plan = try staged(id)
            #expect(plan.staging is DeadliftBellStaging, "\(id)")
            let frames = loop(plan)
            try planted(frames)
            var lowest = Double.infinity
            for f in frames {
                let r = try at(f.body, "foot.r"), l = try at(f.body, "foot.l")
                var low = Double.infinity, lowY = 0.0
                for p in f.props {
                    // Between the feet, never below the floor.
                    #expect(abs(p.center[0]) < min(abs(r.x), abs(l.x)) + 0.02, "\(id) at \(f.t)")
                    let bottom = p.center[2] - (p.shape == .sphere ? p.size[0] / 2 : 0)
                    if bottom < low { low = bottom; lowY = p.center[1] }
                    // Not through the legs: each ball or head clear of the thigh and shin lines.
                    guard p.shape == .sphere || p.size[0] > 0.1 else { continue }
                    for s in ["r", "l"] {
                        let hip = try at(f.body, "femur.\(s)"), knee = try at(f.body, "shin.\(s)"), ankle = try at(f.body, "foot.\(s)")
                        for (a, b) in [(hip, knee), (knee, ankle)] {
                            let c = V(p.center), w = max(0, min(1, (c - a).dot(b - a) / (b - a).dot(b - a)))
                            #expect((c - (a + (b - a) * w)).length > p.size[0] / 2 + 0.03, "\(id) weight in the \(s) leg at \(f.t)")
                        }
                    }
                }
                lowest = min(lowest, low)
                // Low down, under the hips: within some 8 cm of the middle of the feet, not out in front.
                if low < 0.25 { #expect(abs(lowY - ((r.y + l.y) / 2 - 0.055)) < 0.08, "\(id) over midfoot \(lowY) at \(f.t)") }
            }
            // A kettlebell comes down onto the floor; a dumbbell sumo deadlift to near it.
            if id == "3322" || id == "4046" { #expect(abs(lowest) < 0.01, "\(id) bell \(lowest)") }
            if id == "8192" { #expect(lowest < 0.1, "\(id) dumbbell \(lowest)") }
            #expect(lowest > -0.005, "\(id)")
        }
    }

    @Test func sumoAndStretchRomanianDeadliftsHinge() throws {
        for id in ["3731", "1445"] {
            let plan = try staged(id)
            #expect(plan.staging is FreeWeightHingeStaging, "\(id)")
            let frames = loop(plan)
            try planted(frames)
            guard id == "3731" else { continue }
            for f in frames {
                // A wide stance, the hands on the bar inside the knees.
                let ankle = try at(f.body, "foot.l"), knee = try at(f.body, "shin.l"), hand = try at(f.body, "f3a.l")
                #expect(abs(ankle.x) > 0.3, "stance at \(f.t)")
                #expect(abs(hand.x) < abs(knee.x), "grip inside the knees at \(f.t)")
            }
        }
    }

    @Test func staggeredStanceStandsOnTheFrontFootWithTheBackHeelUp() throws {
        for id in ["10047", "11789", "4757", "8800", "8892", "3652"] {
            let plan = try staged(id)
            let frames = loop(plan)
            try planted(frames)
            for f in frames {
                // The right foot flat in front; the left foot's ball just behind the front heel, its heel up.
                let front = try at(f.body, "foot.r"), back = try at(f.body, "foot.l"), ball = try at(f.body, "toes.l")
                #expect(abs(front.z - body.ankleHeight) < 1e-6, "\(id) front foot flat at \(f.t)")
                #expect(back.z > front.z + 0.04, "\(id) back heel up at \(f.t)")
                #expect(ball.y > front.y + 0.03 && ball.y < front.y + 0.15, "\(id) back toes by the front heel at \(f.t)")
                #expect(ball.z < 0.03, "\(id) back toes on the floor at \(f.t)")
            }
        }
    }

    @Test func isometricMidThighPullHoldsAFixedBarAtMidThigh() throws {
        let plan = try staged("9607")
        #expect(plan.staging is DeadliftIsometricStaging)
        let frames = loop(plan, steps: 12)
        try planted(frames)
        let bar = try #require(frames.first?.props.first { $0.shape == .cylinder && $0.size[2] > 1.2 })
        for f in frames {
            let now = try #require(f.props.first { $0.shape == .cylinder && $0.size[2] > 1.2 })
            #expect((V(now.center) - V(bar.center)).length < 1e-6, "the bar does not move at \(f.t)")
            let hip = try at(f.body, "femur.l"), knee = try at(f.body, "shin.l"), ankle = try at(f.body, "foot.l")
            // Mid-thigh: between the knee and the hip; knees about 140 deg (miller2021imtp: 125-145).
            #expect(now.center[2] > knee.z + 0.1 && now.center[2] < hip.z, "bar at mid-thigh")
            let a = (hip - knee).unit, b = (ankle - knee).unit
            let angle = acos(a.dot(b)) * 180 / .pi
            #expect(angle > 125 && angle < 150, "knee angle \(angle)")
            for s in ["r", "l"] {
                let hand = try at(f.body, "f3a.\(s)")
                #expect(abs(hand.y - now.center[1]) < 0.06 && abs(hand.z - now.center[2]) < 0.06, "\(s) hand on the bar")
            }
        }
        // Pins under the bar, and pins on top of it so that it can not rise.
        #expect(plan.fixed.filter { $0.shape == .cylinder && abs($0.center[2] - $0.size[0] / 2 - bar.center[2] - LegWeights.barRadius) < 1e-6 }.count == 2)
        #expect(plan.fixed.contains { $0.shape == .cylinder && $0.center[2] < bar.center[2] && $0.center[2] > bar.center[2] - 0.08 })
    }

    @Test func weightsAtTheSidesHangBesideTheLegs() throws {
        for (id, kind, count) in [("4914", PropKind.dumbbell, 2), ("0300", .dumbbell, 2), ("5119", .dumbbell, 2), ("4133", .kettlebell, 1)] {
            let plan = try staged(id)
            #expect(plan.staging is FreeWeightTrapBarStaging, "\(id)")
            #expect(plan.kinds == [kind], "\(id)")
            let frames = loop(plan)
            try planted(frames)
            for f in frames {
                let knee = abs(try at(f.body, "shin.r").x)
                // Handles along the feet, outside the legs; never below the floor.
                let handles = f.props.filter { $0.shape == .cylinder && abs((Body3D.M($0.rotation) * V(0, 0, 1)).y) > 0.9 }
                #expect(Set(handles.map { $0.center[0] > 0 }).count == count, "\(id) sides at \(f.t)")
                if id == "4133" {
                    // The free arm hangs at the side, shoulders square (onnit-suitcase).
                    let free = try at(f.body, "f3a.l"), hip = try at(f.body, "femur.l")
                    #expect(free.x > hip.x && free.x < hip.x + 0.25, "free arm at the side at \(f.t)")
                }
                for p in f.props {
                    #expect(abs(p.center[0]) > knee + 0.05, "\(id) beside the legs at \(f.t)")
                    #expect(p.center[2] - (p.shape == .sphere ? p.size[0] / 2 : 0) > -0.005, "\(id) above the floor at \(f.t)")
                }
            }
        }
    }

    @Test func deadliftToRowRowsAtTheBottomOfTheHinge() throws {
        for id in ["4749", "5232"] {
            let plan = try staged(id)
            #expect(plan.staging is FreeWeightHingeStaging, "\(id)")
            let keys = plan.guide.keyframes
            func posture(_ phase: String) throws -> (body: BodyFrame, props: [PropPiece]) {
                let k = try #require(keys.first { $0.phase == phase }, "\(phase)")
                let (f, props) = plan.frame(at: k.t)
                return (f, Array(props.dropFirst(plan.fixed.count)))
            }
            let bottom = try posture("Bottom"), row = try posture("Row")
            let low = try #require(bottom.props.first).center[2], high = try #require(row.props.first).center[2]
            // The weights come up some 30 cm, the hips stay back and the trunk stays bent.
            #expect(high - low > 0.25, "\(id) row height \(high - low)")
            #expect(abs(try at(row.body, "femur.r").y - at(bottom.body, "femur.r").y) < 0.02, "\(id) hips stay")
            for s in ["r", "l"] {
                let elbow = try at(row.body, "ulna.\(s)"), hand = try at(row.body, "f3a.\(s)")
                #expect(elbow.z > hand.z + 0.2, "\(id) \(s) elbow up")
                let near = row.props.map { (V($0.center) - hand).length }.min() ?? 9
                #expect(near < 0.15, "\(id) \(s) hand on its dumbbell \(near)")
            }
        }
    }

    @Test func landmineEndGoesRoundItsPivot() throws {
        for id in ["4113", "7883"] {
            let plan = try staged(id)
            #expect(plan.staging is DeadliftBellStaging, "\(id)")
            #expect(plan.kinds == [.landmine], "\(id)")
            let frames = loop(plan)
            try planted(frames)
            var lengths: [Double] = [], lowest = Double.infinity
            for f in frames {
                // The pivot ball, the bar from it, and the plate.
                let pivot = try #require(f.props.first { $0.shape == .sphere })
                let bar = try #require(f.props.first { $0.shape == .cylinder && $0.size[0] < 0.03 && $0.size[2] > 1.5 })
                let axis = Body3D.M(bar.rotation) * V(0, 0, 1)
                let end = V(bar.center) + axis * (bar.size[2] / 2 * (axis.dot(V(bar.center) - V(pivot.center)) > 0 ? 1 : -1))
                let plate = try #require(f.props.first { $0.finish == .plate })
                lengths.append((end - V(pivot.center)).length)
                lowest = min(lowest, plate.center[2] - plate.size[0] / 2)
                // The hands at the far end of the bar, the plate in front of them.
                let hand = try at(f.body, "f3a.r")
                #expect(plate.center[1] < hand.y, "\(id) plate in front at \(f.t)")
            }
            let spread = (lengths.max() ?? 0) - (lengths.min() ?? 0)
            #expect(spread < 0.01, "\(id) bar length changes by \(spread)")
            #expect(lowest > -0.005, "\(id) plate above the floor")
            if id == "7883" { #expect(lowest < 0.04, "plate down to the floor \(lowest)") }
        }
    }

    @Test func assistingBandsHangFromTheRackTop() throws {
        let plan = try staged("4841")
        #expect(plan.staging is FreeWeightDeadliftStaging)
        #expect(plan.fixed.filter { $0.shape == .box && $0.size[2] > 2 }.count == 4, "four uprights")
        for f in loop(plan, steps: 12) {
            let bands = f.props.filter { $0.finish == .accent }
            #expect(bands.count == 2, "two bands at \(f.t)")
            for b in bands {
                let axis = Body3D.M(b.rotation) * V(0, 0, 1)
                let ends = [V(b.center) + axis * (b.size[2] / 2), V(b.center) - axis * (b.size[2] / 2)]
                // One end at the rack's top, the other on the bar.
                #expect(ends.contains { abs($0.z - 2.1) < 0.01 }, "band to the rack top at \(f.t)")
                #expect(ends.contains { $0.z < 1.0 }, "band on the bar at \(f.t)")
            }
        }
    }

    @Test func kneelingPullThroughStaysOnTheKnees() throws {
        let plan = try staged("3352")
        #expect(plan.staging is CablePullThroughStaging)
        let frames = loop(plan)
        var lowest = Double.infinity, highest = -Double.infinity
        for f in frames {
            for s in ["r", "l"] {
                // The knees on the floor, the shins and insteps along it behind them.
                let knee = try at(f.body, "shin.\(s)"), ankle = try at(f.body, "foot.\(s)")
                #expect(knee.z < 0.09 && ankle.z < 0.09, "\(s) at \(f.t)")
                #expect(ankle.y > knee.y + 0.3, "\(s) shin along the floor at \(f.t)")
                #expect(try at(f.body, "hand.\(s)").z > 0.15, "\(s) hand off the floor at \(f.t)")
            }
            #expect(f.props.contains { $0.finish == .cable }, "cable at \(f.t)")
            let pelvis = try at(f.body, "pelvis")
            lowest = min(lowest, pelvis.z)
            highest = max(highest, pelvis.z)
        }
        // The hips sit back toward the heels and come up to tall kneeling.
        #expect(highest - lowest > 0.04)
    }

    @Test func stiffLegDeadliftKeepsTheKneesNearlyStraight() throws {
        for id in ["1543", "0432", "0116"] {
            let plan = try staged(id)
            #expect(plan.staging is FreeWeightHingeStaging, "\(id)")
            let frames = loop(plan)
            try planted(frames)
            var lowest = Double.infinity
            for f in frames {
                let hip = try at(f.body, "femur.r"), knee = try at(f.body, "shin.r"), ankle = try at(f.body, "foot.r")
                let bend = acos(max(-1, min(1, (knee - hip).unit.dot((ankle - knee).unit)))) * 180 / .pi
                #expect(bend < 17, "\(id) knee \(bend) at \(f.t)")
                lowest = min(lowest, try #require(f.props.first).center[2])
            }
            // Further down than a Romanian deadlift: below the knees, down the shins.
            let knee = try at(frames[0].body, "shin.r")
            #expect(lowest < knee.z - 0.06, "\(id) bar \(lowest)")
        }
    }

    @Test func partialPullsKeepTheKneesNearlyStraightAboveTheKnee() throws {
        // At mid-thigh the knees do not bend again under the bar.
        for id in ["0074", "6034", "4171"] {
            let plan = try staged(id)
            let pull = try #require(try guide(id).keyframes.first { $0.phase == "Pull" })
            let f = plan.frame(pull.pose, at: pull.t).body
            let hip = try at(f, "femur.r"), knee = try at(f, "shin.r"), ankle = try at(f, "foot.r")
            let bend = acos((knee - hip).unit.dot((ankle - knee).unit)) * 180 / .pi
            #expect(bend < 22, "\(id) knee \(bend)")
        }
    }

    @Test func deficitRomanianGoesLowerThanTheUsualDepth() throws {
        func low(_ id: String) throws -> Double {
            let plan = try staged(id)
            return try loop(plan, steps: 24).map { f in try #require(f.props.first).center[2] - (try at(f.body, "foot.r").z) }.min() ?? 0
        }
        #expect(try low("1532") < low("0085") - 0.08)
    }

    @Test func smithRackPullRestsOnStops() throws {
        let plan = try staged("4171")
        let frames = loop(plan)
        let low = frames.compactMap { MachineSmithStaging.bar($0.props)?.center[2] }.min() ?? 0
        let radius = try #require(MachineSmithStaging.bar(frames[0].props)).size[0] / 2
        let tops = plan.fixed.filter { $0.shape == .box && $0.size[0] < 0.1 && $0.size[2] < 0.1 && abs($0.center[0]) > 0.3 }
            .map { $0.center[2] + $0.size[2] / 2 }
        #expect(tops.filter { abs($0 - (low - radius)) < 1e-6 }.count == 2, "stops \(tops), bar \(low)")
    }

    @Test func suspensionPullThroughClaimsNoPullThroughDemo() throws {
        let g = try guide("1087")
        #expect(g.subtypeID == nil)
    }

    @Test func bandPullThroughIsAnchoredBehindTheHeels() throws {
        for id in ["0991", "5837"] {
            let plan = try staged(id)
            #expect(plan.staging is CablePullThroughStaging, "\(id)")
            #expect(!plan.fixed.isEmpty, "\(id) anchor post")
            let frames = loop(plan)
            try planted(frames)
            for f in frames {
                #expect(f.props.contains { $0.finish == .accent }, "\(id) band at \(f.t)")
                #expect(!f.props.contains { $0.finish == .cable }, "\(id) no cable")
            }
        }
    }

    // MARK: Bent-over row

    /// The trunk's skin at rest, from the body model: height, front, back and half its width.
    static let trunkSkin: [(z: Double, front: Double, back: Double, half: Double)] = [
        (0.916, -0.109, 0.144, 0.162), (0.976, -0.124, 0.107, 0.154), (1.036, -0.122, 0.102, 0.153),
        (1.096, -0.127, 0.113, 0.150), (1.156, -0.135, 0.128, 0.162), (1.216, -0.133, 0.133, 0.169),
        (1.276, -0.139, 0.140, 0.179), (1.336, -0.124, 0.139, 0.190),
    ]

    /// How deep the middle line of a forearm lies inside the trunk, hips to armpits (below zero: outside).
    /// The trunk is a rounded box round each slice of `trunkSkin`, carried by the bone it belongs to; it
    /// agrees with the posed skin (Body/anatomy/scan_poses.py) to about 1 cm.
    private func inTrunk(_ side: String, _ frame: BodyFrame) throws -> Double {
        let skin = Self.trunkSkin, elbow = try at(frame, "ulna.\(side)"), hand = try at(frame, "hand.\(side)")
        var worst = -1.0
        for bone in ["pelvis", "lumbar", "thorax"] {
            let from = bone == "pelvis" ? skin[0].z : try #require(body.head[bone]).z
            let to = bone == "pelvis" ? try #require(body.head["lumbar"]).z
                : bone == "lumbar" ? try #require(body.head["thorax"]).z : skin[skin.count - 1].z
            let turn = Body3D.M(try #require(frame.rotations[bone])).t, base = try at(frame, bone)
            for k in 0...20 {
                let p = turn * (elbow + (hand - elbow) * (Double(k) / 20) - base) + (try #require(body.head[bone]))
                guard p.z >= from, p.z < to, let i = skin.indices.dropLast().last(where: { skin[$0].z <= p.z }) else { continue }
                let (a, b) = (skin[i], skin[i + 1]), u = (p.z - a.z) / (b.z - a.z)
                let front = a.front + (b.front - a.front) * u, back = a.back + (b.back - a.back) * u
                let wide = a.half + (b.half - a.half) * u, deep = (back - front) / 2
                let r = pow(pow(abs(p.x) / wide, 2.5) + pow(abs(p.y - (front + back) / 2) / deep, 2.5), 0.4)
                worst = max(worst, (1 - r) * min(wide, deep))
            }
        }
        return worst
    }

    /// No arm goes through the body in any row that the app shows: held postures and mistake pictures.
    @Test func rowForearmsStayOutsideTheTrunk() throws {
        var checked = 0
        for ex in catalog.exercises where ex.familyID == "row" && !ex.demoPending {
            guard let g = catalog.howTo(for: ex) else { continue }
            let plan = PropPlan(guide: g, body: body), all = KeyPoses(g)
            guard plan.staging != nil else { continue }
            var shots = all.shots.map { (t: $0.start, pose: $0.pose, name: $0.keyframe.phase ?? "") }
            for m in g.steps.flatMap(\.mistakes) {
                guard let change = m.pose else { continue }
                let t = g.hold(of: m.phase)?.lowerBound ?? g.middleHold
                shots.append((t, Figure.applying(change, to: all.pose(at: t)), "mistake \(m.name)"))
            }
            for shot in shots {
                let frame = plan.frame(shot.pose, at: shot.t).body
                for s in ["r", "l"] {
                    let deep = try inTrunk(s, frame)
                    #expect(deep < 0.01, "\(ex.id) \(shot.name): \(s) forearm \(deep) m in the trunk")
                }
            }
            checked += 1
        }
        #expect(checked > 200, "\(checked)")
    }

    @Test func bentOverRowPullsTheBarToTheRibs() throws {
        // Overhand, wide and underhand.
        for id in ["0027", "3721", "0118"] {
            let plan = try staged(id)
            #expect(plan.staging is FreeWeightRowStaging)
            let frames = loop(plan)
            try planted(frames)
            let first = frames[0].body
            let from = V(try #require(frames[0].props.first).center), to = V(try #require(frames[40].props.first).center)
            for f in frames {
                let bar = try #require(f.props.first)
                for d in try fingers(f.body, on: bar) { #expect(d < 0.05, "\(id) fingers \(d) at \(f.t)") }
                // The bowed body holds still but for the little the keyframes shift it: it is
                // the arms and shoulder blades that move.
                for bone in ["pelvis", "thorax", "head", "shin.r", "shin.l"] {
                    let a = try at(first, bone), b = try at(f.body, bone)
                    #expect((a - b).length < 0.02, "\(id) \(bone) at \(f.t)")
                }
                // The bar keeps to one straight line, outside the legs and the trunk, off the floor.
                let c = V(bar.center)
                let along = (to - from).unit
                #expect(((c - from) - along * (c - from).dot(along)).length < 0.01, "\(id) off its line at \(f.t)")
                #expect(room(c, f.body) > -0.003, "\(id) in the body at \(f.t)")
                #expect(c.z - LegWeights.plateRadius > 0.05, "\(id) \(f.t)")
            }
            // The straight arms slant back a little to it, over the feet, and it comes up to touch
            // the trunk below the chest.
            let shoulder = try at(first, "humerus.r")
            let slant = atan2(from.y - shoulder.y, shoulder.z - from.z) * 180 / .pi
            #expect(slant > 8 && slant < 20 && from.z < shoulder.z - 0.5, "\(id) \(slant)")
            let ankle = try at(first, "foot.r"), toe = try at(first, "toes.r")
            #expect(from.y < ankle.y && from.y > toe.y - 0.09, "\(id) not over the feet")
            let squeeze = frames[40].body
            #expect(to.z > from.z + 0.25 && room(to, squeeze) < 0.02, "\(id)")
            let ribs = try at(squeeze, "thorax"), chest = try at(squeeze, "neck")
            #expect((to - ribs).length < 0.22 && (to - chest).length > 0.25, "\(id)")
            // The trunk is bowed well over, and the elbows end up above the back.
            let hip = try at(squeeze, "femur.r"), elbow = try at(squeeze, "ulna.r")
            #expect(shoulder.y < hip.y - 0.3)
            #expect(elbow.z > (try at(squeeze, "humerus.r")).z - 0.02, "\(id)")
        }
        // An underhand grip turns the palms up.
        let under = try staged("0118").frame(at: 0).body, over = try staged("0027").frame(at: 0).body
        let thumbUnder = try at(under, "f1a.r").x, littleUnder = try at(under, "f5a.r").x
        let thumbOver = try at(over, "f1a.r").x, littleOver = try at(over, "f5a.r").x
        #expect(thumbUnder < littleUnder && thumbOver > littleOver)
        // Rows on a bench, a machine or a cable, and other bars, are not this staging's: the
        // other bars and loads have their own (BentRowStaging, RowProxyStaging), and the seated
        // cable row is the cable group's.
        for id in ["3017", "0064", "4126", "1344", "0293", "0861"] {
            #expect(!(FreeWeightStagings.make(try guide(id), body) is FreeWeightRowStaging), "\(id)")
        }
        #expect(FreeWeightStagings.make(try guide("0861"), body) == nil)
    }

    /// The postures of a row that the app shows, by name.
    private func postures(_ id: String) throws -> [String: BodyFrame] {
        let g = try guide(id).armsInTurn(), plan = PropPlan(guide: g, body: body)
        var out: [String: BodyFrame] = [:]
        for shot in KeyPoses(g).shots {
            if let phase = shot.keyframe.phase, out[phase] == nil { out[phase] = plan.frame(shot.pose, at: shot.start).0 }
        }
        return out
    }

    @Test func twistingRowsTurnTheChestTowardTheWorkingArm() throws {
        /// How far the right shoulder is in front of the left one; the body looks toward -y.
        func ahead(_ f: BodyFrame) throws -> Double { try at(f, "humerus.l").y - at(f, "humerus.r").y }
        // A right-arm row: the working shoulder reaches forward, then goes back past the other one.
        for (id, reach, squeeze) in [("1210", "Reach", "Squeeze"), ("1212", "Reach", "Squeeze"), ("4146", "Reach", "Squeeze"),
                                     ("1205", "Reach", "Squeeze"), ("9875", "Reach", "Squeeze"), ("0990", "Reach", "Squeeze"),
                                     ("1086", "Open", "Top")] {
            let p = try postures(id)
            let far = try ahead(#require(p[reach])), near = try ahead(#require(p[squeeze]))
            #expect(far > 0.08 && near < -0.05, "\(id) reach \(far) squeeze \(near)")
        }
        // Square at the start, then toward the pulling side.
        for (id, right, left) in [("0236", "Squeeze", nil), ("2464", "Right", "Left"), ("3325", "Squeeze", "Other side")] as [(String, String, String?)] {
            let p = try postures(id)
            #expect(abs(try ahead(#require(p["Reach"]))) < 0.02, "\(id)")
            #expect(try ahead(#require(p[right])) < -0.08, "\(id)")
            if let left { #expect(try ahead(#require(p[left])) > 0.08, "\(id)") }
        }
        // Bent over, the working shoulder comes up.
        let p = try postures("5867")
        for (phase, up, down) in [("Squeeze", "r", "l"), ("Other side", "l", "r")] {
            let f = try #require(p[phase])
            #expect(try at(f, "humerus.\(up)").z > at(f, "humerus.\(down)").z + 0.08, "\(phase)")
        }
    }

    @Test func cableRowElbowsStayCloseHalfway() throws {
        for (id, wide) in [("0189", 0.1), ("1319", 0.1), ("3859", 0.2), ("4011", 0.2), ("4367", 0.1), ("4368", 0.1), ("4147", 0.1),
                           ("1210", 0.1), ("1212", 0.1)] {
            let p = try postures(id)
            for phase in ["Pull", "Lower"] {
                let f = try #require(p[phase])
                let up = (try at(f, "neck") - at(f, "thorax")).unit, arm = try at(f, "ulna.r") - at(f, "humerus.r")
                #expect(-arm.dot(up) > 0.145, "\(id) \(phase) elbow toward the hip \(-arm.dot(up))")
                #expect(-arm.x < wide, "\(id) \(phase) elbow out \(-arm.x)")
            }
        }
    }

    @Test func rowHandsGoStraightBetweenPostures() throws {
        // The hand's way from one posture to the next has no detour.
        for id in ["1210", "1212", "0236", "1205", "4147", "0189", "3859", "4368", "6776"] {
            let g = try guide(id).armsInTurn(), plan = PropPlan(guide: g, body: body), keys = KeyPoses(g)
            func hand(_ t: Double) throws -> V { try at(plan.frame(keys.pose(at: t), at: t).0, "hand.r") }
            for (a, b) in zip(keys.shots, keys.shots.dropFirst()) {
                let start = b.start, end = b.start + min(keys.blend, (b.start - a.start) * 0.5)
                let way = try (0...12).map { try hand(start + (end - start) * Double($0) / 12) }
                let path = zip(way, way.dropFirst()).map { ($1 - $0).length }.reduce(0, +)
                #expect(path < max(0.05, (way[12] - way[0]).length * 1.2 + 0.01), "\(id) at \(b.start): \(path)")
            }
        }
    }

    @Test func palmsFacingOnUprightRowHandlesHaveTheThumbUp() throws {
        for id in ["0214", "0234", "0930", "0988", "10668", "1212", "1318", "3325", "4147", "6511", "6776", "7564", "7587", "7597", "0861"] {
            let f = try #require(try postures(id).first { $0.key == "Reach" || $0.key == "Spread" }).value
            #expect(try at(f, "f2a.r").z > at(f, "f5a.r").z + 0.02, "\(id)")
        }
        // A landmine's bar runs forward out of the fist: the thumb points to the plate.
        let f = try #require(try postures("4038")["Reach"])
        #expect(try at(f, "f2a.r").y < at(f, "f5a.r").y - 0.03)
    }

    @Test func rigidRowLeversKeepTheirLength() throws {
        // The incline bar, Smith and lever rows lie on the pad; the T-bar's lever turns on its
        // axle. Every rigid rod long enough to be a lever or a bar keeps its length.
        for (id, inclined) in [("0049", true), ("11762", true), ("10646", true), ("4062", true), ("0606", false),
                               ("4899", false), ("4038", false), ("4039", false), ("10866", false), ("6515", false)] {
            let plan = try staged(id)
            if inclined { #expect(plan.staging is InclineRowStaging, "\(id)") }
            let frames = loop(plan, steps: 24)
            let first = frames[0].props
            for f in frames {
                #expect(f.props.count == first.count, "\(id)")
                for (a, b) in zip(first, f.props) where a.shape == .cylinder && a.finish != .cable && a.finish != .accent
                    && a.size[2] > 0.15 {
                    #expect(abs(a.size[2] - b.size[2]) < 0.01, "\(id) rod length at \(f.t)")
                }
            }
        }
    }

    @Test func rowMistakesShow() throws {
        let g = try guide("0027")
        let plan = PropPlan(guide: g, body: body)
        let mistakes = g.steps.flatMap(\.mistakes)
        let (good, props) = plan.frame(at: g.faultT)
        let bar = V(try #require(props.first).center)
        let toes = try at(good, "toes.r"), head = try at(good, "head")
        // Pulling with the arms only leaves the bar short of the body.
        let short = try #require(mistakes.first { $0.id == "short" }?.pose)
        let (_, low) = plan.frame(at: g.faultT, fault: short)
        #expect(V(try #require(low.first).center).z < bar.z - 0.05)
        // Heaving stands the trunk up; a rounded back drops the head. The feet and hands stay.
        for (id, rise) in [("heave", 0.1), ("round", -0.02)] {
            let fault = try #require(mistakes.first { $0.id == id }?.pose)
            let (bad, held) = plan.frame(at: g.faultT, fault: fault)
            let moved = try at(bad, "head").z - head.z
            #expect(rise > 0 ? moved > rise : moved < rise, "\(id) \(moved)")
            #expect((try at(bad, "toes.r") - toes).length < 1e-6)
            for d in try fingers(bad, on: try #require(held.first)) { #expect(d < 0.05, "\(id)") }
        }
    }

    // MARK: Standing press

    @Test func standingPressTakesTheBarFromTheChestPastTheFace() throws {
        for id in ["1162", "1457", "1456"] {
            let plan = try staged(id)
            #expect(plan.staging is FreeWeightPressStaging)
            let frames = loop(plan)
            // The elbows start in front of the bar in the rack and swing under it as the press
            // starts, so the forearms move a little more than the 5.5 cm of other lifts.
            try planted(frames, jump: 0.07)
            var top = V(0, 0, 0)
            for f in frames {
                let bar = try #require(f.props.first)
                let c = V(bar.center)
                #expect(abs(c.x) < 1e-9 && abs((Body3D.M(bar.rotation) * V(0, 0, 1)).x) > 0.999999)
                for d in try fingers(f.body, on: bar) { #expect(d < 0.05, "\(id) fingers \(d) at \(f.t)") }
                // Never through the chest, the face or the head: below the top of the head it is in front of the face.
                // At the rack it lies on the collarbones and the front of the shoulders. The rods there are
                // fuller than the skin.
                let head = try at(f.body, "head")
                let rests = c.z < head.z
                #expect(room(c, f.body) > (rests ? -0.045 : 0.003), "\(id) bar \(room(c, f.body)) from the body at \(f.t)")
                if c.z < head.z + 0.17 { #expect(c.y < head.y - 0.085, "\(id) behind the face at \(f.t)") }
                if c.z > top.z { top = c }
            }
            // It starts under the chin, on the collarbones, with the elbows under it.
            let start = frames[0].body, low = V(try #require(frames[0].props.first).center)
            let neck = try at(start, "neck"), chin = try at(start, "head"), elbow = try at(start, "ulna.r")
            #expect(low.z < chin.z - 0.02 && low.z > neck.z - 0.12 && low.y < neck.y - 0.06 && low.y > neck.y - 0.16, "\(id)")
            #expect(elbow.z < low.z - 0.15, "\(id)")
            // In the rack the bar is already over the middle of the foot, and the elbows are
            // under it.
            let foot = try at(start, "foot.r")
            #expect(abs(low.y - (foot.y - 0.055)) < 0.02, "\(id) rack bar over \(low.y - foot.y) from the ankle")
            if id == "1162" { #expect(abs(elbow.y - low.y) < 0.035, "\(id) elbow \(low.y - elbow.y) in front of the bar") }
            // It ends on long arms over the shoulders and the middle of the feet.
            let up = try #require(frames.max { $0.props[0].center[2] < $1.props[0].center[2] }).body
            let shoulder = try at(up, "humerus.r"), ankle = try at(up, "foot.r")
            #expect(top.z > shoulder.z + 0.5 && abs(top.y - shoulder.y) < 0.03, "\(id)")
            #expect(abs(top.y - (ankle.y - 0.055)) < 0.07, "\(id) bar over \(top.y)")
            let upper = try at(up, "ulna.r") - shoulder, lower = try at(up, "hand.r") - at(up, "ulna.r")
            #expect(upper.unit.dot(lower.unit) > 0.96)
        }
        // Seated, kneeling and Bradford presses are not this staging's.
        for id in ["9694", "0105", "4866", "0426"] {
            #expect(FreeWeightStagings.make(try guide(id), body) == nil, "\(id)")
        }
    }

    /// How far a forearm leans from vertical, seen from the front and from the side.
    func lean(_ f: BodyFrame, _ s: String) throws -> (front: Double, side: Double) {
        let up = try at(f, "hand.\(s)") - at(f, "ulna.\(s)")
        return (abs(atan2(up.x, up.z)) * 180 / .pi, abs(atan2(up.y, up.z)) * 180 / .pi)
    }

    @Test func pressesStartWithUprightForearms() throws {
        // Barbell, close and wide grip, EZ bar, Smith, half-kneeling, dumbbells, palms in, Arnold,
        // band, cable, lever and the bodyweight pattern: the elbows are under the hands.
        for id in ["1162", "1456", "1457", "1226", "0766", "0091", "9694", "0426", "0427", "3690", "2137", "0997", "4010",
                   "0587", "4346"] {
            let f = PropPlan(guide: try guide(id), body: body).frame(at: 0).body
            for s in ["r", "l"] {
                let (front, side) = try lean(f, s)
                // Hands set wide are outside the elbows.
                #expect(front < (id == "1457" ? 20 : 15) && side < 15, "\(id) forearm leans \(front) and \(side)")
            }
        }
    }

    @Test func palmsFaceTheWayTheNotesSay() throws {
        // At lockout: forward for the dumbbell, Arnold and band presses, to each other for the
        // neutral grip.
        for (id, inward) in [("0426", false), ("2137", false), ("0997", false), ("4346", false), ("0427", true), ("0404", true), ("0424", true)] {
            let g = try guide(id)
            let f = PropPlan(guide: g, body: body).frame(at: try #require(g.hold(of: "Lockout")).lowerBound).body
            // From the first knuckle to the little one: out to the side with the palm forward,
            // forward with the palm in.
            let line = (try at(f, "f5a.r") - at(f, "f2a.r")).unit
            #expect(inward ? line.y < -0.8 : line.x < -0.8, "\(id) knuckles \(line)")
        }
    }

    @Test func pressedDumbbellsDoNotTouch() throws {
        for id in ["0426", "0290", "3690", "4577", "2137", "0427"] {
            let plan = PropPlan(guide: try guide(id), body: body)
            for shot in KeyPoses(try guide(id)).shots {
                let (f, props) = plan.frame(shot.pose, at: shot.start)
                let up = try at(f, "humerus.r").z
                for p in props where p.shape == .cylinder && p.center[2] > up {
                    // The end nearest the middle: along the piece's own axis, or its round side.
                    let axis = Body3D.M(p.rotation) * V(0, 0, 1)
                    let half = abs(axis.x) * p.size[2] / 2 + (1 - axis.x * axis.x).squareRoot() * p.size[0] / 2
                    #expect(abs(p.center[0]) - half > 0.02, "\(id) \(shot.keyframe.phase ?? "")")
                }
            }
        }
    }

    @Test func ezBarPressStaysOverTheMiddleOfTheFoot() throws {
        let plan = try staged("1226")
        #expect(plan.staging is FreeWeightPressStaging && plan.kinds == [.ezBar])
        for shot in KeyPoses(try guide("1226")).shots {
            let (f, props) = plan.frame(shot.pose, at: shot.start)
            // The plates are on the bar's own ends.
            let plate = try #require(props.last), ankle = try at(f, "foot.r")
            #expect(abs(plate.center[1] - (ankle.y - 0.055)) < 0.04, "\(shot.keyframe.phase ?? "")")
        }
    }

    @Test func ballPressSitsWithLevelThighs() throws {
        let plan = try staged("3690")
        #expect(plan.staging is FreeWeightBallPressStaging && plan.kinds.contains(.stabilityBall))
        let f = plan.frame(at: 0).body
        let hip = try at(f, "femur.r"), knee = try at(f, "shin.r"), ankle = try at(f, "foot.r")
        #expect(hip.z - knee.z > 0 && hip.z - knee.z < 0.08)
        #expect(abs((hip - knee).unit.dot((ankle - knee).unit)) < 0.2)
    }

    @Test func behindTheNeckPressPassesBehindTheHead() throws {
        let plan = try staged("0788")
        #expect(plan.staging is FreeWeightPressStaging)
        let frames = loop(plan)
        try planted(frames)
        var top = V(0, 0, 0)
        for f in frames {
            let bar = try #require(f.props.first)
            let c = V(bar.center)
            for d in try fingers(f.body, on: bar) { #expect(d < 0.05, "fingers \(d) at \(f.t)") }
            #expect(room(c, f.body) > 0.0, "bar \(room(c, f.body)) from the body at \(f.t)")
            // Below the top of the head the bar is behind it.
            let head = try at(f.body, "head")
            if c.z < head.z + 0.17 { #expect(c.y > head.y + 0.05, "in front of the head at \(f.t)") }
            if c.z > top.z { top = c }
        }
        // It starts on the upper back behind the neck, with the elbows out under it.
        let start = frames[0].body, low = V(try #require(frames[0].props.first).center)
        let neck = try at(start, "neck"), elbow = try at(start, "ulna.r"), shoulder = try at(start, "humerus.r")
        #expect(low.y > neck.y + 0.04 && abs(low.z - neck.z) < 0.06)
        #expect(elbow.z < low.z - 0.2 && abs(elbow.x) > abs(shoulder.x) + 0.06)
        // It ends on long arms over the shoulders and the middle of the feet.
        let up = try #require(frames.max { $0.props[0].center[2] < $1.props[0].center[2] }).body
        let ankle = try at(up, "foot.r")
        #expect(top.z > (try at(up, "humerus.r")).z + 0.5 && abs(top.y - (ankle.y - 0.055)) < 0.07, "bar over \(top.y)")
        // On a Smith machine the same press runs up the rails.
        for id in ["0747", "0772"] { #expect(try staged(id).staging is MachineSmithStaging, "\(id)") }
    }

    @Test func landminePressHoldsTheBarEndOnItsArc() throws {
        for (id, kneeling) in [("9695", true), ("3525", true), ("5094", false)] {
            let plan = try staged(id)
            #expect(plan.staging is FreeWeightLandmineStaging)
            // The pivot sits on the floor in front of the lifter and stays put.
            let base = V(try #require(plan.fixed.first).center)
            let frames = loop(plan, steps: 24)
            var lengths: [Double] = []
            for f in frames {
                let shaft = try #require(f.props.first), sleeve = try #require(f.props.dropFirst(2).first)
                let a = V(shaft.center) - (Body3D.M(shaft.rotation) * V(0, 0, 1)) * (shaft.size[2] / 2)
                #expect((a - base).length < 0.12 && a.z < 0.12, "\(id) pivot at \(f.t)")
                #expect(base.y < (try at(f.body, "toes.r")).y - 0.6, "\(id)")
                // The end of the sleeve is in the pressing hand.
                let axis = Body3D.M(sleeve.rotation) * V(0, 0, 1)
                let end = V(sleeve.center) + axis * (sleeve.size[2] / 2)
                let wrist = try at(f.body, "hand.r"), off = wrist - V(sleeve.center)
                #expect((off - axis * off.dot(axis)).length < 0.1 && (wrist - end).length < 0.2, "\(id) hand off the bar at \(f.t)")
                lengths.append((end - base).length)
                // Kneeling, the down knee is on the floor; standing, both feet are.
                let knee = try at(f.body, "shin.r")
                #expect(kneeling ? knee.z < 0.1 : knee.z > 0.3, "\(id) knee at \(f.t)")
            }
            // The bar the hands hold rises up and forward from the chest.
            let low = V(try #require(frames[0].props.dropFirst(2).first).center)
            let high = frames.map { V(try! #require($0.props.dropFirst(2).first).center) }.max { $0.z < $1.z }!
            #expect(high.z > low.z + 0.2 && high.y < low.y - 0.15, "\(id)")
            #expect((lengths.max() ?? 0) - (lengths.min() ?? 0) < 0.5, "\(id)")
        }
        // A banded press: the band runs from the sleeve to under the ball of the right foot, which stays put;
        // the bar is not taken for a free bar with bands on both sleeves.
        let banded = try staged("10056")
        #expect(banded.staging is FreeWeightLandmineStaging)
        for f in loop(banded, steps: 8) {
            let bands = f.props.filter { $0.finish == .accent && $0.shape == .cylinder }
            #expect(bands.count == 2, "band pieces at \(f.t)")
            let ball = try at(f.body, "toes.r")
            for band in bands {
                let axis = Body3D.M(band.rotation) * V(0, 0, 1), c = V(band.center)
                let low = [c + axis * (band.size[2] / 2), c - axis * (band.size[2] / 2)].min { $0.z < $1.z }!
                #expect(low.z < 0.02 && abs(low.y - ball.y) < 0.01, "band under the foot at \(f.t)")
            }
        }
    }

    @Test func pressMistakesShow() throws {
        let g = try guide("1162")
        let plan = PropPlan(guide: g, body: body)
        let mistakes = g.steps.flatMap(\.mistakes)
        let (good, props) = plan.frame(at: g.faultT)
        let bar = V(try #require(props.first).center)
        let toes = try at(good, "toes.r"), head = try at(good, "head")
        // A press that stops short leaves the bar in front of the head, still in the hands.
        let short = try #require(mistakes.first { $0.id == "short-lockout" }?.pose)
        let (stopped, held) = plan.frame(at: g.faultT, fault: short)
        let front = try #require(held.first)
        #expect(front.center[1] < bar.y - 0.12)
        for d in try fingers(stopped, on: front) { #expect(d < 0.05) }
        // Leaning back takes the head back behind the hips, which go forward to keep the
        // balance; the feet stay.
        let lean = try #require(mistakes.first { $0.id == "lean-back" }?.pose)
        let (leaned, _) = plan.frame(at: g.faultT, fault: lean)
        let over = head.y - (try at(good, "femur.r")).y, back = try at(leaned, "head").y - at(leaned, "femur.r").y
        #expect(back > over + 0.04)
        #expect((try at(leaned, "toes.r") - toes).length < 1e-6)
        // At the rack, flared elbows go out to the sides and back behind the bar, and bent-back
        // wrists turn the knuckles back; the bar stays in the hands.
        let rack = try #require(g.hold(of: "Rack")).lowerBound
        let (clean, cleanBar) = plan.frame(at: rack)
        let flare = try #require(mistakes.first { $0.id == "elbows-back" }?.pose)
        let (flared, flaredBar) = plan.frame(at: rack, fault: flare)
        let rod = V(try #require(flaredBar.first).center)
        let behind = try at(flared, "ulna.r").y - rod.y
        #expect(behind > 0.14, "\(behind)")
        #expect(abs(try at(flared, "ulna.r").x) > abs(try at(clean, "ulna.r").x) + 0.1)
        for d in try fingers(flared, on: try #require(flaredBar.first)) { #expect(d < 0.05) }
        func bend(_ f: BodyFrame) throws -> Double {
            let forearm = try at(f, "hand.r") - at(f, "ulna.r"), hand = try at(f, "f3a.r") - at(f, "hand.r")
            return acos(max(-1, min(1, forearm.unit.dot(hand.unit)))) * 180 / .pi
        }
        let wrist = try #require(mistakes.first { $0.id == "wrist" }?.pose)
        let (bent, bentBar) = plan.frame(at: rack, fault: wrist)
        #expect(try bend(bent) > bend(clean) + 15)
        for d in try fingers(bent, on: try #require(bentBar.first)) { #expect(d < 0.05) }
        _ = cleanBar
    }

    // MARK: Kettlebell swing

    @Test func kettlebellSwingsBackBetweenTheLegs() throws {
        for id in ["0549", "3680"] {
            let plan = try staged(id)
            #expect(plan.staging is FreeWeightSwingStaging)
            #expect(plan.kinds == [.kettlebell])
            // The arms sweep fast: a hand covers some 10 cm in a hundredth of the loop.
            let frames = loop(plan)
            try planted(frames, jump: 0.12)
            var lowest = Double.infinity, back = -Double.infinity
            for f in frames {
                // The handle is the first piece, the ball the second.
                let handle = try #require(f.props.first), ball = V(try #require(f.props.dropFirst().first).center)
                for d in try fingers(f.body, on: handle) { #expect(d < 0.05, "\(id) fingers \(d) at \(f.t)") }
                // The ball stays out of the legs and the trunk and off the floor.
                #expect(room(ball, f.body, half: 0.001, radius: FreeWeightSwingStaging.ball) > -0.012, "\(id) ball in the body at \(f.t)")
                #expect(ball.z > 0.25, "\(id) \(f.t)")
                // The lifter stays over the middle of the feet.
                let ankle = try at(f.body, "foot.r")
                #expect(abs(balance(f.body, bar: ball, share: FreeWeightSwingStaging.mass) - (ankle.y - 0.055)) < 0.03, "\(id) balance at \(f.t)")
                lowest = min(lowest, ball.z)
                back = max(back, ball.y - (try at(f.body, "shin.r")).y)
            }
            // At the bottom the ball is behind the knees, between the thighs; at the top it
            // is out in front at shoulder height.
            #expect(back > 0.1, "\(id) ball \(back) behind the knees")
            let hiked = frames[48]
            let ball = V(try #require(hiked.props.dropFirst().first).center)
            let knee = try at(hiked.body, "shin.r"), hip = try at(hiked.body, "femur.r")
            #expect(abs(ball.x) < 0.01 && ball.z > knee.z && ball.z < hip.z + 0.05, "\(id)")
            let top = V(try #require(frames[0].props.dropFirst().first).center), shoulder = try at(frames[0].body, "humerus.r")
            #expect(top.y < shoulder.y - 0.6 && abs(top.z - shoulder.z) < 0.08, "\(id)")
        }
        // One-arm, side, banded and overhead swings, and swings with other weights, are not this staging's.
        for id in ["1568", "10192", "4167", "3571", "3368", "7548", "0532"] {
            #expect(FreeWeightStagings.make(try guide(id), body) == nil, "\(id)")
        }
    }

    @Test func swingMistakesShow() throws {
        let g = try guide("0549")
        let plan = PropPlan(guide: g, body: body)
        let mistakes = g.steps.flatMap(\.mistakes)
        let (good, _) = plan.frame(at: g.faultT)
        // Squatting the swing sends the knees forward; the feet stay.
        let squat = try #require(mistakes.first { $0.id == "squat" }?.pose)
        let (sat, _) = plan.frame(at: g.faultT, fault: squat)
        #expect(try at(sat, "shin.r").y < at(good, "shin.r").y - 0.03)
        #expect((try at(sat, "toes.r") - at(good, "toes.r")).length < 1e-6)
        // Lifting with the arms raises the bell, still in the hands.
        let arms = try #require(mistakes.first { $0.id == "arms" }?.pose)
        let (lifted, high) = plan.frame(at: 0, fault: arms)
        let (_, level) = plan.frame(at: 0)
        #expect(try #require(high.dropFirst().first).center[2] > (try #require(level.dropFirst().first).center[2]) + 0.15)
        for d in try fingers(lifted, on: try #require(high.first)) { #expect(d < 0.05) }
    }

    // MARK: One arm, arms in turn, holds

    /// A hand's wrist as the rib cage carries it, so a trunk that sways does not count as the arm moving.
    private func wrist(_ frame: BodyFrame, _ s: String) throws -> V {
        let ribs = Body3D.M(try #require(frame.rotations["thorax"]))
        return ribs.t * (try at(frame, "hand.\(s)") - at(frame, "thorax"))
    }

    @Test func oneArmVersionsMoveOneArmAndHoldOneWeight() throws {
        // Standing and seated. TricepsStagingTests checks the triceps versions, also the one for the left arm.
        for (id, side) in [("1670", "r"), ("0361", "r"), ("0355", "r"), ("0363", "r"), ("1669", "r")] {
            let plan = try staged(id)
            #expect(plan.staging is FreeWeightArmsStaging, "\(id)")
            let idle = side == "r" ? "l" : "r"
            let frames = loop(plan, steps: 48)
            let first = frames[0].body
            var travelled = 0.0
            for f in frames {
                // The idle arm hangs at the side (or, sitting, rests its hand on the thigh) and
                // stays there, with nothing near its hand.
                let hung = try wrist(f.body, idle), was = try wrist(first, idle)
                #expect((hung - was).length < 0.03, "\(id) idle arm moves at \(f.t)")
                let hand = try at(f.body, "hand.\(idle)"), shoulder = try at(f.body, "humerus.\(idle)")
                let hip = try at(f.body, "femur.\(idle)"), knee = try at(f.body, "shin.\(idle)")
                let along = max(0, min(1, (hand - hip).dot(knee - hip) / (knee - hip).dot(knee - hip)))
                let onThigh = (hand - (hip + (knee - hip) * along)).length < 0.15 && abs(knee.z - hip.z) < 0.2
                #expect(hand.z < shoulder.z - 0.45 || onThigh, "\(id) idle arm not hanging or resting at \(f.t)")
                #expect(!f.props.isEmpty, "\(id) no weight at \(f.t)")
                let working = try at(f.body, "hand.\(side)")
                for piece in f.props {
                    #expect((V(piece.center) - hand).length > 0.2, "\(id) weight in the idle hand at \(f.t)")
                    #expect((V(piece.center) - working).length < 0.35, "\(id) weight away from the working hand at \(f.t)")
                }
                travelled = max(travelled, (try wrist(f.body, side) - wrist(first, side)).length)
            }
            #expect(travelled > 0.2, "\(id) working arm moves \(travelled)")
        }
        // Lying, bent over and padded versions, and the plain exercises, are left alone.
        for id in ["10043", "1663", "0294", "0334"] {
            #expect(FreeWeightStagings.make(try guide(id), body) == nil, "\(id)")
        }
    }

    @Test func alternatingVersionsTakeTurns() throws {
        for id in ["0285", "0414", "4852", "3761"] {
            let plan = try staged(id)
            #expect(plan.staging is FreeWeightArmsStaging, "\(id)")
            let frames = loop(plan)
            let first = frames[0].body
            var right = 0.0, left = 0.0
            for (i, f) in frames.enumerated() {
                // The right arm works in the first half of the loop and the left in the second;
                // the other waits where the rep starts.
                let r = (try wrist(f.body, "r") - wrist(first, "r")).length, l = (try wrist(f.body, "l") - wrist(first, "l")).length
                if f.t <= 0.5 { #expect(l < 0.03, "\(id) left moves at \(f.t)") } else { #expect(r < 0.03, "\(id) right moves at \(f.t)") }
                if f.t <= 0.5 { right = max(right, r) } else { left = max(left, l) }
                // Each hand keeps its weight.
                for s in ["r", "l"] {
                    let hand = try at(f.body, "hand.\(s)")
                    #expect(f.props.contains { (V($0.center) - hand).length < 0.15 }, "\(id) no weight in hand \(s) at \(f.t)")
                }
                guard i > 0 else { continue }
                for s in ["r", "l"] {
                    let step = (try at(f.body, "hand.\(s)") - at(frames[i - 1].body, "hand.\(s)")).length
                    #expect(step < 0.09, "\(id) hand \(s) jumps at \(f.t)")
                }
            }
            #expect(right > 0.2 && left > 0.2, "\(id) \(right) \(left)")
            #expect(abs(right - left) < 0.02, "\(id) the two arms do the same rep")
            // A mistake shows in the right arm at the moment the how-to shows it.
            let g = try guide(id)
            if let fault = g.steps.flatMap(\.mistakes).first?.pose {
                let (bad, _) = plan.frame(at: g.faultT, fault: fault)
                #expect((try wrist(bad, "r") - wrist(first, "r")).length > 0.15, "\(id)")
                // The waiting arm stays down; a mistake that shrugs lifts both shoulders a little.
                #expect((try wrist(bad, "l") - wrist(first, "l")).length < 0.08, "\(id)")
            }
        }
    }

    @Test func holdsStayAtTheWorkingPosition() throws {
        for id in ["7588", "10138"] {
            let plan = try staged(id)
            #expect(plan.staging is FreeWeightArmsStaging, "\(id)")
            let frames = loop(plan, steps: 24)
            let first = frames[0].body
            for f in frames {
                for s in ["r", "l"] {
                    #expect((try at(f.body, "hand.\(s)") - at(first, "hand.\(s)")).length < 0.03, "\(id) hand \(s) moves at \(f.t)")
                }
            }
            let hand = try at(first, "hand.r"), elbow = try at(first, "ulna.r"), shoulder = try at(first, "humerus.r")
            if id == "7588" {
                // The plate is held out in front at shoulder height.
                #expect(hand.y < shoulder.y - 0.4 && abs(hand.z - shoulder.z) < 0.15)
            } else {
                // The forearms are level, the elbows by the ribs.
                #expect(abs(hand.z - elbow.z) < 0.08 && elbow.z < shoulder.z - 0.2)
            }
        }
    }

    // MARK: EZ bar

    @Test func ezBarIsBentAndTheHandsHoldItsSlopes() throws {
        // Underhand, overhand and an upright row; the overhead press is FreeWeightPressStaging's, and
        // TricepsStagingTests checks the overhead extension.
        for id in ["0447", "0451", "7114"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? FreeWeightEZStaging, "\(id)")
            #expect(plan.kinds.contains(.ezBar))
            let g = try guide(id)
            for i in 0...24 {
                let t = Double(i) / 24
                let (frame, found) = staging.solve(Figure.smooth(g.keyframes, at: t), at: t)
                let bar = try #require(found, "\(id) at \(t)")
                // The bar is level, and its bends are real: a slope a hand holds leans some 20 degrees off the bar's line.
                #expect(abs(bar.axis.z) < 0.02, "\(id) at \(t)")
                for (s, side) in [("r", -1.0), ("l", 1.0)] {
                    let x = try #require(bar.at[s])
                    let slope = (bar.point(x + side * 0.01) - bar.point(x - side * 0.01)).unit
                    let lean = acos(min(1, abs(slope.dot(bar.axis)))) * 180 / .pi
                    #expect(lean > 15 && lean < 30, "\(id) slope \(lean)")
                    // The knuckles are round the slope itself, not round the straight line.
                    for bone in ["f3a", "f3c"] {
                        let d = try at(frame, "\(bone).\(s)") - bar.point(x)
                        #expect((d - slope * d.dot(slope)).length < 0.05, "\(id) \(bone).\(s) at \(t)")
                    }
                }
                // The plates are outside the body and off the floor.
                for side in [-1.0, 1.0] {
                    let plate = bar.point(side * FreeWeightEZStaging.plates)
                    #expect(plate.z > FreeWeightEZStaging.plateRadius, "\(id) at \(t)")
                    #expect(room(plate, frame, half: 0.035, radius: FreeWeightEZStaging.plateRadius) > 0, "\(id) plate in the body at \(t)")
                }
            }
        }
        // Seated, lying and preacher versions, and a straight bar, are not this staging's.
        for id in ["1458", "5873", "6406", "0031"] {
            #expect(FreeWeightStagings.make(try guide(id), body) as? FreeWeightEZStaging == nil, "\(id)")
        }
    }

    // MARK: Deadlift round 7

    /// The middle of the barbell among the pieces, and its direction.
    private func barbell(_ props: [PropPiece]) throws -> (mid: V, axis: V) {
        let bar = try #require(props.first { $0.shape == .cylinder && $0.size[2] > 1.2 && $0.size[0] < 0.06 })
        return (V(bar.center), Body3D.M(bar.rotation) * V(0, 0, 1))
    }

    @Test func jeffersonDeadliftStraddlesTheBar() throws {
        for id in ["5706", "0051"] {
            let plan = try staged(id)
            #expect(plan.staging is DeadliftStraddleStaging, "\(id)")
            let frames = loop(plan)
            try planted(frames)
            var lowest = Double.infinity, highest = -Double.infinity
            for f in frames {
                let (mid, axis) = try barbell(f.props)
                lowest = min(lowest, mid.z)
                highest = max(highest, mid.z)
                // The bar runs mostly front to back, between the feet: one ankle on each side of it.
                #expect(abs(axis.y) > 0.8, "\(id) bar front to back at \(f.t)")
                let n = V(-axis.y, axis.x, 0).unit
                let r = try at(f.body, "foot.r") - mid, l = try at(f.body, "foot.l") - mid
                #expect(r.dot(n) * l.dot(n) < 0, "\(id) feet either side of the bar at \(f.t)")
                // The left foot ahead; the right hand in front of the left.
                #expect(try at(f.body, "foot.l").y < at(f.body, "foot.r").y - 0.05, "\(id) stagger")
                #expect(try at(f.body, "f3a.r").y < at(f.body, "f3a.l").y - 0.1, "\(id) hand in front, hand behind at \(f.t)")
                for s in ["r", "l"] {
                    for bone in ["f3a", "f3c"] {
                        let d = try at(f.body, "\(bone).\(s)") - mid
                        let off = (d - axis * d.dot(axis)).length
                        // The bar lies square across the palm, so the knuckle sits a little further from it.
                        #expect(off < (bone == "f3a" ? 0.065 : 0.05), "\(id) \(s) \(bone) on the bar \(off) at \(f.t)")
                    }
                }
                // The bar stays under the hips, between the legs.
                #expect(mid.z < (try at(f.body, "pelvis")).z, "\(id) bar under the hips at \(f.t)")
            }
            #expect(abs(lowest - LegWeights.plateRadius) < 0.005, "\(id) plates on the floor \(lowest)")
            #expect(highest > 0.6, "\(id) top \(highest)")
        }
    }

    @Test func barbellSuitcaseDeadliftHoldsTheBarBesideTheRightLeg() throws {
        let plan = try staged("0066")
        #expect(plan.staging is FreeWeightTrapBarStaging)
        #expect(plan.kinds == [.barbell])
        let frames = loop(plan)
        try planted(frames)
        for f in frames {
            let (mid, axis) = try barbell(f.props)
            #expect(abs(axis.y) > 0.99, "bar front to back at \(f.t)")
            #expect(mid.x < -abs(try at(f.body, "shin.r").x) - 0.05, "beside the right leg at \(f.t)")
            #expect(mid.z > LegWeights.plateRadius - 1e-6, "plates above the floor at \(f.t)")
            let hand = try at(f.body, "f3a.r")
            #expect((V(hand.x, 0, hand.z) - V(mid.x, 0, mid.z)).length < 0.06, "right hand on the bar at \(f.t)")
            // The free arm hangs at the side, shoulders square (onnit-suitcase).
            let free = try at(f.body, "f3a.l").x, hip = try at(f.body, "femur.l").x
            #expect(free > hip && free < hip + 0.25, "free arm at the side at \(f.t)")
        }
    }

    @Test func trapBarSplitStanceRDLHoldsTheHandlesAtTheSides() throws {
        let plan = try staged("3652")
        #expect(plan.staging is FreeWeightHingeStaging)
        #expect(plan.kinds == [.trapBar])
        for f in loop(plan) {
            // The handles: the two rods along y at the sides; each hand on its own.
            let handles = f.props.filter { $0.shape == .cylinder && abs((Body3D.M($0.rotation) * V(0, 0, 1)).y) > 0.99 && abs($0.center[0]) > 0.3 }
            #expect(handles.count == 2, "handles at \(f.t)")
            for (s, m) in [("r", -1.0), ("l", 1.0)] {
                let rod = try #require(handles.first { $0.center[0] * m > 0 })
                let hand = try at(f.body, "f3a.\(s)")
                #expect(abs(hand.x - rod.center[0]) < 0.06 && abs(hand.z - rod.center[2]) < 0.06, "\(s) hand at \(f.t)")
            }
            // Never on the floor: an RDL, not a deadlift.
            #expect(handles[0].center[2] > LegWeights.plateRadius + 0.05, "handles off the floor at \(f.t)")
        }
    }

    @Test func twoKettlebellSumoDeadliftHoldsABellInEachHand() throws {
        let plan = try staged("4403")
        #expect(plan.staging is DeadliftBellStaging)
        let frames = loop(plan)
        try planted(frames)
        var lowest = Double.infinity
        for f in frames {
            let balls = f.props.filter { $0.shape == .sphere && $0.size[0] > 0.15 }
            #expect(balls.count == 2, "two bells at \(f.t)")
            for b in balls { lowest = min(lowest, b.center[2] - b.size[0] / 2) }
            for (s, m) in [("r", -1.0), ("l", 1.0)] {
                let hand = try at(f.body, "f3a.\(s)")
                #expect(hand.x * m > 0.03, "\(s) hand on its own side at \(f.t)")
                let bell = try #require(balls.min { abs($0.center[0] - hand.x) < abs($1.center[0] - hand.x) })
                #expect(abs(bell.center[0] - hand.x) < 0.06, "\(s) bell under the hand at \(f.t)")
                // Between the feet.
                #expect(abs(bell.center[0]) + bell.size[0] / 2 < abs(try at(f.body, "foot.\(s)").x), "\(s) bell inside the feet at \(f.t)")
            }
        }
        #expect(lowest > -0.005 && lowest < 0.03, "bells down to the floor \(lowest)")
    }

    @Test func bandDeadliftRowsOneArmAtTheTop() throws {
        for id in ["3771", "3787"] {
            let plan = try staged(id)
            #expect(plan.staging is DeadliftStandInStaging, "\(id)")
            // Two reps and two rows in one loop: a hand or the head covers up to some 10 cm in a
            // hundredth of it (the loop runs 10 s, so that is no faster than a 4 s single rep).
            #expect(plan.guide.seconds == 10)
            try planted(loop(plan), jump: 0.12)
            let keys = plan.guide.keyframes
            for (phase, rowing, holding) in [("Row", "r", "l"), ("Other side", "l", "r")] {
                let k = try #require(keys.first { $0.phase == phase }, "\(phase)")
                let (f, props) = plan.frame(at: k.t)
                let up = try at(f, "f3a.\(rowing)"), down = try at(f, "f3a.\(holding)")
                #expect(up.z > down.z + 0.2, "\(id) \(rowing) hand rows at \(phase)")
                #expect(try at(f, "ulna.\(rowing)").y > (try at(f, "humerus.\(rowing)")).y, "\(id) elbow back at \(phase)")
                // A band handle in each hand.
                let grips = props.filter { $0.shape == .cylinder && abs($0.size[0] - 2 * LegWeights.dumbbellGrip) < 1e-6 && $0.size[2] < 0.2 }
                for hand in [up, down] {
                    #expect(grips.contains { (V($0.center) - hand).length < 0.08 }, "\(id) handle in the hand at \(phase)")
                }
            }
        }
    }
}

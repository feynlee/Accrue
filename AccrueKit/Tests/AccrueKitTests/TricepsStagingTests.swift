import Foundation
import Testing
@testable import AccrueKit

/// The triceps extensions: the elbow has the angle that the text gives, only the forearm moves, the
/// hands hold the equipment, and cables, bands and weights stay out of the body.
struct TricepsStagingTests {
    typealias V = Body3D.V

    let body = Body3D(rig: try! BodyRig.bundled())
    let catalog = try! Catalog.bundled()

    /// The exercises of the family whose demo the app shows.
    private var shown: [Exercise] {
        catalog.exercises.filter { $0.familyID == "triceps-extension" && !$0.hidden && !$0.demoPending }
    }

    private func guide(_ id: String) throws -> HowToGuide {
        let ex = try #require(catalog.exercises.first { $0.id == id }, "\(id)")
        return try #require(catalog.howTo(for: ex))
    }

    private func arms(_ id: String) throws -> (HowToGuide, TricepsStaging) {
        let g = try guide(id)
        return (g, try #require(Stagings.make(g, body) as? TricepsStaging, "\(id)"))
    }

    private func at(_ f: BodyFrame, _ bone: String) throws -> V { V(try #require(f.heads[bone], "\(bone)")) }

    private func bend(_ f: BodyFrame, _ s: String) throws -> Double {
        let e = try at(f, "ulna.\(s)"), a = (e - (try at(f, "humerus.\(s)"))).unit, b = (try at(f, "hand.\(s)") - e).unit
        return acos(max(-1, min(1, a.dot(b)))) * 180 / .pi
    }

    private func loop(_ g: HowToGuide, _ n: Int = 24) -> [JointPose] {
        (0...n).map { Figure.smooth(g.keyframes, at: Double($0) / Double(n)) }
    }

    /// The postures and the mistakes.
    private func held(_ g: HowToGuide) -> [JointPose] {
        g.keyframes.map(\.pose) + g.steps.flatMap(\.mistakes).compactMap { m in
            m.pose.map { Figure.applying($0, to: Figure.smooth(g.keyframes, at: g.faultT)) }
        }
    }

    @Test func eachShownExerciseHasAStagingOfThisFamily() throws {
        #expect(shown.count > 110)
        for ex in shown {
            let g = try #require(catalog.howTo(for: ex))
            let made = Stagings.make(g, body)
            #expect(made is TricepsStaging || made is TricepsBodyweightStaging, "\(ex.id) \(ex.name)")
            #expect(g.subtypeID != nil && g.keyframes.allSatisfy { $0.phase == nil || $0.note != nil }, "\(ex.id)")
        }
    }

    /// The picture has the elbow angle of the keyframe, and the wrist is straight. The knuckles are up to
    /// 40° off the forearm's line in a straight wrist that holds a handle. The palms under the head of one
    /// dumbbell bend the wrists back.
    @Test func theElbowHasTheAngleOfTheKeyframe() throws {
        for ex in shown {
            let g = try #require(catalog.howTo(for: ex))
            guard let staging = Stagings.make(g, body) as? TricepsStaging else { continue }
            for key in g.keyframes {
                let f = staging.frame(key.pose).body
                for s in staging.setup.sides {
                    let want = TricepsStaging.angle(key.pose, "elbowFlex", s), is_ = try bend(f, s)
                    #expect(abs(want - is_) < 5, "\(ex.id) \(key.phase ?? "") \(s): \(is_) for \(want)")
                    if staging.setup.load == .oneDumbbell { continue }
                    let fore = (try at(f, "hand.\(s)") - (try at(f, "ulna.\(s)"))).unit
                    let hand = (try at(f, "f3a.\(s)") - (try at(f, "hand.\(s)"))).unit
                    #expect(acos(max(-1, min(1, fore.dot(hand)))) * 180 / .pi < 43, "\(ex.id) \(key.phase ?? "") \(s) wrist")
                }
            }
        }
    }

    /// Where the keyframes keep the upper arm still, the elbow does not travel.
    @Test func onlyTheForearmMoves() throws {
        for ex in shown {
            let g = try #require(catalog.howTo(for: ex))
            guard let staging = Stagings.make(g, body) as? TricepsStaging else { continue }
            let still = Set(g.keyframes.map { [$0.pose.angles["shoulderFlex"] ?? 0, $0.pose.angles["shoulderAbd"] ?? 0] }).count == 1
            guard still else { continue }
            let first = staging.frame(g.keyframes[0].pose).body
            for pose in loop(g, 12) {
                let f = staging.frame(pose).body
                for s in staging.setup.sides {
                    #expect((try at(f, "ulna.\(s)") - (try at(first, "ulna.\(s)"))).length < 0.012, "\(ex.id) \(s)")
                }
                for foot in ["foot.r", "foot.l"] {
                    #expect((try at(f, foot) - (try at(first, foot))).length < 0.005, "\(ex.id) \(foot)")
                }
            }
        }
    }

    /// Each working hand is closed on what it holds.
    @Test func theHandsHoldTheEquipment() throws {
        for ex in shown {
            let g = try #require(catalog.howTo(for: ex))
            guard let staging = Stagings.make(g, body) as? TricepsStaging else { continue }
            switch staging.setup.load {
            case .none, .oneDumbbell, .oneKettlebell, .plate: continue
            default: break
            }
            for pose in loop(g, 8) + held(g) {
                let p = staging.pose(pose)
                for s in staging.setup.sides {
                    let k = try #require(p.h["f3a.\(s)"]), fist = try #require(p.fists[s]), line = try #require(p.across[s]).unit
                    let d = k - fist
                    #expect((d - line * d.dot(line)).length < 0.07, "\(ex.id) \(s)")
                }
            }
        }
    }

    /// No cable and no band goes through the trunk, the neck or the head: in a posture, between two, or in a mistake.
    @Test func cablesAndBandsStayOutOfTheBody() throws {
        for ex in shown {
            let g = try #require(catalog.howTo(for: ex))
            guard let staging = Stagings.make(g, body) as? TricepsStaging else { continue }
            let band: Bool
            switch staging.setup.load {
            case .cable: band = false
            case .band: band = true
            default: continue
            }
            let moves = loop(g, 12)
            for (i, pose) in (moves + held(g)).enumerated() {
                // The rods are thicker than the head. A mistake may graze them, but not go through the skin.
                let limit = i < moves.count ? 0.02 : 0.055
                let p = staging.pose(pose), rods = body.bulk(p.g, p.h, walls: false)
                for piece in staging.frame(pose).props where piece.shape == .cylinder && (band ? piece.finish == .accent : piece.finish == .cable) {
                    let axis = V.axis(of: piece), c = V(piece.center)
                    let way = Body3D.wayOut(c, axis: axis, half: piece.size[2] / 2, radius: 0, of: rods, front: Body3D.forward)
                    #expect((way?.length ?? 0) < limit, "\(ex.id) at \(i): \(way?.length ?? 0)")
                }
            }
        }
    }

    /// The stack goes up as the arms straighten, and never below its rest.
    @Test func theStackRisesWithThePush() throws {
        for id in ["0201", "0200", "1723", "0194", "3040", "0187", "4545"] {
            let (g, staging) = try arms(id)
            let ends = g.keyframes.map { key -> Double in
                let p = staging.pose(key.pose), e = staging.eyes(p)
                return e.map { ($0.value - (staging.stations[$0.key]?.wheel ?? V(0, 0, 0))).length }.max() ?? 0
            }
            let bends = g.keyframes.map { $0.pose.angles["elbowFlex"] ?? 0 }
            let low = try #require(zip(bends, ends).max { $0.0 < $1.0 }).1, high = try #require(zip(bends, ends).min { $0.0 < $1.0 }).1
            #expect(high > low + 0.1, "\(id): \(low) to \(high)")
        }
    }

    /// The long head: the arm is at the side, level or overhead as the exercise says.
    @Test func theUpperArmPointsWhereTheExerciseSaysItDoes() throws {
        // Degrees from straight down, forward.
        for (id, low, high) in [("0201", -5.0, 25.0), ("0389", 160, 185), ("0109", 160, 185), ("0060", 172, 188), ("1720", 195, 218),
                                ("0449", 180, 200), ("2186", 172, 188), ("3040", 80, 105), ("0354", -95, -80), ("0333", -95, -80)] {
            let (g, staging) = try arms(id)
            for key in g.keyframes {
                let f = staging.frame(key.pose).body
                let d = (try at(f, "ulna.r") - (try at(f, "humerus.r"))).unit
                var a = atan2(-d.y, -d.z) * 180 / .pi
                if low > 150, a < 0 { a += 360 }
                #expect(a > low && a < high, "\(id) \(key.phase ?? ""): \(a)")
            }
        }
    }

    /// A bar, a dumbbell or a bottle never touches the head.
    @Test func theWeightStaysClearOfTheHead() throws {
        for ex in shown {
            let g = try #require(catalog.howTo(for: ex))
            guard let staging = Stagings.make(g, body) as? TricepsStaging else { continue }
            switch staging.setup.load {
            case .bar, .ezBar, .dumbbells, .lever: break
            default: continue
            }
            for (i, pose) in loop(g).enumerated() {
                let (f, props) = staging.frame(pose)
                let head = try at(f, "head"), up = (head - (try at(f, "neck"))).unit
                let centre = head + up * 0.09
                for piece in props where piece.shape == .cylinder && !staging.fixed.contains(piece) {
                    let axis = V.axis(of: piece), d = centre - V(piece.center), t = max(-piece.size[2] / 2, min(piece.size[2] / 2, d.dot(axis)))
                    let gap = (d - axis * t).length - piece.size[0] / 2
                    #expect(gap > 0.085, "\(ex.id) at \(i): \(gap)")
                }
            }
        }
    }

    /// Two arms that take turns: one full rep on the right, then one on the left.
    @Test func alternatingArmsTakeTurns() throws {
        for id in ["1729", "1739", "1730", "6148"] {
            let (g, staging) = try arms(id)
            let work = g.keyframes.dropLast().map { ($0.pose.angles["elbowFlex"] ?? 0, TricepsStaging.angle($0.pose, "elbowFlex", "l")) }
            #expect(work.count == 4)
            #expect(work[0] == work[2] && work[0].0 == work[0].1, "\(id)")
            #expect(work[1].0 != work[0].0 && work[1].1 == work[0].1, "\(id) right")
            #expect(work[3].1 != work[0].1 && work[3].0 == work[0].0, "\(id) left")
            let rest = staging.frame(g.keyframes[0].pose).body, right = staging.frame(g.keyframes[1].pose).body
            #expect((try at(rest, "hand.l") - (try at(right, "hand.l"))).length < 0.01, "\(id)")
        }
    }

    /// A mistake of the right arm does not move the arm that waits.
    @Test func theWaitingArmStaysStillInAMistake() throws {
        for id in ["1729", "1739", "1730", "6148"] {
            let (g, staging) = try arms(id)
            let good = Figure.smooth(g.keyframes, at: g.faultT)
            for m in g.steps.flatMap(\.mistakes) {
                guard let fault = m.pose, fault.angles["shoulderFlex"] != nil || fault.angles["shoulderAbd"] != nil, fault.angles["trunk"] == nil else { continue }
                let bad = staging.frame(Figure.applying(fault, to: good)).body, was = staging.frame(good).body
                #expect((try at(bad, "ulna.l") - (try at(was, "ulna.l"))).length < 0.01, "\(id) \(m.id)")
                #expect((try at(bad, "ulna.r") - (try at(was, "ulna.r"))).length > 0.03, "\(id) \(m.id)")
            }
        }
    }

    /// One arm works, and the other arm stays still with no weight near its hand. 6159 is the left arm's.
    @Test func oneArmWorksAndTheOtherRests() throws {
        for (id, side) in [("0423", "r"), ("4343", "r"), ("0362", "r"), ("6158", "r"), ("6159", "l"), ("0354", "r"), ("1735", "r")] {
            let (g, staging) = try arms(id)
            #expect(staging.setup.sides == [side], "\(id)")
            let idle = side == "r" ? "l" : "r", first = staging.frame(g.keyframes[0].pose).body
            var travelled = 0.0
            for pose in loop(g) {
                let (f, props) = staging.frame(pose)
                #expect((try at(f, "hand.\(idle)") - (try at(first, "hand.\(idle)"))).length < 0.01, "\(id)")
                travelled = max(travelled, (try at(f, "hand.\(side)") - (try at(first, "hand.\(side)"))).length)
                let near = props.filter { !staging.fixed.contains($0) }
                #expect(!near.isEmpty, "\(id)")
                for piece in near {
                    #expect((V(piece.center) - (try at(f, "hand.\(idle)"))).length > 0.2, "\(id)")
                    #expect((V(piece.center) - (try at(f, "hand.\(side)"))).length < 0.35, "\(id)")
                }
            }
            #expect(travelled > 0.2, "\(id) \(travelled)")
        }
    }

    /// The bar of a lever machine turns about its axle, and its plates go up with the push.
    @Test func theLeverTurnsOnItsAxle() throws {
        for id in ["0607", "7864"] {
            let (g, staging) = try arms(id)
            let axle = try #require(staging.axle)
            var reach: [Double] = [], plate: [Double] = []
            for pose in loop(g) {
                let p = staging.pose(pose), r = try #require(p.fists["r"])
                reach.append(V(0, r.y - axle.y, r.z - axle.z).length)
                plate.append(try #require(staging.frame(pose).props.last { $0.finish == .plate }).center[2])
            }
            #expect((reach.max() ?? 1) - (reach.min() ?? 0) < 0.004, "\(id)")
            let bent = g.keyframes.max { ($0.pose.angles["elbowFlex"] ?? 0) < ($1.pose.angles["elbowFlex"] ?? 0) }
            let start = try #require(bent)
            let low = try #require(staging.frame(start.pose).props.last { $0.finish == .plate }).center[2]
            #expect(abs(low - (plate.min() ?? 0)) < 0.01 && (plate.max() ?? 0) > low + 0.1, "\(id)")
        }
    }

    /// The hands and the feet (or the knees) stay where they are, and the body is one line.
    @Test func theBodyMovesAsOneLine() throws {
        for id in ["0137", "4893", "1771", "1191", "0816", "4803", "4804", "5876"] {
            let g = try guide(id), staging = try #require(Stagings.make(g, body) as? TricepsBodyweightStaging, "\(id)")
            let first = staging.frame(g.keyframes[0].pose).body, straps = staging.setup.hands == .straps
            for (i, pose) in loop(g).enumerated() {
                let f = staging.frame(pose).body
                for s in ["r", "l"] {
                    if straps {
                        var grip = try at(f, "hand.\(s)") - TricepsBodyweightStaging.anchor
                        grip.x = 0
                        #expect(abs(grip.length - staging.strap) < 0.12, "\(id) \(i)")
                    } else if id == "1191" {
                        // The palms roll round the round edge and stay on it.
                        var knuckle = try at(f, "f3a.\(s)") - staging.hold
                        knuckle.x = 0
                        #expect(abs(knuckle.length - TricepsBodyweightStaging.edge - 0.02) < 0.02, "\(id) \(i) \(s) \(knuckle.length)")
                    } else {
                        #expect((try at(f, "hand.\(s)") - (try at(first, "hand.\(s)"))).length < (staging.setup.knees || id == "0137" ? 0.006 : 0.12), "\(id) \(i) \(s)")
                    }
                    let foot = staging.setup.knees ? "shin.\(s)" : "toes.\(s)"
                    #expect((try at(f, foot) - (try at(first, foot))).length < 0.02, "\(id) \(i) \(foot)")
                    #expect(try at(f, "ulna.\(s)").z > 0.03, "\(id) \(i) elbow")
                }
                let knee = try at(f, "shin.r"), hip = try at(f, "femur.r"), shoulder = try at(f, "humerus.r")
                var a = hip - knee, b = shoulder - hip
                a.x = 0
                b.x = 0
                #expect(acos(min(1, a.unit.dot(b.unit))) * 180 / .pi < 8, "\(id) \(i) line")
            }
            #expect(staging.frame(g.keyframes[1].pose).body.heads["head"]![2] < first.heads["head"]![2] - 0.08, "\(id)")
        }
    }

    /// A standing overhead lift: the trunk is upright, the straight arms are vertical, and the weight is over the feet.
    @Test func theStandingLiftStaysOverTheFeet() throws {
        for id in ["0109", "0637", "1749", "0430", "6221", "0423", "4343", "5863", "5860", "6067", "4667"] {
            let (g, staging) = try arms(id)
            for key in g.keyframes {
                let f = staging.frame(key.pose).body
                let trunk = (try at(f, "neck") - (try at(f, "pelvis"))).unit, arm = (try at(f, "ulna.r") - (try at(f, "humerus.r"))).unit
                #expect(abs(asin(-trunk.y)) * 180 / .pi < 5, "\(id) \(key.phase ?? "") trunk")
                #expect(abs(asin(-arm.y)) * 180 / .pi < 8, "\(id) \(key.phase ?? "") arm")
                // Over the feet at the top: between the ankles and the toes.
                if key.pose.angles["elbowFlex"] ?? 0 < 10 {
                    let hand = try at(f, "hand.r").y
                    #expect(try hand < at(f, "foot.r").y + 0.03 && hand > at(f, "toes.r").y - 0.02, "\(id) \(hand)")
                }
            }
        }
    }

    /// "To the forehead": the bar stops over the front half of the head, not beyond the crown.
    @Test func theBarStopsOverTheHairline() throws {
        for id in ["0057", "0060", "0061", "0056", "1721", "5873", "0187", "5243", "4353", "1726", "2186", "0448", "0035"] {
            let (g, staging) = try arms(id)
            let last = try #require(g.keyframes.last { $0.phase == "Bottom" || $0.phase == "Forehead" })
            let p = staging.pose(last.pose), r = try #require(p.fists["r"])
            let crown = try #require(body.benchSkin("head", back: 0.02, up: BenchStagings.Skin.crown, p.g, p.h))
            let along = ((p.h["neck"] ?? crown) - (p.h["pelvis"] ?? crown)).unit
            var past = r - crown
            past.x = 0
            #expect(past.dot(along) < 0 && past.dot(along) > -0.12, "\(id): \(past.dot(along))")
        }
    }

    /// The bench holds the upper arms of a kneeling body; an incline bench points them to the feet.
    @Test func theHighPulleyBehindTheBody() throws {
        for id in ["0176", "1859"] {
            let (g, staging) = try arms(id)
            let pad = try #require(staging.fixed.first { $0.finish == .pad })
            for key in g.keyframes {
                let f = staging.frame(key.pose).body, elbow = try at(f, "ulna.r"), top = pad.center[2] + pad.size[2] / 2
                #expect(elbow.z > top + 0.03 && elbow.z < top + 0.07, "\(id) \(elbow.z) \(top)")
                #expect(abs(elbow.y - pad.center[1]) < pad.size[1] / 2, "\(id)")
                #expect(try at(f, "shin.r").z < 0.09, "\(id) knee")
            }
        }
        let (g, staging) = try arms("0173")
        let f = staging.frame(g.keyframes[0].pose).body, arm = (try at(f, "ulna.r") - (try at(f, "humerus.r"))).unit
        #expect(arm.y < 0 && abs(asin(-arm.z) * 180 / .pi - 25) < 4, "\(arm)")
        for id in ["0173", "0176", "1859"] {
            let (g, staging) = try arms(id), f = staging.frame(g.keyframes[0].pose).body
            let wheel = try #require(staging.stations["b"]).wheel
            #expect(try wheel.y > at(f, "head").y + 0.3 && wheel.z > 1.9, "\(id)")
        }
    }

    /// The hands go round the edge of the bench, the fingers on its top, and the head goes below it.
    @Test func theHeadGoesBelowTheEdgeOfTheBench() throws {
        let g = try guide("1191"), staging = try #require(Stagings.make(g, body) as? TricepsBodyweightStaging)
        let top = 0.5
        for pose in loop(g) {
            let f = staging.frame(pose).body
            for s in ["r", "l"] {
                let tip = V(try #require(f.heads["f3c.\(s)"]))
                #expect(tip.z > top && tip.z < top + 0.04, "\(s) \(tip.z)")
                let fore = (try at(f, "hand.\(s)") - (try at(f, "ulna.\(s)"))).unit, hand = (try at(f, "f3a.\(s)") - (try at(f, "hand.\(s)"))).unit
                #expect(acos(max(-1, min(1, fore.dot(hand)))) * 180 / .pi < 43, "\(s) wrist")
            }
        }
        let low = staging.frame(g.keyframes[1].pose).body
        #expect(try at(low, "head").z < top - 0.05)
        #expect(try at(low, "ulna.r").z > 0.06)
    }

    /// The elbow rests on the inner side of the front thigh, and the forearm is about level at the start.
    @Test func theElbowRestsOnTheInnerThigh() throws {
        let (g, staging) = try arms("0152")
        let f = staging.frame(g.keyframes[0].pose).body
        let elbow = try at(f, "ulna.l"), hip = try at(f, "femur.l"), knee = try at(f, "shin.l"), thigh = knee - hip
        let share = (elbow - hip).dot(thigh) / thigh.dot(thigh), off = elbow - (hip + thigh * share)
        #expect(share > 0.6 && share < 0.98 && off.length < 0.14 && off.x < 0, "\(share) \(off)")
        #expect(try abs(at(f, "hand.l").z - elbow.z) < 0.08)
        #expect(try at(f, "shin.r").z < 0.09 && at(f, "foot.l").z < 0.12)
    }

    /// The trunk of a seated kickback is far over, as the text says.
    @Test func theSeatedKickbackBendsOver() throws {
        for id in ["0394", "1737", "0398", "1730"] {
            let (g, staging) = try arms(id), f = staging.frame(g.keyframes[0].pose).body
            let trunk = (try at(f, "neck") - (try at(f, "pelvis"))).unit
            #expect(asin(-trunk.y) * 180 / .pi > 55, "\(id)")
            #expect(try abs(at(f, "ulna.r").x - at(f, "humerus.r").x) < 0.12, "\(id) elbow")
        }
    }

    /// The band comes up from the foot of the working side, behind the arm.
    @Test func theBandComesUpBehindTheArm() throws {
        for id in ["3939", "4680", "4140"] {
            let (g, staging) = try arms(id), f = staging.frame(g.keyframes[0].pose).body
            let tie = try #require(staging.ties["r"])
            #expect(try abs(tie.x - at(f, "toes.r").x) < 0.03, "\(id)")
            #expect(try at(f, "hand.r").y > at(f, "humerus.r").y - 0.01, "\(id)")
            // The band goes past the wrist and the elbow, not through the forearm.
            for pose in loop(g, 12) {
                let (f, props) = staging.frame(pose)
                let elbow = try at(f, "ulna.r"), wrist = try at(f, "hand.r"), fore = wrist - elbow
                let ring = V(try #require(props.first { $0.shape == .sphere && $0.finish == .metal }).center)
                let off = ring - elbow - fore * ((ring - elbow).dot(fore) / fore.dot(fore))
                #expect((ring - elbow).dot(fore.unit) > fore.length || off.length > 0.045, "\(id) \(off.length)")
            }
        }
    }

    /// Both hands hold the lower edge of the plate between the fingers and the thumbs, and the bottle like a bar.
    @Test func bothHandsHoldThePlateAndTheBottle() throws {
        let (g, staging) = try arms("4092")
        for pose in loop(g, 8) {
            let (f, props) = staging.frame(pose)
            let plate = try #require(props.first { $0.finish == .plate && !staging.fixed.contains($0) })
            let axis = V.axis(of: plate), centre = V(plate.center)
            for s in ["r", "l"] {
                let finger = (try at(f, "f3c.\(s)") - centre).dot(axis), thumb = (try at(f, "f1c.\(s)") - centre).dot(axis)
                #expect(finger * thumb < 0 && abs(finger) < 0.05 && abs(thumb) < 0.06, "\(s) \(finger) \(thumb)")
                #expect(try (at(f, "f3c.\(s)") - centre).length < 0.15, "\(s)")
            }
        }
        #expect(try arms("6067").1.kinds.isEmpty)
    }

    /// The rear drive: across the chest, then the elbow out, then the straight arm.
    @Test func theRearDriveHasThreeSteps() throws {
        let (g, staging) = try arms("0204")
        #expect(g.keyframes.compactMap(\.phase) == ["Stretch", "Elbow out", "Straight"])
        let x = try g.keyframes.prefix(3).map { try at(staging.frame($0.pose).body, "ulna.r").x }
        #expect(x[0] > x[1] + 0.15 && abs(x[1] - x[2]) < 0.02)
    }


    /// In a forearm plank the forearm lies on the floor, the elbow below the shoulder.
    @Test func thePlankRestsOnTheForearms() throws {
        for id in ["0137", "4893"] {
            let g = try guide(id), staging = try #require(Stagings.make(g, body) as? TricepsBodyweightStaging)
            let f = staging.frame(g.keyframes[1].pose).body
            let elbow = try at(f, "ulna.r"), shoulder = try at(f, "humerus.r"), wrist = try at(f, "hand.r")
            #expect(elbow.z < 0.075 && abs(elbow.y - shoulder.y) < 0.06, "\(id) \(elbow) \(shoulder)")
            #expect(abs(elbow.z - wrist.z) < 0.05, "\(id)")
        }
    }
}

private extension Body3D.V {
    /// The long axis of a cylinder.
    static func axis(of piece: PropPiece) -> Body3D.V { (Body3D.M(piece.rotation) * Body3D.V(0, 0, 1)).unit }
}

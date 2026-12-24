import Foundation
import Testing
@testable import AccrueKit

/// The dips with their own equipment: rings, straps, one bar, a band, chairs, the floor.
struct DipStagingTests {
    let body = Body3D(rig: try! BodyRig.bundled())
    let catalog = try! Catalog.bundled()

    private func guide(_ id: String) throws -> HowToGuide {
        let ex = try #require(catalog.exercises.first { $0.id == id }, "\(id)")
        return try #require(catalog.howTo(for: ex))
    }

    private func staged(_ id: String) throws -> PropPlan {
        let plan = PropPlan(guide: try guide(id), body: body)
        #expect(plan.staging != nil, "\(id) is not staged")
        return plan
    }

    private func loop(_ plan: PropPlan) -> [(body: BodyFrame, props: [PropPiece])] {
        (0...24).map { plan.frame(at: Double($0) / 24) }
    }

    private func at(_ f: BodyFrame, _ bone: String) throws -> [Double] { try #require(f.heads[bone], "\(bone)") }

    /// How far a bone moves on one axis over the loop.
    private func sweep(_ frames: [(body: BodyFrame, props: [PropPiece])], _ bone: String, _ axis: Int) throws -> Double {
        let v = try frames.map { try at($0.body, bone)[axis] }
        return (v.max() ?? 0) - (v.min() ?? 0)
    }

    @Test func eachShownDipHasAStagingAndEachUnclearNameIsPending() throws {
        for ex in catalog.exercises where ex.familyID == "dip" && !ex.hidden {
            let made = Stagings.make(try #require(catalog.howTo(for: ex)), body)
            #expect((made == nil) == ex.demoPending || ex.name == "reverse dip", "\(ex.id) \(ex.name)")
        }
    }

    @Test func ringsAndStrapsCarryTheHandsFromTheBeam() throws {
        for (id, handles, feet) in [("0677", DipRingStaging.Handles.rings, DipRingStaging.Feet.free), ("1072", .straps, .free),
                                    ("1103", .straps, .free), ("1093", .straps, .under), ("1095", .straps, .legsOut)] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? DipRingStaging, "\(id)")
            #expect(staging.handles == handles && staging.feet == feet, "\(id)")
            let frames = loop(plan)
            for f in frames {
                for s in ["r", "l"] {
                    // The middle of the fist stays on its handle.
                    let k = try at(f.body, "f3a.\(s)"), h = staging.hold(s)
                    #expect(hypot(hypot(k[0] - h.x, k[1] - h.y), k[2] - h.z) < 0.06, "\(id) hand.\(s)")
                    let ankle = try at(f.body, "foot.\(s)")
                    if feet == .free { #expect(ankle[2] > 0.1, "\(id) feet off the floor \(ankle[2])") }
                    if feet == .under { #expect(abs(ankle[2] - body.ankleHeight) < 0.005, "\(id)") }
                }
            }
            if feet != .free {
                #expect(try sweep(frames, "foot.r", 1) < 0.005 && sweep(frames, "foot.r", 2) < 0.005, "\(id)")
            }
            let sunk = try sweep(frames, "humerus.r", 2)
            #expect(sunk > 0.15, "\(id) \(sunk)")
        }
    }

    @Test func overBarDipsKeepTheBodyOnTheirSideOfTheBar() throws {
        for (id, behind) in [("2462", false), ("3313", false), ("3288", true)] {
            let plan = try staged(id)
            #expect(plan.staging is DipOverBarStaging, "\(id)")
            let frames = loop(plan)
            #expect(try sweep(frames, "hand.r", 2) < 0.06, "\(id)")
            for f in frames {
                // The straight bar is in front of the hips, the Korean bar behind them.
                let hand = try at(f.body, "f3a.r"), hips = try at(f.body, "pelvis")
                #expect(behind ? hips[1] < hand[1] : hips[1] > hand[1], "\(id)")
            }
            #expect(try sweep(frames, "humerus.r", 2) > 0.18, "\(id)")
        }
    }

    @Test func floorDipKeepsHandsAndFeetDownAndTheHipsUp() throws {
        for id in ["0815", "5110", "4364"] {
            let plan = try staged(id)
            #expect(plan.staging is DipFloorStaging, "\(id)")
            let frames = loop(plan)
            #expect(try sweep(frames, "foot.r", 2) < 0.005 && sweep(frames, "foot.r", 1) < 0.005, "\(id)")
            for f in frames {
                let hips = try at(f.body, "pelvis")[2], left = try at(f.body, "foot.l")[2]
                #expect(hips > 0.1, "\(id) \(hips)")
                #expect(id == "4364" ? left > 0.25 : left < 0.12, "\(id) left ankle \(left)")
            }
            #expect(try sweep(frames, "pelvis", 2) > 0.06, "\(id)")
        }
    }

    @Test func bandHangsFromBothBarsAndGetsLongerOnTheWayDown() throws {
        for (id, band) in [("4205", DipStaging.Band.shins), ("4719", .foot)] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? DipStaging)
            #expect(staging.band == band && plan.kinds == [.dipBars, .band], "\(id)")
            let length = loop(plan).map { f in
                f.props.filter { $0.shape == .cylinder && $0.finish == .accent && $0.size[0] < 0.03 }.map { $0.size[2] }.reduce(0, +)
            }
            #expect(length[0] < (length.min() ?? 0) + 0.02 && (length.max() ?? 0) > length[0] + 0.1, "\(id) \(length)")
        }
    }

    @Test func handsRestOnTwoBenchesOrTwoChairs() throws {
        for id in ["1753", "1754", "3387"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? BenchDipStaging, "\(id)")
            #expect(staging.apart, "\(id)")
            #expect(id == "3387" ? staging.feet == .heels : staging.feet == .raised)
            let frames = loop(plan)
            for f in frames {
                #expect(abs(try at(f.body, "f3a.r")[0] + BenchDipStaging.halfApart) < 0.03, "\(id)")
            }
        }
    }

    @Test func dipBeltLiesOnTheSkinOfTheHips() throws {
        for id in ["1755", "1767", "3313"] {
            let plan = try staged(id)
            for f in loop(plan) {
                let pelvis = try at(f.body, "pelvis")
                let belt = f.props.filter { $0.shape == .cylinder && $0.finish == .dark && abs($0.size[0] - 0.024) < 0.001 }
                #expect(belt.count == DipKit.hips.count * 2 - 2, "\(id) \(belt.count)")
                // The pelvis joint is well inside the ring: no link of the belt comes near it.
                for link in belt {
                    let d = hypot(hypot(link.center[0] - pelvis[0], link.center[1] - pelvis[1]), link.center[2] - pelvis[2])
                    #expect(d > 0.1 && d < 0.2, "\(id) \(d)")
                }
                let plate = try #require(f.props.first { $0.finish == .plate }, "\(id)")
                #expect(plate.center[2] < pelvis[2] - 0.1, "\(id)")
                if id != "3313" { #expect(plate.center[1] < pelvis[1], "\(id)") }
            }
        }
    }

    /// The angle at bone `b` between the lines to `a` and `c`, as a bend: 0 is straight.
    private func bend(_ f: BodyFrame, _ a: String, _ b: String, _ c: String) throws -> Double {
        let p = Body3D.V(try at(f, a)), q = Body3D.V(try at(f, b)), r = Body3D.V(try at(f, c))
        return acos(min(1, max(-1, (q - p).unit.dot((r - q).unit)))) * 180 / .pi
    }

    /// The two ends of a rod.
    private func ends(_ p: PropPiece) -> (Body3D.V, Body3D.V) {
        let half = Body3D.M(p.rotation) * Body3D.V(0, 0, p.size[2] / 2), c = Body3D.V(p.center)
        return (c - half, c + half)
    }

    /// The whole body's centre of mass in front of (+) or behind (-) the bar's axis, metres.
    /// `balance` leaves the arms out, so this adds them: 2.8 % of the mass for each upper arm and
    /// 2.2 % for each forearm with the hand (Winter).
    private func overBar(_ f: BodyFrame) throws -> Double {
        let g = f.rotations.mapValues { Body3D.M($0) }, h = f.heads.mapValues { Body3D.V($0) }
        var sum = body.balance(g, h).y * 0.9
        for s in ["r", "l"] {
            let shoulder = try at(f, "humerus.\(s)")[1], elbow = try at(f, "ulna.\(s)")[1], hand = try at(f, "hand.\(s)")[1]
            sum += (shoulder + (elbow - shoulder) * 0.436) * 0.028 + (elbow + (hand - elbow) * 0.6) * 0.022
        }
        return -sum
    }

    @Test func dipMachineHandlesAreBesideTheHips() throws {
        for id in ["0591", "1451", "1871"] {
            let plan = try staged(id), g = try guide(id)
            let start = plan.frame(at: 0).body
            let press = plan.frame(at: try #require(g.keyframes.first { $0.phase == "Press" }).t).body
            for f in [start, press] {
                let behind = try at(f, "f3a.r")[1] - at(f, "femur.r")[1]
                #expect(abs(behind) < 0.1, "\(id) \(behind)")
            }
            #expect(abs(try bend(start, "humerus.r", "ulna.r", "hand.r") - 90) < 8, "\(id)")
            #expect(try bend(press, "humerus.r", "ulna.r", "hand.r") < 8, "\(id)")
            // The upper arm hangs at the end of the press; it does not reach back round the pad.
            #expect(try at(press, "ulna.r")[1] - at(press, "humerus.r")[1] < 0.06, "\(id)")
        }
    }

    @Test func benchDipKeepsTheLegsLongAndTheHeelsStill() throws {
        for (id, most) in [("0830", 38.0), ("2346", 38), ("4728", 38), ("3387", 38),
                           ("0812", 37), ("0813", 37), ("4360", 37), ("4729", 37), ("1753", 37), ("1754", 37)] {
            let frames = loop(try staged(id))
            for f in frames {
                let knee = try bend(f.body, "femur.r", "shin.r", "foot.r")
                #expect(knee < most, "\(id) knee \(knee)")
            }
            #expect(try sweep(frames, "foot.r", 1) < 0.005 && sweep(frames, "foot.r", 2) < 0.005, "\(id)")
            // The legs bend a little more in the middle of the move than in the held postures.
            let plan = try staged(id)
            for key in try guide(id).keyframes where key.phase != nil {
                let knee = try bend(plan.frame(at: key.t).body, "femur.r", "shin.r", "foot.r")
                #expect(knee < (most == 38 ? 38 : 30), "\(id) \(key.phase ?? "") knee \(knee)")
            }
        }
    }

    /// How deep a round weight is inside the hips, the waist, the ribs or the chest, metres.
    private func depthInTrunk(_ p: PropPiece, _ f: BodyFrame) -> Double {
        let bones = Set(["pelvis", "lumbar", "thorax"])
        let rods = body.bulk(f.rotations.mapValues { Body3D.M($0) },
                             f.heads.filter { bones.contains($0.key) }.mapValues { Body3D.V($0) }, walls: false)
        let turn = Body3D.M(p.rotation), c = Body3D.V(p.center)
        var deepest = -1.0
        for end in [-0.5, 0, 0.5] {
            for k in 0..<36 {
                let a = Double(k) * .pi / 18
                let q = c + turn * Body3D.V(cos(a) * p.size[0] / 2, sin(a) * p.size[0] / 2, end * p.size[2])
                for rod in rods {
                    let line = rod.b - rod.a, u = min(1, max(0, (q - rod.a).dot(line) / max(1e-9, line.dot(line))))
                    let d = q - (rod.a + line * u)
                    deepest = max(deepest, rod.ra - d.dot(d).squareRoot())
                }
            }
        }
        return deepest
    }

    @Test func weightOnTheLapStaysOutOfTheBelly() throws {
        for id in ["0830", "1754", "4728", "4729"] {
            let base = try guide(id)
            for variation in [nil] + base.variations.map(\.id) {
                let g = base.with(variation: variation), plan = PropPlan(guide: g, body: body)
                var frames = (0...24).map { plan.frame(at: Double($0) / 24) }
                for m in g.steps.flatMap(\.mistakes) {
                    guard let pose = m.pose, let hold = g.hold(of: m.phase) else { continue }
                    frames.append(plan.frame(at: hold.lowerBound, fault: pose))
                }
                for (i, f) in frames.enumerated() {
                    let weights = f.props.filter { $0.shape == .cylinder && ($0.finish == .plate || $0.finish == .dark) }
                    #expect(!weights.isEmpty)
                    for w in weights {
                        let depth = depthInTrunk(w, f.body)
                        #expect(depth < 0.025, "\(id) \(variation ?? "") frame \(i) \(depth)")
                    }
                }
            }
        }
    }

    @Test func leanPictureChangesOnlyTheTrunk() throws {
        for id in ["0129", "0812", "0830", "1753", "1754", "2346", "3387", "4728", "4729"] {
            let g = try guide(id), plan = PropPlan(guide: g, body: body)
            let m = try #require(g.steps.flatMap(\.mistakes).first { $0.id == "lean" }, "\(id)")
            let t = try #require(g.hold(of: m.phase)).lowerBound
            let right = plan.frame(at: t).body, wrong = plan.frame(at: t, fault: try #require(m.pose)).body
            let a = try bend(right, "humerus.r", "ulna.r", "hand.r"), b = try bend(wrong, "humerus.r", "ulna.r", "hand.r")
            #expect(abs(a - b) < 3, "\(id) elbow \(a) \(b)")
            #expect(try at(right, "neck")[1] - at(wrong, "neck")[1] > 0.1, "\(id)")
        }
    }

    @Test func shruggedShouldersStayUnderTheParallelHandles() throws {
        for id in ["0015", "0253"] {
            let g = try guide(id), plan = PropPlan(guide: g, body: body)
            for m in g.steps.flatMap(\.mistakes) where m.id == "shrug" {
                let hold = try #require(g.hold(of: m.phase))
                let f = plan.frame(at: hold.lowerBound, fault: try #require(m.pose)).body
                for s in ["r", "l"] {
                    let below = try PullUpStaging.barHeight - at(f, "humerus.\(s)")[2]
                    #expect(below > 0.06, "\(id) \(below)")
                }
            }
        }
    }

    @Test func overBarDipsAreBalancedOverTheBar() throws {
        // The Korean dip has the bar behind the body: the legs cannot bring all the weight back over it.
        for (id, top, low) in [("2462", 0.035, 0.06), ("3313", 0.035, 0.06), ("3288", 0.075, 0.075)] {
            let plan = try staged(id)
            for key in try guide(id).keyframes where key.phase != nil {
                let d = try overBar(plan.frame(at: key.t).body)
                #expect(abs(d) < (key.phase == "Top" ? top : low), "\(id) \(key.phase ?? "") \(d)")
            }
        }
    }

    @Test func beltChainStaysOnTheBodysSideOfTheStraightBar() throws {
        let plan = try staged("3313")
        for f in loop(plan) {
            for chain in f.props where chain.shape == .cylinder && chain.finish == .metal && abs(chain.size[0] - 0.01) < 0.001 {
                let (a, b) = ends(chain)
                for k in 0...20 {
                    let p = a + (b - a) * (Double(k) / 20)
                    #expect(hypot(p.y, p.z - DipOverBarStaging.barHeight) > 0.03, "chain at the bar")
                    #expect(p.z < DipOverBarStaging.barHeight - 0.03 || p.y > 0.01, "chain in front of the bar \(p)")
                }
            }
        }
    }

    @Test func tooDeepPicturesAreClearlyDeeper() throws {
        for ex in catalog.exercises where ex.familyID == "dip" && !ex.hidden && !ex.demoPending {
            let g = try guide(ex.id), plan = PropPlan(guide: g, body: body)
            for m in g.steps.flatMap(\.mistakes) where m.id == "too-deep" {
                let t = try #require(g.hold(of: m.phase)).lowerBound
                let right = try at(plan.frame(at: t).body, "humerus.r")[2]
                let wrong = try at(plan.frame(at: t, fault: try #require(m.pose)).body, "humerus.r")[2]
                #expect(right - wrong > 0.1, "\(ex.id) \(right - wrong)")
            }
        }
    }

    @Test func wideDipStopsAtTheTaughtDepth() throws {
        for id in ["2363", "2364"] {
            let plan = try staged(id), t = try #require(guide(id).keyframes.first { $0.phase == "Bottom" }).t
            let f = plan.frame(at: t).body
            let below = try at(f, "ulna.r")[2] - at(f, "humerus.r")[2]
            #expect(below > 0 && below < 0.06, "\(id) \(below)")
        }
    }

    @Test func textOnWeightsIsOnlyOnWeightedDips() throws {
        for ex in catalog.exercises where ex.familyID == "dip" && !ex.hidden && !ex.demoPending {
            // The family's own text has no subtype.
            guard let sub = catalog.subtype(for: ex) else { continue }
            let words = (sub.change + (sub.setup ?? []).joined()).lowercased()
            let said = words.contains("dip belt") || words.contains("on your lap") || words.contains("plate from a belt")
            #expect(said == ["weighted", "dumbbell"].contains(ex.equipment), "\(ex.id) \(ex.name)")
        }
    }

    @Test func variationMayHaveItsOwnMuscles() throws {
        var g = try guide("0251")
        let own = MuscleSet(primary: ["triceps"], secondary: ["chest"])
        g.variations = [Variation(id: "a", name: "A", note: "A", muscles: own), Variation(id: "b", name: "B", note: "B")]
        #expect(g.with(variation: "a").muscles == own)
        #expect(g.with(variation: "b").muscles == g.muscles && g.with(variation: nil).muscles == g.muscles)
        // The field is optional in the catalog's JSON.
        let read = try JSONDecoder().decode([Variation].self, from: Data("""
            [{"id": "a", "name": "A", "note": "A", "muscles": {"primary": ["triceps"], "secondary": ["chest"]}},
             {"id": "b", "name": "B", "note": "B"}]
            """.utf8))
        #expect(read[0].muscles == own && read[1].muscles == nil)
    }

    @Test func eachDipSubtypeHasItsOwnText() throws {
        let family = try #require(catalog.families["dip"])
        for sub in family.subtypes {
            #expect(sub.setup?.isEmpty == false && sub.cues?.isEmpty == false && sub.mistakes?.isEmpty == false, "\(sub.id)")
            #expect(sub.steps?.isEmpty == false && sub.breathing != nil && sub.tempo != nil && sub.muscles != nil, "\(sub.id)")
        }
    }
}

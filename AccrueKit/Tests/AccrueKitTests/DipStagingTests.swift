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
                #expect(plate.center[2] < pelvis[2] - 0.1 && plate.center[1] < pelvis[1], "\(id)")
            }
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

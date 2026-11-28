import Foundation
import Testing
@testable import AccrueKit

/// The shared fallbacks that every family's plain picture goes through: lying bodies with their
/// feet down, a bar seated on the body, one arm at a time, bands and chains, a face-down incline
/// pad, and a standing body balanced over its feet.
struct SharedStagingTests {
    typealias V = Body3D.V

    let body = Body3D(rig: try! BodyRig.bundled())
    let catalog = try! Catalog.bundled()

    private func guide(_ name: String) throws -> HowToGuide {
        let ex = try #require(catalog.exercises.first { $0.name == name }, "\(name)")
        return try #require(catalog.howTo(for: ex))
    }

    private func plan(_ name: String) throws -> PropPlan { PropPlan(guide: try guide(name), body: body) }

    private func at(_ f: BodyFrame, _ bone: String) throws -> V { V(try #require(f.heads[bone], "\(bone)")) }

    /// The bend at a joint from three heads, in degrees (0 is straight).
    private func bend(_ f: BodyFrame, _ a: String, _ b: String, _ c: String) throws -> Double {
        let u = (try at(f, b) - (try at(f, a))).unit, v = (try at(f, c) - (try at(f, b))).unit
        return acos(min(1, max(-1, u.dot(v)))) * 180 / .pi
    }

    /// The postures the app holds.
    private func postures(_ p: PropPlan) -> [(body: BodyFrame, props: [PropPiece])] {
        KeyPoses(p.guide).shots.map { p.frame($0.pose, at: $0.start) }
    }

    private func bar(_ props: [PropPiece]) -> PropPiece? {
        props.first { $0.shape == .cylinder && $0.finish == .metal && $0.size[2] > 1.2 }
    }

    @Test func lyingOnABenchPutsTheFeetOnTheFloor() throws {
        for name in ["barbell bench press (knees at 90 degrees)", "dumbbell around pullover", "dumbbell lying extension (across face)"] {
            for (f, _) in postures(try plan(name)) {
                for s in ["r", "l"] {
                    let ankle = try at(f, "foot.\(s)")
                    #expect(ankle.z < 0.13, "\(name) ankle \(s) at \(ankle.z)")
                    let knee = try bend(f, "femur.\(s)", "shin.\(s)", "foot.\(s)")
                    #expect(knee > 60 && knee < 110, "\(name) knee \(s) \(knee)")
                }
            }
        }
    }

    @Test func feetOnABenchStayUp() throws {
        let p = try plan("floor crunch feet on bench")
        #expect(p.lift == 0)
        for (f, _) in postures(p) {
            #expect(try at(f, "pelvis").z < 0.3)
            #expect(try at(f, "foot.r").z > 0.3)
        }
    }

    @Test func barOnTheBackSitsOnTheUpperTraps() throws {
        for (f, props) in postures(try plan("weighted squat")) {
            let b = V(try #require(bar(props)).center), neck = try at(f, "neck")
            // Behind the base of the neck, on the upper trapezius, in the rib cage's own axes:
            // not up at the head.
            let thorax = Body3D.M(try #require(f.rotations["thorax"]))
            let local = thorax.t * (b - neck)
            #expect(local.y > 0.04 && local.y < 0.13, "bar \(local) from the neck")
            #expect(abs(local.z) < 0.06, "bar \(local) from the neck")
        }
    }

    @Test func frontRackSitsOnTheFrontOfTheShoulders() throws {
        for (f, props) in postures(try plan("barbell front squat (from blocks)")) {
            let b = V(try #require(bar(props)).center), neck = try at(f, "neck")
            let shoulders = (try at(f, "humerus.r") + (try at(f, "humerus.l"))) * 0.5
            // In front of the throat, about as high as the shoulders.
            #expect(neck.y - b.y > 0.05 && neck.y - b.y < 0.2, "bar \(b) neck \(neck)")
            #expect(abs(b.z - shoulders.z) < 0.1, "bar \(b) shoulders \(shoulders)")
            // Elbows high: up in front, well above the hands' lowest reach.
            let elbow = try at(f, "ulna.r")
            #expect(elbow.z > shoulders.z - 0.2, "elbow \(elbow)")
        }
    }

    @Test func zercherBarSitsInTheElbows() throws {
        for (f, props) in postures(try plan("barbell zercher squat")) {
            let b = V(try #require(bar(props)).center)
            let elbows = (try at(f, "ulna.r") + (try at(f, "ulna.l"))) * 0.5
            #expect((b - elbows).length < 0.15, "bar \(b) elbows \(elbows)")
        }
    }

    @Test func oneArmWorksWithOneHand() throws {
        let p = try plan("barbell one arm bent over row")
        let hands = try #require(p.hands)
        #expect(hands.stance.oneArm == "r")
        #expect(hands.stance.free == .thigh)
        for (f, props) in postures(p) {
            let b = V(try #require(bar(props)).center)
            #expect((b - (try at(f, "f3a.r"))).length < 0.12)
            #expect((b - (try at(f, "f3a.l"))).length > 0.3)
            // The feet are staggered: the free side's foot in front.
            #expect(try at(f, "foot.l").y < (try at(f, "foot.r")).y - 0.2)
        }
    }

    @Test func oneArmOnASupportHoldsOneDumbbell() throws {
        let p = try plan("dumbbell single arm chest supported row")
        for (f, props) in postures(p) {
            let bells = props.filter { $0.finish == .plate || $0.finish == .metal && $0.shape == .cylinder }
            let near = { (s: String) throws -> Bool in
                let hand = try at(f, "f3a.\(s)")
                return bells.contains { (V($0.center) - hand).length < 0.2 }
            }
            #expect(try near("r"))
            #expect(try !near("l"))
        }
    }

    @Test func benchBandsTieToTheBenchNotTheFeet() throws {
        let p = try plan("band bench press")
        let (f, props) = p.frame(at: 0)
        let bands = props.filter { $0.finish == .accent && $0.shape == .cylinder }
        #expect(!bands.isEmpty)
        let feet = [try at(f, "foot.r"), try at(f, "foot.l")]
        for s in ["r", "l"] {
            let anchor = try #require(p.bandTo[s])
            #expect(anchor.z < 0.15)
            #expect(feet.allSatisfy { ($0 - anchor).length > 0.4 }, "anchor \(anchor)")
        }
    }

    @Test func chainsAndBandsHangFromTheSleeves() throws {
        let chains = try plan("barbell squat with chains")
        #expect(chains.accommodation == .chains)
        let (_, props) = chains.frame(at: 0)
        // A heap of chain on the floor under each sleeve.
        #expect(props.filter { $0.shape == .box && $0.finish == .metal && abs($0.size[0] - 0.22) < 1e-6 }.count == 2)
        let banded = try plan("barbell banded bench press")
        #expect(banded.accommodation == .bands)
        let (_, bandProps) = banded.frame(at: 0)
        let b = V(try #require(bar(bandProps)).center)
        // A band from each sleeve down to the floor, outside the hands.
        let ends = bandProps.filter { $0.finish == .accent }.map { V($0.center) }
        #expect(ends.count >= 4)
        #expect(ends.allSatisfy { abs($0.x - b.x) > 0.6 })
    }

    @Test func inclinePadComesUpUnderTheChestAndTheArmsHang() throws {
        let g = try guide("barbell incline row")
        let s = try #require(Stagings.make(g, body) as? PostureStaging)
        let pad = try #require(s.fixed.first { $0.finish == .pad })
        let (f, _) = s.frame(g.keyframes[0].pose)
        let shoulders = (try at(f, "humerus.r") + (try at(f, "humerus.l"))) * 0.5
        // The pad's top edge: its far end up the trunk.
        let along = Body3D.M(pad.rotation) * V(0, 1, 0)
        let top = [V(pad.center) + along * (pad.size[1] / 2), V(pad.center) - along * (pad.size[1] / 2)].max { $0.z < $1.z }!
        let trunk = (try at(f, "neck") - (try at(f, "pelvis"))).unit
        #expect((shoulders - top).dot(trunk) < 0.08, "pad top \(top) shoulders \(shoulders)")
        // The arms hang straight at the reach.
        #expect(try bend(f, "humerus.r", "ulna.r", "hand.r") < 15)
    }

    @Test func plainStandingBodyStandsOverItsFeet() throws {
        for name in ["lateral raise arms (form check)", "dumbbell biceps curl", "dumbbell standing overhead press"] {
            for (f, _) in postures(try plan(name)) {
                let ankles = (try at(f, "foot.r") + (try at(f, "foot.l"))) * 0.5
                let neck = try at(f, "neck")
                // The neck straight over the feet, a little ahead of the ankles (Lakie & Loram).
                let ahead = ankles.y - neck.y
                #expect(ahead > -0.03 && ahead < 0.1, "\(name) neck ahead \(ahead)")
            }
        }
    }

    @Test func squatFeetStayPlanted() throws {
        for (f, _) in postures(try plan("weighted squat")) {
            let apart = (try at(f, "foot.r") - (try at(f, "foot.l"))).flat.length
            #expect(apart > 0.2, "feet \(apart) apart")
            #expect(try at(f, "foot.r").z < 0.12)
        }
    }
}

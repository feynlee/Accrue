import Foundation
import Testing
@testable import AccrueKit

/// What the shown overhead presses must keep: where the weight rests, how the arms finish, and
/// that nothing passes through the body, in every held posture and in the moves between them.
struct OverheadPressTests {
    typealias V = Body3D.V

    let body = Body3D(rig: try! BodyRig.bundled())
    let catalog = try! Catalog.bundled()

    private func plan(_ id: String) throws -> PropPlan {
        let ex = try #require(catalog.exercises.first { $0.id == id }, "\(id)")
        return PropPlan(guide: try #require(catalog.howTo(for: ex)), body: body)
    }

    private func at(_ f: BodyFrame, _ bone: String) throws -> V { V(try #require(f.heads[bone], "\(bone)")) }

    /// The frames of one loop as the app plays it, held postures and moves.
    private func movie(_ p: PropPlan, _ count: Int = 96) -> [(t: Double, body: BodyFrame, props: [PropPiece])] {
        let motion = KeyPoses(p.guide)
        return (0..<count).map { i in
            let t = Double(i) / Double(count)
            let (f, props) = p.frame(motion.pose(at: t), at: t)
            return (t, f, props)
        }
    }

    /// The held postures by name.
    private func held(_ p: PropPlan, _ phase: String) throws -> (body: BodyFrame, props: [PropPiece]) {
        let shots: [KeyPoses.Shot] = KeyPoses(p.guide).shots
        let found = shots.filter { $0.keyframe.phase == phase }.first
        let shot = try #require(found, "\(phase)")
        return p.frame(shot.pose, at: shot.start)
    }

    private func degrees(_ a: V, _ b: V) -> Double { acos(min(1, max(-1, a.unit.dot(b.unit)))) * 180 / .pi }

    @Test func aBandUnderTheFeetStaysOutsideTheBody() throws {
        for id in ["0698", "0997", "2996", "5204", "5205"] {
            let p = try plan(id)
            #expect(p.staging is BandPressStaging, "\(id)")
            for (t, f, props) in movie(p, id == "0698" ? 48 : 8) {
                let band = props.filter { $0.finish == .accent && $0.shape == .cylinder && $0.size[0] / 2 > 0.006 }
                try #require(band.count >= 2, "\(id) \(t)")
                for piece in band {
                    let c = V(piece.center), axis = Body3D.M(piece.rotation) * V(0, 0, 1) * (piece.size[2] / 2)
                    for s in ["r", "l"] {
                        let room = BandKit.room(c - axis, c + axis, BandPressStaging.front(body, f, s), skip: 0)
                        #expect(room > -0.002, "\(id) \(t): band \(-room) m into the body")
                    }
                }
                // It ends on the floor beside the foot, not in it.
                let low = band.map { min($0.center[2], $0.center[2] - abs((Body3D.M($0.rotation) * V(0, 0, 1)).z) * $0.size[2] / 2) }.min() ?? 1
                #expect(low > 0 && low < 0.02, "\(id) \(t): band ends at \(low)")
            }
        }
    }

    // MARK: Where the bar rests

    @Test func theBarStartsOnTheCollarbones() throws {
        for id in ["1162", "1456", "1457", "0091", "9694", "0774"] {
            let (f, props) = try held(try plan(id), "Rack")
            let bars = props.filter { $0.shape == .cylinder && $0.size[2] > 0.9 && $0.size[0] < 0.05 && abs((Body3D.M($0.rotation) * V(0, 0, 1)).x) > 0.9 }
            let shoulder = (try at(f, "humerus.r") + (try at(f, "humerus.l"))) * 0.5
            let bar = try #require(bars.map { V($0.center) }.min { ($0 - shoulder).length < ($1 - shoulder).length }, "\(id)")
            // 7 to 8 cm in front of the shoulder joints and 6 to 7 cm above them the bar lies on
            // the collarbones and the front deltoids of the model.
            let front = shoulder.y - bar.y, above = bar.z - shoulder.z
            #expect(front < 0.09 && above < 0.075, "\(id): bar \(front) m in front, \(above) m above")
            // Nearer than that it would be in the throat, and lower in the chest.
            #expect(front > 0.065 && above > 0.045, "\(id): bar \(front) m in front, \(above) m above, in the body")
            let fore = try at(f, "hand.r") - (try at(f, "ulna.r"))
            #expect(degrees(fore, V(0, 0, 1)) < 20, "\(id): forearm")
        }
    }

    // MARK: Landmine

    @Test func aLandminePressEndsHighInOneLine() throws {
        for id in ["5094", "4202", "10056", "3525", "9695"] {
            let p = try plan(id)
            let (a, _) = try held(p, "Start"), (b, _) = try held(p, "Press")
            let arm = try at(b, "hand.r") - (try at(b, "humerus.r"))
            #expect(asin(arm.unit.z) * 180 / .pi > 43, "\(id): the arm ends too low")
            #expect(degrees(arm, try at(b, "neck") - (try at(b, "pelvis"))) < 35, "\(id): the arm is off the trunk's line")
            for joint in ["foot.r", "foot.l", "toes.r", "toes.l"] {
                #expect((try at(a, joint) - (try at(b, joint))).length < 0.005, "\(id): \(joint) slides")
            }
        }
    }

    /// The front foot is flat, the back foot is on its ball, and the front knee is over the foot.
    @Test func aLandminePressStandsOnAFlatFrontFoot() throws {
        for (id, kneeling) in [("5094", false), ("4202", false), ("10056", false), ("3525", true), ("9695", true)] {
            let p = try plan(id)
            for phase in ["Start", "Press"] {
                let f = try held(p, phase).body, name = "\(id) \(phase)"
                let ankle = try at(f, "foot.l"), toes = try at(f, "toes.l"), knee = try at(f, "shin.l")
                #expect(abs(ankle.z - body.ankleHeight) < 0.005, "\(name): front ankle \(ankle.z) m up")
                let flat = try #require(body.head["foot.l"]).z - (try #require(body.head["toes.l"]).z)
                #expect(abs(ankle.z - toes.z - flat) < 0.005, "\(name): the front heel is up")
                #expect((try at(f, "foot.r")).z > body.ankleHeight + 0.03, "\(name): the back heel is down")
                #expect((try at(f, "toes.r")).z < 0.03, "\(name): the back toes are off the floor")
                let shin = knee - ankle
                let lean = atan2(-shin.y, shin.z) * 180 / .pi
                #expect(kneeling ? abs(lean) < 16 : lean > -5 && lean < 20, "\(name): front shin \(lean)")
                #expect(abs(shin.x) < 0.06, "\(name): the front knee is \(shin.x) m to the side of the foot")
                if kneeling { #expect(abs((try at(f, "shin.r")).z - FreeWeightLandmineStaging.downKnee) < 0.01, "\(name): the back knee is off the floor") }
            }
        }
    }

    @Test func aLandmineBandGoesUnderTheBackFoot() throws {
        for id in ["4202", "10056"] {
            for (t, f, props) in movie(try plan(id), 24) {
                let band = props.filter { $0.finish == .accent }, sides = band.filter { $0.shape == .cylinder }
                #expect(band.count == 3 && sides.count == 2, "\(id) \(t)")
                let ball = try at(f, "toes.r")
                for side in sides {
                    let c = V(side.center), half = Body3D.M(side.rotation) * V(0, 0, 1) * (side.size[2] / 2)
                    let low = [c - half, c + half].min { $0.z < $1.z } ?? c
                    #expect(low.z > 0 && low.z < 0.02 && abs(low.y - ball.y) < 0.01, "\(id) \(t): band ends at \(low)")
                    #expect(abs(low.x - ball.x) > 0.05, "\(id) \(t): the band goes into the foot")
                }
            }
        }
    }

    @Test func aSmithPressKeepsTheKneesOfTheFreePress() throws {
        for id in ["0747", "0772", "0766", "0774", "1224"] {
            let f = try held(try plan(id), "Lockout").body
            for s in ["r", "l"] {
                let bend = degrees((try at(f, "shin.\(s)")) - (try at(f, "femur.\(s)")), (try at(f, "foot.\(s)")) - (try at(f, "shin.\(s)")))
                #expect(bend < 6, "\(id): knee \(bend)")
            }
        }
    }

    /// The text about a kettlebell on a band, or a band under the foot, is only on the exercises that have it.
    @Test func bandTextIsOnlyOnTheBandedPresses() throws {
        func setup(_ id: String) throws -> String {
            let step = try plan(id).guide.steps.first { $0.kind == .setup }
            return try #require(step?.body, "\(id)").lowercased()
        }
        for id in ["1162", "0766", "5328", "5094", "3525", "9695"] {
            #expect(try !setup(id).contains("band"), "\(id)")
        }
        for id in ["3186", "4202", "10056"] {
            #expect(try setup(id).contains("band"), "\(id)")
        }
    }

    @Test func aLandmineBarPassesInFrontOfTheFace() throws {
        for id in ["5094", "10056", "3525", "9695"] {
            for (t, f, props) in movie(try plan(id), 144) {
                let g = f.rotations.mapValues { Body3D.M($0) }, h = f.heads.mapValues { V($0) }
                let sleeve = props[2]
                let axis = Body3D.M(sleeve.rotation) * V(0, 0, 1)
                let out = Body3D.wayOut(V(sleeve.center), axis: axis, half: sleeve.size[2] / 2, radius: sleeve.size[0] / 2,
                                        of: body.bulk(g, h, walls: false), front: Body3D.forward)
                #expect((out?.length ?? 0) < 0.012, "\(id) \(t): the bar is \(out?.length ?? 0) m in the body")
            }
        }
    }

    // MARK: The moves

    @Test func aKettlebellStaysBelowTheFistInTheMoves() throws {
        for id in ["0520", "0553", "2934", "3737"] {
            for (t, f, props) in movie(try plan(id)) {
                for s in ["r", "l"] {
                    let wrist = try at(f, "hand.\(s)")
                    let bells = props.filter { $0.shape == .sphere && $0.size[0] > 0.15 && (V($0.center) - wrist).length < 0.3 }
                    guard let bell = bells.first else { continue }
                    #expect(bell.center[2] < wrist.z, "\(id) \(t): bell above the hand")
                    #expect(degrees(wrist - (try at(f, "ulna.\(s)")), V(0, 0, 1)) < 20, "\(id) \(t): forearm")
                }
            }
        }
    }

    @Test func behindTheNeckTheHandsNeverComeInFront() throws {
        for id in ["0086", "0788", "0747"] {
            for (t, f, _) in movie(try plan(id)) {
                let hand = try at(f, "hand.r"), shoulder = try at(f, "humerus.r")
                #expect(hand.y > shoulder.y - 0.01, "\(id) \(t): the hand is \(shoulder.y - hand.y) m in front")
            }
        }
    }

    @Test func theHandsRiseAllTheWayUp() throws {
        for id in ["0765", "0091", "0427", "0405", "0553", "1162"] {
            let p = try plan(id), motion = KeyPoses(p.guide)
            var last = -Double.infinity
            for i in 0...60 {
                let t = 0.1 + 0.5 * Double(i) / 60
                let z = try at(p.frame(motion.pose(at: t), at: t).body, "hand.r").z
                #expect(z > last - 0.012, "\(id) \(t): the hand drops by \(last - z) m")
                last = z
            }
        }
    }

    // MARK: Mistakes and wrists

    @Test func leaningBackOnASeatTipsTheChestUp() throws {
        for id in ["0091", "0086", "0405", "0603", "0765"] {
            let p = try plan(id)
            let step = try #require(p.guide.steps.first { $0.mistakes.contains { $0.id.hasSuffix("lean-back") } }, "\(id)")
            let fault = try #require(step.mistakes.first { $0.id.hasSuffix("lean-back") }?.pose, "\(id)")
            let shots: [KeyPoses.Shot] = KeyPoses(p.guide).shots
            let found = shots.filter { $0.keyframe.phase == "Press" }.first
            let shot = try #require(found, "\(id)")
            let clean = p.frame(shot.pose, at: shot.start).body
            let lean = p.frame(Figure.applying(fault, to: shot.pose), at: shot.start).body
            func chest(_ f: BodyFrame) throws -> V { try at(f, "neck") - (try at(f, "thorax")) }
            #expect(degrees(try chest(clean), try chest(lean)) > 15, "\(id)")
            #expect(try at(lean, "pelvis").y < (try at(clean, "pelvis").y) - 0.05, "\(id): the hips stay")
        }
    }
}

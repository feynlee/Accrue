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
        // (3174 "knees at 90 degrees" is the bench family's legs-up press, feet off the floor,
        // so the plain barbell bench press stands in for it here.)
        for name in ["barbell bench press", "dumbbell around pullover", "dumbbell lying extension (across face)"] {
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
        #expect(p.staging is OneArmBentRowStaging)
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
        if p.staging is BenchPressStaging {
            // The bench family's band press runs the band round the upper back: nothing at the feet.
            for band in bands { #expect(feet.allSatisfy { (V(band.center) - $0).length > 0.4 }, "band at \(band.center)") }
            return
        }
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
        // The row family stages its bar rows on the incline with InclineRowStaging, which lies
        // the body on the pad with the same PostureStaging and puts the hands on the bar.
        let made = try #require(Stagings.make(g, body))
        let s = try #require((made as? InclineRowStaging)?.posture ?? made as? PostureStaging)
        let pad = try #require(s.fixed.first { $0.finish == .pad })
        let (f, _) = made.frame(g.keyframes[0].pose)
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

    @Test func landmineIsARigidBarFromAFloorPivot() throws {
        for name in ["landmine one arm bent over row", "landmine squat", "landmine banded press"] {
            let p = try plan(name)
            guard p.staging == nil else { continue }
            var lengths: [Double] = []
            for (f, props) in postures(p) {
                // The shaft starts at the pivot on the floor; the plate is on the pivot's side of the hands.
                let shaft = try #require(props.first { $0.shape == .cylinder && $0.finish == .metal && abs($0.size[0] / 2 - 0.014) < 0.001 })
                let axis = Body3D.M(shaft.rotation) * V(0, 0, 1), c = V(shaft.center)
                let ends = [c - axis * (shaft.size[2] / 2), c + axis * (shaft.size[2] / 2)]
                let pivot = try #require(ends.min { $0.z < $1.z })
                #expect(pivot.z < 0.12, "\(name) pivot at \(pivot.z)")
                let plate = try #require(props.first { $0.shape == .cylinder && $0.finish == .plate })
                let near = try at(f, "f3a.r")
                lengths.append((near - pivot).length)
                #expect((V(plate.center) - pivot).length < (near - pivot).length, "\(name) plate past the hands")
                // Not in the face or through the trunk.
                let fromHead = (V(plate.center) - (try at(f, "head"))).length
                #expect(fromHead > 0.22, "\(name) plate at the head \(fromHead)")
                // A banded press stands on its band: the band's low end is under a foot.
                if name.contains("banded") {
                    let bands = props.filter { $0.finish == .accent && $0.shape == .cylinder && abs($0.size[0] / 2 - 0.006) < 0.001 }
                    #expect(!bands.isEmpty, "\(name) no band")
                    for band in bands {
                        let a = Body3D.M(band.rotation) * V(0, 0, 1), m = V(band.center)
                        let low = [m - a * (band.size[2] / 2), m + a * (band.size[2] / 2)].min { $0.z < $1.z }!
                        let foot = min((low - (try at(f, "foot.r"))).length, (low - (try at(f, "foot.l"))).length)
                        #expect(low.z < 0.06 && foot < 0.15, "\(name) band end \(low) not under a foot")
                    }
                }
            }
            if name.contains("banded") {
                #expect(p.accommodation == .bands)
                #expect(p.cableTop.count == 2, "the band's foot end")
            }
        }
    }

    @Test func framingTakesInASledOnItsStrapsButNotABarsSleeves() throws {
        let p = try plan("barbell deadlift")
        let samples = (0...12).map { p.frame(at: Double($0) / 12).body }
        let plain = BodyFraming(guide: p.guide, samples: samples, pieces: p.fixed, forward: Body3D.forward)
        // A sled 2.6 m in front on the floor, and a bar 2.2 m long across the body at the shins.
        let sled = PropPlan.box(V(0, -2.6, 0.1), (0.7, 0.9, 0.2), .metal)
        let bar = PropPlan.rod(V(-1.1, -0.1, 0.2), V(1.1, -0.1, 0.2), 0.014, .metal)
        let withSled = BodyFraming(guide: p.guide, samples: samples, pieces: p.fixed + [sled], forward: Body3D.forward)
        let withBar = BodyFraming(guide: p.guide, samples: samples, pieces: p.fixed + [bar], forward: Body3D.forward)
        // The sled's far edge is inside the view; the bar changes the view no more than its margin did.
        #expect(withSled.center[1] - plain.center[1] < -0.9, "the view moves toward the sled")
        #expect(abs(-3.05 - withSled.center[1]) < withSled.radius, "sled out of frame")
        #expect(withSled.radius > plain.radius + 0.6)
        #expect(abs(withBar.radius - plain.radius) < 0.3)
        #expect(withBar.center == plain.center || abs(withBar.center[1] - plain.center[1]) < 0.01)
    }

    @Test func neutralGripTurnsTheHandlesFrontToBack() throws {
        for name in ["dumbbell hammer curl", "dumbbell standing palms in press"] {
            let p = try plan(name)
            guard p.staging == nil else { continue }
            for (f, props) in postures(p) {
                // The handle runs front to back across a thumbs-up hand: square to the line between the shoulders.
                let across = (try at(f, "humerus.l") - (try at(f, "humerus.r"))).unit
                for piece in props where piece.shape == .cylinder && abs(piece.size[2] - 0.26) < 0.01 {
                    let axis = Body3D.M(piece.rotation) * V(0, 0, 1)
                    #expect(abs(axis.dot(across)) < 0.5, "\(name) handle along the shoulders \(axis)")
                }
            }
        }
    }

    @Test func heldSquatSitsBackOnItsSupport() throws {
        for name in ["suspender squat", "suspension sumo squat"] {
            let p = try plan(name)
            guard p.staging == nil, let stance = p.hands?.stance else { continue }
            #expect(stance.supported, "\(name)")
            for (f, _) in postures(p) {
                // Both feet flat on the floor, the knees bent as the keyframes have them.
                for s in ["r", "l"] { #expect(try at(f, "foot.\(s)").z < 0.13, "\(name) foot \(s)") }
            }
        }
    }

    @Test func bosuSquatStandsTiltedOnTheDome() throws {
        let p = try plan("bosu ball squat")
        guard p.staging == nil, let stance = p.hands?.stance else { return }
        let dome = try #require(stance.dome)
        for (f, _) in postures(p) {
            for s in ["r", "l"] {
                let ankle = try at(f, "foot.\(s)")
                #expect(ankle.z > 0.2, "ankle \(s) on the dome at \(ankle.z)")
                // The sole lies on the dome's slope: tilted away from the middle.
                let sole = Body3D.M(try #require(f.rotations["foot.\(s)"])) * V(0, 0, 1)
                let away = (ankle - dome).flat.unit
                #expect(sole.dot(away) > 0.1, "foot \(s) not tilted with the dome")
            }
        }
    }

    @Test func safetyBarRidesOnTheBackWithHandlesInFront() throws {
        let p = try plan("safety bar good morning")
        guard p.staging == nil else { return }
        #expect(p.hands?.seat == .safety)
        for (f, props) in postures(p) {
            let neck = try at(f, "neck"), ribs = Body3D.M(try #require(f.rotations["thorax"]))
            #expect(props.contains { $0.finish == .pad }, "the yoke's pad")
            for s in ["r", "l"] {
                // The hand holds the handle's end in front of the chest, below the neck.
                let hand = ribs.t * (try at(f, "f3a.\(s)") - neck)
                #expect(hand.y < -0.2 && hand.z < 0 && hand.z > -0.3, "\(s) hand at \(hand)")
            }
        }
    }

    /// The ball of a kettlebell near a hand, the largest sphere.
    private func ball(_ props: [PropPiece], near hand: V) -> (at: V, radius: Double)? {
        props.filter { $0.shape == .sphere && $0.size[0] > 0.12 }.map { (V($0.center), $0.size[0] / 2) }
            .min { ($0.0 - hand).length < ($1.0 - hand).length }
    }

    private func press(_ id: String) throws -> PropPlan {
        let ex = try #require(catalog.exercises.first { $0.id == id }, "\(id)")
        return PropPlan(guide: try #require(catalog.howTo(for: ex)), body: body)
    }

    @Test func kettlebellLiesOnTheBackOfTheForearm() throws {
        for id in ["0539", "0546", "0547", "0520", "2932", "2934", "3737", "4244"] {
            let p = try press(id)
            for (i, (f, props)) in postures(p).enumerated() {
                for (s, m) in [("r", 1.0), ("l", -1.0)] {
                    let elbow = try at(f, "ulna.\(s)"), wrist = try at(f, "hand.\(s)"), shoulder = try at(f, "humerus.\(s)")
                    let fore = (wrist - elbow).unit
                    guard fore.z > 0.7, let bell = ball(props, near: wrist), (bell.at - wrist).length < 0.25 else { continue }
                    let name = "\(id) posture \(i + 1) \(s)"
                    // It touches the forearm just below the wrist and is not in it.
                    let along = (bell.at - wrist).dot(fore), off = (bell.at - wrist - fore * along).length - bell.radius
                    #expect(off > 0.015 && off < 0.04, "\(name) ball \(off) from the forearm's line")
                    #expect(along < -0.01 && along > -0.12, "\(name) ball \(along) along the forearm from the wrist")
                    // It lies on the back of the forearm: behind a long arm, outside a folded one.
                    let hand = Body3D.M(try #require(f.rotations["hand.\(s)"]))
                    #expect((hand * V(0, -1, 0)).dot((bell.at - wrist).unit) < -0.55, "\(name) ball not on the back of the hand")
                    let bend = try bend(f, "humerus.\(s)", "ulna.\(s)", "hand.\(s)")
                    let side = (bell.at - wrist - fore * along).unit
                    if bend < 25 { #expect(side.y > 0.8, "\(name) ball \(side) not behind the arm") }
                    if bend > 100 { #expect(side.x * -m > 0.2, "\(name) ball \(side) not outside the arm") }
                    // The wrist is straight.
                    let fist = (try at(f, "f3a.\(s)") - wrist).unit
                    #expect(fist.dot(fore) > 0.97, "\(name) wrist bent")
                    // Clear of the upper arm and the head.
                    let rods = body.bulk(f.rotations.mapValues { Body3D.M($0) }, f.heads.mapValues { V($0) }, walls: false)
                        + [BulkRod(a: shoulder, b: elbow, ra: 0.06, rb: 0.045)]
                    for rod in rods {
                        let t = Body3D.nearest(bell.at, bell.at, rod.a, rod.b).1
                        let gap = (bell.at - mix(rod.a, rod.b, t)).length - (rod.ra + (rod.rb - rod.ra) * t) - bell.radius
                        #expect(gap > -0.02, "\(name) ball \(-gap) into the body")
                    }
                }
            }
        }
    }

    @Test func bottomsUpKettlebellStandsAboveTheFist() throws {
        for id in ["3736", "2927", "4446", "9697"] {
            for (f, props) in postures(try press(id)) {
                let wrist = try at(f, "hand.r"), knuckles = try at(f, "f3a.r")
                let bell = try #require(ball(props, near: wrist))
                #expect(bell.at.z > knuckles.z + 0.1, "\(id) ball at \(bell.at.z), fist at \(knuckles.z)")
                #expect((bell.at - knuckles).unit.z > 0.75, "\(id) ball not above the fist")
            }
        }
    }

    @Test func dumbbellHandlesOfAPressMirrorEachOther() throws {
        // Palms forward: one line across the body. Palms in: front to back.
        for (id, forward) in [("0426", true), ("0405", true), ("4577", true), ("0290", true), ("5667", true), ("0427", false), ("0404", false)] {
            for (i, (f, props)) in postures(try press(id)).enumerated() {
                let left = (try at(f, "humerus.l") - (try at(f, "humerus.r"))).unit
                let handles = props.filter { $0.shape == .cylinder && $0.finish == .metal && abs($0.size[2] - 0.26) < 0.01 }
                #expect(handles.count == 2, "\(id)")
                for piece in handles {
                    let axis = Body3D.M(piece.rotation) * V(0, 0, 1), along = abs(axis.dot(left))
                    #expect(forward ? along > 0.9 : along < 0.4, "\(id) posture \(i + 1) handle \(axis)")
                }
                // The wrists stay in line with the forearms, within what a wrist bends.
                for s in ["r", "l"] {
                    let wrist = try at(f, "hand.\(s)")
                    let fore = (wrist - (try at(f, "ulna.\(s)"))).unit, fist = (try at(f, "f3a.\(s)") - wrist).unit
                    #expect(fore.dot(fist) > 0.77, "\(id) posture \(i + 1) wrist \(s) bent \(fore.dot(fist))")
                }
            }
        }
    }

    @Test func theFreeArmOfAOneArmCableExerciseStaysStillOnTheTrunk() throws {
        for id in ["1205", "10112", "10667", "5369", "0193", "9875", "4948", "6219", "1723", "0190"] {
            let p = try press(id)
            #expect(p.staging != nil, "\(id)")
            // The arm in the rib cage's own axes, from the base of the neck.
            var first: [String: V] = [:]
            for (i, (f, _)) in postures(p).enumerated() {
                let ribs = Body3D.M(try #require(f.rotations["thorax"])), neck = try at(f, "neck")
                for bone in ["humerus.l", "ulna.l", "hand.l"] {
                    let here = ribs.t * (try at(f, bone) - neck)
                    let moved = (here - (first[bone] ?? here)).length
                    if i == 0 { first[bone] = here }
                    #expect(moved < 0.01, "\(id) \(bone) moved \(moved) at posture \(i + 1)")
                }
            }
        }
    }

    @Test func aLeverMachinesArmsTakeTurnsWhenTheKeyframesDo() throws {
        let ex = try #require(catalog.exercises.first { $0.id == "0571" })
        var g = try #require(catalog.howTo(for: ex))
        // The family's rep with the right arm, then with the left; the other arm stays long.
        let reach = Keyframe(t: 0, pose: JointPose(angles: ["shoulderFlex": 80, "shoulderAbd": 10, "elbowFlex": 5, "elbowFlexL": 5]))
        func bent(_ t: Double, _ r: Double, _ l: Double) -> Keyframe {
            var p = reach.pose
            p.angles["elbowFlex"] = r
            p.angles["elbowFlexL"] = l
            p.scapula = Scapula(protraction: r > 50 || l > 50 ? -0.9 : 0.7, elevation: 0, upRot: 5)
            return Keyframe(t: t, pose: p)
        }
        g.keyframes = [bent(0, 5, 5), bent(0.25, 105, 5), bent(0.5, 5, 5), bent(0.75, 5, 105), bent(1, 5, 5)]
        let staging = try #require(PropPlan(guide: g, body: body).staging as? MachinePressStaging)
        #expect(staging.apart)
        let rest = staging.frame(g.keyframes[0].pose), right = staging.frame(g.keyframes[1].pose), left = staging.frame(g.keyframes[3].pose)
        func moved(_ a: BodyFrame, _ b: BodyFrame, _ s: String) throws -> Double { (try at(a, "hand.\(s)") - (try at(b, "hand.\(s)"))).length }
        #expect(try moved(right.body, rest.body, "r") > 0.3)
        #expect(try moved(right.body, rest.body, "l") < 0.01, "the left hand moved while the right pulled")
        #expect(try moved(left.body, rest.body, "l") > 0.3)
        #expect(try moved(left.body, rest.body, "r") < 0.01, "the right hand moved while the left pulled")
        // The two reps mirror each other.
        let r = try at(right.body, "hand.r"), l = try at(left.body, "hand.l")
        #expect((V(-r.x, r.y, r.z) - l).length < 0.01)
        // Both hands stay on their handles, and the arms' length does not change.
        for f in [rest, right, left] {
            for s in ["r", "l"] {
                let fist = try at(f.body, "f3a.\(s)")
                let grips = f.props.filter { $0.finish == .dark && $0.shape == .cylinder }.map { (V($0.center) - fist).length }
                #expect((grips.min() ?? 1) < 0.07, "\(s) hand off its handle")
            }
        }
    }

    @Test func aBandTiedBehindPassesOutsideTheArm() throws {
        // A press standing up, both arms, one arm and the arms in turn, on the plain picture.
        for name in ["band standing chest press", "band cross body one arm chest press", "band standing incline chest press",
                     "band standing alternate chest press", "band kneeling incline press"] {
            var g = try guide(name)
            g.contacts = ["feet"]
            func key(_ t: Double, _ flex: Double, _ abd: Double, _ rot: Double, _ elbow: Double) -> Keyframe {
                Keyframe(t: t, pose: JointPose(angles: ["trunk": 3, "shoulderFlex": flex, "shoulderAbd": abd, "shoulderRot": rot,
                                                        "elbowFlex": elbow, "forearm": 75, "hipFlex": 5, "kneeFlex": 8]))
            }
            g.keyframes = [key(0, 80, 12, 0, 5), key(0.3, 40, 45, 0, 70), key(0.5, 5, 55, 0, 105), key(0.8, 40, 45, 0, 70), key(1, 80, 12, 0, 5)]
            let p = PropPlan(guide: g, body: body, plain: true)
            #expect(p.bandBehind, "\(name)")
            for (i, (f, props)) in postures(p).enumerated() {
                let h = f.heads.mapValues { V($0) }
                let band = props.filter { $0.finish == .accent && $0.shape == .cylinder && $0.size[0] / 2 > 0.006 }
                #expect(!band.isEmpty, "\(name)")
                for piece in band {
                    let c = V(piece.center), axis = Body3D.M(piece.rotation) * V(0, 0, 1), half = piece.size[2] / 2
                    for s in ["r", "l"] {
                        // Off the skin; a drawn corner may cut in by a few millimetres.
                        let room = BandKit.room(c - axis * half, c + axis * half, BandKit.arm(s, h), skip: 0)
                        #expect(room > -0.004, "\(name) posture \(i + 1): band \(-room) into arm \(s)")
                    }
                }
                let shoulder = try at(f, "humerus.r")
                #expect(try #require(p.bandTo["r"]).y > shoulder.y + 0.2, "\(name) tied behind")
            }
        }
    }

    @Test func aBandUnderTheBackLeavesTheArmsFree() throws {
        // A press lying on the floor on the band.
        do {
            let name = "band standing chest press"
            var g = try guide(name)
            // On the back with bent knees, as on a bench, but with nothing below it.
            g.contacts = ["back", "feet"]
            g.keyframes = [(0.0, 90.0, 10.0, 5.0), (0.3, 50, 40, 70), (0.5, 15, 55, 95), (1, 90, 10, 5)].map { t, flex, abd, elbow in
                Keyframe(t: t, pose: JointPose(angles: ["trunk": -90, "hipFlex": 45, "kneeFlex": 90, "shoulderFlex": flex,
                                                        "shoulderAbd": abd, "elbowFlex": elbow, "forearm": 75]))
            }
            let p = PropPlan(guide: g, body: body, plain: true)
            #expect(p.bandBehind)
            try #require(!p.bandTo.isEmpty)
            for (i, (f, props)) in postures(p).enumerated() {
                let h = f.heads.mapValues { V($0) }
                for piece in props where piece.finish == .accent && piece.shape == .cylinder && piece.size[0] / 2 > 0.006 {
                    let c = V(piece.center), axis = Body3D.M(piece.rotation) * V(0, 0, 1), half = piece.size[2] / 2
                    for s in ["r", "l"] {
                        let room = BandKit.room(c - axis * half, c + axis * half, BandKit.arm(s, h), skip: 0)
                        #expect(room > -0.004, "\(name) posture \(i + 1): band \(-room) into arm \(s)")
                    }
                }
            }
        }
    }

    @Test func aBandHighRowIsTiedAboveTheHead() throws {
        for id in ["4147", "4148"] {
            let p = try press(id)
            guard p.staging == nil else { continue }
            let tie = try #require(p.bandTo["r"])
            for (f, _) in postures(p) {
                let head = try at(f, "head"), hand = try at(f, "hand.r"), chest = try at(f, "thorax")
                #expect(tie.z > head.z + 0.5 && tie.z < head.z + 0.85, "\(id) tie at \(tie.z), head \(head.z)")
                #expect(tie.z > hand.z && tie.y < min(hand.y, chest.y) - 0.3, "\(id) tie \(tie) not in front")
            }
        }
    }

    @Test func aBlockedBandGoesRoundTheOutside() {
        // A line straight through an upper arm that points forward.
        let arm = BulkRod(a: V(-0.2, 0, 1.4), b: V(-0.2, -0.3, 1.4), ra: 0.055, rb: 0.045)
        let points = BandKit.route(from: V(-0.18, -0.4, 1.4), to: V(-0.2, 0.8, 1.4), round: [arm], out: V(-1, 0, 0))
        #expect(points.count > 2)
        #expect(points.map(\.x).min()! < -0.25, "round the outside")
        for (a, b) in zip(points, points.dropFirst()) { #expect(BandKit.room(a, b, [arm], skip: 0) > -0.002) }
    }

    // MARK: One-arm landmine and lever rows

    @Test func aOneArmLandmineRowEndsBesideTheLowerRibs() throws {
        for name in ["landmine one arm bent over row", "landmine one arm bent over bench row", "lever one arm bent over row"] {
            var g = try guide(name)
            // Bent over with one arm working, as the one-arm keyframes have it.
            g.keyframes = [(0.0, 72.0, 0.0, 0.5), (0.25, -40, 100, -0.9), (0.5, -40, 100, -0.9), (1, 72, 0, 0.5)].map { t, flex, elbow, blade in
                var pose = JointPose(angles: ["trunk": 72, "neck": -10, "hipFlex": 90, "kneeFlex": 22, "ankleDorsi": 10,
                                              "shoulderFlex": flex, "shoulderAbd": 12, "elbowFlex": elbow])
                pose.scapula = Scapula(protraction: blade, elevation: 0, upRot: 4)
                return Keyframe(t: t, pose: pose)
            }
            let s = try #require(OneArmLandmineRowStaging(g, body), "\(name)")
            #expect(Stagings.make(g, body) is OneArmLandmineRowStaging, "\(name)")
            let motion = KeyPoses(g)
            var feet: [V] = [], fars: [Double] = []
            for i in 0...40 {
                let t = Double(i) / 40
                let (f, props) = s.frame(motion.pose(at: t))
                let h = f.heads.mapValues { V($0) }
                let hand = try #require(PropPlan.grip(f, "r")).point
                // A rigid bar: the hand stays one length from the pivot, behind on the floor. The
                // point is under the middle knuckle, up to 2.5 cm along the bar from the palm's middle.
                let far = (hand - s.arc.pivot).length
                #expect(abs(far - LandmineArc.length) < 0.025, "\(name) \(t)")
                fars.append(far)
                #expect(s.arc.pivot.y > h["pelvis"]!.y + 0.5 && s.arc.pivot.z < 0.1, "\(name)")
                // The plate stays off the trunk, the legs, the head and the working arm.
                let plate = try #require(props.first { $0.finish == .plate })
                let along = (V(plate.center) - s.arc.pivot).unit
                let rods = body.bulk(f.rotations.mapValues { Body3D.M($0) }, h, walls: false)
                #expect(LandmineArc.plateRoom(hand: hand, along: along, rods) > 0, "\(name) \(t)")
                #expect(LandmineArc.plateRoom(hand: hand, along: along, BandKit.arm("r", h)) > 0, "\(name) \(t)")
                #expect(plate.center[2] > LandmineArc.plate, "\(name) \(t)")
                feet.append(h["foot.r"]!)
            }
            #expect(feet.allSatisfy { ($0 - feet[0]).length < 0.005 })
            // The wrist tilts the knuckles by about 1 cm as the bar rises.
            #expect(fars.max()! - fars.min()! < 0.015, "\(name): the hand slides from \(fars.min()!) to \(fars.max()!) along the bar")
            let bottom = s.frame(g.keyframes[0].pose).body, top = s.frame(g.keyframes[1].pose).body
            #expect(try bend(bottom, "humerus.r", "ulna.r", "hand.r") < 10, "\(name)")
            let hand = try #require(PropPlan.grip(top, "r")).point, ribs = try at(top, "thorax")
            #expect(abs(hand.y - ribs.y) < 0.06, "\(name) hand \(hand.y - ribs.y) from the lower ribs")
            #expect(hand.z > ribs.z - 0.2, "\(name) hand \(ribs.z - hand.z) below the lower ribs")
            // The elbow comes level with the back but not past what a shoulder can do.
            let behind = OneArmLandmineRowStaging.extension(top.rotations.mapValues { Body3D.M($0) }, top.heads.mapValues { V($0) })
            #expect(behind > 10 && behind < 60, "\(name) \(behind)")
        }
    }

    // MARK: Fork levers

    @Test func aForkLeverIsRigidAndItsPlatesKeepTheirSize() throws {
        for name in ["lever deadlift", "lever t bar romanian deadlift", "lever romanian deadlift (plate loaded)",
                     "lever t bar row", "lever incline prone row", "lever hip thrust"] {
            let p = try plan(name)
            // The row levers may get a staging of their own.
            guard let s = p.staging as? MachineForkLeverStaging else {
                #expect(name.contains("row"), "\(name)")
                continue
            }
            #expect(!s.strapped)
            var lengths: [Double] = [], plates: [Double] = [], bends: [Double] = []
            for k in 0...40 {
                let (f, props) = p.frame(at: Double(k) / 40)
                let moving = props.dropFirst(p.fixed.count)
                let cross = try #require(moving.first { $0.shape == .cylinder && $0.finish == .dark && $0.size[2] > 0.5 })
                let c = V(cross.center)
                lengths.append((c - s.pivot).length)
                for piece in moving where piece.finish == .plate {
                    plates.append(piece.size[0])
                    #expect(piece.center[2] > piece.size[0] / 2, "\(name) plate in the floor at \(k)")
                }
                for side in ["r", "l"] {
                    let hand = try at(f, "f3a.\(side)")
                    #expect(V(0, hand.y - c.y, hand.z - c.z).length < 0.06, "\(name) hand \(side) at \(k)")
                }
                bends.append(try bend(f, "humerus.r", "ulna.r", "hand.r"))
                // The bar stays in front of the shins and thighs.
                if name.contains("deadlift") {
                    let knee = try at(f, "shin.r"), hip = try at(f, "femur.r"), ankle = try at(f, "foot.r")
                    for (a, b) in [(hip, knee), (knee, ankle)] {
                        let near = Body3D.nearest(c, c, a, b).1
                        #expect((V(0, c.y, c.z) - V(0, mix(a, b, near).y, mix(a, b, near).z)).length > 0.055, "\(name) bar in the leg at \(k)")
                    }
                }
            }
            #expect(lengths.max()! - lengths.min()! < 0.001, "\(name)")
            #expect(plates.max()! - plates.min()! < 1e-9 && plates.min()! > 0.1, "\(name)")
            if name.contains("deadlift") { #expect(bends.max()! < 12, "\(name) \(bends.max()!)") }
        }
    }

    // MARK: Standing on a bench

    @Test func aStiffLegDeadliftOnABenchStandsOnItAndGoesBelowTheFloorLimit() throws {
        for name in ["barbell stiff leg deadlift on bench", "dumbbell stiff leg deadlift on bench"] {
            let p = try plan(name)
            let s = try #require(p.staging as? RaisedHingeStaging, "\(name)")
            let top = s.stance.top, barbell = name.contains("barbell")
            #expect(p.kinds.contains(.bench))
            var lowest = Double.infinity, first: V?
            for k in 0...40 {
                let (f, props) = p.frame(at: Double(k) / 40)
                // Both feet flat on the bench, still, inside its edges, over nothing but its pad.
                for side in ["r", "l"] {
                    let ankle = try at(f, "foot.\(side)"), ball = try at(f, "toes.\(side)")
                    #expect(abs(ankle.z - top - body.ankleHeight) < 0.01, "\(name)")
                    #expect(abs(ball.x) < s.stance.half && ball.y > s.stance.front, "\(name)")
                    if side == "r" {
                        #expect((ankle - (first ?? ankle)).length < 0.005, "\(name)")
                        first = first ?? ankle
                    }
                    #expect(try bend(f, "femur.\(side)", "shin.\(side)", "foot.\(side)") < 20, "\(name)")
                    #expect(try bend(f, "humerus.\(side)", "ulna.\(side)", "hand.\(side)") < 12, "\(name)")
                }
                for piece in props.dropFirst(p.fixed.count) {
                    // Off the real floor, and nothing of the weight in the bench.
                    let low = piece.center[2] - (piece.finish == .plate ? piece.size[0] / 2 : 0)
                    #expect(low > 0, "\(name)")
                    if abs(piece.center[0]) < s.stance.half { #expect(piece.center[2] > top + 0.03, "\(name)") }
                    lowest = min(lowest, low)
                }
            }
            // The bar's plates go below what the lifter stands on; dumbbells to the tops of the feet.
            #expect(lowest < top + (barbell ? -0.015 : 0.24), "\(name) \(lowest - top)")
        }
    }

    // MARK: Arms in turn, as the app plays them

    /// How far each hand gets from where the loop starts, seen from the rib cage, in the first and in
    /// the second half of the loop as the app plays it (KeyPoses).
    private func played(_ p: PropPlan) throws -> (right: [Double], left: [Double]) {
        let motion = KeyPoses(p.guide)
        func wrist(_ f: BodyFrame, _ s: String) throws -> V {
            Body3D.M(try #require(f.rotations["thorax"])).t * (try at(f, "hand.\(s)") - (try at(f, "thorax")))
        }
        let first = p.frame(motion.shots[0].pose, at: motion.shots[0].start).body
        var right = [0.0, 0.0], left = [0.0, 0.0]
        for i in 0..<48 {
            // Past the quick move into the first posture, which belongs to the end of the loop.
            let t = (Double(i) + 0.5) / 48, half = i < 24 ? 0 : 1
            guard motion.index(at: t).into >= 1 else { continue }
            let f = p.frame(motion.pose(at: t), at: t).body
            right[half] = max(right[half], (try wrist(f, "r") - (try wrist(first, "r"))).length)
            left[half] = max(left[half], (try wrist(f, "l") - (try wrist(first, "l"))).length)
        }
        return (right, left)
    }

    @Test func alternatingArmsTakeTurnsAsTheAppPlaysThem() throws {
        var seen: Set<String> = []
        for ex in catalog.exercises where ex.name.lowercased().contains("alternat") {
            let g = try #require(catalog.howTo(for: ex))
            guard g.takesTurns else { continue }
            seen.insert(ex.id)
            let p = PropPlan(guide: g, body: body)
            #expect(p.staging is FreeWeightArmsStaging, "\(ex.id)")
            let m = try played(p)
            // A full rep of the right arm while the left waits, then the same rep of the left arm.
            #expect(m.right[0] > 0.2 && m.left[1] > 0.2, "\(ex.id) right \(m.right) left \(m.left)")
            #expect(m.left[0] < 0.02 && m.right[1] < 0.02, "\(ex.id) right \(m.right) left \(m.left)")
            #expect(abs(m.right[0] - m.left[1]) < 0.02, "\(ex.id) right \(m.right) left \(m.left)")
            // The second half is the first with the arms changed over.
            let shots = KeyPoses(g).shots
            #expect(shots.count % 2 == 0, "\(ex.id)")
            for (r, l) in zip(shots, shots.dropFirst(shots.count / 2)) {
                #expect(abs(l.start - r.start - 0.5) < 1e-9, "\(ex.id)")
                for key in FreeWeightArmsStaging.armKeys {
                    #expect(r.pose.angles[key] == l.pose.angles[key + "L"], "\(ex.id) \(key)")
                    #expect(r.pose.angles[key + "L"] == l.pose.angles[key], "\(ex.id) \(key)")
                }
            }
            // The steps and the mistakes show the right arm at work, in the first half.
            for step in g.steps { #expect(step.window.upperBound <= 0.75, "\(ex.id) \(step.title) \(step.window)") }
            #expect(g.faultT < 0.5 && g.middleHold < 0.5, "\(ex.id)")
            let t = g.middleHold, right = KeyPoses(g).pose(at: t)
            #expect(right.angles != shots[0].pose.angles, "\(ex.id) the mistakes show the start")
            // A second call changes nothing.
            #expect(g.armsInTurn() == g, "\(ex.id)")
        }
        #expect(seen.isSuperset(of: ["0285", "0387", "0388", "0414", "0415", "0520", "3546", "3972", "4065", "4067", "4852", "6148"]))
    }

    @Test func keyframesWithTheirOwnLeftArmStayAsTheyAre() throws {
        // A subtype that already lists the turns ("Top", "Right bottom", "Both up", "Left bottom").
        var g = try guide("dumbbell standing alternate overhead press")
        g.takesTurns = false
        #expect(g.armsInTurn() == g)
        // Both arms together stay together.
        let both = try guide("dumbbell seated shoulder press")
        #expect(!both.takesTurns && both.keyframes.allSatisfy { $0.pose.angles["elbowFlexL"] == nil })
    }

    @Test func holdsStayStillAsTheAppPlaysThem() throws {
        for name in ["weighted front raise hold", "standing isometric biceps hold"] {
            let p = try plan(name)
            #expect(p.staging is FreeWeightArmsStaging, "\(name)")
            let m = try played(p)
            #expect((m.right + m.left).allSatisfy { $0 < 0.03 }, "\(name) right \(m.right) left \(m.left)")
        }
    }
}

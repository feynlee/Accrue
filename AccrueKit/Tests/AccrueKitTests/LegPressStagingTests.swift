import Foundation
import Testing
@testable import AccrueKit

/// The rules of the leg press demos: the machine moves only as it can, the feet keep their place
/// on the plate, and the hips stay on the pad.
struct LegPressStagingTests {
    typealias V = Body3D.V
    typealias Sample = (t: Double, body: BodyFrame, props: [PropPiece])

    let body = Body3D(rig: try! BodyRig.bundled())
    let catalog = try! Catalog.bundled()

    static let sleds = ["0739", "0740", "1575", "7593", "1425", "10198", "4327"]
    static let levers = ["2267", "2611", "2287", "8375", "9387"]
    static let lying = ["0744", "10764"]

    private func plan(_ id: String, _ variation: String? = nil) throws -> PropPlan {
        let ex = try #require(catalog.exercises.first { $0.id == id }, "\(id)")
        var guide = try #require(catalog.howTo(for: ex))
        if let variation {
            guide = guide.with(variation: variation)
            #expect(guide.variationID == variation)
        }
        let plan = PropPlan(guide: guide, body: body)
        #expect(plan.staging != nil, "\(id)")
        return plan
    }

    private func press(_ plan: PropPlan) throws -> LegPressStaging {
        try #require(plan.staging as? LegPressStaging)
    }

    private func loop(_ plan: PropPlan, steps: Int = 40) -> [Sample] {
        (0...steps).map { i in
            let t = Double(i) / Double(steps)
            let (f, props) = plan.frame(at: t)
            return (t, f, Array(props.dropFirst(plan.fixed.count)))
        }
    }

    private func joint(_ f: BodyFrame, _ bone: String) throws -> V { V(try #require(f.heads[bone], "\(bone)")) }

    private func knee(_ f: BodyFrame, _ s: String) throws -> Double {
        let hip = try joint(f, "femur.\(s)"), knee = try joint(f, "shin.\(s)"), ankle = try joint(f, "foot.\(s)")
        let c: Double = (knee - hip).unit.dot((ankle - knee).unit)
        return acos(min(1, max(-1, c))) * 180 / .pi
    }

    /// The foot plates among the pieces: one, or one for each leg.
    private func plates(_ props: [PropPiece]) -> [PropPiece] {
        props.filter { $0.shape == .box && $0.finish == .dark && abs($0.size[1] - LegPressStaging.plate.tall) < 1e-6 }
    }

    @Test func everyShownMemberHasASubtypeAndAStaging() throws {
        for ex in catalog.exercises {
            guard let g = catalog.howTo(for: ex), g.familyID == "leg-press" else { continue }
            // A name that no subtype takes is not staged as a machine.
            if g.subtypeID == nil { #expect(MachineStagings.make(g, body) == nil, "\(ex.name)"); continue }
            let staging = MachineStagings.make(g, body)
            #expect(staging is LegPressStaging || staging is MachineHackSquatStaging, "\(ex.name)")
        }
    }

    @Test func aSledMovesInAStraightLineAlongItsRails() throws {
        for id in Self.sleds {
            let plan = try plan(id), staging = try press(plan)
            let frames = loop(plan)
            let first = V(try #require(plates(frames[0].props).first).center)
            var travel: [Double] = []
            for f in frames {
                let moved = V(try #require(plates(f.props).first).center) - first
                let along = moved.dot(staging.push)
                #expect((moved - staging.push * along).length < 1e-6, "\(id) off its rails at \(f.t)")
                travel.append(along)
            }
            #expect((travel.max() ?? 0) - (travel.min() ?? 0) > 0.12, "\(id)")
            // The rails have the direction of the push.
            let rails = plan.fixed.filter { $0.shape == .cylinder && $0.size[2] > 0.6 && abs($0.size[0] - 0.05) < 1e-6 }
                .filter { abs((Body3D.M($0.rotation) * V(0, 0, 1)).dot(staging.push)) > 0.9999 }
            #expect(rails.count == 2, "\(id) has \(rails.count) rails")
        }
    }

    @Test func aLeverTurnsOnFixedAxlesAndKeepsThePlateAtOneAngle() throws {
        for id in Self.levers {
            let plan = try plan(id), staging = try press(plan)
            #expect(staging.setup.drive == .lever)
            let axles = LegPressStaging.axles(staging.setup, hip: staging.rest.hip, push: staging.push, toes: staging.toes,
                                              sole: staging.sole, near: staging.near, far: staging.far)
            let frames = loop(plan)
            for f in frames {
                for plate in plates(f.props) {
                    #expect((Body3D.M(plate.rotation) * V(0, 0, 1)).dot(staging.push) > 0.999999, "\(id) at \(f.t)")
                }
                // Every arm has one length, and one end of it is on an axle.
                let arms = f.props.filter { $0.shape == .cylinder && abs($0.size[2] - LegPressStaging.arm) < 1e-6 }
                #expect(arms.count == 4, "\(id) has \(arms.count) arms at \(f.t)")
                for arm in arms {
                    let axis = Body3D.M(arm.rotation) * V(0, 0, 1), c = V(arm.center)
                    let ends = [c - axis * (LegPressStaging.arm / 2), c + axis * (LegPressStaging.arm / 2)]
                    let off = ends.flatMap { e in axles.map { a in V(0, e.y - a.y, e.z - a.z).length } }.min() ?? 9
                    #expect(off < 1e-6, "\(id) arm is \(off) off its axle at \(f.t)")
                }
            }
        }
    }

    @Test func theFeetKeepTheirPlaceFlatOnThePlate() throws {
        let cases: [(String, String?)] = (Self.sleds + Self.levers).map { ($0, nil) }
            + [("0739", "feet-high"), ("0739", "feet-low"), ("2267", "seated-feet-high"), ("2267", "seated-feet-low")]
        for (id, variation) in cases where id != "10198" {
            let plan = try plan(id, variation), staging = try press(plan)
            let frames = loop(plan)
            let single = staging.setup.single
            for s in single ? ["r"] : ["r", "l"] {
                var marks: [V] = [], first: V?
                for f in frames {
                    let own = plates(f.props)
                    let plate = try #require(s == "r" ? own.first : own.last)
                    let heel = try joint(f.body, "foot.\(s)") - V(plate.center), ball = try joint(f.body, "toes.\(s)") - V(plate.center)
                    let at = heel + ball
                    #expect((at - (first ?? at)).length < 0.002, "\(id) \(s) slides at \(f.t)")
                    if first == nil { first = at }
                    marks.append(at)
                    // The ankle is the height of the foot above the plate's face: the heel is down.
                    let up = -heel.dot(staging.push) - LegPressStaging.plate.thick / 2
                    #expect(abs(up - staging.sole) < 0.002, "\(id) heel at \(f.t)")
                }
            }
        }
    }

    @Test func theHipsStayOnThePadAndTheKneesNeverLock() throws {
        for id in Self.sleds + Self.levers + ["0760"] {
            let plan = try plan(id)
            let frames = loop(plan)
            let hip = try joint(frames[0].body, "pelvis")
            var bends: [Double] = []
            for f in frames {
                #expect((try joint(f.body, "pelvis") - hip).length < 1e-6, "\(id) hips move at \(f.t)")
                bends.append(try knee(f.body, "r"))
            }
            #expect((bends.min() ?? 0) > 8, "\(id) locks the knee")
            // In the negative press this leg also steps on and off the plate.
            if id != "10198" { #expect((bends.max() ?? 0) < 95, "\(id)") }
        }
    }

    @Test func theWaitingLegIsStill() throws {
        for id in ["1425", "2611", "9387"] {
            let frames = loop(try plan(id))
            let foot = try joint(frames[0].body, "foot.l"), shin = try joint(frames[0].body, "shin.l")
            for f in frames {
                #expect((try joint(f.body, "foot.l") - foot).length < 1e-6, "\(id) at \(f.t)")
                #expect((try joint(f.body, "shin.l") - shin).length < 1e-6, "\(id) at \(f.t)")
            }
        }
        // The resting foot of a seated press is flat on the floor.
        let floor = try joint(loop(try plan("2611"))[0].body, "foot.l")
        #expect(abs(floor.z - body.ankleHeight) < 1e-6)
        // In the alternate press one leg waits with its knee bent while the other works.
        for f in loop(try plan("2287")) {
            #expect(max(try knee(f.body, "r"), try knee(f.body, "l")) > 85, "both legs work at \(f.t)")
        }
    }

    @Test func theNegativePressGoesUpWithBothFeetAndDownWithOne() throws {
        let plan = try plan("10198"), staging = try press(plan)
        let frames = loop(plan, steps: 200)
        func on(_ f: Sample, _ s: String) throws -> Bool {
            let plate = V(try #require(plates(f.props).first).center)
            let up = -(try joint(f.body, "foot.\(s)") - plate).dot(staging.push) - LegPressStaging.plate.thick / 2
            return abs(up - staging.sole) < 0.004
        }
        var alone: Set<String> = []
        for (a, b) in zip(frames, frames.dropFirst()) {
            let from = V(try #require(plates(a.props).first).center), to = V(try #require(plates(b.props).first).center)
            let move = (to - from).dot(staging.push)
            let right = try on(a, "r") && on(b, "r"), left = try on(a, "l") && on(b, "l")
            #expect(right || left, "nobody holds the sled at \(a.t)")
            if move > 1e-4 { #expect(right && left, "one leg presses at \(a.t)") }
            if move < -1e-4, right != left { alone.insert(right ? "r" : "l") }
        }
        #expect(alone == ["r", "l"])
    }

    @Test func theSmithBarStaysOnTheSolesAndOnItsRails() throws {
        let plan = try plan("0760")
        let frames = loop(plan)
        let bar0 = V(try #require(frames[0].props.first).center)
        for f in frames {
            let bar = V(try #require(f.props.first).center)
            #expect(abs(bar.y - bar0.y) < 1e-6 && abs(bar.x) < 1e-6, "off its rails at \(f.t)")
            for s in ["r", "l"] {
                // The bar is under the middle of the foot, between the ankle and the ball.
                let ankle = try joint(f.body, "foot.\(s)"), ball = try joint(f.body, "toes.\(s)")
                let middle = (ankle + ball) * 0.5
                #expect(V(0, bar.y - middle.y, bar.z - middle.z).length < 0.08, "\(s) at \(f.t)")
            }
        }
    }

    @Test func theBandGoesFromTheFistsToTheSoles() throws {
        for f in loop(try plan("8142")) {
            let long = f.props.filter { $0.shape == .cylinder && $0.size[2] > 0.25 }
            #expect(long.count >= 2)
            for s in ["r", "l"] {
                let fist = try joint(f.body, "f3a.\(s)"), ankle = try joint(f.body, "foot.\(s)")
                func near(_ p: V) -> Double {
                    long.flatMap { rod -> [Double] in
                        let axis = Body3D.M(rod.rotation) * V(0, 0, 1), c = V(rod.center), half = rod.size[2] / 2
                        return [(c - axis * half - p).length, (c + axis * half - p).length]
                    }.min() ?? 9
                }
                #expect(near(fist) < 0.07, "\(s) fist at \(f.t)")
                #expect(near(ankle) < 0.13, "\(s) foot at \(f.t)")
            }
        }
    }

    @Test func theLyingSquatRidesOverFeetThatStayAndClearsTheFloor() throws {
        for id in Self.lying {
            let plan = try plan(id)
            let frames = loop(plan)
            let foot = try joint(frames[0].body, "foot.r")
            for f in frames {
                #expect((try joint(f.body, "foot.r") - foot).length < 0.004, "\(id) at \(f.t)")
                for piece in f.props where piece.finish == .plate {
                    #expect(piece.center[2] - piece.size[0] / 2 > 0, "\(id) weight in the floor at \(f.t)")
                }
            }
        }
    }

    /// The skin of a foot.
    private func sole(_ f: BodyFrame, _ s: String) -> [V] {
        let g = f.rotations.mapValues { Body3D.M($0) }, h = f.heads.mapValues { V($0) }
        return ["foot.\(s)", "toes.\(s)"].flatMap { body.floorSkin($0, g, h) }
    }

    @Test func thePlateHoldsTheWholeFoot() throws {
        let feet = ["feet-high", "feet-low"]
        let cases: [(String, String?)] = (Self.sleds + Self.levers).map { ($0, nil) }
            + feet.map { ("0739", $0) } + feet.map { ("2267", "seated-" + $0) }
        for (id, variation) in cases {
            let plan = try plan(id, variation), staging = try press(plan)
            let frame = plan.frame(at: 0)
            for s in staging.setup.single ? ["r"] : ["r", "l"] {
                let own = plates(frame.props), plate = try #require(s == "r" ? own.first : own.last)
                let skin = sole(frame.body, s)
                #expect(!skin.isEmpty)
                for p in skin {
                    let from = p - V(plate.center)
                    #expect(abs(from.dot(staging.toes)) < plate.size[1] / 2, "\(id) \(variation ?? "") \(s) over the top or bottom edge")
                    #expect(abs(from.x) < plate.size[0] / 2, "\(id) \(variation ?? "") \(s) over the side")
                }
            }
        }
    }

    @Test func theAnkleOnTheSmithBarBendsAsFarAsAnAnkleDoes() throws {
        let rest = (try #require(body.head["toes.r"]) - (try #require(body.head["foot.r"]))).unit
        let sole = asin(-rest.z) * 180 / .pi
        for f in loop(try plan("0760")) {
            let shin = (try joint(f.body, "shin.r") - joint(f.body, "foot.r")).unit
            let foot = (try joint(f.body, "toes.r") - joint(f.body, "foot.r")).unit
            // The angle between shin and foot is 90 degrees and the slope of the foot when the ankle is neutral.
            let bend: Double = 90 + sole - acos(shin.dot(foot)) * 180 / .pi
            #expect(bend > 0 && bend < 45, "\(bend) at \(f.t)")
        }
    }

    @Test func theFreeFootOfTheLyingSquatStandsStillOnTheFloor() throws {
        let frames = loop(try plan("10764"))
        let foot = try joint(frames[0].body, "foot.l")
        #expect(abs(foot.z - body.ankleHeight) < 1e-6)
        for f in frames { #expect((try joint(f.body, "foot.l") - foot).length < 1e-6, "at \(f.t)") }
        // At the deepest point the thigh is level with the plate.
        for id in Self.lying {
            let plan = try plan(id)
            let staging = try #require(plan.staging as? MachineHackSquatStaging)
            let slope = try loop(plan).map { f -> Double in
                let thigh = (try joint(f.body, "shin.r") - joint(f.body, "femur.r")).unit
                return asin(thigh.dot(staging.press.push)) * 180 / .pi
            }
            #expect(abs(slope.min() ?? 90) < 5, "\(id): \(slope.min() ?? 90)")
        }
    }

    /// In the alternate press the picture of a knee that falls in shows the leg that presses: the knee of the leg
    /// that waits stays over its foot. A locked knee is straight, and it does not bend backward.
    @Test func aMistakeShowsTheLegAndTheJointThatItNames() throws {
        func picture(_ id: String, _ mistake: String) throws -> (fault: BodyFrame, right: BodyFrame) {
            let plan = try plan(id)
            let m = try #require(plan.guide.steps.flatMap(\.mistakes).first { $0.id == mistake }, "\(id) \(mistake)")
            let t = try #require(plan.guide.keyframes.first { $0.phase == m.phase }).t
            return (plan.frame(at: t, fault: try #require(m.pose)).body, plan.frame(at: t).body)
        }
        let cave = try picture("2287", "valgus")
        #expect((try joint(cave.fault, "shin.l") - joint(cave.right, "shin.l")).length < 0.01)
        #expect((try joint(cave.fault, "shin.r") - joint(cave.right, "shin.r")).length > 0.06)
        for id in ["0739", "2267", "2287", "8142"] {
            let k = try knee(try picture(id, "lockout").fault, "r")
            #expect(k < 5, "\(id): \(k)")
        }
    }

    @Test func noMistakeGoesUnderTheFloor() throws {
        for id in ["8142", "0760"] {
            let plan = try plan(id)
            for mistake in plan.guide.steps.flatMap(\.mistakes) {
                guard let pose = mistake.pose else { continue }
                let frame = plan.frame(at: plan.guide.faultT, fault: pose).body
                let g = frame.rotations.mapValues { Body3D.M($0) }, h = frame.heads.mapValues { V($0) }
                let low = ["pelvis", "thorax", "humerus.r", "ulna.r"].flatMap { body.floorSkin($0, g, h) }.map(\.z).min() ?? 0
                #expect(low > -0.02, "\(id) \(mistake.id): \(low)")
            }
        }
    }

    /// The hands hold the grips and the band with an almost straight wrist: 45 degrees at most in all, and 25 to a side.
    /// The palms face the body, and they do not turn while the legs work.
    @Test func theWristsAreAlmostStraightAndTheHandsDoNotTurn() throws {
        for id in Self.sleds + Self.levers + Self.lying + ["0760", "8142"] {
            let frames = loop(try plan(id))
            for s in ["r", "l"] {
                var first: V?
                for f in frames {
                    let wrist = try joint(f.body, "hand.\(s)")
                    let forearm = (wrist - (try joint(f.body, "ulna.\(s)"))).unit
                    let index = try joint(f.body, "f2a.\(s)"), little = try joint(f.body, "f5a.\(s)")
                    let hand = ((index + little) * 0.5 - wrist).unit, knuckles = (index - little).unit
                    let bend: Double = acos(min(1, max(-1, forearm.dot(hand)))) * 180 / .pi
                    let side: Double = asin(min(1, max(-1, forearm.dot(knuckles)))) * 180 / .pi
                    #expect(bend < 45, "\(id) \(s) wrist \(bend) at \(f.t)")
                    #expect(abs(side) < 25, "\(id) \(s) wrist to the side \(side) at \(f.t)")
                    var palm = knuckles.cross(hand).unit
                    if s == "l" { palm = palm * -1 }
                    if id != "0760" { #expect(palm.x * (s == "r" ? 1 : -1) > 0.5, "\(id) \(s) palm away from the body") }
                    #expect(palm.dot(first ?? palm) > 0.999, "\(id) \(s) hand turns at \(f.t)")
                    if first == nil { first = palm }
                }
            }
        }
    }

    /// The seat is 12 cm under the hip joints: the buttocks of the posed skin then sink 0.3 to 3.9 cm into its pad.
    @Test func theSeatIsAsFarUnderTheHipsAsTheButtocksAreThick() throws {
        for id in Self.sleds + Self.levers where id != "4327" {
            let plan = try plan(id), staging = try press(plan)
            let seat = try #require(plan.fixed.first { $0.shape == .box && $0.finish == .pad && $0.size[0] == 0.4 }, "\(id)")
            let face: Double = (staging.rest.hip - V(seat.center)).dot(staging.toes) - seat.size[2] / 2
            #expect(abs(face - 0.12) < 0.005, "\(id): \(face)")
        }
    }
}

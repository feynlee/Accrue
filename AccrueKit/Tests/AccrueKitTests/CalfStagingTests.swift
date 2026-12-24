import Foundation
import Testing
@testable import AccrueKit

/// The rules of the calf raise demos: the ankles do the work, the balls of the feet stay in their
/// place with the toes flat, the heels are free at the edge of a step, and the rest of the body is still.
struct CalfStagingTests {
    typealias V = Body3D.V
    typealias Posture = (key: Keyframe, body: BodyFrame, props: [PropPiece])

    let body = Body3D(rig: try! BodyRig.bundled())
    let catalog = try! Catalog.bundled()

    /// Subtypes in which the feet move from place to place.
    static let walks: Set<String> = ["toe-walk", "walking", "walking-dumbbell"]
    /// Subtypes in which the front of the foot comes up.
    static let toes: Set<String> = ["tibialis", "tibialis-smith", "tibialis-band", "tibialis-kettlebell", "tibialis-machine", "tibialis-plate"]
    /// Subtypes whose feet push a plate that moves or turns.
    static let plates: Set<String> = ["press-sled", "press-sled-single", "press-seated", "press-seated-single", "rotary"]
    static let squats: Set<String> = ["goblet-squat", "kettlebell-squat"]

    /// One shown exercise of each subtype.
    private func shown() -> [(id: String, guide: HowToGuide)] {
        var found: [String: (String, HowToGuide)] = [:]
        for ex in catalog.exercises where !ex.demoPending && !ex.hidden {
            guard let g = catalog.howTo(for: ex), g.familyID == "calf-raise" else { continue }
            if found[g.subtypeID ?? "step"] == nil { found[g.subtypeID ?? "step"] = (ex.id, g) }
        }
        return found.sorted { $0.key < $1.key }.map { ($0.value.0, $0.value.1) }
    }

    private func guide(_ id: String, _ variation: String? = nil) throws -> HowToGuide {
        let ex = try #require(catalog.exercises.first { $0.id == id }, "\(id)")
        let g = try #require(catalog.howTo(for: ex))
        guard let variation else { return g }
        let other = g.with(variation: variation)
        #expect(other.variationID == variation)
        return other
    }

    private func postures(_ g: HowToGuide) throws -> [Posture] {
        let staging = try #require(CalfStagings.make(g, body), "\(g.subtypeID ?? "step")")
        return g.keyframes.filter { $0.t < 1 }.map { key in
            let (f, p) = staging.frame(key.pose)
            return (key, f, p)
        }
    }

    private func joint(_ f: BodyFrame, _ bone: String) throws -> V { V(try #require(f.heads[bone], "\(bone)")) }

    private func bend(_ f: BodyFrame, _ s: String) throws -> Double {
        let hip = try joint(f, "femur.\(s)"), knee = try joint(f, "shin.\(s)"), ankle = try joint(f, "foot.\(s)")
        let c: Double = (knee - hip).unit.dot((ankle - knee).unit)
        return acos(min(1, max(-1, c))) * 180 / .pi
    }

    /// The ankle angle, from the shin and the line from the ankle to the ball of the foot. In the rig
    /// this line makes 117.4 degrees with a shin that is square to the sole.
    private func dorsi(_ f: BodyFrame, _ s: String) throws -> Double {
        let knee = try joint(f, "shin.\(s)"), ankle = try joint(f, "foot.\(s)"), ball = try joint(f, "toes.\(s)")
        return 117.4 - acos(min(1, max(-1, (knee - ankle).unit.dot((ball - ankle).unit)))) * 180 / .pi
    }

    private func working(_ g: HowToGuide) -> [String] {
        let id = g.subtypeID ?? ""
        let one = id.contains("single") || ["on-dumbbell", "seated-dumbbell-hammer", "seated-dumbbell-palm-up", "split-stance", "tibialis-band", "tibialis-kettlebell", "bent-knee-alternate"].contains(id)
        return one ? ["r"] : ["r", "l"]
    }

    @Test func everyShownMemberIsStagedHere() throws {
        var ids: Set<String> = []
        for ex in catalog.exercises where !ex.demoPending && !ex.hidden {
            guard let g = catalog.howTo(for: ex), g.familyID == "calf-raise" else { continue }
            ids.insert(ex.id)
            #expect(CalfStagings.make(g, body) != nil, "\(ex.id) \(ex.name)")
        }
        #expect(ids.count == 81)
        // Sources that disagree, or one weak source: no demo.
        for id in ["0742", "2334", "1385", "1220", "1382", "3240", "3241", "1396", "1000", "10535", "10917", "10540", "10548",
                   "6759", "2990", "4895", "8755", "10760", "10761", "10762"] {
            #expect(!ids.contains(id), "\(id)")
        }
    }

    @Test func theAnkleHasTheAngleOfTheKeyframe() throws {
        for (id, g) in shown() {
            for p in try postures(g) {
                let a = p.key.pose.angles
                for s in working(g) {
                    let want = try #require(s == "l" ? a["ankleDorsiL"] ?? a["ankleDorsi"] : a["ankleDorsi"])
                    let made = try dorsi(p.body, s)
                    #expect(abs(made - want) < 3, "\(id) \(g.subtypeID ?? "step") \(p.key.phase ?? "") \(s): \(made), not \(want)")
                }
            }
        }
    }

    @Test func theBallOfTheFootStaysInItsPlace() throws {
        for (id, g) in shown() {
            let sub = g.subtypeID ?? "step"
            if Self.walks.contains(sub) || Self.toes.contains(sub) || Self.plates.contains(sub) || sub == "rocking" { continue }
            let all = try postures(g)
            for s in working(g) {
                let first = try joint(all[0].body, "toes.\(s)")
                for p in all {
                    let ball = try joint(p.body, "toes.\(s)")
                    #expect((ball - first).length < 0.004, "\(id) \(sub) \(p.key.phase ?? "")")
                }
            }
        }
    }

    @Test func theKneeKeepsItsBend() throws {
        // Straight knees for the big calf muscle, bent knees for the soleus. Only the ankles move.
        for (id, g) in shown() {
            let sub = g.subtypeID ?? "step"
            if Self.walks.contains(sub) || Self.squats.contains(sub) || sub.hasPrefix("squat-hold") { continue }
            let bends = try postures(g).map { try bend($0.body, "r") }
            let low = bends.min() ?? 0, high = bends.max() ?? 0
            #expect(high - low < 14, "\(id) \(sub) knee \(low) to \(high)")
            if sub.hasPrefix("seated") || ["split-stance", "tibialis-kettlebell", "tibialis-machine"].contains(sub) {
                #expect(low > 70 && high < 115, "\(id) \(sub) knee \(low) to \(high)")
            } else if sub.hasPrefix("bent-knee") {
                #expect(low > 24 && high < 36, "\(id) \(sub) knee \(low) to \(high)")
            } else {
                #expect(high < (sub == "rotary" ? 24 : 13), "\(id) \(sub) knee \(low) to \(high)")
            }
        }
    }

    @Test func nothingGoesUnderTheFloorOrIntoTheStep() throws {
        for (id, g) in shown() {
            for p in try postures(g) {
                for (bone, at) in p.body.heads { #expect(at[2] > 0, "\(id) \(bone)") }
            }
            guard g.subtypeID == nil || ["support", "chair", "single", "barbell", "dumbbell", "bent-knee", "smith"].contains(g.subtypeID ?? "") else { continue }
            // The edge of the step is under the balls of the feet and the heels are free.
            let staging = try #require(CalfStagings.make(g, body))
            let step = try #require(staging.fixed.first { $0.finish == .wood && $0.shape == .box })
            let top: Double = step.center[2] + step.size[2] / 2, edge: Double = step.center[1] + step.size[1] / 2
            for p in try postures(g) {
                let ball = try joint(p.body, "toes.r"), ankle = try joint(p.body, "foot.r")
                #expect(abs(ball.z - top - 0.017) < 0.004, "\(id)")
                #expect(ball.y < edge && ball.y > edge - 0.05, "\(id)")
                #expect(ankle.y > edge + 0.012, "\(id)")
            }
        }
    }

    @Test func theWeightIsOverTheBallsOfTheFeetAtTheTop() throws {
        // Free standing on a step or on the floor: the hips are over the feet, a little in front at the top.
        for id in ["3018", "1387", "0108", "0417"] {
            for p in try postures(try guide(id)) where p.key.phase == "Top" {
                let ball = try joint(p.body, "toes.r"), hip = try joint(p.body, "femur.r"), neck = try joint(p.body, "neck")
                #expect(abs(hip.y - ball.y) < 0.1, "\(id) hips \(hip.y - ball.y)")
                #expect(abs(neck.y - hip.y) < 0.08, "\(id) the body is upright")
            }
        }
    }

    @Test func theHeelsAreAsHighAsMeasured() throws {
        // Measured heel heights: about 9 cm on one leg and 11 cm on two (Jeong 2021). The ankle joint is
        // in front of the heel, so it goes up less.
        for (id, low, high) in [("1370", 0.055, 0.075), ("1387", 0.045, 0.065)] {
            let z = try postures(try guide(id)).map { try joint($0.body, "foot.r").z }
            let rise: Double = (z.max() ?? 0) - (z.min() ?? 0)
            #expect(rise > low && rise < high, "\(id) \(rise)")
            #expect(abs((z.min() ?? 0) - body.ankleHeight) < 0.002, "\(id) the heel starts on the floor")
        }
    }

    @Test func toeRaisesLiftTheToesAndLightTheShin() throws {
        for (id, g) in shown() where Self.toes.contains(g.subtypeID ?? "") {
            let all = try postures(g)
            #expect(g.muscles.primary.contains("shins") && !g.muscles.primary.contains("calves"), "\(id)")
            let bottom = try joint(all[0].body, "toes.r"), top = try joint(all[1].body, "toes.r")
            #expect(top.z > bottom.z + 0.03, "\(id) \(top.z - bottom.z)")
            let low = try joint(all[0].body, "foot.r"), high = try joint(all[1].body, "foot.r")
            #expect((low - high).length < 0.04, "\(id) the heel stays")
        }
        for (id, g) in shown() where !Self.toes.contains(g.subtypeID ?? "") {
            #expect(g.muscles.primary.contains("calves") || g.muscles.primary.contains("soleus"), "\(id)")
        }
    }

    @Test func oneHeelAtATimeInTheSquatHold() throws {
        for id in ["4160", "4563"] {
            let all = try postures(try guide(id))
            #expect(all.count == 4)
            let r = try all.map { try joint($0.body, "foot.r").z }, l = try all.map { try joint($0.body, "foot.l").z }
            #expect(r[1] > r[0] + 0.03 && abs(l[1] - l[0]) < 0.01, "\(id)")
            #expect(l[3] > l[0] + 0.03 && abs(r[3] - r[0]) < 0.01, "\(id)")
            // The hips stay at one height.
            let hips = try all.map { try joint($0.body, "pelvis").z }
            #expect((hips.max() ?? 0) - (hips.min() ?? 0) < 0.03, "\(id)")
        }
    }

    @Test func splitStanceKeepsTheHipsAndTheBackLeg() throws {
        let all = try postures(try guide("10819"))
        let first = all[0].body
        for p in all {
            for bone in ["pelvis", "shin.l", "foot.l", "toes.l"] {
                let a = try joint(first, bone), b = try joint(p.body, bone)
                #expect((a - b).length < 0.001, "\(bone)")
            }
            let knee = try joint(p.body, "shin.l")
            #expect(knee.z > 0.05 && knee.z < 0.16)
        }
    }

    @Test func walksRiseOnEachStepAndToeWalksKeepTheHeelsUp() throws {
        for p in try postures(try guide("4802")) {
            for s in ["r", "l"] { #expect(try joint(p.body, "foot.\(s)").z > body.ankleHeight + 0.04) }
        }
        let all = try postures(try guide("5700"))
        let hips = try all.map { try joint($0.body, "pelvis").z }
        #expect(hips[1] > hips[0] + 0.03 && hips[1] > hips[2] + 0.03)
        #expect(hips[4] > hips[3] + 0.03 && hips[4] > hips[5] + 0.03)
        for (i, a) in all.enumerated() {
            // One foot is always on the floor.
            let low = min(try joint(a.body, "toes.r").z, try joint(a.body, "toes.l").z)
            #expect(abs(low - 0.017) < 0.004, "\(i)")
        }
    }

    @Test func rotaryPlateTurnsAboutTheAnkles() throws {
        let all = try postures(try guide("2315"))
        let first = try joint(all[0].body, "foot.r")
        for p in all { #expect((try joint(p.body, "foot.r") - first).length < 0.001) }
    }

    @Test func variationsTurnTheFeetAndUseTheFloor() throws {
        func out(_ variation: String?) throws -> Double {
            let p = try postures(try guide("3018", variation))[0]
            let toe = try joint(p.body, "toes.r") - (try joint(p.body, "foot.r"))
            return atan2(-toe.x, -toe.y) * 180 / .pi
        }
        let plain = try out(nil), turned = try out("toes-out"), inward = try out("toes-in")
        #expect(turned > plain + 15)
        #expect(inward < plain - 10)
        let floor = try #require(CalfStagings.make(try guide("3018", "on-floor"), body))
        #expect(floor.fixed.isEmpty)
        #expect(!(try #require(CalfStagings.make(try guide("3018"), body))).fixed.isEmpty)
        let half = try postures(try guide("3018", "low-half")).map { try dorsi($0.body, "r") }
        #expect((half.min() ?? -99) > -3)
    }

    /// How far a bone is turned between two frames, in degrees.
    private func turned(_ a: BodyFrame, _ b: BodyFrame, _ bone: String) throws -> Double {
        let p = Body3D.M(try #require(a.rotations[bone])), q = Body3D.M(try #require(b.rotations[bone]))
        return [V(1, 0, 0), V(0, 1, 0), V(0, 0, 1)].map { acos(min(1, max(-1, (p * $0).dot(q * $0)))) * 180 / .pi }.max() ?? 0
    }

    @Test func theFingersOfAForearmOnAPadGoWithTheHand() throws {
        for id in ["0284", "0833", "1386"] {
            for p in try postures(try guide(id)) {
                for s in ["r", "l"] {
                    let hand = Body3D.M(try #require(p.body.rotations["hand.\(s)"]))
                    for bone in p.body.rotations.keys where bone.hasSuffix(".\(s)") && ["f1", "f2", "f3", "f4", "f5"].contains(String(bone.prefix(2))) {
                        let finger = Body3D.M(try #require(p.body.rotations[bone]))
                        for axis in [V(1, 0, 0), V(0, 0, 1)] {
                            #expect((finger * axis).dot(hand * axis) > 0.999, "\(id) \(p.key.phase ?? "") \(bone)")
                        }
                    }
                }
            }
        }
    }

    @Test func theBodyIsInOneLineWithTheLegs() throws {
        // The hips are not pushed forward: the line from the pelvis to the neck goes on from the thighs.
        let straight: Set<String> = ["step", "support", "chair", "stairs", "stairs-single", "single", "single-floor", "single-balance", "barbell", "barbell-floor",
                                     "dumbbell", "dumbbell-single", "on-dumbbell", "kettlebell", "cable", "cable-single", "band", "band-step", "band-single",
                                     "smith", "smith-single", "hold", "pulse", "suspension", "rocking", "heel-drop", "standing-machine"]
        for (id, g) in shown() where straight.contains(g.subtypeID ?? "step") {
            for p in try postures(g) {
                let hip = try joint(p.body, "femur.r"), knee = try joint(p.body, "shin.r")
                let pelvis = try joint(p.body, "pelvis"), neck = try joint(p.body, "neck")
                let trunk: Double = atan2(-(neck.y - pelvis.y), neck.z - pelvis.z), thigh: Double = atan2(-(hip.y - knee.y), hip.z - knee.z)
                #expect(abs(trunk - thigh) * 180 / .pi < 6, "\(id) \(g.subtypeID ?? "step") \(p.key.phase ?? "") \((trunk - thigh) * 180 / .pi)")
            }
        }
    }

    /// How far the foot is tilted, heel up, from level.
    private func tilt(_ f: BodyFrame, _ s: String = "r") throws -> Double {
        let line = try joint(f, "toes.\(s)") - (try joint(f, "foot.\(s)"))
        return asin(-line.z / line.length) * 180 / .pi - 27.4
    }

    /// The mistakes that have a picture, each on the posture that it names, as the app shows them.
    private func mistakes(_ g: HowToGuide) throws -> [(id: String, right: BodyFrame, wrong: BodyFrame)] {
        let staging = try #require(CalfStagings.make(g, body))
        return try g.steps.flatMap(\.mistakes).compactMap { m in
            guard let change = m.pose else { return nil }
            let pose = try #require(g.keyframes.first { $0.phase == m.phase }?.pose, "\(m.name) \(m.phase ?? "")")
            return (m.name, staging.frame(pose).body, staging.frame(Figure.applying(change, to: pose)).body)
        }
    }

    @Test func bentKneeRaisesAreLevelHalfwayDown() throws {
        for id in ["9409", "9410"] {
            let g = try guide(id)
            for p in try postures(g) where p.key.phase == "Lower" { #expect(abs(try tilt(p.body)) < 10, "\(id)") }
            let stretch = try #require(try mistakes(g).first { $0.id.hasPrefix("No stretch") })
            #expect(abs(try tilt(stretch.wrong)) < 7, "\(id)")
        }
    }

    @Test func theNotesDoNotSayLevelWhenTheHeelsAreUp() throws {
        for (id, g) in shown() {
            for p in try postures(g) where (p.key.note ?? "").contains("level") && (p.key.note ?? "").hasPrefix("Halfway") {
                let up = try tilt(p.body)
                #expect(abs(up) < 5, "\(id) \(up)")
            }
            // One leg: the texts do not speak of two.
            guard (g.subtypeID ?? "").contains("single") else { continue }
            for step in g.steps { #expect(!step.body.contains("heels") && !step.body.contains("calves"), "\(id) \(step.body)") }
        }
    }

    @Test func everyMistakePictureIsClear() throws {
        // A mistake that looks like the correct posture, or like another mistake, teaches nothing.
        func apart(_ a: BodyFrame, _ b: BodyFrame) throws -> Bool {
            if try turned(a, b, "foot.r") > 11.5 || abs(try bend(a, "r") - bend(b, "r")) > 15 { return true }
            return try ["neck", "pelvis", "shin.r", "toes.r"].contains { (try joint(a, $0) - (try joint(b, $0))).length > 0.09 }
        }
        for (id, g) in shown() {
            let all = try mistakes(g)
            #expect(!all.isEmpty, "\(id)")
            for (i, m) in all.enumerated() {
                #expect(try apart(m.wrong, m.right), "\(id) \(g.subtypeID ?? "step") \(m.id)")
                for n in all[(i + 1)...] { #expect(try apart(m.wrong, n.wrong), "\(id) \(g.subtypeID ?? "step") \(m.id) and \(n.id)") }
            }
        }
    }

    @Test func alternateBentKneeRaiseWorksOneLeg() throws {
        let all = try postures(try guide("9411"))
        let heel = try all.map { try joint($0.body, "foot.r").z }
        #expect((heel.max() ?? 0) - (heel.min() ?? 0) > 0.045)
        for p in all {
            #expect(abs(try bend(p.body, "r") - 30) < 3)
            // The other foot hangs behind, off the floor.
            let free = try joint(p.body, "toes.l"), ball = try joint(p.body, "toes.r")
            #expect(free.z > 0.1 && free.y > ball.y + 0.2)
        }
    }

    @Test func thePlateLiesOnTheFrontOfTheFeet() throws {
        for p in try postures(try guide("6559")) {
            let plate = try #require(p.props.first { $0.finish == .plate })
            for s in ["r", "l"] {
                let ball = try joint(p.body, "toes.\(s)"), ankle = try joint(p.body, "foot.\(s)")
                let away: Double = (V(plate.center) - (ball + ankle) * 0.5).length
                #expect(away > 0.05 && away < 0.12, "\(s) \(away)")
                // The heels rest on the floor in front of the bench, and the hands beside the hips.
                #expect(abs(ankle.z - CalfToesStaging.heelHigh) < 0.005 && ankle.y < -0.6)
                let palm = Body3D.M(try #require(p.body.rotations["hand.\(s)"])) * V(0, -1, 0)
                #expect(abs(try joint(p.body, "f3a.\(s)").z - CalfToesStaging.bench) < 0.065)
                #expect(palm.z < -0.95, "the palms are down")
            }
        }
    }

    @Test func thePlateOfTheDonkeyRaiseIsOverTheHipsAndTheLowRibs() throws {
        for p in try postures(try guide("0833")) {
            let plate = V(try #require(p.props.first { $0.finish == .plate }).center)
            let pelvis = try joint(p.body, "pelvis"), neck = try joint(p.body, "neck"), up = (neck - pelvis).unit
            let along: Double = (plate - pelvis).dot(up)
            #expect(along > 0.13 && along < 0.21, "\(along)")
            #expect(plate.z > pelvis.z + 0.1)
        }
    }

    @Test func theFootHoldsTheKettlebell() throws {
        // A foot that points far down lets the handle slide off.
        for p in try postures(try guide("10367")) { #expect(try dorsi(p.body, "r") > -18) }
    }

    @Test func rotaryWeightsGoUpWhenTheToesPushAway() throws {
        let all = try postures(try guide("2315"))
        let stack = try all.map { p in try #require(p.props.first { $0.finish == .plate }).center[2] }
        #expect(stack[1] > stack[0] + 0.05)
        for z in stack { #expect(z >= 0.21) }
    }

    @Test func handsHoldTheSupport() throws {
        for (id, rod) in [("3120", CalfGear.railRadius), ("3390", CalfGear.railRadius), ("9411", CalfGear.railRadius)] {
            let g = try guide(id)
            let staging = try #require(CalfStagings.make(g, body))
            let bar = try #require(staging.fixed.first { $0.shape != .box && abs($0.size[0] - rod) < 0.02 && abs($0.center[0]) < 0.01 && $0.center[2] > 0.9 }, "\(id)")
            for p in try postures(g) {
                for s in ["r", "l"] {
                    let k = try joint(p.body, "f3a.\(s)")
                    let d: Double = ((k.y - bar.center[1]) * (k.y - bar.center[1]) + (k.z - bar.center[2]) * (k.z - bar.center[2])).squareRoot()
                    #expect(d < 0.07, "\(id) hand.\(s) \(d)")
                }
            }
        }
    }
}

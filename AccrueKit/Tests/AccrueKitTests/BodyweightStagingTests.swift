import Foundation
import Testing
@testable import AccrueKit

struct BodyweightStagingTests {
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

    /// Every frame of the loop, and the common mistakes at the moment they show.
    private func frames(_ plan: PropPlan, _ id: String, mistakes: Bool = true) throws -> [BodyFrame] {
        var out = (0...24).map { plan.frame(at: Double($0) / 24).body }
        if mistakes {
            let g = try guide(id)
            out += g.steps.flatMap(\.mistakes).compactMap { m in m.pose.map { plan.frame(at: g.faultT, fault: $0).body } }
        }
        return out
    }

    private func point(_ f: BodyFrame, _ bone: String) throws -> [Double] { try #require(f.heads[bone], "\(bone)") }

    /// The angle at the hips between the trunk and the thighs, in degrees from straight.
    private func hipBreak(_ f: BodyFrame) throws -> Double {
        let s = try point(f, "humerus.r"), p = try point(f, "femur.r"), k = try point(f, "shin.r")
        let a = [s[1] - p[1], s[2] - p[2]], b = [p[1] - k[1], p[2] - k[2]]
        let dot = (a[0] * b[0] + a[1] * b[1]) / (hypot(a[0], a[1]) * hypot(b[0], b[1]))
        return acos(min(1, max(-1, dot))) * 180 / .pi
    }

    // MARK: Which exercises

    @Test func stagesOnlyWhatFits() throws {
        func kind(_ name: String) throws -> (any BodyStaging)? {
            let ex = try #require(catalog.exercises.first { $0.name == name }, "\(name)")
            return Stagings.make(try #require(catalog.howTo(for: ex)), body)
        }
        #expect(try kind("chest dip") is DipStaging)
        #expect(try kind("weighted tricep dips") is DipStaging)
        #expect(try kind("scapula dips") is DipStaging)
        #expect(try kind("bench dip (knees bent)") is BenchDipStaging)
        #expect(try kind("triceps dip (between benches)") is BenchDipStaging)
        #expect(try kind("push-up") is PushUpStaging)
        #expect(try kind("push up (on knees)") is PushUpStaging)
        #expect(try kind("incline push-up") is PushUpStaging)
        #expect(try kind("decline push-up") is PushUpStaging)
        #expect(try kind("front plank") is PlankStaging)
        #expect(try kind("chin-up") is BarHangStaging)
        #expect(try kind("wide grip pull-up") is BarHangStaging)
        #expect(try kind("pull up (neutral grip)") is BarHangStaging)
        #expect(try kind("hanging leg raise") is BarHangStaging)
        #expect(try kind("mixed grip chin-up") is BarHangStaging)
        #expect(try kind("band assisted pull-up") is BarHangStaging)
        #expect(try kind("l-pull-up") is BarHangStaging)
        #expect(try kind("scapular pull-up") is BarHangStaging)
        #expect(try kind("ring pull up") is BarHangStaging)
        #expect(try kind("top pull up hold") is BarHangStaging)
        // Over the bar, one hand, feet down: their own stagings.
        #expect(try kind("muscle up") is OverBarStaging)
        #expect(try kind("kipping muscle up") is OverBarStaging)
        #expect(try kind("one arm chin-up") is HangHoldStaging)
        #expect(try kind("archer pull up") is HangHoldStaging)
        #expect(try kind("ring archer pull up") is HangHoldStaging)
        #expect(try kind("commando pull up") is HangHoldStaging)
        #expect(try kind("box assisted pull up") is FeetDownStaging)
        #expect(try kind("seated pull up") is FeetDownStaging)
        // Ropes, handles, chairs, floor bands and a pull behind the neck.
        #expect(try kind("rope climb") is RopeClimbStaging)
        #expect(try kind("rear pull-up") is HangHoldStaging)
        #expect(try kind("suspension pull up") is HangHoldStaging)
        #expect(try kind("band resisted chin up") is BarHangStaging)
        #expect(try kind("seated pull up between chairs") is FeetDownStaging)
        // The starter pull-up keeps its own staging.
        #expect(try kind("pull-up") is PullUpStaging)
        // Rings, balls, one arm, jumps and climbs are other pictures.
        for name in ["one arm dip", "elbow dips", "exercise ball dip", "bench dip on floor",
                     "cross arms push up", "corkscrew push up", "lunge push up",
                     "hanging toes to bar", "captains chair leg raise", "scapular pull up swing",
                     "assisted commando pull up"] {
            #expect(try kind(name) == nil, "\(name)")
        }
        // How many of the catalog each family's staging covers.
        var count: [String: Int] = [:]
        for ex in catalog.exercises where !ex.hidden {
            guard let fam = ex.familyID, ["dip", "push-up", "plank", "pull-up", "hanging-leg-raise"].contains(fam),
                  let g = catalog.howTo(for: ex), BodyweightStagings.make(g, body) != nil else { continue }
            count[fam, default: 0] += 1
        }
        #expect(count["dip", default: 0] >= 15)
        #expect(count["push-up", default: 0] >= 20)
        #expect(count["plank", default: 0] >= 3)
        #expect(count["pull-up", default: 0] >= 80)
        #expect(count["hanging-leg-raise", default: 0] >= 5)
    }

    // MARK: Dips

    @Test func dipCarriesTheBodyBetweenTheBars() throws {
        for id in ["0251", "1755", "3012"] {
            let plan = try staged(id)
            #expect(plan.kinds == [.dipBars])
            let bar = DipStaging.barHeight, half = DipStaging.halfWidth
            var high = -Double.infinity, low = Double.infinity
            let all = try frames(plan, id)
            let start = try point(all[0], "f3a.r")
            for (i, f) in all.enumerated() {
                for (s, x) in [("r", -half), ("l", half)] {
                    // Each hand stays closed on its own bar and does not slide along it.
                    let k = try point(f, "f3a.\(s)")
                    #expect(hypot(k[0] - x, k[2] - bar) < 0.06, "\(id) knuckle \(k)")
                    #expect(abs(k[1] - start[1]) < 0.01)
                    // The arm stays above the bar: elbow and shoulder over the hand.
                    #expect(try point(f, "ulna.\(s)")[2] > bar + 0.1)
                    // The picture of a dip that is too deep brings the shoulder close to the bar's height.
                    #expect(try point(f, "humerus.\(s)")[2] > bar + (i <= 24 ? 0.12 : 0.03), "\(id) frame \(i)")
                    // The legs hang between the bars, clear of the floor.
                    for bone in ["femur", "shin", "foot", "toes"] {
                        let p = try point(f, "\(bone).\(s)")
                        #expect(abs(p[0]) < half - 0.08, "\(id) \(bone) \(p)")
                        #expect(p[2] > 0.1)
                    }
                }
                let neck = try point(f, "neck")
                high = max(high, neck[2])
                low = min(low, neck[2])
            }
            // A dip sinks a forearm's length; a scapula dip only as far as the shoulders shrug.
            #expect(high - low > (id == "3012" ? 0.02 : 0.25), "\(id) travels \(high - low)")
        }
    }

    @Test func benchDipKeepsHandsOnTheEdgeAndHeelsDown() throws {
        for (id, feet) in [("0129", BenchDipStaging.Feet.flat), ("0830", .heels), ("0813", .raised), ("4728", .heels)] {
            let plan = try staged(id)
            #expect(plan.kinds.first == .bench)
            let all = try frames(plan, id)
            let first = all[0]
            var high = -Double.infinity, low = Double.infinity
            for f in all {
                for s in ["r", "l"] {
                    // The heel of the hand is on the pad behind the edge, and the middle knuckle is over the
                    // edge and lower, so that the wrist does not bend back more than it can.
                    let k = try point(f, "f3a.\(s)"), w = try point(f, "hand.\(s)")
                    #expect(abs(k[1] + 0.052) < 0.01 && abs(k[2] - BenchDipStaging.top + 0.006) < 0.015, "\(id) knuckle \(k)")
                    #expect(w[1] > 0.02 && w[1] < 0.05 && abs(w[2] - BenchDipStaging.top - 0.03) < 0.015, "\(id) wrist \(w)")
                    // The fingers hang over the edge.
                    #expect(try point(f, "f3c.\(s)")[2] < BenchDipStaging.top)
                    // The feet do not slide, and the elbows bend back, not out.
                    let ankle = try point(f, "foot.\(s)"), was = try point(first, "foot.\(s)")
                    #expect(zip(ankle, was).allSatisfy { abs($0 - $1) < 0.004 }, "\(id) ankle \(ankle)")
                    let elbow = try point(f, "ulna.\(s)"), shoulder = try point(f, "humerus.\(s)")
                    #expect(elbow[1] > shoulder[1])
                }
                let ankle = try point(f, "foot.r")
                switch feet {
                case .flat: #expect(abs(ankle[2] - body.ankleHeight) < 0.005)
                case .heels: #expect(ankle[2] < 0.11)
                case .raised: #expect(ankle[2] > BenchDipStaging.top && ankle[2] < BenchDipStaging.top + 0.11)
                }
                // The hips stay in front of the bench and off the floor.
                let hips = try point(f, "pelvis")
                #expect(hips[1] < -0.12 && hips[2] > 0.18, "\(id) hips \(hips)")
                high = max(high, hips[2])
                low = min(low, hips[2])
            }
            #expect(high - low > 0.18, "\(id) travels \(high - low)")
        }
    }

    // MARK: Push-ups and planks

    @Test func pushUpKeepsPalmsAndToesPlanted() throws {
        // Plain, knees, incline on a bench and on a box, decline, close, diamond, wide, with a plate.
        for id in ["0662", "1182", "0493", "3785", "0279", "0259", "0283", "1311", "8076"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? PushUpStaging)
            let setup = staging.setup
            let handsUp = setup.handHeight
            let rest = setup.base == .knees ? "shin" : "toes"
            let all = try frames(plan, id)
            let first = all[0]
            var high = -Double.infinity, low = Double.infinity
            for (i, f) in all.enumerated() {
                for s in ["r", "l"] {
                    // The hand lies flat where it was put: wrist, knuckles and fingertips all on the surface.
                    let w = try point(f, "hand.\(s)"), was = try point(first, "hand.\(s)")
                    #expect(zip(w, was).allSatisfy { abs($0 - $1) < 0.004 }, "\(id) frame \(i) wrist \(w) was \(was)")
                    #expect(abs(w[2] - handsUp - 0.027) < 0.006)
                    #expect(abs(try point(f, "f3a.\(s)")[2] - handsUp - 0.019) < 0.006)
                    for finger in 1...5 {
                        let tip = try point(f, "f\(finger)c.\(s)")[2] - handsUp
                        #expect(tip > 0.003 && tip < 0.03, "\(id) finger \(finger) \(tip)")
                    }
                    // Fingers forward of the wrist (turned in for the diamond).
                    #expect(try point(f, "f3a.\(s)")[1] < w[1] - 0.05)
                    // The toes (or knees) are the hinge and never slide.
                    let p = try point(f, "\(rest).\(s)"), q = try point(first, "\(rest).\(s)")
                    #expect(zip(p, q).allSatisfy { abs($0 - $1) < 0.002 }, "\(id) \(rest) \(p)")
                    // Elbows bend back toward the feet.
                    #expect(try point(f, "ulna.\(s)")[1] > w[1] - 0.06)
                }
                // Nothing sinks into the floor.
                #expect(f.heads.allSatisfy { $0.value[2] > 0.005 }, "\(id) frame \(i)")
                let neck = try point(f, "neck")
                high = max(high, neck[2])
                low = min(low, neck[2])
                // The body stays in a line through the loop itself (the mistakes break it on purpose).
                if i <= 24 { #expect(try hipBreak(f) < 12, "\(id) frame \(i)") }
            }
            // The chest comes down by most of an arm's length, to just above the floor.
            #expect(high - low > 0.25, "\(id) travels \(high - low)")
            let lowest = "\(id) lowest neck \(low)"
            if setup.handHeight == 0 { #expect(lowest.isEmpty || low < 0.32, "\(lowest)") }
        }
    }

    @Test func plankRestsOnForearmsAndToes() throws {
        for id in ["0463", "3238", "2135"] {
            let plan = try staged(id)
            let knees = id == "3238"
            for f in try frames(plan, id) {
                for s in ["r", "l"] {
                    // The forearm lies on the floor, the elbow under the shoulder, the palm down.
                    let elbow = try point(f, "ulna.\(s)"), wrist = try point(f, "hand.\(s)"), shoulder = try point(f, "humerus.\(s)")
                    #expect(abs(elbow[2] - PlankStaging.elbowPad) < 0.012, "\(id) elbow \(elbow)")
                    #expect(abs(wrist[2] - 0.027) < 0.01, "\(id) wrist \(wrist)")
                    #expect(abs(elbow[1] - shoulder[1]) < 0.05 && abs(elbow[0] - shoulder[0]) < 0.05)
                    #expect(wrist[1] < elbow[1] - 0.2)
                    #expect(try point(f, "f3c.\(s)")[2] < 0.03)
                    let rest = try point(f, knees ? "shin.\(s)" : "toes.\(s)")
                    // A knee rests at the kneeling height that all stagings share.
                    if knees { #expect(abs(rest[2] - PostureStaging.kneePad) < 0.012, "\(id) knee \(rest)") }
                    else { #expect(rest[2] < 0.06 && rest[2] > 0.01, "\(id) toes \(rest)") }
                }
                #expect(f.heads.allSatisfy { $0.value[2] > 0.005 })
            }
            // Held in a line when nothing is wrong.
            #expect(try hipBreak(plan.frame(at: 0).body) < 8)
        }
    }

    // MARK: The bar

    @Test func everyGripHangsFromTheBar() throws {
        // Chin-up, close chin-up, wide pull-up, neutral grip, weighted chin-up, mixed grip, band assisted.
        for id in ["1326", "1327", "1429", "0651", "4102", "0627", "0970", "4206"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? BarHangStaging)
            let bar = staging.barHeight
            var top = -Double.infinity, low = Double.infinity
            for f in try frames(plan, id) {
                for s in ["r", "l"] {
                    // The knuckles stay on the bar (or the handle), at the grip's width.
                    let k = try point(f, "f3a.\(s)"), at = staging.hold(s)
                    let off = staging.grip == .neutral ? hypot(k[0] - at.x, k[2] - at.z) : hypot(k[1] - at.y, k[2] - at.z)
                    #expect(off < 0.06, "\(id) knuckle \(k)")
                    #expect(abs(abs(k[0]) - staging.halfGrip) < 0.07)
                    #expect(try point(f, "toes.\(s)")[2] > 0.09)
                    // Palms toward the face: the thumb is outside the little finger. Palms away: inside.
                    let thumb = abs(try point(f, "f2a.\(s)")[0]), little = abs(try point(f, "f5a.\(s)")[0])
                    let grip = s == "r" ? staging.grip : staging.leftGrip
                    if grip == .under { #expect(thumb > little, "\(id) \(s) thumb") }
                    if grip == .over { #expect(thumb < little, "\(id) \(s) thumb") }
                }
                let neck = try point(f, "neck")
                top = max(top, neck[2])
                low = min(low, neck[2])
            }
            // The chin clears the bar at the top, and the arms hang long at the bottom.
            #expect(top > bar - 0.06, "\(id) top \(top)")
            #expect(low < bar - 0.45, "\(id) low \(low)")
        }
    }

    @Test func legRaiseHangsStillAndLiftsTheKnees() throws {
        let plan = try staged("0472")
        let bar = try #require(plan.staging as? BarHangStaging).barHeight
        var kneeTop = -Double.infinity
        let all = try frames(plan, "0472")
        let hips = try point(all[0], "pelvis")
        for f in all {
            for s in ["r", "l"] {
                let k = try point(f, "f3a.\(s)")
                #expect(hypot(k[1], k[2] - bar) < 0.06)
                // The arms stay long: the shoulders hang an arm's length under the bar.
                #expect(try point(f, "humerus.\(s)")[2] < bar - 0.45)
                #expect(try point(f, "toes.\(s)")[2] > 0.09)
            }
            kneeTop = max(kneeTop, try point(f, "shin.r")[2])
        }
        // The knees come up to the hips or higher.
        #expect(kneeTop > hips[2])
    }

    @Test func handstandAndBodyweightPressHoldNothing() throws {
        // Upside down on flat hands: no bar, the hands flat on the floor under the shoulders with
        // the fingers away from the chest side, the feet up. On the wall, the chest is to the wall
        // and the hands are a hand-span out from it.
        for (id, wall) in [("3302", false), ("6545", true)] {
            let plan = try staged(id)
            #expect(plan.staging is HandstandStaging && plan.kinds.isEmpty, "\(id)")
            #expect(plan.fixed.isEmpty != wall, "\(id) wall")
            for i in 0...8 {
                let (f, props) = plan.frame(at: Double(i) / 8)
                #expect(props.count == plan.fixed.count, "\(id) nothing moves but the body")
                for s in ["r", "l"] {
                    let wrist = try #require(f.heads["hand.\(s)"]), knuckle = try #require(f.heads["f3a.\(s)"])
                    #expect(wrist[2] < 0.06 && knuckle[2] < 0.04 && knuckle[2] > 0, "\(id) hand at \(i)")
                    // Fingers toward the back of the body (away from the wall), thumbs in, shoulders over the palms.
                    #expect(knuckle[1] < wrist[1] - 0.05, "\(id) fingers away from the chest")
                    let thumb = try #require(f.heads["f1c.\(s)"]), shoulder = try #require(f.heads["humerus.\(s)"])
                    #expect(abs(thumb[0]) < abs(wrist[0]), "\(id) thumbs in")
                    #expect(abs(shoulder[1] - (wrist[1] + knuckle[1]) / 2) < 0.02, "\(id) shoulders over the hands")
                }
                let foot = try #require(f.heads["foot.r"])
                #expect(foot[2] > 1.3, "\(id) at \(i)")
                if wall, let face = plan.fixed.first {
                    let front = face.center[1] - face.size[1] / 2
                    let hand = try #require(f.heads["f3a.r"])
                    let wrist = try #require(f.heads["hand.r"])
                    #expect(front - wrist[1] > 0.15 && front - wrist[1] < 0.25 && hand[1] < wrist[1], "\(id) hands from the wall")
                    for b in f.heads.values { #expect(b[1] < front + 0.005, "\(id) through the wall") }
                }
            }
        }
        // A wall walk: from a plank with the heels on the wall over a diagonal up to the handstand,
        // chest to it, and back.
        let walk = try staged("5234")
        #expect(walk.staging is HandstandStaging)
        let face = try #require(walk.fixed.first)
        let front = face.center[1] - face.size[1] / 2
        for shot in KeyPoses(try guide("5234")).shots {
            let (f, _) = walk.frame(shot.pose, at: shot.start)
            for b in f.heads.values { #expect(b[1] < front + 0.005 && b[2] > -0.01, "through the wall or floor") }
            let toes = try #require(f.heads["toes.r"])
            #expect(front - toes[1] < 0.12, "\(shot.keyframe.phase ?? "") feet at the wall")
        }
        // Standing with nothing in the hands.
        let plan = try staged("4346")
        #expect(plan.staging is EmptyHandsStaging)
        #expect(plan.frame(at: 0).props.isEmpty)
    }

    @Test func gripWidthsFollowTheName() throws {
        // Plain a little wider than the shoulders, wide almost 2x the shoulder joints (68 cm, so the wrists stay straight), chin-up shoulder width, close chin-up 25 cm.
        for (id, half) in [("1429", 0.34), ("1326", 0.2), ("5473", 0.2), ("1327", 0.125)] {
            let staging = try #require(try staged(id).staging as? BarHangStaging)
            #expect(staging.halfGrip == half, "\(id)")
        }
        let mixed = try #require(try staged("0627").staging as? BarHangStaging)
        #expect(mixed.grip == .under && mixed.leftGrip == .over)
    }

    @Test func bandRunsFromTheBarUnderTheFeetOrKnee() throws {
        for (id, band) in [("0970", BarHangStaging.Band.feet), ("4206", .knee)] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? BarHangStaging)
            #expect(staging.band == band)
            #expect(plan.kinds.contains(.band))
            for t in [0.0, 0.25, 0.5] {
                let (f, props) = plan.frame(at: t)
                let strands = props.filter { $0.finish == .accent && $0.shape == .cylinder }
                #expect(strands.count > 6, "\(id) band at \(t)")
                // The lowest point of the loop is under the soles, or just under the right knee.
                let low = strands.map { $0.center[2] - $0.size[2] / 2 }.min() ?? 0
                if band == .feet {
                    let toes = min(try point(f, "toes.r")[2], try point(f, "foot.r")[2])
                    #expect(low < toes, "\(id) loop \(low) toes \(toes)")
                } else {
                    let knee = try point(f, "shin.r")[2]
                    #expect(low < knee && low > knee - 0.2, "\(id) loop \(low) knee \(knee)")
                }
                // Nothing of the band is above the bar.
                #expect(strands.allSatisfy { $0.center[2] < staging.barHeight + 0.05 })
            }
        }
    }

    @Test func ringsHangFromStraps() throws {
        for id in ["5522", "7228"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? BarHangStaging)
            #expect(plan.kinds == [.rings])
            var top = -Double.infinity
            for f in try frames(plan, id) {
                for s in ["r", "l"] {
                    let k = try point(f, "f3a.\(s)"), at = staging.hold(s)
                    #expect(hypot(k[0] - at.x, k[2] - at.z) < 0.06, "\(id) knuckle \(k)")
                    #expect(try point(f, "toes.\(s)")[2] > 0.09)
                }
                top = max(top, try point(f, "neck")[2])
            }
            #expect(top > staging.barHeight - 0.06)
        }
    }

    @Test func holdsAndHalvesStayHigh() throws {
        // A top hold never leaves the top; a top-half rep never reaches long arms.
        for id in ["4983", "9320", "4913"] {
            let plan = try staged(id)
            let bar = try #require(plan.staging as? BarHangStaging).barHeight
            for f in try frames(plan, id, mistakes: false) {
                let neck = try point(f, "neck")[2]
                #expect(neck > bar - (id == "4913" ? 0.4 : 0.06), "\(id) neck \(neck)")
            }
        }
    }

    @Test func scapularPullUpKeepsTheArmsLong() throws {
        let plan = try staged("0688")
        let bar = try #require(plan.staging as? BarHangStaging).barHeight
        var high = -Double.infinity, low = Double.infinity
        for f in try frames(plan, "0688", mistakes: false) {
            for s in ["r", "l"] { #expect(try point(f, "humerus.\(s)")[2] < bar - 0.45) }
            let neck = try point(f, "neck")[2]
            high = max(high, neck)
            low = min(low, neck)
        }
        // Only the shoulder blades move: a few centimetres.
        #expect(high - low > 0.02 && high - low < 0.12, "travel \(high - low)")
    }

    @Test func lSitHoldsTheLegsOut() throws {
        let plan = try staged("3418")
        for f in try frames(plan, "3418", mistakes: false) {
            for s in ["r", "l"] {
                // The ankles stay about level with the hips, well in front of them.
                let hip = try point(f, "femur.\(s)"), ankle = try point(f, "foot.\(s)")
                #expect(abs(ankle[2] - hip[2]) < 0.2, "ankle \(ankle) hip \(hip)")
                #expect(hip[1] - ankle[1] > 0.6)
                #expect(ankle[2] > 0.1)
            }
        }
    }

    // MARK: Over the bar, one hand, feet down

    @Test func muscleUpGoesOverTheBar() throws {
        // Strict, kipping, weighted, band assisted.
        for id in ["0631", "0558", "3312", "5801"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? OverBarStaging)
            let bar = staging.barHeight
            var hipsTop = -Double.infinity, neckLow = Double.infinity
            for f in try frames(plan, id) {
                for s in ["r", "l"] {
                    // The hands stay on the bar at the grip's width.
                    let k = try point(f, "f3a.\(s)"), at = staging.hold(s)
                    #expect(hypot(k[1] - at.y, k[2] - at.z) < 0.08, "\(id) knuckle \(k)")
                    #expect(abs(k[0] - at.x) < 0.07, "\(id) knuckle \(k)")
                    #expect(try point(f, "toes.\(s)")[2] > 0.09)
                }
                hipsTop = max(hipsTop, try point(f, "pelvis")[2])
                neckLow = min(neckLow, try point(f, "neck")[2])
            }
            // In the support the hips come up near the bar; in the hang the neck is an arm under it.
            #expect(hipsTop > bar - 0.25, "\(id) hips \(hipsTop) bar \(bar)")
            #expect(neckLow < bar - 0.45, "\(id) neck \(neckLow)")
        }
    }

    @Test func muscleUpSupportsOverTheBar() throws {
        // At the lockout the shoulders are over the bar and the elbows straight.
        let id = "0631"
        let plan = try staged(id)
        let bar = try #require(plan.staging as? OverBarStaging).barHeight
        let g = try guide(id)
        let lock = try #require(g.keyframes.first { $0.phase == "Lockout" })
        let f = plan.frame(at: lock.t).body
        for s in ["r", "l"] {
            #expect(try point(f, "humerus.\(s)")[2] > bar + 0.3)
            #expect(try point(f, "ulna.\(s)")[2] > bar + 0.15)
        }
    }

    @Test func oneHandHangsUnderTheWorkingHand() throws {
        // One arm (bar, weighted, rings, negative), one-hand hang, wrist assist via the name.
        for id in ["0638", "3290", "7517", "10902", "1357"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? HangHoldStaging)
            let at = staging.barHold("r")
            var top = -Double.infinity
            for f in try frames(plan, id) {
                let k = try point(f, "f3a.r")
                #expect(hypot(k[0] - at.x, k[2] - at.z) < 0.08, "\(id) knuckle \(k)")
                // The weight hangs under the working hand, and the free hand is off the bar.
                let pelvis = try point(f, "pelvis")
                #expect(abs(pelvis[0] - at.x) < 0.15, "\(id) pelvis \(pelvis)")
                #expect(try point(f, "f3a.l")[2] < at.z - 0.1, "\(id) free hand")
                #expect(try point(f, "toes.r")[2] > 0.09)
                top = max(top, try point(f, "neck")[2])
            }
            if id != "1357" { #expect(top > at.z - 0.15, "\(id) top \(top)") }
        }
    }

    @Test func archerAndTowelHoldTwoPlaces() throws {
        // Archer on the bar: both hands on it, wide. Uneven: the free hand on a towel lower down.
        let archer = try staged("3293")
        let a = try #require(archer.staging as? HangHoldStaging)
        #expect(a.halfGrip == 0.5)
        for f in try frames(archer, "3293") {
            for s in ["r", "l"] {
                let k = try point(f, "f3a.\(s)"), at = a.barHold(s)
                #expect(hypot(k[0] - at.x, k[2] - at.z) < 0.08, "archer \(s) \(k)")
            }
        }
        let uneven = try staged("6961")
        let u = try #require(uneven.staging as? HangHoldStaging)
        #expect(u.hands == .towel)
        for f in try frames(uneven, "6961", mistakes: false) {
            let k = try point(f, "f3a.l"), at = u.towelHold()
            #expect(hypot(k[0] - at.x, k[2] - at.z) < 0.1, "towel hand \(k)")
        }
    }

    @Test func commandoTurnsTheHeadToEachSide() throws {
        let plan = try staged("4726")
        let staging = try #require(plan.staging as? HangHoldStaging)
        #expect(staging.gear == .lengthwise)
        var sides: Set<Bool> = []
        for f in try frames(plan, "4726", mistakes: false) {
            for s in ["r", "l"] {
                let k = try point(f, "f3a.\(s)"), at = staging.barHold(s)
                #expect(hypot(k[0] - at.x, k[2] - at.z) < 0.08, "\(s) knuckle \(k)")
            }
            // The head is off to one side of the bar when the neck is high.
            let head = try point(f, "head"), neck = try point(f, "neck")
            if neck[2] > staging.barHeight - 0.3 && abs(head[0]) > 0.05 { sides.insert(head[0] > 0) }
        }
        // Near the top the head passes the bar on one side, then on the other.
        #expect(sides.count == 2)
    }

    @Test func feetStayDownUnderALowBar() throws {
        for (id, feet) in [("4785", FeetDownStaging.Feet.seated), ("4783", .raised), ("4724", .squat),
                           ("9511", .box), ("9512", .boxOneLeg)] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? FeetDownStaging)
            #expect(staging.feet == feet, "\(id)")
            if feet == .raised || feet == .box || feet == .boxOneLeg { #expect(plan.kinds.contains(.box)) }
            for f in try frames(plan, id, mistakes: false) {
                for s in ["r", "l"] {
                    let k = try point(f, "f3a.\(s)"), at = staging.hold(s)
                    #expect(hypot(hypot(k[0] - at.x, k[1] - at.y), k[2] - at.z) < 0.09, "\(id) knuckle \(k)")
                }
                // The feet stay on their support: on the floor, or on the box.
                let low = try ["foot.r", "toes.r"].map { try point(f, $0)[2] }.min() ?? 0
                // (the ankle joint of a heel on the box is about 10 cm over it).
                #expect(abs(low - staging.support) < 0.11, "\(id) foot \(low) support \(staging.support)")
            }
        }
    }

    // MARK: Ropes, handles, chairs, floor bands

    @Test func ropeClimbHoldsTheRopeHandOverHand() throws {
        // Feet locked, L-sit, two ropes.
        for id in ["0680", "10731", "10439"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? RopeClimbStaging)
            var tops: Set<String> = []
            for f in try frames(plan, id) {
                for s in ["r", "l"] {
                    // Each hand is on its rope: on the rope's line, seen from above.
                    let k = try point(f, "f3a.\(s)")
                    #expect(hypot(k[0] - staging.ropeX(s), k[1]) < 0.07, "\(id) \(s) knuckle \(k)")
                    #expect(try point(f, "toes.\(s)")[2] > 0.3)
                }
                let r = try point(f, "f3a.r")[2], l = try point(f, "f3a.l")[2]
                if abs(r - l) > 0.15 { tops.insert(r > l ? "r" : "l") }
            }
            // Each hand is the top hand in turn.
            #expect(tops.count == 2, "\(id) top hands \(tops)")
        }
    }

    @Test func monkeyBarsHoldARungWithAtLeastOneHand() throws {
        let plan = try staged("4216")
        let staging = try #require(plan.staging as? MonkeyBarsStaging)
        for k in 0...24 {
            let t = Double(k) / 24
            let f = plan.frame(at: t).body
            let held = staging.rungs(t)
            #expect(!held.isEmpty)
            // A hand that has just caught its next rung is still on its way (see REPORT.md).
            for (s, rung) in held where !((0.45..<0.5).contains(t) && s == "r" || (0.95..<1).contains(t) && s == "l") {
                let p = try point(f, "f3a.\(s)")
                #expect(abs(p[1] - staging.rung(rung, t)) < 0.06 && abs(p[2] - staging.height) < 0.06, "\(t) \(s) \(p)")
            }
            #expect(try point(f, "toes.r")[2] > 0.09)
        }
    }

    @Test func handlesHangFromOneAnchor() throws {
        // Suspension pull-up and chin-up off the floor; self-assisted with the feet down.
        for id in ["1088", "5008"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? HangHoldStaging)
            #expect(staging.gear == .handles && plan.kinds == [.suspension])
            for f in try frames(plan, id) {
                for s in ["r", "l"] {
                    let k = try point(f, "f3a.\(s)"), at = staging.barHold(s)
                    #expect(hypot(k[0] - at.x, k[2] - at.z) < 0.08, "\(id) knuckle \(k)")
                    #expect(try point(f, "toes.\(s)")[2] > 0.09)
                }
            }
        }
        let assisted = try #require(try staged("1094").staging as? FeetDownStaging)
        #expect(assisted.rig == .handles && assisted.feet == .bent)
    }

    @Test func behindTheNeckKeepsTheHeadInFront() throws {
        // At the top of a behind-the-neck pull, the head is in front of the bar (-y) and the
        // neck close under it; the rocky pull-up does one rep each way.
        for id in ["0670", "0678"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? HangHoldStaging)
            var front = false, behind = false
            for f in try frames(plan, id, mistakes: false) {
                let head = try point(f, "head"), neck = try point(f, "neck")
                guard neck[2] > staging.barHeight - 0.2 else { continue }
                if head[1] < -0.03 { behind = true }
                if head[1] > 0.03 { front = true }
            }
            #expect(behind, "\(id) never pulls behind the neck")
            #expect(front == (id == "0678"), "\(id) front pull \(front)")
        }
    }

    @Test func floorBandsRunFromTheFloorToTheHips() throws {
        let plan = try staged("4415")
        #expect(try #require(plan.staging as? BarHangStaging).resisted)
        for t in [0.0, 0.3] {
            let (f, props) = plan.frame(at: t)
            let strands = props.filter { $0.finish == .accent && $0.shape == .cylinder }
            #expect(strands.count > 6)
            // Each strand's two ends: half its length along its own axis.
            let ends = strands.flatMap { p -> [Double] in
                let q = p.rotation, half = p.size[2] / 2
                let up = 1 - 2 * (q.x * q.x + q.y * q.y)
                return [p.center[2] - half * up, p.center[2] + half * up]
            }
            let low = ends.min() ?? 9, high = ends.max() ?? 0
            #expect(low < 0.4, "band bottom \(low)")
            #expect(abs(high - (try point(f, "pelvis")[2])) < 0.25, "band top \(high)")
        }
    }

    @Test func chairsCarryTheBarAndTheSeatStaysLow() throws {
        for id in ["3550", "3487"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? FeetDownStaging)
            #expect(staging.rig == .chairs && plan.kinds == [.dowel])
            for f in try frames(plan, id, mistakes: false) {
                for s in ["r", "l"] {
                    let k = try point(f, "f3a.\(s)"), at = staging.hold(s)
                    #expect(hypot(hypot(k[0] - at.x, k[1] - at.y), k[2] - at.z) < 0.09, "\(id) knuckle \(k)")
                }
                let low = try ["foot.r", "toes.r"].map { try point(f, $0)[2] }.min() ?? 0
                #expect(low < 0.12, "\(id) foot \(low)")
            }
        }
    }

    @Test func assistedAloneMeansTheMachine() throws {
        #expect(try staged("1222").staging is MachineAssistStaging)
        #expect(try staged("4919").staging is MachineAssistStaging)
    }

    // MARK: Review of 72b7060: chin over the bar at the top

    /// The top of the bar (or the hands, on rings) that the chin must clear.
    private func barTop(_ plan: PropPlan) -> Double? {
        switch plan.staging {
        case let s as HangHoldStaging: return s.barHeight + HangHoldStaging.barRadius
        case let s as FeetDownStaging: return s.bar.z + FeetDownStaging.barRadius
        case let s as BarHangStaging: return s.barHeight + BarHangStaging.barRadius
        case let s as MachineAssistStaging: return (s.inner as? BarHangStaging).map { $0.barHeight + BarHangStaging.barRadius }
        default: return nil
        }
    }

    private func chin(_ f: BodyFrame) -> Body3D.V? {
        HoldFit.chin(f.rotations.mapValues { Body3D.M($0) }, f.heads.mapValues { Body3D.V($0) })
    }

    @Test func chinClearsTheBarAtTheTop() throws {
        // Every Top the review measured under the bar: neutral handles, one arm, archer, side to
        // side, uneven, commando, seated, squat, box and jumping pulls.
        let ids = ["0651", "0253", "1865", "2986", "5473", "0015", "0638", "3290", "10660", "10902",
                   "3293", "0720", "6961", "4773", "4780", "4781", "4783", "4784", "4785",
                   "4806", "9317", "9511", "9512", "1198"]
        for id in ids {
            let plan = try staged(id)
            let top = try #require(barTop(plan), "\(id) staging")
            for key in try guide(id).keyframes where key.phase == "Top" {
                let c = try #require(chin(plan.frame(at: key.t).body))
                #expect(c.z > top - 0.005, "\(id) chin \(Int((c.z - top) * 100)) cm over the bar at \(key.t)")
            }
        }
    }

    @Test func neutralHandlesLeaveNothingBehindTheHead() throws {
        let plan = try staged("0651")
        let staging = try #require(plan.staging as? BarHangStaging)
        // No bar crosses between the handles.
        for piece in staging.fixed where abs(piece.center[2] - staging.barHeight) < 0.01 && abs(piece.center[1]) < 0.01 {
            #expect(abs(piece.center[0]) > staging.halfGrip, "bar piece at \(piece.center)")
        }
    }

    @Test func oneArmTopPutsTheHeadBesideTheHand() throws {
        for id in ["0638", "3290", "10660", "10902"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? HangHoldStaging)
            let top = try #require(try guide(id).keyframes.first { $0.phase == "Top" })
            let f = plan.frame(at: top.t).body
            let hand = staging.barHold("r"), c = try #require(chin(f))
            // The chin is not under the fist: it is beside it, or behind it.
            #expect(hypot(c.x - hand.x, c.y - hand.y) > 0.04, "\(id) chin \(c) hand \(hand)")
        }
    }

    @Test func feetStayOnTheirSupport() throws {
        // Seated heels on the box (4783), toes on the box at the top (9511).
        for (id, bone) in [("4783", "foot.r"), ("9511", "toes.r")] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? FeetDownStaging)
            for f in try frames(plan, id, mistakes: false) {
                let p = try point(f, bone)
                #expect(p[2] < staging.support + 0.12, "\(id) \(bone) \(p[2]) over \(staging.support)")
            }
        }
    }

    @Test func topHalfStartsAtNinetyDegrees() throws {
        let plan = try staged("4913")
        let f = plan.frame(at: 0).body
        let s = try point(f, "humerus.r"), e = try point(f, "ulna.r"), w = try point(f, "hand.r")
        let a = [s[0] - e[0], s[1] - e[1], s[2] - e[2]], b = [w[0] - e[0], w[1] - e[1], w[2] - e[2]]
        let cos = (a[0] * b[0] + a[1] * b[1] + a[2] * b[2]) / (hypot(hypot(a[0], a[1]), a[2]) * hypot(hypot(b[0], b[1]), b[2]))
        let flex = 180 - acos(cos) * 180 / .pi
        #expect(abs(flex - 90) < 15, "elbow \(flex)")
    }

    // MARK: Second review: straight arms at the start, own subtypes

    private func elbow(_ f: BodyFrame, _ s: String) throws -> Double {
        let a = Body3D.V(try point(f, "humerus.\(s)")), b = Body3D.V(try point(f, "ulna.\(s)")), c = Body3D.V(try point(f, "hand.\(s)"))
        return acos(max(-1, min(1, (b - a).unit.dot((c - b).unit)))) * 180 / .pi
    }

    @Test func feetDownPullsStartFromStraightArms() throws {
        // Box, one leg on the box, squat under a bar and under rings, seated under handles.
        for id in ["9511", "9512", "4724", "4920", "1094"] {
            let plan = try staged(id), g = try guide(id)
            let start = plan.frame(at: 0).body
            #expect(try elbow(start, "r") < 8, "\(id)")
            // The feet stay in one place through the whole rep: the right ball of the foot.
            let at = try point(start, "toes.r")
            for key in g.keyframes {
                let toe = try point(plan.frame(at: key.t).body, "toes.r")
                #expect(hypot(toe[1] - at[1], toe[2] - at[2]) < 0.02, "\(id) at \(key.t)")
            }
        }
    }

    @Test func muscleUpTransitionKeepsTheBarOutOfTheBody() throws {
        for id in ["0631", "0558", "3286", "3312", "5801"] {
            let plan = try staged(id)
            let staging = try #require(plan.staging as? OverBarStaging)
            let bar = staging.barHeight
            let rod = HoldFit.Rod(a: Body3D.V(-0.6, 0, bar), b: Body3D.V(0.6, 0, bar), radius: 0.016)
            for key in try guide(id).keyframes where key.phase == "Transition" {
                let f = plan.frame(at: key.t).body
                let bulk = staging.body.bulk(f.rotations.mapValues { Body3D.M($0) }, f.heads.mapValues { Body3D.V($0) }, walls: false)
                #expect(HoldFit.depth([rod], in: bulk, clear: 0) < 0.005, "\(id)")
            }
        }
    }

    @Test func everyPullUpSubtypeHasItsOwnText() throws {
        // Weighted, band, ring and grip members say what they are.
        for (id, word) in [("0841", "belt"), ("3312", "belt"), ("0970", "band"), ("5801", "band"), ("7512", "ring"),
                           ("0140", "toward you"), ("0651", "facing each other"), ("1429", "wide")] {
            let g = try guide(id)
            #expect(g.steps.map(\.body).joined(separator: " ").lowercased().contains(word), "\(id)")
            #expect(g.steps.contains { !$0.cues.isEmpty } && g.steps.contains { !$0.mistakes.isEmpty }, "\(id)")
        }
    }
}

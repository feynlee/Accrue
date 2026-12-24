import Foundation
import Testing
@testable import AccrueKit

/// The wrists of the row, squat, deadlift, press, dip, pull-up and triceps and calf raise demos: near straight under a load (KEY-POSES.md, "Wrists and handles"),
/// and the tools that keep them so.
struct WristTests {
    typealias V = Body3D.V
    typealias M = Body3D.M

    let body = Body3D(rig: try! BodyRig.bundled())
    let catalog = try! Catalog.bundled()

    /// One hand of one posture: the bend back (less than 0: to the palm), the bend to the thumb (less than 0:
    /// to the little finger), in degrees, and the heads of the arm.
    private struct Hand {
        var back: Double, thumb: Double
        var shoulder: V, elbow: V, hand: V, palm: V
    }

    private func hand(_ f: BodyFrame, _ s: String) throws -> Hand {
        func at(_ bone: String) throws -> V { V(try #require(f.heads["\(bone).\(s)"])) }
        let wrist = try at("hand"), elbow = try at("ulna")
        let along: V = (try at("f3a") - wrist).unit, knuckles: V = try at("f2a") - (try at("f5a"))
        let thumb: V = (knuckles - along * knuckles.dot(along)).unit
        let palm: V = thumb.cross(along) * (s == "r" ? 1 : -1), forearm: V = (wrist - elbow).unit
        let back: Double = atan2(forearm.dot(palm), forearm.dot(along)) * 180 / .pi
        let side: Double = -asin(min(1, max(-1, forearm.dot(thumb)))) * 180 / .pi
        return Hand(back: back, thumb: side, shoulder: try at("humerus"), elbow: elbow, hand: wrist, palm: palm)
    }

    private func postures(_ id: String, variation: String? = nil) throws -> [(phase: String, frame: BodyFrame, props: [PropPiece])] {
        let ex = try #require(catalog.exercises.first { $0.id == id }, "\(id)")
        let guide = try #require(catalog.howTo(for: ex)).with(variation: variation).armsInTurn(), plan = PropPlan(guide: guide, body: body)
        return KeyPoses(guide).shots.map { shot in
            let made = plan.frame(shot.pose, at: shot.start)
            return (shot.keyframe.phase ?? "", made.body, made.props)
        }
    }

    /// Nine pictures of the quick move into each posture with one of these names.
    private func moves(_ id: String, into names: Set<String>) throws -> [(phase: String, frame: BodyFrame, props: [PropPiece])] {
        let ex = try #require(catalog.exercises.first { $0.id == id }, "\(id)")
        let guide = try #require(catalog.howTo(for: ex)).armsInTurn(), plan = PropPlan(guide: guide, body: body), all = KeyPoses(guide)
        return all.shots.filter { names.contains($0.keyframe.phase ?? "") }.flatMap { shot in
            (1...9).map { i in
                let t: Double = shot.start + Double(i) / 10 * all.blend, made = plan.frame(all.pose(at: t), at: t)
                return (shot.keyframe.phase ?? "", made.body, made.props)
            }
        }
    }

    /// Each common mistake (or only the ones with this name) on the posture where the app shows it.
    private func mistakes(_ id: String, _ name: String? = nil) throws -> [(phase: String, frame: BodyFrame, props: [PropPiece])] {
        let ex = try #require(catalog.exercises.first { $0.id == id }, "\(id)")
        let guide = try #require(catalog.howTo(for: ex)).armsInTurn(), plan = PropPlan(guide: guide, body: body), all = KeyPoses(guide)
        return guide.steps.flatMap(\.mistakes).compactMap { m in
            guard let change = m.pose, name == nil || m.name == name else { return nil }
            let t = guide.hold(of: m.phase)?.lowerBound ?? guide.middleHold
            let made = plan.frame(Figure.applying(change, to: all.pose(at: t)), at: t)
            return (m.phase ?? "", made.body, made.props)
        }
    }

    /// The turns and the heads of a frame.
    private func parts(_ f: BodyFrame) -> (g: [String: M], h: [String: V]) {
        (f.rotations.mapValues { M($0) }, f.heads.mapValues { V($0) })
    }

    /// The lowest point of the skin of these bones.
    private func low(_ bones: [String], _ f: BodyFrame) -> Double {
        let (g, h) = parts(f)
        return bones.flatMap { body.floorSkin($0, g, h) }.map(\.z).min() ?? .infinity
    }

    static let corrected: Set<String> = ["row", "squat", "deadlift", "bench-press", "dip", "pull-up", "triceps-extension", "overhead-press", "calf-raise"]

    /// No shown row, squat, deadlift, press, dip, pull-up, triceps extension or calf raise bends a wrist far to a side. The empty hand on the thigh of a one-arm row,
    /// and the hands cupped round a dumbbell's head or a landmine, may bend more to the little finger.
    @Test func noWristBendsFarToASide() throws {
        for ex in catalog.exercises where !ex.hidden && !ex.demoPending && Self.corrected.contains(ex.familyID ?? "") {
            for (i, p) in try postures(ex.id).enumerated() {
                for s in ["r", "l"] {
                    let h = try hand(p.frame, s)
                    #expect(h.thumb < 40, "\(ex.id) \(ex.name) posture \(i) \(s): \(h.thumb) to the thumb")
                    #expect(h.thumb > -46, "\(ex.id) \(ex.name) posture \(i) \(s): \(h.thumb) to the little finger")
                }
            }
        }
    }

    /// The most bend to the thumb and to the little finger of each corrected kind.
    @Test(arguments: [
        ("dumbbell and cable rows", ["0292", "1236", "0541", "0214", "10668", "7564", "4147", "1212", "1080", "1071", "0808", "4379", "1318"], 24.0, 33.0),
        // A little more to the thumb, so that the elbow ends above the back and the hand at the lower ribs.
        ("low cable rows", ["0189"], 28, 33),
        ("lever rows", ["0571", "0588", "1235", "1313", "1350"], 35, 33),
        ("low bar", ["1434", "1435", "1868"], 33, 20),
        ("high bar", ["0043", "0026", "3593", "0102"], 23, 20),
        ("overhead", ["0069"], 29, 20),
        ("Zercher", ["0127", "1446", "1545", "1598", "9878"], 20, 20),
        ("plate", ["1603", "2728", "2720", "7411", "5529", "10097"], 22, 25),
        ("safety bar", ["4219"], 28, 20),
        ("supported", ["4797", "6600", "3132"], 34, 33),
        ("dumbbell front rack", ["2966", "9690"], 20, 20),
        ("lever squat", ["1039", "1875"], 22, 33),
        ("handles on a line", ["1003", "1717", "3770", "3786"], 27, 33),
        ("calf raise weights", ["0605", "0400", "1379", "1380", "1381", "0417", "0108"], 30, 33),
        ("deadlift handles", ["0300", "0811", "4105", "4842", "1459", "3652", "4403", "1535", "1544"], 34, 25),
        ("cable presses", ["0151", "2144", "11764", "4010"], 23, 20),
        ("lever presses", ["1029", "1195", "1301"], 30, 25),
        ("reverse grip presses", ["1214", "1624", "1626", "2187", "4836"], 26, 15),
        ("decline hammer presses", ["0303", "1617"], 20, 20),
        ("wide presses", ["0036", "0045", "0122", "1308", "1309"], 29, 20),
        ("presses behind the neck", ["0086", "0747", "0772", "0788", "1457", "0587", "0590", "0603", "1454"], 24, 20),
        ("free hand on the thigh", ["1231", "3737", "4120"], 26, 32),
        ("dip bars", ["0251", "0814"], 20, 20),
        ("bench dips", ["0129", "0812", "0813", "0830", "1753", "1754", "2346", "3387", "4360", "4728", "4729"], 20, 20),
        ("chin-ups", ["0466", "4920"], 30, 20),
        ("seated pull-ups", ["4773", "4806"], 24, 20),
        ("side to side", ["0720"], 26, 31),
        ("wide pull-ups", ["1429", "1866"], 23, 19),
        ("triceps ropes", ["0194", "0200", "1724", "1725", "1726", "4353", "11436"], 24, 20),
    ] as [(String, [String], Double, Double)])
    func correctedKindsStayNearStraight(_ kind: String, _ ids: [String], _ thumb: Double, _ little: Double) throws {
        for id in ids {
            for p in try postures(id) {
                // The left hand of a one-arm row lies flat on the thigh or the bench.
                for s in kind.hasSuffix(" rows") ? ["r"] : ["r", "l"] {
                    let h = try hand(p.frame, s)
                    #expect(h.thumb < thumb && h.thumb > -little, "\(kind) \(id) \(p.phase) \(s): \(h.thumb)")
                }
            }
        }
    }

    /// The front rack: the wrist bent back, never to the palm, and the elbows well in front and high.
    @Test func frontRackBendsTheWristBackWithHighElbows() throws {
        for id in ["0024", "0029", "0039", "0042", "10092", "1433", "1595", "3309", "3311", "3727", "3871", "4848", "9516"] {
            for (i, p) in try postures(id).enumerated() {
                for s in ["r", "l"] {
                    let h = try hand(p.frame, s)
                    #expect(h.back > 0 && h.back < 60, "\(id) \(p.phase) back \(h.back)")
                    #expect(h.thumb < 30, "\(id) \(p.phase) side \(h.thumb)")
                    #expect(h.shoulder.y - h.elbow.y > 0.17, "\(id) \(p.phase) elbow ahead \(h.shoulder.y - h.elbow.y)")
                    // Level with the shoulder at the top, little lower at the bottom.
                    let drop = h.shoulder.z - h.elbow.z
                    #expect(drop < (i == 0 && p.phase == "Top" ? 0.03 : 0.1), "\(id) \(p.phase) elbow drop \(drop)")
                }
            }
        }
    }

    /// The bell swings on straight arms between the hike and the front, and no wrist bends far on the way to the chest.
    @Test func swingKeepsTheArmsStraight() throws {
        for id in ["5335", "7563"] {
            for p in try moves(id, into: ["Hike", "Swing", "Clean"]) {
                for s in ["r", "l"] {
                    let h = try hand(p.frame, s), bend = acos(min(1, (h.elbow - h.shoulder).unit.dot((h.hand - h.elbow).unit))) * 180 / .pi
                    #expect(abs(h.thumb) < 30, "\(id) \(p.phase) wrist \(h.thumb)")
                    if p.phase != "Clean" { #expect(bend < 20, "\(id) \(p.phase) elbow \(bend)") }
                }
            }
        }
    }

    /// The hands of the rotational cable row turn late: no kink on the way.
    @Test func rotationalRowTurnsWithoutAKink() throws {
        for p in try moves("1319", into: ["Pull", "Squeeze"]) {
            for s in ["r", "l"] { #expect(abs(try hand(p.frame, s).thumb) < 32, "\(p.phase)") }
        }
    }

    /// Empty hands pressed overhead stay on their own side.
    @Test func emptyHandsDoNotCrossInAPress() throws {
        for id in ["4499", "4703"] {
            for p in try moves(id, into: ["Press", "Top"]) { #expect(try hand(p.frame, "r").hand.x < -0.1, "\(id) \(p.phase)") }
        }
    }

    /// The feet and the hips of the deck squat stay over the floor as the body rolls.
    @Test func deckSquatRollsOnTheFloor() throws {
        for p in try moves("3579", into: ["Roll back", "Roll forward"]) {
            #expect(try #require(p.frame.heads["femur.r"])[2] > 0.145, "\(p.phase)")
            #expect(try #require(p.frame.heads["foot.r"])[2] > body.ankleHeight - 0.001, "\(p.phase)")
        }
    }

    /// Between the thighs the strands of a pull-through's band stay near the middle.
    @Test func pullThroughBandStaysBetweenTheThighs() throws {
        for p in try moves("0991", into: ["Top", "Bottom"]) {
            let g = p.frame.rotations.mapValues { M($0) }, h = p.frame.heads.mapValues { V($0) }
            for piece in p.props where piece.finish == .accent && piece.shape == .cylinder && piece.size[0] < 0.02 {
                let along: V = M(piece.rotation) * V(0, 0, 1), half: Double = piece.size[2] / 2
                for k in stride(from: -1.0, through: 1, by: 0.1) {
                    let at = V(piece.center) + along * (half * k)
                    for s in ["r", "l"] { #expect((body.depthInThigh(at, s, g, h) ?? -1) < 0.01, "\(p.phase) \(s)") }
                }
            }
        }
    }

    /// A hand on a handle, a rope or a plate's rim keeps its palm facing in: it does not turn between two postures.
    @Test func handsDoNotTurnOnTheirHandles() throws {
        for id in ["1003", "1717", "3770", "3786", "5529", "10097", "2720"] {
            for p in try postures(id) {
                #expect(try hand(p.frame, "r").palm.x > 0.5, "\(id) \(p.phase)")
            }
        }
    }

    /// The hips stop on the box in a mistake that goes too deep.
    @Test func hipsStopOnTheBoxInAMistake() throws {
        for id in ["4962", "4963", "10168", "1593", "2835"] {
            let ex = try #require(catalog.exercises.first { $0.id == id })
            let guide = try #require(catalog.howTo(for: ex)), plan = PropPlan(guide: guide, body: body)
            let deepest = try #require(guide.keyframes.max { ($0.pose.angles["kneeFlex"] ?? 0) < ($1.pose.angles["kneeFlex"] ?? 0) })
            let seat = try #require(plan.frame(deepest.pose, at: deepest.t).body.heads["pelvis"])[2]
            for m in guide.steps.flatMap(\.mistakes) {
                guard let change = m.pose else { continue }
                var pose = deepest.pose
                for (key, value) in change.angles { pose.angles[key] = value }
                let hips = try #require(plan.frame(pose, at: deepest.t).body.heads["pelvis"])[2]
                #expect(hips > seat - 0.01, "\(id) hips \(hips), seat \(seat)")
            }
        }
    }

    /// The heel of a flat hand on a bench edge: the wrist bends back less than 90 degrees.
    @Test func benchDipsDoNotFoldTheWrist() throws {
        for id in ["0129", "0812", "0813", "0830", "1753", "1754", "2346", "3387", "4360", "4728", "4729"] {
            for p in try postures(id) { #expect(try hand(p.frame, "r").back < 90, "\(id) \(p.phase)") }
        }
    }

    /// The feet of the jumping pull-up stay on the floor in the moves and in the mistakes.
    @Test func jumpingPullUpStaysOverTheFloor() throws {
        let moves = try moves("1198", into: ["Dip", "Top", "Lower", "Hang"]), wrong = try mistakes("1198")
        #expect(moves.count > 9 && !wrong.isEmpty)
        for p in moves + wrong { #expect(low(FloorSkin.whole, p.frame) > -0.012, "\(p.phase) \(low(FloorSkin.whole, p.frame))") }
    }

    /// A mistake on a bench keeps the head and the back on the pad, not in it.
    @Test func mistakesStayOnTheBench() throws {
        for id in ["0025", "0151", "0343", "3695", "3545", "1289", "0047", "1260", "4544", "4070"] {
            let right = try postures(id), head = try #require(right.map { low(["head"], $0.frame) }.min())
            let back = try #require(right.map { low(["thorax"], $0.frame) }.min())
            for p in try mistakes(id) {
                #expect(low(["head"], p.frame) > head - 0.02, "\(id) \(p.phase) head \(low(["head"], p.frame) - head)")
                #expect(low(["thorax"], p.frame) > back - 0.03, "\(id) \(p.phase) back \(low(["thorax"], p.frame) - back)")
            }
        }
    }

    /// The band of a banded press runs on the skin of the trunk, not through it.
    @Test func pressBandsStayOutOfTheChest() throws {
        for id in ["1254", "4544"] {
            for p in try postures(id) {
                let (g, h) = parts(p.frame)
                for piece in p.props where piece.finish == .accent && piece.shape == .cylinder && piece.size[0] < 0.03 {
                    let deep = body.depthInTrunk(V(piece.center), g, h) ?? -1
                    #expect(deep < 0.012, "\(id) \(p.phase) \(deep)")
                }
            }
        }
    }

    /// The body of a muscle-up rises evenly round the bar: no jump, and never down.
    @Test func muscleUpRisesEvenly() throws {
        for id in ["0631", "3286", "3312", "5801"] {
            let way = try moves(id, into: ["Pull"]).map { try #require($0.frame.heads["pelvis"])[2] }
            for (a, b) in zip(way, way.dropFirst()) { #expect(b - a > -0.005 && b - a < 0.22, "\(id) \(b - a)") }
        }
    }

    /// The hand of the kneeling kickback lies on the bench, and both palms of a kettlebell skull crusher on the
    /// ball, also in the mistake with wide elbows.
    @Test func handsTouchWhatTheyHold() throws {
        for p in try postures("7880") {
            // The joint of the wrist is 2.7 cm over the surface when the palm lies on it.
            let up = try #require(p.frame.heads["hand.l"])[2] - TricepsStaging.Rest.kneeBench
            #expect(up > 0.02 && up < 0.035, "\(p.phase) \(up)")
        }
        for id in ["5860", "5861"] {
            let right = try #require(postures(id).last), apart = try hand(right.frame, "r").hand.x
            for p in try mistakes(id) { #expect(abs(try hand(p.frame, "r").hand.x - apart) < 0.06, "\(id) \(p.phase)") }
        }
    }

    /// The hand of the floor rope extension does not roll over and back in the move.
    @Test func floorRopeDoesNotRollTheHand() throws {
        let way = try moves("1726", into: ["Top"]).map { try hand($0.frame, "r").palm }
        for (a, b) in zip(way, way.dropFirst()) { #expect(a.dot(b) > 0.75, "\(a.dot(b))") }
    }

    /// The arched mistake of a handstand stays in front of its wall.
    @Test func archedHandstandStaysOffTheWall() throws {
        for id in ["5234", "6545"] {
            for p in try mistakes(id) {
                let wall = try #require(p.props.first { $0.finish == .pad && $0.size[2] > 2 })
                let (g, h) = parts(p.frame), face = wall.center[1] - wall.size[1] / 2
                let skin = ["thorax", "lumbar", "pelvis"].flatMap { body.floorSkin($0, g, h) }.map(\.y).max() ?? 1
                #expect(skin < face + 0.02, "\(id) \(p.phase) \(skin - face)")
            }
        }
    }

    // MARK: The common mistakes

    private func bend(_ h: Hand) -> Double { acos(max(-1, min(1, (h.elbow - h.shoulder).unit.dot((h.hand - h.elbow).unit)))) * 180 / .pi }

    /// The bar of a Smith press stops on the chest when the elbows flare out.
    @Test func smithBarStopsOnTheChestInAMistake() throws {
        for id in ["0748", "0751", "0753", "0754", "1308", "1309", "1625", "1626"] {
            let wrong = try mistakes(id, "Elbows flare out")
            #expect(wrong.count == 1, "\(id)")
            for p in wrong {
                let bar = try #require(p.props.first { $0.finish == .metal && $0.shape == .cylinder && $0.size[2] > 1.5 && abs((M($0.rotation) * V(0, 0, 1)).x) > 0.9 })
                let (g, h) = parts(p.frame), deep = body.depthInTrunk(V(0, bar.center[1], bar.center[2]), g, h) ?? -1
                #expect(deep < 0.02, "\(id) \(deep)")
            }
        }
    }

    /// The arms stay long when the shoulders shrug in a lever press: only the shoulders move.
    @Test func shrugOfALeverPressKeepsTheArmsLong() throws {
        for id in ["1195", "4213", "1301", "1029", "0576", "0577", "10669", "10671", "1299", "2659", "6355"] {
            let wrong = try mistakes(id, "Shoulders shrug up"), long = try #require(postures(id).map { try bend(hand($0.frame, "r")) }.min())
            #expect(wrong.count == 1, "\(id)")
            for p in wrong {
                let now = bend(try hand(p.frame, "r"))
                #expect(now < long + 8, "\(id) \(now) \(long)")
            }
        }
    }

    /// The wide pull-up starts on straight arms, and at the top the elbows are out to the sides.
    @Test func widePullUpKeepsItsArms() throws {
        for id in ["1429", "1866"] {
            for p in try postures(id) {
                let h = try hand(p.frame, "r")
                if ["Hang", "Set"].contains(p.phase) { #expect(bend(h) < 6, "\(id) \(p.phase) \(bend(h))") }
                if p.phase == "Top" { #expect(h.shoulder.x - h.elbow.x > 0.12, "\(id) \(h.shoulder.x - h.elbow.x)") }
            }
        }
    }

    /// Hips that drop in a pike push-up, and the turn of a rotation push-up, do not fold the hand on the floor.
    @Test func pushUpsDoNotFoldTheWrist() throws {
        for id in ["1296", "2831", "2921"] {
            let wrong = try mistakes(id, "Hips drop")
            #expect(wrong.count == 1, "\(id)")
            for p in wrong {
                let h = try hand(p.frame, "r")
                #expect(h.back < 90, "\(id) \(h.back)")
            }
        }
        for id in ["0681", "3492", "3553"] {
            let ex = try #require(catalog.exercises.first { $0.id == id }), phases = try #require(catalog.howTo(for: ex)).keyframes.compactMap(\.phase)
            for p in try moves(id, into: Set(phases)) {
                for s in ["r", "l"] {
                    let h = try hand(p.frame, s)
                    if h.hand.z < 0.08 { #expect(h.back < 100, "\(id) \(p.phase) \(s) \(h.back)") }
                }
            }
        }
    }

    /// Hips that lift on a decline bench leave the knees on their roller.
    @Test func declineKneesStayOnTheRoller() throws {
        for id in ["0033", "0301", "1309", "5097"] {
            let first = try postures(id)[0].frame, knee = V(try #require(first.heads["shin.r"])), hips = try #require(first.heads["pelvis"])[2]
            let wrong = try mistakes(id, "Butt lifts off the bench")
            #expect(wrong.count == 1, "\(id)")
            for p in wrong {
                let now = V(try #require(p.frame.heads["shin.r"]))
                #expect((now - knee).length < 0.025, "\(id) \((now - knee).length)")
                #expect(try #require(p.frame.heads["pelvis"])[2] > hips + 0.05, "\(id)")
            }
        }
    }

    /// The plate of an arm blaster stays out of the trunk, also when the elbows leave it.
    @Test func armBlasterStaysOutOfTheTrunk() throws {
        for id in ["2405", "2406"] {
            let all = try postures(id) + mistakes(id)
            #expect(all.count > 3)
            for p in all {
                let (g, h) = parts(p.frame)
                for piece in p.props where piece.shape == .box && piece.finish != .pad && (0.9...1.4).contains(piece.center[2]) && piece.center[1] > -0.4 {
                    #expect((body.depthInTrunk(V(piece.center), g, h) ?? -1) < 0.012, "\(id) \(p.phase)")
                }
            }
        }
    }

    /// The pulling hand of a one-arm chin-up also stays near straight when the free hand helps.
    @Test(arguments: ["wrist-assist", "towel-assist"])
    func aHelpedOneArmPullKeepsItsWrist(_ variation: String) throws {
        for p in try postures("0638", variation: variation) {
            let bend = try hand(p.frame, "r").thumb
            #expect(abs(bend) < 40, "\(variation) \(p.phase) \(bend)")
        }
    }

    /// A row's weight goes round the front of the legs, also in the mistake pictures.
    @Test func rowWeightsStayOutOfTheLegs() throws {
        for id in ["10389", "3017", "4145", "7230", "7276"] {
            let shown = try postures(id)
            let wrong = try ["Body heaves", "Arms-only pull"].flatMap { try mistakes(id, $0) }
            #expect(!wrong.isEmpty, "\(id)")
            for p in shown + wrong {
                let h = p.frame.heads.mapValues { V($0) }
                for piece in p.props where piece.finish != .plate && piece.finish != .pad && [.sphere, .cylinder].contains(piece.shape) {
                    // The band itself runs down beside the shin to the foot.
                    if id == "4145", piece.finish == .accent { continue }
                    let radius = piece.size[0] / 2, c = V(piece.center)
                    let reach = piece.shape == .sphere ? V(0, 0, 0) : M(piece.rotation) * V(0, 0, piece.size[2] / 2)
                    for s in ["l", "r"] {
                        let bones = [h["femur.\(s)"], h["shin.\(s)"], h["foot.\(s)"]].compactMap { $0 }
                        for (p0, p1) in zip(bones, bones.dropFirst()) {
                            let (u, v) = Body3D.nearest(c - reach, c + reach + V(0.0001, 0, 0), p0, p1)
                            let gap = ((c - reach + reach * 2 * u) - (p0 + (p1 - p0) * v)).length
                            #expect(gap > radius + 0.044, "\(id) \(p.phase) \(gap - radius)")
                        }
                    }
                }
            }
        }
    }

    /// The weights of squats and deadlifts stay out of the body in the mistake pictures.
    @Test func squatAndDeadliftWeightsStayOutOfTheBody() throws {
        /// The gap from the middle line of a rod to the middle line of a bone.
        func gap(_ piece: PropPiece, _ a: V, _ b: V) -> Double {
            let c = V(piece.center), reach = M(piece.rotation) * V(0, 0, piece.size[2] / 2)
            let (u, v) = Body3D.nearest(c - reach, c + reach, a, b)
            return ((c - reach + reach * 2 * u) - (a + (b - a) * v)).length
        }
        // The bell and the bag come off a chest that rounds over them.
        for id in ["5335", "7563", "10384"] {
            for p in try mistakes(id, "Lower back rounds at the bottom") {
                let (g, h) = parts(p.frame)
                let weight = try #require(p.props.filter { $0.finish == .dark }.max { $0.size[0] < $1.size[0] })
                #expect((body.depthInTrunk(V(weight.center), g, h) ?? -1) < -weight.size[0] / 2 + 0.02, "\(id)")
            }
        }
        // The back of the trap bar's frame, and the bar of a hack squat, touch the legs only.
        for (id, name, bones, least) in [("5304", "Hips shoot up first", ("femur", "shin"), 0.08), ("0046", "Lower back rounds at the bottom", ("shin", "foot"), 0.07),
                                         ("9607", "Knees too bent", ("femur", "shin"), 0.08)] {
            let wrong = try mistakes(id, name)
            #expect(wrong.count == 1, "\(id)")
            for p in wrong {
                let h = p.frame.heads.mapValues { V($0) }
                for piece in p.props where piece.shape == .cylinder && piece.finish == .metal && piece.size[0] < 0.031 && abs(piece.center[0]) < 0.01 {
                    for s in ["l", "r"] {
                        let a = try #require(h["\(bones.0).\(s)"]), b = try #require(h["\(bones.1).\(s)"])
                        #expect(gap(piece, a, b) > least, "\(id) \(gap(piece, a, b))")
                    }
                }
            }
        }
        // Dumbbells go out round the seat when the trunk leans back.
        for id in ["0300", "4914"] {
            let wrong = try mistakes(id, "Leaning back at lockout")
            #expect(wrong.count == 1, "\(id)")
            for p in wrong { #expect(p.props.allSatisfy { abs($0.center[0]) > 0.28 }, "\(id)") }
        }
    }

    // MARK: The tools

    private func arm() -> (g: [String: M], h: [String: V]) {
        let g = body.rotations(JointPose())
        return (g, body.place(g, root: V(0, 0, 1)))
    }

    /// `holdFree` with no room to turn is `hold`. With room, it takes the side bend into its range, no further than `most`.
    @Test func aFreeHandleTurnsOnlyAsFarAsTheWristNeeds() throws {
        let grip = try #require(body.grip("r", radius: 0.016)), start = arm()
        let shoulder = try #require(start.h["humerus.r"]), point = shoulder + V(0, -0.3, -0.3), pole = V(-0.2, 1, -0.5)
        for across in [V(0, 0, -1), V(0, 1, 0), V(0, 0.7, -0.7)] {
            var fixed = start.g, still = start.g, free = start.g
            body.hold("r", grip, at: point, across: across, pole: pole, &fixed, start.h)
            let same = body.holdFree("r", grip, at: point, across: across, pole: pole, most: 0, &still, start.h)
            #expect((same - across.unit).length < 1e-9)
            #expect(((still["hand.r"] ?? .identity) * V(1, 2, 3) - (fixed["hand.r"] ?? .identity) * V(1, 2, 3)).length < 1e-9)
            let line = body.holdFree("r", grip, at: point, across: across, pole: pole, most: 90, &free, start.h)
            let bend = body.sideBend("r", grip, at: point, free, start.h).degrees
            #expect(bend > -15 && bend < 15, "\(bend)")
            // The handle lies on the line that comes back, in the hand.
            #expect(((free["hand.r"] ?? .identity) * grip.across - line).length < 1e-6)
            let little = body.holdFree("r", grip, at: point, across: across, pole: pole, most: 10, &free, start.h)
            #expect(acos(min(1, little.dot(across.unit))) * 180 / .pi < 10.01)
        }
    }

    /// `slant` takes the side bend it names off the thumb side of a fixed bar.
    @Test func aSlantedGripTakesOffSideBend() throws {
        let start = arm(), shoulder = try #require(start.h["humerus.r"])
        let point = shoulder + V(0, -0.3, -0.3), pole = V(-0.2, 1, -0.5), across = V(0, 0, -1)
        func bend(_ square: Double) throws -> Double {
            var g = start.g
            let grip = try #require(body.grip("r", radius: 0.016, square: square))
            body.hold("r", grip, at: point, across: across, pole: pole, &g, start.h)
            return body.sideBend("r", grip, at: point, g, start.h).degrees
        }
        let less = try bend(0.5) - bend(body.slant(10, from: 0.5))
        #expect(less > 6 && less < 14, "\(less)")
        #expect(body.slant(90, from: 0) < 3)
    }

    /// A band round a leg stays out of it and keeps its number of points; a clear one is straight.
    @Test func aTightBandGoesRoundTheLeg() throws {
        var pose = JointPose()
        pose.angles = ["kneeFlex": 90, "hipFlex": 90]
        let g = body.rotations(pose), h = body.place(g, root: V(0, 0, 0.6))
        let hip = try #require(h["femur.r"]), knee = try #require(h["shin.r"]), mid = mix(hip, knee, 0.6)
        let path = body.roundLeg("r", from: mid - V(0, 0, 0.4), to: mid + V(0, 0, 0.4), out: V(-1, 0, 0), g, h)
        #expect(path.count == 13)
        for p in path { #expect((body.depthInThigh(p, "r", g, h) ?? -1) < 0.001) }
        let clear = body.roundLeg("r", from: V(-0.6, 0, 0), to: V(-0.6, 0, 1), out: V(-1, 0, 0), g, h)
        #expect(clear.count == 13 && clear.allSatisfy { abs($0.x + 0.6) < 1e-9 })
        #expect(LimbSkin.tight([0, 0, 0.3, 0, 0]) == [0, 0.15, 0.3, 0.15, 0])
        // A loop round both thighs has its corners on the skin.
        let loop = body.thighLoop(g, h)
        #expect(loop.count == 20)
        for p in loop { for s in ["r", "l"] { #expect((body.depthInThigh(p, s, g, h) ?? -1) < 0.001) } }
    }

    /// The band of the band squats and deadlifts is clear of the thigh in every posture.
    @Test func bandsStayOutOfTheThighs() throws {
        for id in ["0784", "1004", "4186", "7203", "6558", "4618", "3771", "0894", "0973", "0999"] {
            for p in try postures(id) {
                let g = p.frame.rotations.mapValues { M($0) }, h = p.frame.heads.mapValues { V($0) }
                for piece in p.props where piece.finish == .accent && piece.shape == .cylinder && piece.size[0] < 0.02 {
                    for s in ["r", "l"] {
                        let deep = body.depthInThigh(V(piece.center), s, g, h) ?? -1
                        #expect(deep < 0.012, "\(id) \(p.phase) \(s) \(deep)")
                    }
                }
            }
        }
    }
}

import Foundation
import Testing
@testable import AccrueKit

/// The rules of the plank family: each shown member has its own picture, and that picture is right.
struct PlankStagingTests {
    static let catalog = try! Catalog.bundled()
    typealias V = Body3D.V
    let body = Body3D(rig: try! BodyRig.bundled())

    static let members = catalog.exercises.filter { $0.familyID == "plank" }
    static let shown = members.filter { !$0.demoPending && !$0.hidden }

    private func guide(_ id: String) throws -> HowToGuide {
        let ex = try #require(Self.catalog.exercises.first { $0.id == id }, "\(id)")
        return try #require(Self.catalog.howTo(for: ex))
    }

    private func point(_ f: BodyFrame, _ bone: String) throws -> V { V(try #require(f.heads[bone], "\(bone)")) }

    /// The frame of one posture, and the staging that made it.
    private func posture(_ id: String, _ phase: String) throws -> (frame: BodyFrame, pose: JointPose) {
        let g = try guide(id)
        let k = try #require(g.keyframes.first { $0.phase == phase }, "\(id) \(phase)")
        return (PropPlan(guide: g, body: body).frame(k.pose, at: k.t).body, k.pose)
    }

    private func angle(_ a: V, _ b: V) -> Double { acos(min(1, max(-1, a.unit.dot(b.unit)))) * 180 / .pi }
    private func middle(_ f: BodyFrame, _ bone: String) throws -> V { (try point(f, bone + ".r") + (try point(f, bone + ".l"))) * 0.5 }

    // MARK: Names

    @Test func eachShownMemberHasAStagingThatKnowsItsName() throws {
        #expect(Self.shown.count >= 55)
        for ex in Self.shown {
            #expect(PlankStagings.make(try guide(ex.id), body) != nil, "\(ex.id) \(ex.name)")
        }
        for ex in Self.members where PlankStagings.make(try guide(ex.id), body) == nil {
            #expect(ex.demoPending, "\(ex.id) \(ex.name)")
        }
    }

    @Test func aNameWithAnUnknownWordGetsNoPicture() throws {
        for id in ["0463", "3699", "1706", "0867", "1246", "7275"] {
            var g = try guide(id)
            #expect(PlankStagings.make(g, body) != nil, "\(id)")
            g.exerciseName += " corkscrew"
            #expect(PlankStagings.make(g, body) == nil, "\(id)")
        }
    }

    /// A word that changes the picture must be in the subtype too, not only in the list of known words.
    @Test func theSubtypeShowsWhatTheNameSays() throws {
        let words: [(String, [String])] = [
            ("kneeling", ["knees"]), ("knees", ["knees"]), ("wall", ["wall"]), ("ball", ["ball"]), ("vibrate", ["platform"]),
            ("weighted", ["weighted"]), ("incline", ["incline"]), ("decline", ["decline"]), ("reverse", ["reverse"]),
            ("elbows", ["elbows"]), ("bear", ["bear"]), ("kickback", ["kickback"]), ("tap", ["tap"]), ("hollow", ["hollow"]),
            ("dish", ["hollow"]), ("rock", ["rock"]), ("hanging", ["hang"]), ("dumbbell", ["dumbbell"]), ("kettlebell", ["kettlebell"]),
            ("band", ["band"]), ("pulldown", ["pulldown"]), ("march", ["march"]), ("suspension", ["suspension"]),
            ("suspender", ["suspension"]), ("single", ["one-", "pulldown"]), ("hands", ["high"]), ("straight", ["high"]),
            ("push", ["high", "up-down", "leg-lift", "arm-l"]), ("twist", ["twist"]), ("walkout", ["walkout"]), ("chinese", ["benches"]),
        ]
        for ex in Self.shown {
            let g = try guide(ex.id), said = BodyweightStagings.words(g.exerciseName)
            for (word, parts) in words where said.contains(word) {
                #expect(parts.contains { (g.subtypeID ?? "").contains($0) }, "\(ex.id) \(ex.name) shows \(g.subtypeID ?? "the plank")")
            }
        }
    }

    // MARK: The line

    /// In every hold and every "Plank" posture, the shoulder, the hip and the ankle (the knee, for a
    /// kneeling plank) are in one line.
    @Test func thePlankIsOneLine() throws {
        for ex in Self.shown {
            let g = try guide(ex.id)
            guard let sub = PlankStagings.form(g.subtypeID, BodyweightStagings.words(g.exerciseName)), sub.other != .hollow, sub.other != .hang,
                  g.subtypeID?.hasPrefix("bear") != true else { continue }
            let plan = PropPlan(guide: g, body: body)
            for k in g.keyframes where ["Hold", "Plank", "Hands", "Forearms"].contains(k.phase ?? "") {
                let f = plan.frame(k.pose, at: k.t).body
                let shoulder = try middle(f, "humerus"), hip = try middle(f, "femur")
                let far = try middle(f, sub.setup.base == .knees ? "shin" : "foot")
                let off = angle(hip - shoulder, far - hip)
                #expect(off < 11, "\(ex.id) \(ex.name) \(k.phase ?? ""): \(off)")
            }
        }
    }

    // MARK: Elbows and hands

    /// The elbow of a forearm plank is under the shoulder and lies on the floor, and the upper arm is upright.
    @Test func theElbowsAreUnderTheShoulders() throws {
        for (id, phase) in [("0463", "Hold"), ("2135", "Hold"), ("3238", "Hold"), ("7275", "Hold"), ("1135", "Hold"), ("3501", "Plank"),
                            ("3501", "Lift right"), ("0464", "Plank"), ("9999", "Tap right"), ("5045", "Hold")] {
            let (f, _) = try posture(id, phase)
            for s in ["r", "l"] {
                let shoulder = try point(f, "humerus.\(s)"), elbow = try point(f, "ulna.\(s)")
                #expect(abs(elbow.z - PlankLineStaging.elbowPad) < 0.012, "\(id) \(phase) elbow at \(elbow.z)")
                #expect(angle(shoulder - elbow, V(0, 0, 1)) < 8, "\(id) \(phase) \(s): \(angle(shoulder - elbow, V(0, 0, 1)))")
            }
        }
    }

    /// The forearm lies on the floor with the palm down, and points forward.
    @Test func theForearmsLieOnTheFloor() throws {
        for id in ["0463", "3238", "2135"] {
            let (f, _) = try posture(id, "Hold")
            for s in ["r", "l"] {
                let elbow = try point(f, "ulna.\(s)"), wrist = try point(f, "hand.\(s)")
                #expect(abs(wrist.z - 0.027) < 0.01, "\(id) wrist \(wrist)")
                #expect(wrist.y < elbow.y - 0.2, "\(id)")
                #expect(try point(f, "f3c.\(s)").z < 0.03, "\(id)")
            }
        }
    }

    /// The hand of a high plank is under the shoulder and the arm is straight.
    @Test func theHandsAreUnderTheShoulders() throws {
        for (id, phase) in [("5159", "Hold"), ("0143", "Hold"), ("3699", "Plank"), ("3348", "Plank"), ("3823", "Plank"), ("4506", "Plank"),
                            ("2793", "Hands"), ("4170", "Hold"), ("3854", "Plank"), ("8221", "Plank"), ("0867", "Hold")] {
            let (f, _) = try posture(id, phase)
            for s in ["r", "l"] {
                let shoulder = try point(f, "humerus.\(s)"), elbow = try point(f, "ulna.\(s)"), hand = try point(f, "hand.\(s)")
                #expect(angle(elbow - shoulder, hand - elbow) < 12, "\(id) \(phase) \(s) bends")
                #expect(angle(shoulder - hand, V(0, 0, 1)) < 9, "\(id) \(phase) \(s): \(angle(shoulder - hand, V(0, 0, 1)))")
            }
        }
    }

    /// Supports that stay down do not slide between the postures.
    @Test func supportsDoNotSlide() throws {
        for id in ["0463", "2135", "3501", "2894", "0464", "4385", "0870", "9999", "3699", "2895", "9002", "4386", "3814", "6092", "2152", "5497"] {
            let g = try guide(id), plan = PropPlan(guide: g, body: body)
            let first = plan.frame(at: 0).body
            for i in 0...48 {
                let t = Double(i) / 48, f = plan.frame(at: t).body, pose = Figure.smooth(g.keyframes, at: t)
                for (s, suffix) in [("r", ""), ("l", "L")] {
                    func key(_ name: String) -> Double { pose.angles[name + suffix] ?? pose.angles[name] ?? 0 }
                    if abs(key("footUp")) < 0.001 {
                        let toe = (try point(f, "toes.\(s)") - (try point(first, "toes.\(s)"))).length
                        #expect(toe < 0.02, "\(id) toes \(s) move \(toe) at \(i)/48")
                    }
                    guard ["free", "toShoulder", "toFoot", "toLoad", "toHip"].allSatisfy({ abs(key($0)) < 0.001 }) else { continue }
                    let part = key("fore") > 0.5 ? "ulna.\(s)" : "f3a.\(s)"
                    let hand = (try point(f, part) - (try point(first, part))).length
                    #expect(hand < 0.02, "\(id) \(part) moves \(hand) at \(i)/48")
                }
            }
        }
    }

    // MARK: Members

    /// The knees of a bear plank are 2 to 6 cm above the place where they rest.
    @Test func theBearKeepsItsKneesJustOffTheFloor() throws {
        let (f, _) = try posture("4170", "Hold")
        for s in ["r", "l"] {
            let up = try point(f, "shin.\(s)").z - PushUpStaging.kneePad
            #expect(up > 0.02 && up < 0.06, "\(up)")
        }
        #expect(abs(try middle(f, "femur").z - (try middle(f, "humerus").z)) < 0.12)
    }

    /// The hand that taps touches the other shoulder, and the hand that reaches touches the other foot.
    @Test func theFreeHandGetsWhereTheNameSays() throws {
        for id in ["3699", "3239", "3348", "3823"] {
            let (f, _) = try posture(id, "Tap right")
            #expect((try point(f, "f3a.r") - (try point(f, "humerus.l"))).length < 0.17, "\(id)")
        }
        for id in ["3814", "4023"] {
            let (f, _) = try posture(id, "Tap right")
            let tip = try point(f, "f3c.r"), foot = try point(f, "foot.l")
            #expect((tip - foot).length < 0.14, "\(id): \((tip - foot).length)")
        }
    }

    /// In the set-up the knees rest on the floor; in the hold they are off it.
    @Test func theKneesRestOnTheFloorBeforeTheHold() throws {
        for id in ["0463", "2135", "2526", "5159", "4170"] {
            for (phase, down) in [("Set up", true), ("Hold", false)] {
                let (f, _) = try posture(id, phase)
                for s in ["r", "l"] {
                    let up = try point(f, "shin.\(s)").z - PushUpStaging.kneePad
                    #expect(down ? abs(up) < 0.012 : up > 0.02, "\(id) \(phase): \(up)")
                }
            }
        }
        for id in ["0867", "5045"] {
            let g = try guide(id), staging = try #require(PlankStagings.make(g, body) as? PlankSupineStaging)
            func low(_ phase: String) throws -> Double {
                let (turns, heads) = staging.place(try #require(g.keyframes.first { $0.phase == phase }).pose)
                return body.floorLow(["pelvis"], turns, heads)
            }
            #expect(abs(try low("Set up")) < 0.015, "\(id)")
            #expect(try low("Hold") > 0.08, "\(id)")
        }
    }

    /// The walkout: one hand steps, the other one stays.
    @Test func theWalkoutMovesOneHandAtATime() throws {
        let g = try guide("3854"), keys = g.keyframes.filter { ($0.pose.angles["free"] ?? 0) < 0.01 }
        #expect(keys.count >= 9)
        let hands = try keys.map { k in try ["r", "l"].map { try point(PropPlan(guide: g, body: body).frame(k.pose, at: k.t).body, "f3a.\($0)") } }
        for (a, b) in zip(hands, hands.dropFirst()) {
            #expect(min((a[0] - b[0]).length, (a[1] - b[1]).length) < 0.02)
        }
    }

    /// A step to the side: both legs stay straight.
    @Test func theSideStepKeepsBothLegsStraight() throws {
        for phase in ["Plank", "Step right", "Step left"] {
            let (f, _) = try posture("3958", phase)
            for s in ["r", "l"] {
                let hip = try point(f, "femur.\(s)"), knee = try point(f, "shin.\(s)"), ankle = try point(f, "foot.\(s)")
                #expect(angle(knee - hip, ankle - knee) < 8, "\(phase) \(s)")
            }
        }
    }

    /// Only one hand is off the floor at a time, and it goes up, not along the floor.
    @Test func theTapsLiftOneHandAtATime() throws {
        for id in ["3699", "4506", "3348", "3823"] {
            let plan = PropPlan(guide: try guide(id), body: body), start = plan.frame(at: 0).body
            for i in 0...48 {
                let f = plan.frame(at: Double(i) / 48).body
                let now = try ["r", "l"].map { try point(f, "hand.\($0)") }, was = try ["r", "l"].map { try point(start, "hand.\($0)") }
                let moved = zip(now, was).map { ($0 - $1).length }
                #expect(min(moved[0], moved[1]) < 0.005, "\(id)")
                for j in 0..<2 where moved[j] > 0.03 { #expect(now[j].z > was[j].z + 0.01, "\(id)") }
            }
        }
    }

    /// The weight of a pass-through goes from side to side, always in the opposite hand.
    @Test func theWeightGoesUnderTheBody() throws {
        for id in ["5497", "7229"] {
            let g = try guide(id), plan = PropPlan(guide: g, body: body)
            let staging = try #require(plan.staging as? PlankLineStaging)
            for (phase, s) in [("Right hand reaches", "r"), ("Pull to the right", "r"), ("Left hand reaches", "l"), ("Pull to the left", "l")] {
                let k = try #require(g.keyframes.first { $0.phase == phase })
                let f = plan.frame(k.pose, at: k.t).body
                let far = (try point(f, "f3a.\(s)") - staging.load(k.pose)).length
                #expect(far < 0.08, "\(id) \(phase): the hand is \(far) from the handle")
            }
        }
    }

    /// The low back of a hollow hold is on the floor; shoulders and heels are off it.
    @Test func theHollowKeepsTheLowBackDown() throws {
        for id in ["1246", "9486"] {
            let (f, _) = try posture(id, "Hold")
            let g = f.rotations.mapValues { Body3D.M($0) }, h = f.heads.mapValues { V($0) }
            #expect(body.floorLow(["pelvis", "lumbar"], g, h) < 0.012, "\(id)")
            #expect(body.floorLow(["foot.r", "foot.l"], g, h) > 0.05, "\(id)")
            #expect(try middle(f, "humerus").z > 0.12, "\(id)")
        }
    }

    /// The rock turns the body and keeps its shape.
    @Test func theHollowRockKeepsItsShape() throws {
        let (a, _) = try posture("5649", "Rock back"), (b, _) = try posture("5649", "Rock forward")
        for (x, y) in [("humerus.r", "foot.r"), ("hand.r", "shin.r"), ("head", "foot.l")] {
            #expect(abs((try point(a, x) - (try point(a, y))).length - (try point(b, x) - (try point(b, y))).length) < 0.01, "\(x) \(y)")
        }
        #expect(try point(a, "foot.r").z - (try point(b, "foot.r").z) > 0.2)
    }
}

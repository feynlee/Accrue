import Foundation
import Testing
@testable import AccrueKit

/// The rules of the push-up family: each shown member has its own picture, and that picture is right.
struct PushUpStagingTests {
    static let catalog = try! Catalog.bundled()
    typealias V = Body3D.V
    let body = Body3D(rig: try! BodyRig.bundled())

    static let members = catalog.exercises.filter { $0.familyID == "push-up" }
    static let shown = members.filter { !$0.demoPending && !$0.hidden }

    private func guide(_ id: String) throws -> HowToGuide {
        let ex = try #require(Self.catalog.exercises.first { $0.id == id }, "\(id)")
        return try #require(Self.catalog.howTo(for: ex))
    }

    private func plan(_ g: HowToGuide) throws -> (PropPlan, PushUpStaging) {
        let plan = PropPlan(guide: g, body: body)
        return (plan, try #require(plan.staging as? PushUpStaging, "\(g.exerciseName)"))
    }

    private func point(_ f: BodyFrame, _ bone: String) throws -> V { V(try #require(f.heads[bone], "\(bone)")) }

    /// The bend of the elbow: 0 is a straight arm.
    private func bend(_ f: BodyFrame, _ s: String) throws -> Double {
        let a = try point(f, "humerus.\(s)"), b = try point(f, "ulna.\(s)"), c = try point(f, "hand.\(s)")
        return acos(min(1, max(-1, (b - a).unit.dot((c - b).unit)))) * 180 / .pi
    }

    // MARK: Names

    @Test func eachShownMemberHasAStagingThatKnowsItsName() throws {
        #expect(Self.shown.count >= 80)
        for ex in Self.members where !ex.demoPending {
            let g = try guide(ex.id)
            #expect(PushUpStagings.make(g, body) != nil, "\(ex.id) \(ex.name): a word that the staging does not know")
        }
    }

    /// A word that changes the picture must be in the subtype too, not only in the list of known words.
    @Test func theSubtypeShowsWhatTheNameSays() throws {
        let words: [(String, [String])] = [
            ("wide", ["wide"]), ("close", ["close", "medicine-ball", "chair"]), ("narrow", ["close"]), ("diamond", ["diamond"]),
            ("knees", ["knee"]), ("kneeling", ["knee"]), ("incline", ["incline"]), ("decline", ["decline", "ball-feet"]),
            ("wall", ["wall", "chair"]), ("archer", ["archer"]), ("clap", ["clap"]), ("plyo", ["plyo"]), ("explosive", ["plyo"]),
            ("pike", ["pike", "dive"]), ("rotate", ["rotation"]), ("supported", ["one-arm-wall"]), ("handstand", ["handstand"]), ("planche", ["planche"]), ("scapula", ["scapular"]),
            ("scapular", ["scapular"]), ("tap", ["tap"]), ("single", ["one-", "arm-raise"]), ("isometric", ["hold"]),
            ("negative", ["negative"]), ("knuckle", ["knuckle"]), ("finger", ["fingertip"]), ("band", ["band"]),
            ("suspended", ["suspension"]), ("suspender", ["suspension"]), ("bosu", ["bosu"]), ("staggered", ["staggered"]),
            ("weighted", ["weighted"]), ("deep", ["deep", "renegade"]), ("rotational", ["rotation"]),
        ]
        for ex in Self.members where !ex.demoPending {
            let g = try guide(ex.id), said = BodyweightStagings.words(g.exerciseName)
            for (word, parts) in words where said.contains(word) {
                #expect(parts.contains { (g.subtypeID ?? "").contains($0) }, "\(ex.id) \(ex.name) shows \(g.subtypeID ?? "the push-up")")
            }
        }
    }

    @Test func aNameWithAnUnknownWordGetsNoPicture() throws {
        for id in ["0662", "0279", "1182", "0655"] {
            var g = try guide(id)
            #expect(PushUpStagings.make(g, body) != nil)
            g.exerciseName += " corkscrew"
            #expect(PushUpStagings.make(g, body) == nil, "\(id)")
        }
        // Each member that no staging knows stays hidden.
        for ex in Self.members where PushUpStagings.make(try guide(ex.id), body) == nil {
            #expect(ex.demoPending, "\(ex.id) \(ex.name)")
        }
    }

    @Test func membersThatWentToAnotherFamilyStayHidden() throws {
        let moved = ["0050": "bench-press", "0328": "bench-press", "0759": "bench-press", "5311": "mobility-flow",
                     "5024": "mobility-flow", "10928": "mobility-flow", "1772": "row", "1149": "triceps-extension",
                     "10664": "lever-hold"]
        for (id, family) in moved {
            let ex = try #require(Self.catalog.exercises.first { $0.id == id })
            #expect(ex.familyID == family && ex.demoPending, "\(id) is in \(ex.familyID ?? "-")")
        }
    }

    // MARK: Postures

    /// In each checked posture the arm that carries the body bends as the keyframe says, and nothing
    /// is in the floor.
    @Test func armsBendAsTheKeyframesSay() throws {
        for ex in Self.shown {
            let g = try guide(ex.id), (plan, _) = try plan(g)
            for k in g.keyframes where (k.pose.angles["lie"] ?? 0) == 0 {
                let f = plan.frame(k.pose, at: k.t).body
                #expect(f.heads.allSatisfy { $0.value[2] > -0.01 }, "\(ex.id) \(k.phase ?? "") is in the floor")
                for (s, suffix) in [("r", ""), ("l", "L")] {
                    func key(_ name: String) -> Double? { k.pose.angles[name + suffix] ?? k.pose.angles[name] }
                    guard key("free") ?? 0 == 0, key("drive") ?? 1 == 1, let want = key("elbowFlex") else { continue }
                    let got = try bend(f, s)
                    // A closed hand also turns in the wrist, so the arm needs a little less bend.
                    #expect(abs(got - want) < 13, "\(ex.id) \(k.phase ?? "") \(s): \(got), the keyframe says \(want)")
                }
            }
        }
    }

    /// Hands and toes that stay on the floor do not slide, also between the postures.
    @Test func handsAndToesDoNotSlide() throws {
        for id in ["0662", "1311", "0259", "0283", "3021", "3145", "5556", "3294", "4153", "3824", "2921", "2831",
                   "0471", "4192", "3981", "1486", "6910", "0653", "0655", "0278", "9312", "0915", "3491", "1296", "8076", "5866"] {
            let g = try guide(id), (plan, staging) = try plan(g)
            let first = plan.frame(at: 0).body
            for i in 0...48 {
                let f = plan.frame(at: Double(i) / 48).body
                for s in ["r", "l"] {
                    // The hands of the archer push-up turn in their place, so the wrist is measured.
                    let part = id == "3294" ? "hand.\(s)" : "f3a.\(s)"
                    let hand = (try point(f, part) - (try point(first, part))).length
                    #expect(hand < 0.02, "\(id) hand \(s) moves \(hand) at \(i)/48")
                    guard staging.setup.base == .toes || staging.setup.base == .wallSoles else { continue }
                    let toe = (try point(f, "toes.\(s)") - (try point(first, "toes.\(s)"))).length
                    #expect(toe < 0.02, "\(id) toes \(s) move \(toe) at \(i)/48")
                }
            }
        }
    }

    /// The bottom of the push-up: elbows about 105°, forearms near upright, upper arms about 45° from the trunk.
    @Test func thePushUpBottomAgreesWithTheStudy() throws {
        let g = try guide("0662"), (plan, _) = try plan(g)
        let k = try #require(g.keyframes.first { $0.phase == "Bottom" })
        let f = plan.frame(k.pose, at: k.t).body
        let shoulder = try point(f, "humerus.r"), elbow = try point(f, "ulna.r"), hand = try point(f, "hand.r")
        let hip = try point(f, "femur.r")
        let forearm = (elbow - hand).unit, arm = (elbow - shoulder).unit
        let trunk = (V(shoulder.x, hip.y, hip.z) - shoulder).unit
        #expect(abs(try bend(f, "r") - 105) < 3)
        #expect(acos(forearm.z) * 180 / .pi < 26)
        let flare = acos(arm.dot(trunk)) * 180 / .pi
        #expect(flare > 38 && flare < 52, "\(flare)")
        // The wrist has 90° of motion or less: the shoulder is not behind the hand.
        #expect(hand.y - shoulder.y < 0.2)
    }

    /// In a pike the elbows go back at about 45° and not out to the sides, and the forearms stay near upright.
    @Test func thePikeElbowsPointBack() throws {
        for id in ["2921", "2831", "1296"] {
            let g = try guide(id), (plan, _) = try plan(g)
            let k = try #require(g.keyframes.first { $0.phase == "Bottom" })
            let f = plan.frame(k.pose, at: k.t).body
            let shoulder = try point(f, "humerus.r"), elbow = try point(f, "ulna.r"), hand = try point(f, "hand.r")
            let line = (hand - shoulder).unit, off = elbow - shoulder
            let to = off - line * off.dot(line)
            let out = atan2(-to.x, to.y) * 180 / .pi
            #expect(out > 30 && out < 60, "\(id): \(out)")
            #expect(acos((elbow - hand).unit.z) * 180 / .pi < 32, "\(id)")
        }
    }

    /// At the bottom the upper arm stays at an angle to the trunk that does not flare the elbow. Wide hands are wider by name.
    @Test func theElbowsDoNotFlare() throws {
        let limits = ["0662": 50.0, "0279": 60, "0278": 60, "3491": 60, "0659": 65, "2740": 70, "1311": 60, "0493": 50]
        for (id, limit) in limits {
            let g = try guide(id), (plan, _) = try plan(g)
            let k = try #require(g.keyframes.first { $0.phase == "Bottom" })
            let f = plan.frame(k.pose, at: k.t).body
            let arm = (try point(f, "ulna.r") - (try point(f, "humerus.r"))).unit
            let down = (try point(f, "thorax") - (try point(f, "neck"))).unit
            let angle = acos(max(-1, min(1, arm.dot(down)))) * 180 / .pi
            #expect(angle < limit, "\(id): \(angle)")
        }
    }

    /// The head and the trunk stay out of the floor, and a hand that carries no weight has a straight wrist.
    @Test func theHeadIsClearAndTheFreeWristIsStraight() throws {
        for ex in Self.shown {
            let g = try guide(ex.id), (plan, _) = try plan(g)
            for k in g.keyframes where (k.pose.angles["lie"] ?? 0) == 0 {
                let f = plan.frame(k.pose, at: k.t).body
                #expect(try point(f, "head").z > 0.13, "\(ex.id) \(k.phase ?? "")")
                for (s, suffix) in [("r", ""), ("l", "L")] where (k.pose.angles["free" + suffix] ?? 0) == 1 {
                    let fore = (try point(f, "hand.\(s)") - (try point(f, "ulna.\(s)"))).unit
                    let hand = (try point(f, "f3a.\(s)") - (try point(f, "hand.\(s)"))).unit
                    #expect(acos(min(1, fore.dot(hand))) * 180 / .pi < 60, "\(ex.id) \(k.phase ?? "") \(s)")
                }
            }
        }
    }

    /// The soles stay flat on the wall behind the body.
    @Test func theSolesStayOnTheWall() throws {
        let g = try guide("3491"), (plan, _) = try plan(g)
        let wall = try #require(plan.frame(at: 0).props.first)
        let face = wall.center[1] - wall.size[1] / 2
        for i in 0...24 {
            let f = plan.frame(at: Double(i) / 24).body
            for s in ["r", "l"] {
                let toe = try point(f, "toes.\(s)"), ankle = try point(f, "foot.\(s)")
                #expect(face - toe.y > 0 && face - toe.y < 0.05)
                #expect(ankle.z > toe.z + 0.08 && face - ankle.y > 0.04 && face - ankle.y < 0.12)
            }
        }
    }

    // MARK: On the way from one posture to the next

    /// The foot that carries the body stays in its place while the other leg moves, and no part goes under the floor.
    @Test func theSupportFootStaysAndNothingGoesUnderTheFloor() throws {
        for id in ["0778", "4860", "8894", "0667", "4060", "3553", "0681", "0725", "3002", "5278", "4121"] {
            let g = try guide(id), (plan, staging) = try plan(g)
            // The lowest height of each joint in a posture where the skin touches the floor.
            let least = ["toes": 0.02, "foot": 0.05, "shin": 0.055, "hand": 0.02, "f3a": 0.012, "ulna": 0.04]
            for (a, b) in zip(g.keyframes, g.keyframes.dropFirst()) {
                for i in 0...8 {
                    let f = plan.frame(at: a.t + (b.t - a.t) * Double(i) / 8).body
                    for (bone, low) in least {
                        for s in ["r", "l"] {
                            let z = try point(f, "\(bone).\(s)").z
                            #expect(z > low, "\(id) \(bone).\(s) is at \(z) after \(a.phase ?? "")")
                        }
                    }
                    guard staging.setup.base == .toes, id != "3553" else { continue }
                    for (s, suffix) in [("r", ""), ("l", "L")] {
                        func up(_ k: Keyframe) -> Double { k.pose.angles["footUp" + suffix] ?? k.pose.angles["footUp"] ?? 0 }
                        guard up(a) == 0, up(b) == 0 else { continue }
                        let toe = (try point(f, "toes.\(s)") - (try point(plan.frame(a.pose, at: a.t).body, "toes.\(s)"))).length
                        #expect(toe < 0.02, "\(id) toes \(s) move \(toe) after \(a.phase ?? "")")
                    }
                }
            }
        }
    }

    /// A rep on one side goes down and up before the body changes to the other side. Then both hands or both feet are down.
    @Test func aRepEndsWithThePressBeforeTheSideChanges() throws {
        for id in ["0725", "3002", "4617", "0667", "4121", "5278"] {
            let keys = try guide(id).keyframes
            var presses = 0
            for (i, k) in keys.enumerated() where (k.phase ?? "").lowercased().contains("bottom") {
                let top = keys[i - 1].pose.angles, up = keys[i + 1]
                presses += 1
                #expect((up.phase ?? "").hasPrefix("Up"), "\(id) after \(k.phase ?? "")")
                #expect(up.pose.angles == top, "\(id) \(up.phase ?? "") is not the start of the rep")
                let next = keys[i + 2].pose.angles
                for key in ["free", "freeL", "footUp", "footUpL"] { #expect((next[key] ?? 0) == 0, "\(id) \(key)") }
            }
            #expect(presses == 2, "\(id)")
        }
    }

    /// A flat hand under load does not bend far to the thumb side.
    @Test func theFlatHandDoesNotBendToTheThumb() throws {
        for ex in Self.shown {
            let g = try guide(ex.id), (plan, _) = try plan(g)
            for k in g.keyframes {
                let f = plan.frame(k.pose, at: k.t).body
                for (s, suffix) in [("r", ""), ("l", "L")] where (k.pose.angles["free" + suffix] ?? k.pose.angles["free"] ?? 0) == 0 {
                    let wrist = try point(f, "hand.\(s)"), long = (try point(f, "f3a.\(s)") - wrist).unit
                    var thumb = try point(f, "f2a.\(s)") - (try point(f, "f5a.\(s)"))
                    thumb = (thumb - long * thumb.dot(long)).unit
                    let fore = (wrist - (try point(f, "ulna.\(s)"))).unit
                    let side = -asin(max(-1, min(1, fore.dot(thumb)))) * 180 / .pi
                    #expect(side < 23 && side > -36, "\(ex.id) \(k.phase ?? "") \(s): \(side)")
                }
            }
        }
    }

    // MARK: Left and right

    /// A member that works one side at a time does the same on the left as on the right.
    @Test func theLeftRepMirrorsTheRight() throws {
        var pairs = 0
        for ex in Self.shown {
            let g = try guide(ex.id), (plan, staging) = try plan(g)
            // A picture with a wall is turned as a whole: look at it from the front again.
            let front = staging.scene.t
            for k in g.keyframes {
                guard let name = k.phase, name.contains("ight"), g.subtypeID != "archer-one-side" else { continue }
                let other = name.replacingOccurrences(of: "Right", with: "#").replacingOccurrences(of: "right", with: "%")
                    .replacingOccurrences(of: "Left", with: "Right").replacingOccurrences(of: "left", with: "right")
                    .replacingOccurrences(of: "#", with: "Left").replacingOccurrences(of: "%", with: "left")
                let l = try #require(g.keyframes.first { $0.phase == other }, "\(ex.id) has \(name) and no \(other)")
                pairs += 1
                let a = plan.frame(k.pose, at: k.t).body, b = plan.frame(l.pose, at: l.t).body
                for bone in ["ulna", "hand", "shin", "foot", "humerus"] {
                    let p = front * (try point(a, bone + ".r")), q = front * (try point(b, bone + ".l"))
                    let d = (V(-p.x, p.y, p.z) - q).length
                    #expect(d < 0.04, "\(ex.id) \(name): \(bone) is \(d) away from the mirror")
                }
            }
        }
        #expect(pairs >= 12, "\(pairs)")
    }
}

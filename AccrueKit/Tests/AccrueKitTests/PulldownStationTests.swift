import Foundation
import Testing
@testable import AccrueKit

/// The pulldown station: each way to do a lat pulldown, held in each posture of its keyframes.
struct PulldownStationTests {
    typealias V = Body3D.V
    let catalog = try! Catalog.bundled()
    let body = Body3D(rig: try! BodyRig.bundled())

    private func made(_ id: String) throws -> (HowToGuide, PulldownStationStaging) {
        let ex = try #require(catalog.exercises.first { $0.id == id }, "\(id)")
        let g = try #require(catalog.howTo(for: ex), "\(id)")
        return (g, try #require(Stagings.make(g, body) as? PulldownStationStaging, "\(id) has no pulldown station"))
    }

    private func point(_ f: BodyFrame, _ name: String) throws -> V {
        let p = try #require(f.heads[name], "\(name)")
        return V(p)
    }

    private func degrees(_ a: V, _ b: V) -> Double {
        acos(max(-1, min(1, a.unit.x * b.unit.x + a.unit.y * b.unit.y + a.unit.z * b.unit.z))) * 180 / .pi
    }

    private func plates(_ props: [PropPiece]) -> [Double] { props.filter { $0.finish == .plate }.map { $0.center[2] } }

    static let all = ["0198", "2291", "1047", "0245", "10503", "2616", "7583", "4217", "0177", "1325", "1204", "0007", "0153",
                      "2330", "4948", "0579", "1870", "2665", "0673", "1347", "11309", "0905", "0974", "1013", "0983", "4144"]

    @Test(arguments: all)
    func theArmsStartLongAndTheHandsStayOnTheHandle(_ id: String) throws {
        let (g, staging) = try made(id)
        let working = staging.setup.arms == .right ? ["r"] : ["r", "l"]
        let first = staging.layout(g.keyframes[0].pose)
        for s in working {
            let shoulder = try point(first.frame, "humerus.\(s)"), elbow = try point(first.frame, "ulna.\(s)")
            let wrist = try point(first.frame, "hand.\(s)")
            #expect(degrees(elbow - shoulder, wrist - elbow) < 10, "\(id) \(s): the elbow is bent at the top")
            // The long arm points along its cable. A wide hand reaches out to the side as well.
            if let wheel = staging.wheels[s] {
                func flat(_ v: V) -> V { V(0, v.y, v.z) }
                // Crossed arms pass one in front of the other, so each arm leaves its cable a little.
                let limit = staging.setup.crossed ? 16.0 : 15
                #expect(degrees(flat(wrist - shoulder), flat(wheel - shoulder)) < limit, "\(id) \(s): the arm is off the cable")
            }
        }
        for k in g.keyframes {
            let at = staging.layout(k.pose)
            for s in working {
                let knuckle = try point(at.frame, "f3a.\(s)")
                let hand = try #require(at.hands[s]), across = try #require(at.across[s]).unit
                let off = knuckle - hand, along = off.x * across.x + off.y * across.y + off.z * across.z
                #expect((off - across * along).length < 0.065, "\(id) \(s) at \(k.t)")
            }
            // The body does not leave its support.
            #expect((try point(at.frame, "pelvis") - point(first.frame, "pelvis")).length < 0.005, "\(id) at \(k.t)")
            for s in ["r", "l"] {
                #expect((try point(at.frame, "foot.\(s)") - point(first.frame, "foot.\(s)")).length < 0.005, "\(id) at \(k.t)")
            }
        }
    }

    @Test(arguments: all)
    func theHandleComesToTheUpperChestAndTheWeightRises(_ id: String) throws {
        let (g, staging) = try made(id)
        let last = try #require(g.keyframes.first { $0.phase == "Squeeze" })
        let first = staging.layout(g.keyframes[0].pose), end = staging.layout(last.pose)
        let from = try #require(first.hands["r"]), to = try #require(end.hands["r"]), neck = try point(end.frame, "neck")
        #expect((from - to).length > 0.4, "\(id)")
        if staging.setup.base != .hinge {
            #expect(from.z - to.z > 0.4 && to.z < neck.z + 0.04, "\(id)")
            #expect(staging.setup.behind ? to.y > neck.y : to.y < neck.y, "\(id)")
        }
        let rest = plates(staging.frame(g.keyframes[0].pose).props), up = plates(staging.frame(last.pose).props)
        if staging.setup.rig != .band {
            #expect(!rest.isEmpty && rest.count == up.count, "\(id)")
            #expect((zip(rest, up).map { $1 - $0 }.max() ?? 0) > 0.1, "\(id): the weight does not rise")
        }
    }

    @Test(arguments: ["1204", "4948", "1347", "11309", "0983"])
    func theFreeHandStaysStill(_ id: String) throws {
        let (g, staging) = try made(id)
        let hands = try g.keyframes.map { try point(staging.layout($0.pose).frame, "hand.l") }
        for h in hands { #expect((h - hands[0]).length < 0.01, "\(id)") }
    }

    @Test func oneArmWaitsWhileTheOtherPulls() throws {
        let (g, staging) = try made("0007")
        for k in g.keyframes {
            let pulls = staging.pulls(k.pose)
            #expect(min(pulls["r"] ?? 1, pulls["l"] ?? 1) < 0.02, "at \(k.t)")
        }
    }

    /// The side bend of a wrist in degrees: positive toward the thumb, negative toward the little finger.
    private func sideBend(_ f: BodyFrame, _ s: String) throws -> Double {
        let elbow = try point(f, "ulna.\(s)"), wrist = try point(f, "hand.\(s)"), knuckle = try point(f, "f3a.\(s)")
        let arm = (wrist - elbow).unit, hand = (knuckle - wrist).unit
        let row = try point(f, "f5a.\(s)") - point(f, "f2a.\(s)"), across = (row - hand * row.dot(hand)).unit
        return atan2(arm.dot(across), arm.dot(hand)) * 180 / .pi
    }

    /// Where the palm of a hand looks.
    private func palm(_ f: BodyFrame, _ s: String) throws -> V {
        let hand = try (point(f, "f3a.\(s)") - point(f, "hand.\(s)")).unit
        let row = try (point(f, "f5a.\(s)") - point(f, "f2a.\(s)")).unit
        let n = V(row.y * hand.z - row.z * hand.y, row.z * hand.x - row.x * hand.z, row.x * hand.y - row.y * hand.x).unit
        return s == "r" ? n * -1 : n
    }

    /// The shortest distance between two straight pieces.
    private func gap(_ a: V, _ b: V, _ c: V, _ d: V) -> Double {
        var least = Double.infinity
        for i in 0...20 {
            for j in 0...20 {
                least = min(least, (a + (b - a) * (Double(i) / 20) - c - (d - c) * (Double(j) / 20)).length)
            }
        }
        return least
    }

    @Test(arguments: all)
    func theWristsStayNearlyStraightInTheFullMove(_ id: String) throws {
        let (g, staging) = try made(id)
        let working = staging.setup.arms == .right ? ["r"] : ["r", "l"], keys = KeyPoses(g)
        for t in g.keyframes.map(\.pose) + (0..<12).map({ keys.pose(at: Double($0) / 12) }) {
            let f = staging.layout(t).frame
            for s in working {
                let bend = try sideBend(f, s)
                #expect(bend <= 20.5 && bend >= -30, "\(id) \(s): the wrist bends \(bend) degrees to the side")
            }
        }
    }

    @Test(arguments: all)
    func theForearmFollowsTheCableAndTheElbowStaysByTheRibs(_ id: String) throws {
        let (g, staging) = try made(id)
        let end = try #require(g.keyframes.first { $0.phase == "Squeeze" })
        let at = staging.layout(end.pose), side = staging.setup.arms == .turns ? ["r"] : staging.setup.arms == .right ? ["r"] : ["r", "l"]
        let spine = try (point(at.frame, "neck") - point(at.frame, "pelvis")).unit
        let back = (V(0, 1, 0) - spine * spine.y).unit
        for s in side {
            let shoulder = try point(at.frame, "humerus.\(s)"), elbow = try point(at.frame, "ulna.\(s)")
            #expect((elbow - shoulder).dot(back) < 0.085, "\(id) \(s): the elbow is far behind the shoulder")
            guard let wheel = staging.wheels[s] ?? staging.wheels["r"], let hand = at.hands[s] else { continue }
            func flat(_ v: V) -> V { V(0, v.y, v.z) }
            let wrist = try point(at.frame, "hand.\(s)")
            #expect(degrees(flat(wrist - elbow), flat(wheel - hand)) < 34, "\(id) \(s): the forearm is off the cable")
        }
    }

    @Test(arguments: all)
    func theWristsStayInRangeInTheMistakes(_ id: String) throws {
        let (g, staging) = try made(id)
        let end = try #require(g.keyframes.first { $0.phase == "Squeeze" })
        for m in g.steps.flatMap(\.mistakes) {
            guard let fault = m.pose else { continue }
            let f = staging.layout(Figure.applying(fault, to: end.pose)).frame
            #expect(abs(try sideBend(f, "r")) <= 30.5, "\(id) \(m.id): the wrist bends too far to the side")
        }
    }

    @Test(arguments: ["1204", "3563", "1347", "11309"])
    func theFreeHandIsClearOfTheThighPad(_ id: String) throws {
        let (g, staging) = try made(id)
        // The left pad is a short cylinder across the thigh.
        let pad = try #require(staging.fixed.first { $0.shape == .cylinder && $0.finish == .pad && $0.center[0] > 0 })
        let f = staging.layout(g.keyframes[0].pose).frame
        for n in 1...5 {
            let joint = try point(f, "f\(n)c.l"), before = try point(f, "f\(n)b.l")
            let tip = joint + (joint - before) * 0.8
            // A finger beside the end of the pad cannot touch it.
            guard abs(tip.x - pad.center[0]) < pad.size[2] / 2 + 0.008 else { continue }
            let off = V(0, tip.y - pad.center[1], tip.z - pad.center[2]).length
            #expect(off > pad.size[0] / 2 + 0.001, "\(id) finger \(n): \(off)")
        }
    }

    @Test func thePalmsFaceEachOtherOnTheRopeInTheFullMove() throws {
        let (g, staging) = try made("0177")
        let keys = KeyPoses(g)
        for i in 0..<16 {
            let f = staging.layout(keys.pose(at: Double(i) / 16)).frame
            let r = try palm(f, "r"), l = try palm(f, "l")
            let inward = try (point(f, "f3a.l") - point(f, "f3a.r")).unit
            #expect(r.dot(inward) > 0.8 && l.dot(inward) < -0.8, "\(i): the palms do not face each other")
        }
    }

    @Test func crossedArmsStayApartAndClearOfTheFace() throws {
        let (g, staging) = try made("2330")
        let keys = KeyPoses(g)
        for i in 0..<48 {
            let f = staging.layout(keys.pose(at: Double(i) / 48)).frame
            let r = try (point(f, "ulna.r"), point(f, "hand.r")), l = try (point(f, "ulna.l"), point(f, "hand.l"))
            #expect(gap(r.0, r.1, l.0, l.1) > 0.08, "\(i): the forearms cut")
            #expect(try (point(f, "f3a.r") - point(f, "f3a.l")).length > 0.11, "\(i): the hands touch")
            // The head is a ball of about 11 cm around its middle.
            let turn = try (point(f, "head") - point(f, "neck")).unit, middle = try point(f, "head") + turn * 0.08
            for s in ["r", "l"] {
                #expect(try (point(f, "f3a.\(s)") - middle).length > 0.19, "\(i) \(s): the handle is at the face")
            }
        }
        let top = staging.layout(g.keyframes[0].pose).frame
        #expect(try point(top, "hand.r").x > point(top, "hand.l").x, "the hands are crossed at the top")
        #expect(try point(top, "hand.r").y < point(top, "hand.l").y - 0.1, "the right arm is in front")
    }

    @Test(arguments: ["0579", "1870", "2665", "0673", "1347", "11309"])
    func onALeverMachineTheTrunkLeansSlightlyForward(_ id: String) throws {
        let (g, staging) = try made(id)
        for k in g.keyframes {
            let f = staging.layout(k.pose).frame
            let spine = try point(f, "neck") - point(f, "pelvis"), lean = atan2(-spine.y, spine.z) * 180 / .pi
            #expect(lean > 1 && lean < 15, "\(id): \(lean) degrees")
        }
    }

    @Test(arguments: ["", "wide", "neutral", "underhand", "lean"])
    func theMistakeBehindTheNeckIsBehindTheNeck(_ variation: String) throws {
        let ex = try #require(catalog.exercises.first { $0.id == "0198" })
        var g = try #require(catalog.howTo(for: ex))
        if !variation.isEmpty { g = g.with(variation: variation) }
        let staging = try #require(Stagings.make(g, body) as? PulldownStationStaging)
        let end = try #require(g.keyframes.first { $0.phase == "Squeeze" })
        let faults = g.steps.flatMap(\.mistakes)
        let mistake = try #require(faults.first(where: { $0.id == "behind" })?.pose)
        let at = staging.layout(Figure.applying(mistake, to: end.pose))
        #expect(try at.centre.y > point(at.frame, "neck").y, "\(variation)")
    }

    @Test func eachNameAsksForItsOwnStation() throws {
        func setup(_ id: String) throws -> PulldownStationStaging.Setup { try made(id).1.setup }
        #expect(try setup("0198").half == PulldownStationStaging.medium)
        #expect(try setup("2291").half == PulldownStationStaging.wide)
        #expect(try setup("0245").grip == .under)
        #expect(try setup("2616").handle == .vHandle)
        #expect(try setup("4217").handle == .parallelBar)
        #expect(try setup("0177").handle == .rope)
        #expect(try setup("1325").behind)
        #expect(try setup("0007").arms == .turns)
        #expect(try setup("2330").crossed)
        #expect(try setup("10503").half < PulldownStationStaging.shoulder)
        #expect(try setup("1870").rig == .lever(plates: true))
        #expect(try setup("0579").rig == .lever(plates: false))
        #expect(try setup("4144").base == .hinge)
        #expect(try setup("0905").rig == .band)
    }
}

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
                #expect(degrees(flat(wrist - shoulder), flat(wheel - shoulder)) < 15, "\(id) \(s): the arm is off the cable")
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
        #expect(try setup("1870").rig == .lever(plates: true))
        #expect(try setup("0579").rig == .lever(plates: false))
        #expect(try setup("4144").base == .hinge)
        #expect(try setup("0905").rig == .band)
    }
}

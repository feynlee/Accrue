import Foundation
import Testing
@testable import AccrueKit

/// The face pull's rules, measured on the bones in every posture, in the move between the
/// postures and in the mistakes: wrists, palms, elbows, fists, and what holds the body.
struct FacePullTests {
    typealias V = Body3D.V

    let body = Body3D(rig: try! BodyRig.bundled())
    let catalog = try! Catalog.bundled()

    /// The members that show a demo.
    static let shown = ["5609", "5656", "11060", "5658", "7743", "7744", "5607", "4195", "4445", "5665", "1113", "6252", "5524"]

    struct Case: CustomTestStringConvertible, Sendable {
        var id: String, variation: String?, palm: Palm
        var testDescription: String { id + (variation.map { " " + $0 } ?? "") }
    }
    enum Palm: Sendable { case facing, down, up }

    static let cases: [Case] =
        ["5609", "5656", "11060", "5658", "7743", "5607", "4195", "4445", "5665", "6252", "5524"].map { Case(id: $0, variation: nil, palm: .facing) }
        + [Case(id: "7744", variation: nil, palm: .up), Case(id: "1113", variation: nil, palm: .down),
           Case(id: "5656", variation: "overhand", palm: .down), Case(id: "5656", variation: "underhand", palm: .up),
           Case(id: "5658", variation: "seated-overhand", palm: .down), Case(id: "5658", variation: "seated-underhand", palm: .up),
           Case(id: "7743", variation: "kneeling-overhand", palm: .down), Case(id: "7743", variation: "kneeling-underhand", palm: .up),
           Case(id: "5607", variation: "band-overhand", palm: .down), Case(id: "4445", variation: "band-seated-overhand", palm: .down),
           Case(id: "4195", variation: "band-kneeling-overhand", palm: .down),
           Case(id: "1113", variation: "strap-neutral", palm: .facing), Case(id: "6252", variation: "ring-overhand", palm: .down)]

    private func guide(_ id: String, _ variation: String? = nil) throws -> HowToGuide {
        let ex = try #require(catalog.exercises.first { $0.id == id }, "\(id)")
        let g = try #require(catalog.howTo(for: ex))
        guard let variation else { return g }
        #expect(g.variations.contains { $0.id == variation }, "\(id) \(variation)")
        return g.with(variation: variation)
    }

    private func point(_ f: BodyFrame, _ bone: String) throws -> V { V(try #require(f.heads[bone], "\(bone)")) }

    /// One arm, measured from the bones in the trunk's own axes.
    struct Arm { var elbowUp, elbowBack, bend, side: Double; var palm: (inward: Double, forward: Double, up: Double); var fist: V }

    private func arm(_ f: BodyFrame, _ s: String) throws -> Arm {
        let neck = try point(f, "neck"), thorax = try point(f, "thorax")
        let up = (neck - thorax).unit
        let left = (try point(f, "humerus.l") - point(f, "humerus.r")).unit
        let forward = left.cross(up).unit
        let shoulder = try point(f, "humerus.\(s)"), elbow = try point(f, "ulna.\(s)"), wrist = try point(f, "hand.\(s)")
        let middle = try point(f, "f3a.\(s)"), index = try point(f, "f2a.\(s)"), little = try point(f, "f5a.\(s)")
        let fore = (wrist - elbow).unit, hand = (middle - wrist).unit, across = (little - index).unit
        let palm = across.cross(hand).unit * (s == "r" ? -1 : 1)
        // The bend in the plane of the palm: more than 0 is toward the little finger.
        let flat = (fore - palm * fore.dot(palm)).unit, out = (across - hand * across.dot(hand)).unit
        let side = -FacePullArms.degrees(flat, hand) * (flat.dot(out) > 0 ? 1 : -1)
        let inward = left * (s == "r" ? 1 : -1), d = elbow - shoulder, p = middle - neck
        return Arm(elbowUp: d.dot(up), elbowBack: -d.dot(forward), bend: FacePullArms.degrees(elbow - shoulder, wrist - elbow), side: side,
                   palm: (palm.dot(inward), palm.dot(forward), palm.dot(up)), fist: V(p.dot(left), p.dot(forward), p.dot(up)))
    }

    /// The sides that pull in this pose. A one-arm pull has one.
    private func working(_ g: HowToGuide, _ pose: JointPose) -> [String] {
        let course = FacePullCourse(g.keyframes)
        return ["r", "l"].filter { course.holds(pose, $0) > 0.98 }
    }

    private func moment(_ g: HowToGuide, _ phase: String) throws -> Double {
        let hold = try #require(g.hold(of: phase), "\(phase)")
        return (hold.lowerBound + hold.upperBound) / 2
    }

    // MARK: The hands

    /// The wrist bends at most 20 degrees toward the thumb and 30 toward the little finger, in
    /// the postures, in the moves and in the mistakes. The palms keep the direction of the grip.
    @Test(arguments: cases) func wristsStayStraightAndPalmsKeepTheirDirection(_ c: Case) throws {
        let g = try guide(c.id, c.variation), made = try #require(Stagings.make(g, body), "\(c)")
        var poses = (0...40).map { Figure.smooth(g.keyframes, at: Double($0) / 40) }
        let clean = poses.count, at = Figure.smooth(g.keyframes, at: try moment(g, "Rotate"))
        poses += g.steps.flatMap(\.mistakes).compactMap { m in m.pose.map { Figure.applying($0, to: at) } }
        for (i, pose) in poses.enumerated() {
            let f = made.frame(pose).body
            for s in working(g, pose) {
                let a = try arm(f, s)
                #expect(a.side > -20 && a.side < 30, "\(c) pose \(i) \(s): \(a.side)")
                guard i < clean else { continue }
                switch c.palm {
                case .facing: #expect(a.palm.inward > 0.7, "\(c) pose \(i) \(s): \(a.palm)")
                // Palms down at arm's length, forward at the face; never toward each other or back.
                case .down: #expect(a.palm.forward - a.palm.up > 0.9 && abs(a.palm.inward) < 0.35, "\(c) pose \(i) \(s): \(a.palm)")
                case .up: #expect(a.palm.up > 0.5 && a.palm.forward < 0.4, "\(c) pose \(i) \(s): \(a.palm)")
                }
            }
        }
    }

    /// At the face the elbows are level with the shoulders and not far behind them. On ropes,
    /// bands and dumbbells the fists are about 44 cm apart beside the temples; on straps and
    /// rings the forearms are upright and the elbows bent about 90 degrees.
    @Test(arguments: cases) func thePullEndsBesideTheHead(_ c: Case) throws {
        let g = try guide(c.id, c.variation), made = try #require(Stagings.make(g, body), "\(c)")
        let pose = Figure.smooth(g.keyframes, at: try moment(g, "Rotate")), f = made.frame(pose).body
        let straps = made is FacePullStraps
        for s in working(g, pose) {
            let a = try arm(f, s)
            #expect(abs(a.elbowUp) < 0.02, "\(c): \(a.elbowUp)")
            #expect(a.elbowBack < 0.08 && a.elbowBack > -0.03, "\(c): \(a.elbowBack)")
            #expect(a.fist.z > 0.12 && a.fist.z < 0.3 && a.fist.y > 0 && a.fist.y < 0.16, "\(c): \(a.fist)")
            #expect(straps ? a.bend > 85 && a.bend < 105 : a.bend > 115 && a.bend < 135, "\(c): \(a.bend)")
            #expect(straps ? abs(a.fist.x) > 0.36 : abs(a.fist.x) > 0.19 && abs(a.fist.x) < 0.27, "\(c): \(a.fist)")
        }
        // Halfway the elbows are up already.
        let half = Figure.smooth(g.keyframes, at: try moment(g, "Pull")), h = made.frame(half).body
        for s in working(g, half) { #expect(abs(try arm(h, s).elbowUp) < 0.02, "\(c)") }
    }

    /// Each mistake looks clearly different from the right end of the pull.
    @Test(arguments: cases) func mistakesDifferFromTheRightPosture(_ c: Case) throws {
        let g = try guide(c.id, c.variation), made = try #require(Stagings.make(g, body), "\(c)")
        let pose = Figure.smooth(g.keyframes, at: try moment(g, "Rotate")), right = made.frame(pose).body, clean = try arm(right, "r")
        let mistakes = g.steps.flatMap(\.mistakes)
        #expect(mistakes.count >= 3)
        for m in mistakes {
            let change = try #require(m.pose), f = made.frame(Figure.applying(change, to: pose)).body, a = try arm(f, "r")
            func moved(_ bone: String) throws -> Double { (try point(f, bone) - point(right, bone)).length }
            switch m.id {
            case "low": #expect(a.elbowUp < -0.18, "\(c): \(a.elbowUp)")
            case "norotate": #expect((a.fist - clean.fist).length > 0.2, "\(c)")
            case "shrug": #expect(try moved("humerus.r") > 0.04, "\(c)")
            case "lean", "sag": #expect(try max(moved("neck"), moved("pelvis")) > 0.1, "\(c) \(m.id)")
            default: Issue.record("\(c): no check for \(m.id)")
            }
        }
    }

    // MARK: What pulls

    @Test func eachNameHasItsOwnSetUp() throws {
        func made(_ id: String) throws -> (any BodyStaging)? { Stagings.make(try guide(id), body) }
        for id in ["5609", "5656", "11060", "5658", "7743", "7744", "5524"] { #expect(try (made(id) as? FacePullStaging)?.line == .rope, "\(id)") }
        for id in ["5607", "4195", "4445"] {
            let band = try #require(try made(id) as? FacePullStaging)
            #expect(band.line == .band && band.kinds.contains(.band) && !band.kinds.contains(.cable), "\(id)")
        }
        #expect(try (made("4445") as? FacePullStaging)?.footing.support == .seat(back: false))
        #expect(try (made("4195") as? FacePullStaging)?.footing.support == .kneel(half: true))
        #expect(try made("5665") is FacePullDumbbells)
        #expect(try (made("1113") as? FacePullStraps)?.rings == false)
        #expect(try (made("6252") as? FacePullStraps)?.rings == true)
        #expect(try (made("7744") as? FacePullStaging)?.grip == .underhand)
        #expect(try (made("1113") as? FacePullStraps)?.arms.grip == .overhand)
        // No source that we could open shows these two; they stay hidden.
        for id in ["7591", "7745"] {
            #expect(try made(id) == nil, "\(id)")
            #expect(try #require(catalog.exercises.first { $0.id == id }).demoPending, "\(id)")
        }
        for id in Self.shown { #expect(try !(#require(catalog.exercises.first { $0.id == id }).demoPending), "\(id)") }
    }

    /// The pulley or the band's knot is level with the eyes: standing, sitting and kneeling.
    @Test(arguments: ["5609", "5658", "7743", "5607", "4195", "4445"]) func theAnchorIsAtEyeHeight(_ id: String) throws {
        let g = try guide(id), made = try #require(Stagings.make(g, body) as? FacePullStaging)
        let neck = try point(made.layout(Figure.smooth(g.keyframes, at: 0)).frame, "neck")
        let anchor = made.pulley.z - (made.line == .rope ? CableKit.wheel : 0)
        #expect(abs(anchor - neck.z - FacePullStaging.eyes) < 0.01)
    }

    /// On one knee, the shin lies on the floor and not in it, and nothing slides.
    @Test(arguments: ["7743", "4195"]) func theKneelingShinLiesOnTheFloor(_ id: String) throws {
        let g = try guide(id), made = try #require(Stagings.make(g, body) as? FacePullStaging)
        let first = made.layout(Figure.smooth(g.keyframes, at: 0)).frame
        #expect(abs(try point(first, "shin.r").z - 0.079) < 0.006)
        #expect(abs(try point(first, "foot.r").z - point(first, "shin.r").z) < 0.02)
        for i in 0...20 {
            let f = made.layout(Figure.smooth(g.keyframes, at: Double(i) / 20)).frame
            for bone in ["pelvis", "shin.r", "foot.r", "foot.l"] { #expect((try point(f, bone) - point(first, bone)).length < 0.003, "\(id) \(i) \(bone)") }
        }
    }

    /// The straps keep their length, the body is one line from the heels to the head and never
    /// goes past upright, and it comes up as the hands come in.
    @Test(arguments: ["1113", "6252"]) func theBodyHangsStraightFromTheStraps(_ id: String) throws {
        let g = try guide(id), made = try #require(Stagings.make(g, body) as? FacePullStraps)
        var leans: [Double] = []
        for i in 0...30 {
            let at = made.layout(Figure.smooth(g.keyframes, at: Double(i) / 30))
            for s in ["r", "l"] { #expect(abs((try #require(at.hands[s]) - made.hook(s)).length - made.strap) < 0.004, "\(id) \(i)") }
            leans.append(at.lean)
            let ankle = try (point(at.frame, "foot.r") + point(at.frame, "foot.l")) * 0.5, hip = try point(at.frame, "pelvis"), neck = try point(at.frame, "neck")
            #expect(FacePullArms.degrees(hip - ankle, neck - hip) < 12, "\(id) \(i)")
            #expect(at.lean > 5, "\(id) \(i)")
        }
        #expect(leans[0] > 28 && (leans.max() ?? 0) - (leans.min() ?? 0) > 15)
    }

    /// Bent over: the trunk stays near level, and the arms hang and then lift the elbows.
    @Test func theDumbbellPullStaysBentOver() throws {
        let g = try guide("5665"), made = try #require(Stagings.make(g, body) as? FacePullDumbbells)
        for i in 0...20 {
            let f = made.layout(Figure.smooth(g.keyframes, at: Double(i) / 20)).frame
            let trunk = FacePullArms.degrees(try point(f, "neck") - point(f, "pelvis"), V(0, 0, 1))
            #expect(trunk > 62 && trunk < 85, "\(i): \(trunk)")
        }
        let hang = made.layout(Figure.smooth(g.keyframes, at: 0)).frame
        #expect(FacePullArms.degrees(try point(hang, "hand.r") - point(hang, "humerus.r"), V(0, 0, -1)) < 10)
    }

    /// One arm: a full rep on the right, then a full rep on the left. The other arm hangs.
    @Test func oneArmDoesAFullRepOnEachSide() throws {
        let g = try guide("5524"), made = try #require(Stagings.make(g, body) as? FacePullStaging)
        for (phase, s, other) in [("Rotate", "r", "l"), ("Rotate (left arm)", "l", "r")] {
            let at = made.layout(Figure.smooth(g.keyframes, at: try moment(g, phase)))
            #expect(at.hands[s] != nil && at.hands[other] == nil)
            #expect(abs(try arm(at.frame, s).elbowUp) < 0.02)
            #expect(try point(at.frame, "hand.\(other)").z < point(at.frame, "pelvis").z + 0.05)
        }
        // A hand holds the rope at every moment, also while the arms change as the app plays it.
        let app = KeyPoses(g)
        // Each posture shows long enough for a full move and a hold after it.
        for (i, shot) in app.shots.enumerated() {
            let end = i + 1 < app.shots.count ? app.shots[i + 1].start : app.shots[0].start + 1
            #expect((end - shot.start) * g.seconds > 2 * KeyPoses.moveSeconds - 0.001, "\(i)")
        }
        for i in 0..<240 { #expect(!made.layout(app.pose(at: Double(i) / 240)).hands.isEmpty, "\(i)") }
    }
}

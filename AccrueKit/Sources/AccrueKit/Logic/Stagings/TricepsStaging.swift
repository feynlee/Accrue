import Foundation

/// The triceps extensions: pushdowns, overhead extensions, skull crushers and kickbacks, on a
/// cable, with free weights or on a band.
///
/// The subtype names the setup (`setups`): what the body rests on, what the hands hold and where a
/// cable or a band comes from. The keyframes give the angles. In this family an arm is posed
/// directly from them, so the picture has the angle that the source gives:
/// - `shoulderFlex` and `shoulderAbd` place the upper arm against the keyframes' own trunk line.
///   The elbow is then fixed. Only the forearm moves about it.
/// - `elbowFlex` is the angle between the upper arm and the forearm.
/// - `shoulderRot` turns the elbow's hinge about the upper arm (0: the forearm folds in the plane
///   in which the arm was raised; positive: outward).
/// - `forearm` is the grip: 90 palm down, 0 palms facing, -90 palm up.
/// With both hands on one bar the hands' width is fixed, so the upper arms point in a little and
/// the hinge turns until each hand is at its place on the bar.
struct TricepsStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    // MARK: What a setup is made of

    enum Base: Sendable, Equatable {
        /// On both feet, hip width.
        case stand
        /// One foot in front (the left one unless it is named), the back heel up.
        case split(length: Double)
        /// Bent over with the left foot in front and the left hand on the left thigh.
        case handOnThigh
        /// Bent over on the right leg, the left leg back in the air.
        case stork
        /// The left knee and the left hand on a flat bench.
        case kneeOnBench
        case seat(back: Bool)
        case ballSeat
        case kneel(half: Bool)
        /// On both knees, bent over a flat bench that stands across the body, the upper arms on it.
        case kneelAtBench
        case supine(tilt: Double)
        case floor
        /// The upper back and the head on a stability ball.
        case backOnBall
        case prone(lean: Double)
        /// The belly on a stability ball, the feet on the floor.
        case bellyOnBall
    }

    enum Handle: Sendable, Equatable { case bar, vBar, ezBar, rope, stirrup, oneRope }

    /// Where a cable or a band comes from: `y` from the shoulders of the first posture (behind is
    /// more), `z` above the floor, and `x` from the hand (one hand) or from the middle.
    struct Source: Sendable, Equatable {
        var x: Double = 0
        var y: Double
        var z: Double
        /// A pulley for each hand, `x` out to its own side; crossed, out to the other side.
        var each = false, crossed = false
    }

    enum Load: Sendable, Equatable {
        case cable(Handle, Source)
        case bar(plates: Double)
        case ezBar
        /// One in each working hand.
        case dumbbells, bottles, kettlebell
        /// One held by both hands.
        case oneDumbbell, oneBottle, oneKettlebell, plate
        /// A band with a handle in each working hand; from under a foot, or from an anchor.
        case band(Source?)
        /// The bar of a lever machine whose axle is in line with the elbows.
        case lever
        case none
    }

    enum Idle: Sendable, Equatable { case hang, lap, belly, hip }

    struct Setup: Sendable, Equatable {
        var base: Base
        var load: Load
        /// The working sides.
        var sides = ["r", "l"]
        /// Half the distance between the hands on a bar.
        var half = 0.17
        var under = false
        var idle = Idle.hang
        /// An arm blaster: the plate on a neck strap that the elbows rest against.
        var blaster = false
        /// Two pads under the upper arms of a lever machine.
        var pads = false
    }

    // MARK: State

    let body: Body3D
    let setup: Setup
    let grips: [String: HandGrip]
    let kinds: [PropKind]
    private(set) var fixed: [PropPiece] = []
    let rest: Rest
    /// The upper arm's abduction and the trunk in the first posture: a mistake is measured from them.
    let firstAbd: Double, firstTrunk: Double
    /// Where the elbows rest on the plate of an arm blaster.
    private(set) var rests: Gear.BlasterRest?
    let elbowRange: (low: Double, high: Double)
    private(set) var stations: [String: Station] = [:]
    private(set) var ties: [String: V] = [:]
    /// The lever machine's axle, midway between the elbows of the first posture.
    private(set) var axle: V?
    /// The EZ bar's slopes lie toward the palms (see `FreeWeightEZStaging`).
    static let ezSlope = 21.0

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.familyID == "triceps-extension", let first = guide.keyframes.first?.pose,
              let setup = Self.setup(guide), let settled = Rest(setup.base, guide, body) else { return nil }
        self.body = body
        self.setup = setup
        var rest = settled
        if setup.base == .stand, (first.angles["shoulderFlex"] ?? 0) > 120, setup.load != .none, setup.load != .band(nil) { rest.ahead = 0.04 }
        self.rest = rest
        firstAbd = first.angles["shoulderAbd"] ?? 0
        firstTrunk = first.angles["trunk"] ?? 0
        let bends = guide.keyframes.map { $0.pose.angles["elbowFlex"] ?? 0 }
        elbowRange = (bends.min() ?? 0, max(bends.max() ?? 1, (bends.min() ?? 0) + 1))
        var radius = 0.015, square = 0.0
        switch setup.load {
        case .cable(let handle, _):
            radius = handle == .rope || handle == .oneRope ? CableKit.rope : 0.015
            square = handle == .bar ? 0.4 : handle == .ezBar ? 0.25 : 0
        case .bar: (radius, square) = (0.014, 0.5)
        case .lever: (radius, square) = (0.015, 0.4)
        case .ezBar: (radius, square) = (0.014, 0.25)
        case .dumbbells: radius = BenchStagings.dumbbellHandle
        case .bottles, .oneBottle: radius = Gear.bottle.radius
        case .kettlebell: radius = KettlebellHold.radius
        case .oneDumbbell, .oneKettlebell, .plate, .none, .band: break
        }
        guard let r = body.grip("r", radius: radius, square: square), let l = body.grip("l", radius: radius, square: square) else { return nil }
        grips = ["r": r, "l": l]
        kinds = Self.kinds(setup)
        fixed = rest.pieces

        // The cable's station and the band's tie are placed from the body, and the stack rests where
        // the cable is shortest through the loop.
        let start = pose(first)
        if setup.blaster { rests = Gear.blasterRest(start.g, start.h) }
        let shoulders = ((start.h["humerus.r"] ?? V(0, 0, 1.4)) + (start.h["humerus.l"] ?? V(0, 0, 1.4))) * 0.5
        func at(_ source: Source, _ s: String) -> V {
            let m = s == "r" ? 1.0 : -1.0
            let own = start.fists[s]?.x ?? 0
            let x = source.each ? (source.crossed ? 1 : -1) * m * source.x : setup.sides.count == 1 ? own - m * source.x : source.x
            return V(x, shoulders.y + source.y, source.z)
        }
        switch setup.load {
        case .cable(let handle, let source):
            let each = source.each || handle == .stirrup || handle == .oneRope
            for s in each ? setup.sides : ["b"] {
                let wheel = at(source, s == "b" ? "r" : s)
                let toward = source.each || source.x != 0 ? shoulders.flat - wheel.flat : V(0, shoulders.y - wheel.y, 0)
                stations[s] = Station(wheel: s == "b" ? V(0, wheel.y, wheel.z) : wheel, toward: toward)
            }
            for (key, station) in stations.sorted(by: { $0.key < $1.key }) {
                var low = Double.infinity
                for i in 0...24 {
                    let p = pose(Figure.smooth(guide.keyframes, at: Double(i) / 24))
                    if let end = eyes(p)[key] { low = min(low, (end - station.wheel).length) }
                }
                stations[key]?.slack = low.isFinite ? low : 0
                fixed += station.pieces
            }
        case .band(let source):
            if let source {
                for s in setup.sides { ties[s] = at(source, s) }
                fixed += Gear.post(ties, from: shoulders)
            } else {
                // Under the middle of the foot on the working side.
                for s in setup.sides {
                    if let ball = start.h["toes.\(s)"], let ankle = start.h["foot.\(s)"] {
                        ties[s] = V(ball.x, mix(ankle, ball, 0.7).y, 0.004)
                    }
                }
            }
        case .lever:
            if let r = start.h["ulna.r"], let l = start.h["ulna.l"] {
                let at = V(0, (r.y + l.y) / 2, (r.z + l.z) / 2)
                axle = at
                fixed += Gear.leverFrame(at)
                if setup.pads { fixed += Gear.armPads(start.h) }
            }
        default: break
        }
    }

    static func kinds(_ setup: Setup) -> [PropKind] {
        var k: [PropKind] = []
        switch setup.load {
        case .cable: k = [.cable]
        case .bar: k = [.barbell]
        case .ezBar: k = [.ezBar]
        case .dumbbells, .oneDumbbell: k = [.dumbbell]
        case .kettlebell, .oneKettlebell: k = [.kettlebell]
        case .plate: k = [.plate]
        case .band: k = [.band]
        case .lever: k = [.machine]
        case .bottles, .oneBottle, .none: k = []
        }
        switch setup.base {
        case .ballSeat, .backOnBall, .bellyOnBall: k.append(.stabilityBall)
        case .seat, .supine, .prone, .kneeOnBench, .kneelAtBench: if setup.load != .lever { k.append(.bench) }
        default: break
        }
        return k
    }

    // MARK: One pose

    /// The upper arm's direction, the elbow's hinge and the forearm's direction.
    struct Line {
        var upper, hinge, fore: V
        /// The way the hand moves when the elbow bends more.
        var fold: V { hinge.cross(fore).unit }
    }

    struct Posed {
        var g: [String: M]
        var h: [String: V]
        var root: V
        /// The middle of each closed hand, its line from the thumb to the little finger, the forearm's line.
        var fists: [String: V] = [:], across: [String: V] = [:], fore: [String: V] = [:], fold: [String: V] = [:]
        /// The swivel of a rope and how it runs through each fist.
        var eye: V?
        var run: [String: V] = [:]
    }

    /// The keyframes' own trunk line, which the arm angles are measured from.
    static func trunk(_ pose: JointPose) -> M {
        func v(_ k: String) -> Double { pose.angles[k] ?? 0 }
        return M.x(v("trunk")) * M.z(-v("trunkRot")) * M.y(-v("trunkSide"))
    }

    static func angle(_ pose: JointPose, _ key: String, _ s: String) -> Double {
        (s == "l" ? pose.angles[key + "L"] : nil) ?? pose.angles[key] ?? 0
    }

    func line(_ pose: JointPose, _ s: String) -> Line {
        let m = s == "r" ? 1.0 : -1.0
        func v(_ k: String) -> Double { Self.angle(pose, k, s) }
        let turn = Self.trunk(pose) * M.x(-v("shoulderFlex")) * M.y(m * v("shoulderAbd"))
        let upper = turn * Body3D.down
        let hinge = M.axis(upper, m * v("shoulderRot")) * (turn * V(-1, 0, 0))
        return Line(upper: upper, hinge: hinge, fore: M.axis(hinge, max(0, v("elbowFlex"))) * upper)
    }

    /// The same line for a hand that holds a bar `half` from its middle: the upper arm points in (or
    /// out) as far as the straight arm needs, and the hinge turns until the hand is at its place.
    func line(_ pose: JointPose, _ s: String, shoulder: V, half: Double, straight: Double? = nil) -> Line {
        let m = s == "r" ? 1.0 : -1.0, target = -m * half
        guard let grip = grips[s] else { return line(pose, s) }
        let upperLength = body.benchUpperArm(s) ?? 0.27, long = body.reach(s, grip, bend: 0)
        let flex = max(0, Self.angle(pose, "elbowFlex", s))
        let along = Self.trunk(pose) * M.x(-Self.angle(pose, "shoulderFlex", s)) * Body3D.down
        let lean = max(-0.6, min(0.6, (-m * (straight ?? half) - shoulder.x) / long))
        var upper = (V(0, along.y, along.z).unit * (1 - lean * lean).squareRoot() + V(lean, 0, 0)).unit
        // A mistake that flares the elbows turns the upper arm out from there.
        let flare = Self.angle(pose, "shoulderAbd", s) - firstAbd
        if abs(flare) > 0.01 {
            let out = V(-m, 0, 0) - upper * (-m * upper.x)
            upper = (upper * cos(flare * .pi / 180) + out.unit * sin(flare * .pi / 180)).unit
        }
        var flat = V(-1, 0, 0)
        flat = (flat - upper * flat.dot(upper)).unit
        let elbow = shoulder + upper * upperLength, lower = long - upperLength
        func made(_ turn: Double, _ flex: Double) -> Line {
            let hinge = M.axis(upper, turn) * flat
            return Line(upper: upper, hinge: hinge, fore: M.axis(hinge, flex) * upper)
        }
        // The hand's place across the body changes one way as the hinge turns.
        func off(_ turn: Double) -> Double { (elbow + made(turn, max(25, flex)).fore * lower).x - target }
        var lo = -75.0, hi = 75.0
        let rising = off(hi) > off(lo)
        for _ in 0..<40 {
            let mid = (lo + hi) / 2
            if (off(mid) > 0) == rising { hi = mid } else { lo = mid }
        }
        return made((lo + hi) / 2, flex)
    }

    /// Lays the arm along `line` with the hand closed so that what it holds runs along `across`.
    /// Returns the middle of the closed hand.
    @discardableResult
    func lay(_ s: String, _ line: Line, across: V, back: Double = 0, close: Bool = true, _ g: inout [String: M], _ h: inout [String: V]) -> V {
        Self.lay(body, s, grips[s], line, across: across, back: back, close: close, &g, &h)
    }

    static func lay(_ body: Body3D, _ s: String, _ grip: HandGrip?, _ line: Line, across: V, back: Double = 0, close: Bool = true, flat: HandPress? = nil, facing: V? = nil,
                    _ g: inout [String: M], _ h: inout [String: V]) -> V {
        let m = s == "r" ? 1.0 : -1.0
        guard let grip, let shoulder = h["humerus.\(s)"], let rShoulder = body.head["humerus.\(s)"],
              let rElbow = body.head["ulna.\(s)"], let rRadius = body.head["radius.\(s)"], let rWrist = body.head["hand.\(s)"]
        else { return V(0, 0, 0) }
        let upper = rElbow - rShoulder, hinge = body.hingeAxis(s), axis = body.pronationAxis(s)
        let toRadius = rRadius - rElbow, toWrist = rWrist - rRadius
        let elbow = shoulder + line.upper * upper.length
        var hand = body.handTurn(grip, across: across, forearm: line.fore)
        if back != 0 {
            let fingers = hand * grip.along, palm = hand * grip.palm
            hand = M.axis(fingers.cross(palm * -1), back) * hand
        }
        // A palm on the side of a weight: it faces the other palm, or away from `facing`.
        if let flat { hand = body.pressTurn(flat, fingers: line.fore, normal: facing ?? V(-m, 0, 0)) }
        var pronation = 90.0, ulna = M.identity, wrist = elbow
        for _ in 0..<6 {
            let v = toRadius + M.axis(axis, -m * pronation) * toWrist
            ulna = Body3D.frameMap(v, hinge, to: line.fore, line.hinge)
            wrist = elbow + line.fore * v.length
            let q = (ulna.t * hand).quat
            var p = -m * 2 * atan2(q.x * axis.x + q.y * axis.y + q.z * axis.z, q.w) * 180 / .pi
            if p < -90 { p += 360 }
            pronation = min(175, max(0, p))
        }
        g["humerus.\(s)"] = Body3D.frameMap(upper, hinge, to: line.upper, line.hinge)
        g["ulna.\(s)"] = ulna
        body.turnForearm(s, ulna: ulna, pronation: pronation, into: &g)
        g["hand.\(s)"] = hand
        for f in 1...5 {
            for seg in ["a", "b", "c"] {
                let bone = "f\(f)\(seg).\(s)"
                g[bone] = close ? hand * ((flat?.turns ?? grip.turns)[bone] ?? .identity) : hand
            }
        }
        h["ulna.\(s)"] = elbow
        h["hand.\(s)"] = wrist
        return wrist + hand * grip.centre
    }

    /// The line of what the hand holds for a grip of `turn` degrees (90 palm down).
    static func across(_ line: Line, _ s: String, turn: Double) -> V {
        let m = s == "r" ? 1.0 : -1.0, a = turn * .pi / 180
        return (line.fold * -cos(a) + line.hinge * (m * sin(a))).unit
    }

    func pose(_ given: JointPose) -> Posed {
        var pose = given
        if setup.sides == ["r"] {
            // The left shoulder blade rests while the right one works.
            pose.angles["scapUpRotL"] = 0
            pose.angles["scapElevationL"] = 0
            pose.angles["scapProtractionL"] = 0
        } else if setup.sides == ["l"], let work = pose.scapula {
            pose.angles["scapUpRotL"] = work.upRot ?? 0
            pose.angles["scapElevationL"] = work.elevation ?? 0
            pose.angles["scapProtractionL"] = work.protraction ?? 0
            pose.scapula = Scapula(protraction: 0, elevation: 0, upRot: 0)
        }
        var (g, h, root) = rest.settle(body, pose)
        var out = Posed(g: g, h: h, root: root)
        func bent(_ s: String) -> Double {
            min(1, max(0, (Self.angle(pose, "elbowFlex", s) - elbowRange.low) / (elbowRange.high - elbowRange.low)))
        }
        let back = pose.angles["wristExt"] ?? 0

        switch setup.load {
        case .bar, .lever, .cable(.bar, _), .oneBottle:
            placeBar(pose, half: setup.load == .oneBottle ? Gear.bottleHalf : setup.half, slope: 0, back: back, &g, &h, &out)
            if setup.pads { leanOver(pose, &g, h, &out) }
        case .ezBar, .cable(.ezBar, _):
            placeBar(pose, half: setup.half, slope: Self.ezSlope, back: back, &g, &h, &out)
        case .cable(.vBar, _):
            placeBar(pose, half: setup.half, slope: 32, back: back, &g, &h, &out)
        case .cable(.rope, _):
            placeRope(pose, bent("r"), &g, &h, &out)
        case .plate:
            placePlate(pose, &g, &h, &out)
        case .oneDumbbell, .oneKettlebell:
            placeClasp(pose, &g, &h, &out)
        default:
            for s in setup.sides {
                let line = self.line(pose, s)
                let across = Self.across(line, s, turn: Self.angle(pose, "forearm", s))
                out.fists[s] = lay(s, line, across: across, back: back, close: setup.load != .none, &g, &h)
                (out.across[s], out.fore[s], out.fold[s]) = (across, line.fore, line.fold)
            }
        }
        if setup.sides.count == 1 { idle(setup.sides[0] == "r" ? "l" : "r", pose, &g, h) }
        h = body.place(g, root: root)
        out.g = g
        out.h = h
        return out
    }

    /// Both hands on one bar, square to the body.
    private func placeBar(_ pose: JointPose, half: Double, slope: Double, back: Double,
                          _ g: inout [String: M], _ h: inout [String: V], _ out: inout Posed) {
        for s in ["r", "l"] {
            let m = s == "r" ? 1.0 : -1.0
            guard let shoulder = h["humerus.\(s)"] else { continue }
            let line = self.line(pose, s, shoulder: shoulder, half: half)
            let fold = V(0, line.fold.y, line.fold.z).unit, a = slope * .pi / 180
            // On a sloping grip the little fingers lie further from the side to which the elbow bends.
            let across = (V(setup.under ? m : -m, 0, 0) * cos(a) - fold * sin(a)).unit
            out.fists[s] = lay(s, line, across: across, back: back, &g, &h)
            (out.across[s], out.fore[s], out.fold[s]) = (across, line.fore, fold)
        }
        // The bar is level and in the middle of the two hands.
        if let r = out.fists["r"], let l = out.fists["l"] {
            let mid = V(0, (r.y + l.y) / 2, (r.z + l.z) / 2)
            out.fists = ["r": V(-half, mid.y, mid.z), "l": V(half, mid.y, mid.z)]
        }
    }

    /// A body that leans over a lever machine. The bar stays on its way round the axle, so the elbows
    /// bend, come off the pads and point out, and the shoulders come over the bar.
    private func leanOver(_ pose: JointPose, _ g: inout [String: M], _ h: [String: V], _ out: inout Posed) {
        guard (pose.angles["trunk"] ?? 0) - firstTrunk > 5 else { return }
        var tall = pose
        tall.angles["trunk"] = firstTrunk
        let bar = self.pose(tall).fists
        for s in ["r", "l"] {
            let m = s == "r" ? 1.0 : -1.0
            guard let at = bar[s], let grip = grips[s] else { continue }
            body.hold(s, grip, at: at, across: V(-m, 0, 0), pole: V(-m, 0.1, 0.35), &g, h)
            out.fists[s] = at
        }
    }

    /// Half the distance between the fists on a rope, with the elbows straight and bent.
    static let ropeHalves = (straight: 0.19, bent: 0.09)

    private func placeRope(_ pose: JointPose, _ bent: Double, _ g: inout [String: M], _ h: inout [String: V], _ out: inout Posed) {
        let half = Self.ropeHalves.straight + (Self.ropeHalves.bent - Self.ropeHalves.straight) * bent
        guard let station = stations["b"] ?? probe else { return }
        var lines: [String: Line] = [:]
        for s in ["r", "l"] {
            guard let shoulder = h["humerus.\(s)"] else { return }
            let line = self.line(pose, s, shoulder: shoulder, half: half, straight: Self.ropeHalves.straight)
            lines[s] = line
            out.across[s] = line.fold * -1
        }
        for _ in 0..<4 {
            var fists: [String: V] = [:]
            for s in ["r", "l"] {
                guard let line = lines[s], let across = out.across[s] else { continue }
                fists[s] = lay(s, line, across: across, &g, &h)
            }
            guard let r = fists["r"], let l = fists["l"], let ar = out.across["r"], let al = out.across["l"] else { return }
            let edges = [r - ar * CableKit.fist, l - al * CableKit.fist]
            let mid = (edges[0] + edges[1]) * 0.5, apart = (edges[0] - edges[1]).length / 2
            let way = (station.wheel - mid).unit
            let eye = mid + way * max(0.02, CableKit.strand * CableKit.strand - apart * apart).squareRoot()
            out.eye = eye
            out.fists = fists
            for s in ["r", "l"] {
                guard let line = lines[s], let at = fists[s] else { continue }
                // The fist holds the rope as nearly along it as the wrist allows.
                let rope = (at - eye).unit, along = CableKit.keep(rope, from: line.fore, within: 88...110)
                // A cable almost in line with the forearm must not turn the palm out: the thumb stays on the side of the bend.
                // Between both the hand turns little by little, so that it does not roll over and back in a move.
                let turned = min(1, max(0, (rope.dot(line.fold) * -1 - 0.05) / 0.35)), on = turned * turned * (3 - 2 * turned)
                let tilt = along.dot(line.fore) * on, square = (along - line.fore * along.dot(line.fore)).unit
                let thumb = mix(line.fold * -1, square, on).unit
                out.across[s] = line.fore * tilt + thumb * (1 - tilt * tilt).squareRoot()
                (out.fore[s], out.fold[s]) = (line.fore, line.fold)
            }
        }
        out.run = out.across
    }

    /// Before the station stands, a rope is laid toward the place where its wheel will be.
    private var probe: Station? {
        guard case .cable(_, let source) = setup.load else { return nil }
        return Station(wheel: V(0, source.y, source.z), toward: V(0, -source.y, 0))
    }

    /// Both hands on one weight between them: the palms face each other.
    private func placeClasp(_ pose: JointPose, _ g: inout [String: M], _ h: inout [String: V], _ out: inout Posed) {
        let half = Gear.claspHalf(setup.load)
        for s in ["r", "l"] {
            let m = s == "r" ? 1.0 : -1.0
            guard let shoulder = h["humerus.\(s)"], let open = body.grip(s, radius: BenchStagings.openHand) else { continue }
            let flat = setup.load == .oneDumbbell ? nil : body.flatHand(s, curl: Gear.claspCurl(setup.load))
            let first = half + (flat == nil ? 0.012 : 0.022)
            var line = self.line(pose, s, shoulder: shoulder, half: first)
            var fold = V(0, line.fold.y, line.fold.z).unit, across = fold * -1, off = 0.0
            for _ in 0..<5 {
                line = self.line(pose, s, shoulder: shoulder, half: first + off, straight: first)
                fold = V(0, line.fold.y, line.fold.z).unit
                across = fold * -1
                if setup.load == .oneDumbbell { across = (across * cos(0.5) + V(-m, 0, 0) * sin(0.5)).unit }
                _ = Self.lay(body, s, open, line, across: across, flat: flat, &g, &h)
                // The middle of the palm.
                guard let wrist = h["hand.\(s)"], let hand = g["hand.\(s)"] else { break }
                let palm = wrist + hand * (open.along * 0.075 + open.palm * (flat == nil ? 0.012 : 0.022))
                out.fists[s] = palm
                // Where the elbows open wide, the wrist is further out than the palm: both palms still lie on the ball.
                let miss = half - palm.x * -m
                guard flat != nil, abs(miss) > 0.003, abs(Self.angle(pose, "shoulderAbd", s) - firstAbd) > 1 else { break }
                off += miss
            }
            (out.across[s], out.fore[s], out.fold[s]) = (across, line.fore, fold)
        }
        if let r = out.fists["r"], let l = out.fists["l"] {
            let mid = V(0, (r.y + l.y) / 2, (r.z + l.z) / 2)
            out.fists = ["r": V(r.x, mid.y, mid.z), "l": V(l.x, mid.y, mid.z)]
        }
    }

    /// Both hands on the lower edge of one plate: the fingers lie on its back, the thumbs on its front.
    private func placePlate(_ pose: JointPose, _ g: inout [String: M], _ h: inout [String: V], _ out: inout Posed) {
        for s in ["r", "l"] {
            guard let shoulder = h["humerus.\(s)"], let grip = grips[s], var flat = body.flatHand(s, curl: Gear.plateCurl),
                  let thumb = body.grip(s, radius: Gear.plateThumb) else { continue }
            for bone in ["a", "b", "c"].map({ "f1\($0).\(s)" }) { flat.turns[bone] = thumb.turns[bone] }
            let line = self.line(pose, s, shoulder: shoulder, half: Gear.plateHalf)
            let fold = V(0, line.fold.y, line.fold.z).unit
            _ = Self.lay(body, s, grip, line, across: fold * -1, flat: flat, facing: fold, &g, &h)
            // Where the middle of the palm meets the plate.
            if let wrist = h["hand.\(s)"], let hand = g["hand.\(s)"] {
                out.fists[s] = wrist + hand * (flat.along * 0.055 + flat.palm * 0.024)
            }
            (out.across[s], out.fore[s], out.fold[s]) = (fold * -1, line.fore, fold)
        }
        if let r = out.fists["r"], let l = out.fists["l"] {
            let mid = V(0, (r.y + l.y) / 2, (r.z + l.z) / 2)
            out.fists = ["r": V(r.x, mid.y, mid.z), "l": V(l.x, mid.y, mid.z)]
        }
    }

    // MARK: The arm that rests

    private func idle(_ s: String, _ pose: JointPose, _ g: inout [String: M], _ given: [String: V]) {
        var h = given
        let m = s == "r" ? 1.0 : -1.0
        if rest.braces(s, body, &g, h) { return }
        switch setup.idle {
        case .hang:
            let turn = M.x(4) * M.y(m * 9)
            let upper = turn * Body3D.down
            let line = Line(upper: upper, hinge: turn * V(-1, 0, 0), fore: M.axis(turn * V(-1, 0, 0), 14) * upper)
            _ = lay(s, line, across: Self.across(line, s, turn: 25), close: false, &g, &h)
        case .lap:
            guard let press = body.flatHand(s, curl: [14, 18, 12]), let hip = h["femur.\(s)"], let knee = h["shin.\(s)"] else { return }
            let along = (knee - hip).unit, up = (V(0, 0, 1) - along * along.z).unit
            body.press(s, press, at: mix(hip, knee, 0.72) + up * 0.084, fingers: along + V(m * 0.25, 0, 0), normal: up,
                       pole: V(-m * 0.8, 0.6, -0.3), &g, h)
        case .belly:
            guard s == "l", let open = body.grip("l", radius: BenchStagings.openHand) else { return }
            BenchStagings.rest(body, open, &g, h)
        case .hip:
            guard let press = body.flatHand(s, curl: [10, 14, 10]), let pelvis = h["pelvis"], let rPelvis = body.head["pelvis"],
                  let turn = g["pelvis"] else { return }
            // A thigh that is bent up takes the room at the front of the hip: the hand sits further out and back.
            let bent = Self.angle(pose, "trunk", s) > 60
            let at = pelvis + turn * (V(-m * (bent ? 0.192 : 0.158), bent ? 0.0 : -0.035, bent ? 0.985 : 0.955) - rPelvis)
            body.press(s, press, at: at, fingers: turn * V(m * 0.3, -1, -0.5), normal: turn * V(-m, -0.25, 0.25),
                       pole: turn * V(-m, 0.7, 0), &g, h)
        }
    }

    // MARK: Equipment

    /// The end of each cable or band: the ring of the handle, or the rope's swivel.
    func eyes(_ p: Posed) -> [String: V] {
        guard case .cable(let handle, _) = setup.load else { return [:] }
        switch handle {
        case .rope: return p.eye.map { ["b": $0] } ?? [:]
        case .bar, .vBar, .ezBar:
            guard let r = p.fists["r"], let l = p.fists["l"], let station = stations["b"] else { return [:] }
            let mid = (r + l) * 0.5
            let stem = handle == .vBar ? Gear.apex(mid, p.across) : mid
            return ["b": stem + (station.wheel - stem).unit * (handle == .vBar ? 0.06 : 0.075)]
        case .stirrup, .oneRope:
            var out: [String: V] = [:]
            for s in setup.sides {
                guard let fist = p.fists[s], let line = p.across[s], let station = stations[s] else { continue }
                var way = station.wheel - fist
                if handle == .oneRope {
                    out[s] = fist - line * CableKit.fist + (way.unit) * 0.16
                } else {
                    way = way - line * way.dot(line)
                    out[s] = fist + way.unit * 0.12
                }
            }
            return out
        }
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let p = self.pose(pose)
        var pieces: [PropPiece] = []
        let ends = eyes(p)
        switch setup.load {
        case .cable(let handle, _):
            if let end = ends["b"], let r = p.fists["r"], let l = p.fists["l"] {
                let mid = (r + l) * 0.5
                switch handle {
                case .rope: pieces += CableKit.ropePieces(eye: end, hands: p.fists, run: p.run)
                case .vBar: pieces += Gear.vBar(mid: mid, eye: end, across: p.across)
                case .ezBar:
                    pieces += Gear.shortEZ(ezBar(p, mid)) + CableKit.swivel(from: mid, eye: end)
                default: pieces += Gear.shortBar(mid, half: setup.half + 0.1) + CableKit.swivel(from: mid, eye: end)
                }
            } else {
                for s in setup.sides {
                    guard let end = ends[s], let fist = p.fists[s], let line = p.across[s] else { continue }
                    pieces += handle == .oneRope ? Gear.oneRope(fist, line, eye: end) : Gear.stirrup(fist, line, eye: end)
                }
            }
            for (key, station) in stations.sorted(by: { $0.key < $1.key }) {
                if let end = ends[key] { pieces += station.cable(to: end) }
            }
        case .bar(let plates):
            if let r = p.fists["r"], let l = p.fists["l"] {
                pieces += BenchStagings.barbell((r + l) * 0.5, length: plates > 0.2 ? 2.0 : 1.5, plate: plates)
            }
        case .ezBar:
            if let r = p.fists["r"], let l = p.fists["l"] { pieces += FreeWeightEZStaging.pieces(ezBar(p, (r + l) * 0.5)) }
        case .dumbbells, .bottles:
            for s in setup.sides {
                guard let fist = p.fists[s], let line = p.across[s] else { continue }
                pieces += setup.load == .bottles ? Gear.bottle(fist, axis: line * -1) : BenchStagings.dumbbell(fist, axis: line)
            }
        case .kettlebell:
            let rods = body.bulk(p.g, p.h, walls: false)
            for s in setup.sides {
                guard let fist = p.fists[s], let line = p.across[s], let hand = p.g["hand.\(s)"], let grip = grips[s] else { continue }
                let held = PropPlan.Grip(point: fist, across: line, palm: hand * grip.palm, fingers: hand * grip.along)
                pieces += KettlebellHold.bell(held, toward: Plan.hanging(held, clear: rods, ball: KettlebellHold.ball, drop: KettlebellHold.drop))
            }
        case .oneDumbbell, .oneBottle, .oneKettlebell, .plate:
            if let r = p.fists["r"], let l = p.fists["l"], let fore = p.fore["r"], let fold = p.fold["r"] {
                pieces += Gear.held(setup.load, (r + l) * 0.5, fore: V(0, fore.y, fore.z).unit, fold: fold)
            }
        case .band:
            let rods = body.bulk(p.g, p.h, walls: false)
            for s in setup.sides {
                guard let fist = p.fists[s], let line = p.across[s], let tie = ties[s], let elbow = p.h["ulna.\(s)"], let wrist = p.h["hand.\(s)"] else { continue }
                pieces += Gear.band(fist, line, tie: tie, elbow: elbow, wrist: wrist, rods: rods,
                                    away: setup.base == .supine(tilt: 0) ? V(s == "r" ? -1 : 1, 0, 0.3) : V(0, 1, 0))
            }
        case .lever:
            if let r = p.fists["r"], let l = p.fists["l"], let axle { pieces += Gear.lever((r + l) * 0.5, axle: axle, down: setup.pads) }
        case .none: break
        }
        if let rests { pieces += Gear.blaster(body, p.g, p.h, at: rests) }
        return (body.made(p.g, p.h, floor: 0), pieces)
    }

    /// The bent bar that passes through both hands: its slopes lie as the hands hold them.
    private func ezBar(_ p: Posed, _ mid: V) -> FreeWeightEZStaging.Bar {
        typealias EZ = FreeWeightEZStaging
        let x = setup.half, inner = x < EZ.close
        let from = EZ.bends[inner ? EZ.inner : EZ.outer], to = EZ.bends[(inner ? EZ.inner : EZ.outer) + 1]
        let fold = p.fold["r"] ?? V(0, -1, 0)
        // Outward along the bar an overhand grip goes away from the fold, an underhand grip toward it.
        let toward = setup.under ? 1.0 : -1.0
        let bend = fold * (toward * (to.off > from.off ? 1 : -1))
        return EZ.Bar(mid: mid - bend * EZ.off(x), axis: V(1, 0, 0), bend: bend, at: ["r": -x, "l": x])
    }
}

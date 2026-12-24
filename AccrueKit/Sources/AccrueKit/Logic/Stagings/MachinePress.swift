import Foundation

/// A machine's seat at chair height with a back pad behind it, and the body that sits in it:
/// hips on the seat, back on the pad, both feet flat on the floor.
struct MachineChair: Sendable {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    let body: Body3D
    let rest: MachineRest
    let ankles: [String: V]

    /// A chair whose back pad leans back by `lean` degrees.
    init?(_ body: Body3D, lean: Double) {
        guard let rHip = body.head["femur.r"], let rKnee = body.head["shin.r"], let rAnkle = body.head["foot.r"],
              let pelvis = body.head["pelvis"] else { return nil }
        self.body = body
        // Thighs level and shins upright: the hips sit as high as the knees.
        let thigh = (rKnee - rHip).length, shin = (rAnkle - rKnee).length
        let hip = V(0, 0, body.ankleHeight + shin)
        rest = MachineRest(body, hip: hip, lean: lean)
        let out = pelvis.x - rHip.x + 0.04
        ankles = ["r": V(-out, -thigh + 0.01, body.ankleHeight), "l": V(out, -thigh + 0.01, body.ankleHeight)]
    }

    /// The pose's rotations, bone heads and the pelvis's place, sitting with the feet planted.
    func sit(_ pose: JointPose, forward: Double = 0) -> (g: [String: M], h: [String: V], root: V) {
        var (g, h) = rest.settle(pose, forward: forward)
        let root = h["pelvis"] ?? rest.hip
        for s in ["r", "l"] {
            guard let ankle = ankles[s] else { continue }
            body.plant(s, ankle: ankle, foot: .identity, pole: V(0, -0.3, 1), &g, h)
        }
        h = body.place(g, root: root)
        return (g, h, root)
    }

    /// How the lower back arches off the pad in the mistake of a seated overhead press: the most
    /// arch that the keyframes add, how far the chest then tips up, both in degrees, and the
    /// place of the shoulder blades, which stay on the pad, from the base of the rib cage to the neck.
    static let arch = (most: 20.0, chest: 18.0, blades: 0.75)

    /// Sitting with the lower back `arch` degrees off its curve: the shoulder blades stay on the
    /// pad, the chest tips up, and the hips slide forward on the seat.
    func sit(_ pose: JointPose, arch: Double) -> (g: [String: M], h: [String: V], root: V) {
        let clean = sit(pose)
        guard arch > 0.01, let chest = clean.h["thorax"], let neck = clean.h["neck"], let hip = clean.h["pelvis"] else { return clean }
        var pose = pose
        let tip = min(1, arch / Self.arch.most) * Self.arch.chest
        pose.angles["trunk"] = -rest.lean - tip - (pose.angles["lumbar"] ?? 0) / 2
        var g = body.rotations(pose)
        let rel = body.place(g, root: V(0, 0, 0))
        guard let low = rel["thorax"], let high = rel["neck"] else { return clean }
        let on = mix(chest, neck, Self.arch.blades), at = mix(low, high, Self.arch.blades)
        let root = V(hip.x, on.y - at.y, hip.z)
        let h = body.place(g, root: root)
        for s in ["r", "l"] {
            guard let ankle = ankles[s] else { continue }
            body.plant(s, ankle: ankle, foot: .identity, pole: V(0, -0.3, 1), &g, h)
        }
        return (g, body.place(g, root: root), root)
    }

    /// The deepest curve of the lower back in the keyframes of a seated overhead press. A pose
    /// that arches more is the mistake.
    static func curve(_ guide: HowToGuide) -> Double? {
        guide.familyID == "overhead-press" ? guide.keyframes.map { $0.pose.angles["lumbar"] ?? 0 }.min() : nil
    }

    /// The seat on its post and the back pad on its spine, up to `top` above the hip joints.
    /// A machine the lifter faces has no back pad.
    func pieces(top: Double = 0.64, headRest: Bool = false, back hasBack: Bool = true) -> [PropPiece] {
        let hip = rest.hip
        let seat = hip.z - MachineFit.seat
        let back = MachineFit.back + 0.02
        var p = [Plan.box(V(0, (back - 0.3) / 2, seat - 0.035), (0.42, back + 0.3, 0.07), .pad),
                 Plan.box(V(0, -0.05, (seat - 0.07) / 2), (0.09, 0.09, seat - 0.07), .metal)]
        guard hasBack else { return p }
        p.append(rest.backPad(from: 0.02, to: top))
        if headRest {
            p.append(rest.backPad(from: top + 0.02, to: top + 0.24, width: 0.26, thick: 0.07 + MachineFit.back - MachineFit.head,
                                  proud: MachineFit.back - MachineFit.head))
        }
        let low = rest.behind(0.0, 0.1), high = rest.behind(top + (headRest ? 0.2 : -0.04), 0.1)
        p.append(Plan.box((low + high) * 0.5, (0.08, (high - low).length, 0.06), z: rest.out, .metal))
        p.append(Plan.rod(V(0, -0.02, seat - 0.06), low, 0.03, .metal))
        return p
    }
}

/// A seated machine press: chest press (level, inclined or declined) or shoulder press. The
/// body sits against the back pad with its feet on the floor; each hand holds a handle on a
/// lever arm, and the arms swing about one axle as the elbows straighten, so the handles
/// travel on an arc that the machine fixes, not the hands. A weight stack behind rises with them.
///
/// A seated lever row and a lever pulldown are the same machine pulled instead of pushed: the
/// lifter faces a chest pad (row) or sits under thigh pads (pulldown) with no back pad, and
/// the handles come from arms' length to the body.
struct MachinePressStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    /// Which press this is.
    struct Setup: Sendable, Equatable {
        /// How far the back pad leans back, and how far the line of the press is tipped up
        /// from square to the chest, both in degrees.
        var lean = 10.0, pitch = 0.0
        /// Each hand's distance from the middle.
        var half = 0.3
        /// Handles that stand along the lever arms (palms facing in) instead of across them.
        var neutral = false
        var headRest = false
        /// The handles with the elbows bent, from the shoulder joints: out along the press
        /// and down across it.
        var near = 0.13, drop = 0.1
        /// A row or a pulldown: pulled toward the body, with no back pad.
        var pull = false
        /// Palms turned up on handles that lie across the arms.
        var under = false
        /// How far in front of the shoulders the axle is, along the line of the press.
        var axle = 0.1
        /// A row: the lifter leans the chest on a pad in front.
        var chestPad = false
        /// Loaded with plates on the lever arms, without a weight stack. The arms turn on an axle
        /// low in front, outside the legs, and a peg in front of it carries each plate.
        var plates = false
        /// How much higher than `plateRest` the plates' pegs stand, in degrees: a low row's arms
        /// start lower, and the plates must stay off the floor.
        var plateUp = 0.0
        /// Only the right arm works; the left holds its handle where the machine rests.
        var single = false
        /// Arms' length is measured from the shoulders where the straightest keyframe puts them,
        /// not where they start: an overhead press shrugs them up at the top.
        var topShoulders = false
        /// How far the front end of a palms-in grip dips below the line of its lever arm, in
        /// degrees. The grip is fixed on the arm at this angle, so that the wrist stays near
        /// straight from the start of the press to the top.
        var dip = 0.0
        /// How far out from the chest the idle handle of a one-arm press rests (0 = in at the
        /// chest), as a share of the swing.
        var idle = 0.0
        /// A band on each lever arm, hooked to the frame's foot, adds to the weight.
        var banded = false
        /// How far the elbows' plane turns out past the keyframes' abduction; nil keeps the
        /// default (in for handles along the arms, out for handles across them).
        var flare: Double?
    }

    static let gripRadius = 0.016, stackHeight = 1.75
    /// The axle the arms turn on is this far from the shoulder joints across the line of the press.
    static let axleAcross = 0.85
    /// The height of a plate-loaded row's axle, how far in front of it each plate's peg is, and how
    /// far above level the peg is at arm's length, in degrees.
    static let lowAxle = 0.16, plateReach = 0.45, plateRest = 8.0

    let body: Body3D
    let setup: Setup
    let chair: MachineChair
    /// The lower back's curve in the clean loop of an overhead press.
    let curve: Double?
    let progress: PullProgress
    /// The keyframes give the left arm its own elbow ("elbowFlexL"): each lever arm then follows
    /// its own hand, so the arms can take turns.
    let apart: Bool
    /// The trunk's lean in the keyframes.
    let sway: Double
    /// How far each shoulder blade is forward with its elbow straight and with it bent.
    let blades: (long: Double, bent: Double)
    let grips: [String: HandGrip]
    /// The line of the press and the direction square to it, toward the axle.
    let along: V, across: V
    /// The axle's middle, the arms' length, and their swing with the elbows bent and straight.
    let pivot: V
    let radius: Double
    let swing: (near: Double, far: Double)
    let column: Double
    /// Where the weight stack stands.
    let stackY: Double
    let kinds: [PropKind] = [.machine]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard let setup = Self.setup(for: guide), let chair = MachineChair(body, lean: setup.lean) else { return nil }
        var square = setup.neutral ? (guide.familyID == "row" ? setup.dip > 0 ? 0.6 : 0.5 : 0) : 0.5
        // Overhead the forearms lean out to the wide handles.
        if guide.familyID == "overhead-press" { square = body.slant(FreeWeightPressStaging.wideSlant, from: square) }
        guard let r = body.grip("r", radius: Self.gripRadius, square: square), let l = body.grip("l", radius: Self.gripRadius, square: square),
              let first = guide.keyframes.first?.pose else { return nil }
        self.body = body
        self.setup = setup
        self.chair = chair
        curve = MachineChair.curve(guide)
        grips = ["r": r, "l": l]
        progress = PullProgress(guide.keyframes)
        sway = CableKit.sway(guide.keyframes)
        apart = guide.keyframes.contains { $0.pose.angles["elbowFlexL"] != nil }
        func elbow(_ k: Keyframe) -> Double { k.pose.angles["elbowFlex"] ?? 0 }
        blades = (guide.keyframes.min { elbow($0) < elbow($1) }?.pose.scapula?.protraction ?? 0,
                  guide.keyframes.max { elbow($0) < elbow($1) }?.pose.scapula?.protraction ?? 0)
        let rest = chair.rest
        let p = setup.pitch * .pi / 180
        let along = rest.out * cos(p) + rest.up * sin(p), across = (rest.up * cos(p) - rest.out * sin(p)) * (setup.plates ? -1 : 1)
        self.along = along
        self.across = across

        // The machine is set to the shoulders: the axle, and where the handles start and end.
        let seated = chair.sit(first)
        let shoulders = ["r", "l"].compactMap { seated.h["humerus.\($0)"] }
        guard shoulders.count == 2 else { return nil }
        var mid = (shoulders[0] + shoulders[1]) * 0.5
        mid.x = 0
        let wide = abs(shoulders[0].x - shoulders[1].x) / 2
        let off = setup.plates ? mid.z - Self.lowAxle : Self.axleAcross
        let pivot = mid + across * off + along * setup.axle
        self.pivot = pivot
        let start = mid + along * setup.near - across * (setup.plates ? -setup.drop : setup.drop)
        radius = (start - pivot).length
        func angle(_ at: V) -> Double { atan2((at - pivot).dot(along), -(at - pivot).dot(across)) }
        let near = angle(start)
        // Arms long: as far round as the hands reach with the elbows all but straight.
        let reach = body.reach("r", r, bend: max(8, progress.low))
        var top = mid
        if setup.topShoulders, let straight = guide.keyframes.min(by: { ($0.pose.angles["elbowFlex"] ?? 0) < ($1.pose.angles["elbowFlex"] ?? 0) }) {
            let high = chair.sit(straight.pose).h
            let ends = ["r", "l"].compactMap { high["humerus.\($0)"] }
            if ends.count == 2 { top = (ends[0] + ends[1]) * 0.5; top.x = 0 }
        }
        let lateral = setup.half - wide
        var lo = near, hi = near + .pi / 2
        for _ in 0..<30 {
            let a = (lo + hi) / 2
            let at = pivot + (along * sin(a) - across * cos(a)) * radius
            if (at - top).length * (at - top).length + lateral * lateral < reach * reach { lo = a } else { hi = a }
        }
        swing = (near, lo)

        // The frame: two uprights up to the axle, and the stack beyond them. They stand behind
        // the seat, or in front of a lifter who faces the machine to row, clear of the handles.
        var pieces = chair.pieces(top: setup.headRest ? 0.62 : 0.64, headRest: setup.headRest, back: !setup.pull)
        // A dip machine's arms come back to the hands from an axle in front of the knees.
        let front = setup.pull && setup.pitch < 45 || setup.pitch < -45
        let column: Double
        if front {
            let far = pivot + (along * sin(lo) - across * cos(lo)) * radius
            column = min(pivot.y, far.y - 0.22)
        } else {
            column = max(pivot.y, rest.behind(0.3, 0.2).y + 0.12)
        }
        self.column = column
        let side = front ? -1.0 : 1.0
        stackY = column + side * 0.38
        let armX = Self.armX(setup)
        for x in [-armX - 0.05, armX + 0.05] where setup.plates {
            // A bracket on the floor holds each end of the low axle.
            pieces.append(Plan.box(V(x, pivot.y, pivot.z / 2 + 0.02), (0.05, 0.1, pivot.z + 0.04), .metal))
            pieces.append(Plan.box(V(x, pivot.y, 0.02), (0.07, 0.5, 0.04), .metal))
        }
        for x in [-armX - 0.05, armX + 0.05] where !setup.plates {
            let top = V(x, column, max(pivot.z, 1.0) + 0.04)
            pieces.append(Plan.box(V(x, column, top.z / 2), (0.07, 0.07, top.z), .metal))
            pieces.append(Plan.box(V(x, column - side * 0.25, 0.02), (0.07, 1.0, 0.04), .metal))
            if abs(pivot.y - column) > 0.01 { pieces.append(Plan.rod(top - V(0, 0, 0.04), V(x, pivot.y, pivot.z), 0.03, .metal)) }
        }
        // On a plate-loaded row each lever has its own short axle on its bracket, and the floor bar
        // lies further back, so that the shins and the heels have room.
        let open = setup.plates && setup.pull && front
        for m in open ? [-1.0, 1.0] : [] {
            pieces.append(Plan.rod(pivot + V(m * (armX - 0.04), 0, 0), pivot + V(m * (armX + 0.05), 0, 0), 0.025, .metal))
        }
        if !open { pieces.append(Plan.rod(pivot - V(armX + 0.05, 0, 0), pivot + V(armX + 0.05, 0, 0), 0.025, .metal)) }
        let cross = open ? max(pivot.y, -0.25) : setup.plates ? pivot.y : column
        pieces.append(Plan.box(V(0, cross, 0.02), (2 * armX + 0.17, 0.07, 0.04), .metal))
        if setup.plates {
            pieces.append(Plan.box(V(0, pivot.y / 2, 0.02), (0.08, abs(pivot.y) + 0.1, 0.04), .metal))
        } else {
            pieces.append(Plan.box(V(0, stackY / 2, 0.02), (0.08, abs(stackY) + 0.2, 0.04), .metal))
            pieces += stackFrame(y: stackY, height: Self.stackHeight)
        }
        if front, setup.pull {
            // The chest pad, on a post that comes up between the knees.
            let pad = rest.hip + V(0, -(MachineFit.front + 0.035), 0.34)
            pieces.append(Plan.box(pad, (0.28, 0.07, 0.26), .pad))
            pieces.append(Plan.rod(pad + V(0, -0.035, -0.05), V(0, pad.y - 0.16, 0.04), 0.03, .metal))
        } else if setup.pull {
            // A roller over the thighs near the knees holds the lifter down, on a post
            // between them.
            let roller = rest.hip + V(0, -0.3, MachineFit.thighTop + 0.05)
            pieces.append(Plan.disc(roller, axis: V(1, 0, 0), radius: 0.05, thickness: 0.5, .pad))
            pieces.append(Plan.rod(roller, V(0, roller.y, rest.hip.z - MachineFit.seat - 0.05), 0.022, .metal))
        }
        fixed = pieces
    }

    /// The lever arms stand outside the hands when the handles lie across them.
    static func armX(_ setup: Setup) -> Double { setup.plates ? max(setup.half + 0.13, 0.39) : setup.neutral ? setup.half : setup.half + 0.1 }

    /// Which press the name describes, or nil for one this machine does not show honestly.
    static func setup(for guide: HowToGuide) -> Setup? {
        let words = MachineStagings.words(guide)
        var setup = Setup()
        switch guide.familyID {
        case "bench-press":
            // "hammer" names the plate-loaded make; "outdoor" the park version of the same seat;
            // "side" the one-arm press done one side at a time.
            guard words.isSuperset(of: ["chest", "press"]),
                  words.isSubset(of: ["lever", "machine", "chest", "press", "v", "2", "4", "stack", "seated", "plate", "loaded",
                                      "incline", "decline", "parallel", "one", "arm", "single", "hammer", "outdoor",
                                      "side", "inner", "banded"]) else { return nil }
            switch BenchStagings.base(guide.subtypeID) {
            // The handles at mid-chest at both ends: the press line tips down to make up for
            // the back pad's lean and the rise of the handles' arc.
            case "seated": (setup.pitch, setup.near, setup.drop) = (-20, 0.26, 0.13)
            case "seated-incline": (setup.lean, setup.pitch, setup.headRest) = (32, 6, true)
            case "seated-decline": (setup.lean, setup.pitch, setup.near, setup.drop) = (8, -42, 0.28, 0.12)
            default: return nil
            }
            // Palms facing in, the elbows stay about 35-45 deg from the sides.
            if words.contains("parallel") { (setup.neutral, setup.half, setup.flare) = (true, 0.25, 5) }
            // On the incline machine "hammer" is the grip: palms facing in.
            if words.contains("hammer"), setup.headRest { (setup.neutral, setup.half, setup.flare) = (true, 0.25, 5) }
            // An inner chest press brings the handles close in front of the breastbone.
            if words.contains("inner") { (setup.neutral, setup.half, setup.flare) = (true, 0.12, 5) }
            // Handles that stand on the arms: tipped so that the wrists stay near straight at both ends.
            if setup.neutral { setup.dip = 24 }
            setup.banded = words.contains("banded")
            // A one-arm chest press: the idle handle rests a little in front of the chest, so
            // its elbow stays clear of the back pad.
            setup.idle = 0.15
        case "overhead-press":
            guard guide.subtypeID == (guide.familyID == "overhead-press" ? "machine" : "seated"), words.contains("press"),
                  words.isSubset(of: ["lever", "military", "shoulder", "press", "v", "2", "3", "seated", "hammer", "grip", "one", "arm"])
            else { return nil }
            // Pressing straight up the line of the back pad: the axle is behind the shoulders.
            // Handles wide enough for the forearms to stand upright over the elbows.
            (setup.lean, setup.pitch, setup.near, setup.drop, setup.half) = (8, 84, 0.12, 0.12, 0.33)
            setup.topShoulders = true
            if words.contains("hammer") { (setup.neutral, setup.half, setup.dip) = (true, 0.26, 22) }
        case "row":
            guard ["seated-machine", "seated-machine-alternating", "seated"].contains(guide.subtypeID), words.contains("row"),
                  words.isSubset(of: ["lever", "seated", "row", "plate", "loaded", "v", "2", "3", "high", "low", "narrow",
                                      "grip", "pronated", "reverse", "one", "arm", "unilateral", "alternating", "machine",
                                      "lateral"]) else { return nil }
            // Facing the chest pad, the handles come back to the sides of the ribs, palms in.
            (setup.pull, setup.lean, setup.near, setup.drop, setup.axle) = (true, 0, 0.12, 0.2, 0.32)
            setup.chestPad = true
            setup.dip = words.contains("high") || words.contains("plate") ? 0 : 9
            setup.plates = words.isSuperset(of: ["plate", "loaded"]) && !words.contains("high")
            (setup.neutral, setup.half) = (true, words.contains("narrow") ? 0.19 : 0.25)
            if words.contains("pronated") { (setup.neutral, setup.half) = (false, 0.3) }
            if words.contains("reverse") { (setup.neutral, setup.under, setup.half) = (false, true, 0.24) }
            // A high row pulls down from above the head, a low row up from below the chest.
            if words.contains("high") { (setup.pitch, setup.near, setup.drop) = (40, 0.14, 0.1) }
            if words.contains("low") { (setup.pitch, setup.drop, setup.plateUp) = (-15, 0.22, 4) }
        default: return nil
        }
        setup.single = !words.isDisjoint(with: ["one", "single", "unilateral", "alternating"])
        return setup
    }

    /// How far round each lever arm has swung.
    struct ArmSwing: Sendable { var r, l: Double }

    /// The swing of both arms for a pose. An arm that does not work stays where the weight
    /// rests: in at the chest for a press, and out at arm's length for a pull.
    func swings(_ pose: JointPose) -> ArmSwing {
        func at(_ u: Double) -> Double { swing.far + (swing.near - swing.far) * u }
        let right = progress(pose)
        if apart {
            var left = pose
            left.angles["elbowFlex"] = pose.angles["elbowFlexL"] ?? pose.angles["elbowFlex"]
            return ArmSwing(r: at(right), l: at(progress(left)))
        }
        // Just short of arm's length: the shoulder goes back a little as the other arm pulls.
        return ArmSwing(r: at(right), l: setup.single ? at(setup.pull ? 0.15 : 1 - setup.idle) : at(right))
    }

    /// The swing of the arm of side `m` (1 right, -1 left).
    func own(_ m: Double, _ angle: ArmSwing) -> Double { m < 0 ? angle.l : angle.r }

    /// Where each hand's handle is when the arms have swung to `angle`, and the way the grip runs.
    func handle(_ m: Double, _ angle: Double) -> (at: V, grip: V) {
        let arm = along * sin(angle) - across * cos(angle)
        let at = pivot + arm * radius + V(-m * setup.half, 0, 0)
        guard setup.neutral else { return (at, V(setup.under ? m : -m, 0, 0)) }
        // The other way across the arm's swing, which is the way the arm goes as it rises.
        let rise = along * cos(angle) + across * sin(angle), dip = setup.dip * .pi / 180
        return (at, (arm * cos(dip) - rise * sin(dip)) * (setup.plates ? -1 : 1))
    }

    /// The direction from the axle to a plate's peg with the arm swung to `angle`: fixed to the
    /// arm, in front of the axle, so the plate rises as the handle comes in.
    func plateArm(_ angle: Double) -> V {
        let a = swing.far - angle + (Self.plateRest + setup.plateUp) * .pi / 180
        return V(0, -cos(a), sin(a))
    }

    /// The posed body, and how far the arms have swung.
    func solve(_ pose: JointPose) -> (frame: BodyFrame, angle: ArmSwing) {
        var pose = pose
        var angle = swings(pose)
        let work = angle
        if apart {
            // Each shoulder blade goes forward and back with its own arm.
            func blade(_ a: Double) -> Double {
                blades.long + (blades.bent - blades.long) * (a - swing.far) / (swing.near - swing.far)
            }
            pose.scapula?.protraction = blade(angle.r)
            pose.angles["scapProtractionL"] = blade(angle.l)
        } else if setup.chestPad && setup.single {
            pose.angles["scapProtractionL"] = blades.long
        }
        // A row whose chest comes off its pad leans the trunk back from the hips.
        let back = setup.chestPad ? (pose.angles["trunk"] ?? 0) - sway : 0
        var (g, h, root) = setup.chestPad ? chair.sit(pose, forward: back < -1 ? back : 0)
            : chair.sit(pose, arch: (curve ?? -.infinity) - (pose.angles["lumbar"] ?? 0))
        let thorax = g["thorax"] ?? .identity
        if setup.chestPad && setup.single, let grip = grips["l"], let shoulder = h["humerus.l"] {
            // The waiting hand stays on its handle: when the shoulder goes back, the long arm
            // takes the lever with it.
            let long = body.reach("l", grip, bend: 4)
            var lo = swing.near, hi = swing.near + .pi / 2
            for _ in 0..<30 {
                let a = (lo + hi) / 2
                if (handle(-1, a).at - shoulder).length < long { lo = a } else { hi = a }
            }
            let waits = apart ? max(0, 1 - (work.l - swing.far) / (swing.near - swing.far) * 5) : 1
            angle.l = min(work.l, lo) * (1 - waits) + lo * waits
        }
        // At arms' length, shoulders that go forward (a mistake) take the handles further on their arc: the
        // elbows stay straight.
        if !setup.pull, !apart, !setup.single, abs(angle.r - swing.far) < 1e-6, let grip = grips["r"], let shoulder = h["humerus.r"],
           (handle(1, angle.r).at - shoulder).length < body.reach("r", grip, bend: 12) {
            let long = body.reach("r", grip, bend: 4)
            for k in 1...80 {
                let a = swing.far - Double(k) * 0.005 * (swing.near > swing.far ? 1 : -1)
                angle = ArmSwing(r: a, l: a)
                if (handle(1, a).at - shoulder).length >= long { break }
            }
        }
        // Elbows out as far as the keyframes flare them: under the hands for an overhead
        // press, behind them for a chest press.
        let flare = min(85, max(15, (pose.angles["shoulderAbd"] ?? 40) + (setup.flare ?? (setup.neutral ? -15 : 10)))) * .pi / 180
        for (s, m) in [("r", 1.0), ("l", -1.0)] {
            guard let grip = grips[s] else { continue }
            let handle = handle(m, own(m, angle))
            // A row's elbows go back past the ribs.
            let behind = setup.pull && setup.pitch < 45 || setup.pitch < -45 ? 0.9 : setup.pitch > 45 ? 0.1 : 0.25
            let pole = thorax * V(-m * sin(flare), behind, -cos(flare))
            body.hold(s, grip, at: handle.at, across: handle.grip, pole: pole, &g, h)
        }
        h = body.place(g, root: root)
        return (body.made(g, h, floor: 0), angle)
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        let (frame, angle) = solve(pose)
        var p: [PropPiece] = []
        let armX = Self.armX(setup)
        for m in [-1.0, 1.0] {
            let handle = handle(m, own(m, angle))
            let hinge = pivot + V(-m * armX, 0, 0)
            if setup.plates {
                // The arm comes up outside the leg and the hand; a short bar runs in to the grip.
                let up = (handle.at + V(-m * (armX - setup.half), 0, 0) - hinge).unit
                let low = setup.neutral ? handle.at - up * 0.07 : handle.at, end = V(-m * armX, low.y, low.z)
                p.append(Plan.rod(hinge, end, 0.022, .metal))
                p.append(Plan.ball(end, 0.022, .metal))
                p.append(Plan.rod(end, low, 0.014, .metal))
                p.append(setup.neutral ? Plan.rod(low, handle.at + up * 0.07, Self.gripRadius, .dark)
                    : Plan.rod(handle.at - V(0.07, 0, 0), handle.at + V(0.07, 0, 0), Self.gripRadius, .dark))
            } else if setup.neutral {
                // The arm ends in the grip itself.
                let arm = setup.dip == 0 ? (handle.at - hinge).unit : handle.grip
                p.append(Plan.rod(hinge, handle.at - arm * 0.07, 0.02, .metal))
                p.append(Plan.rod(handle.at - arm * 0.07, handle.at + arm * 0.07, Self.gripRadius, .dark))
            } else {
                // The arm comes down outside the hand, and the grip stands in from its end.
                let end = handle.at + V(-m * 0.1, 0, 0)
                p.append(Plan.rod(hinge, end, 0.02, .metal))
                p.append(Plan.ball(end, 0.02, .metal))
                p.append(Plan.rod(end, handle.at + V(m * 0.07, 0, 0), Self.gripRadius, .dark))
            }
        }
        if setup.plates {
            for m in [-1.0, 1.0] {
                let hinge = pivot + V(-m * armX, 0, 0)
                let peg = hinge + plateArm(own(m, angle)) * Self.plateReach
                p.append(Plan.rod(hinge, peg, 0.02, .metal))
                p.append(Plan.rod(peg, peg + V(-m * 0.16, 0, 0), 0.02, .metal))
                p.append(Plan.disc(peg + V(-m * 0.11, 0, 0), axis: V(1, 0, 0), radius: 0.17, thickness: 0.05, .plate))
            }
            return (frame, p)
        }
        if setup.banded {
            // Each band runs from the middle of its lever arm down to the frame's foot.
            for m in [-1.0, 1.0] {
                let handle = handle(m, own(m, angle))
                // It hangs on the outside of the arm, clear of an elbow that comes up.
                let on = mix(pivot + V(-m * (armX + 0.03), 0, 0), handle.at + V(-m * 0.13, 0, 0), 0.4)
                p.append(Plan.rod(on, V(-m * (armX + 0.05), column, 0.05), 0.008, .accent))
            }
        }
        // The plates the arms lift.
        // They rest while a press is at the chest, and while a pull is at arm's length.
        let rest = setup.pull ? swing.far : swing.near
        let travel = radius * max(abs(angle.r - rest), apart ? abs(angle.l - rest) : 0) * 0.6
        p += liftedPlates(y: stackY, height: Self.stackHeight, travel: travel)
        return (frame, p)
    }
}

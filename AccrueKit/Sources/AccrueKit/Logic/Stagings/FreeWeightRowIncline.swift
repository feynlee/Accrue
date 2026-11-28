import Foundation

// MARK: - Chest-supported bar and lever rows

/// A row with the chest on an incline bench, the feet on the floor behind it, and both hands on
/// one bar: a barbell, a Smith bar on its rails, or the handles of a plate-loaded lever (the
/// lying T-bar row). The pad ends below the shoulders, so the arms hang straight down from the
/// shoulders at the reach, in front of its top end. The pull brings the bar up and back until
/// it meets the underside of the pad below the lower ribs, the elbows as far past the trunk as
/// the pad lets them go.
///
/// - Barbell: the bar goes straight from the hang to the pad.
/// - Smith: the rails stand where the bar meets the pad, so the bar goes straight up them; at
///   the reach the straight arms slant back a little toward the rails.
/// - Lever: the handles are on a rigid lever that turns on an axle low behind the bench (under
///   the thighs). The hands keep the lever's length from the axle the whole way: the bar comes
///   up on the arc about the axle. Plates sit on pegs out to each side, and in the banded row a
///   band runs from each end of the handle bar down to the floor.
struct InclineRowStaging: BodyStaging {
    typealias V = Body3D.V
    typealias M = Body3D.M
    typealias Plan = PropPlan

    enum Load: Sendable, Equatable { case barbell, smith, lever }

    /// How far the lever's handles stand off its beam, away from the pad.
    static let stem = 0.12
    /// The lever's axle height.
    static let axleHeight = 0.12
    /// Half the Smith machine's rail spacing.
    static let smithRail = 0.62

    let body: Body3D
    let posture: PostureStaging
    let load: Load
    let palmsUp: Bool
    let neutral: Bool
    let banded: Bool
    let half: Double
    let grips: [String: HandGrip]
    let progress: PullProgress
    /// Where the bar touches the pad at the top, in the pad's frame: down the pad from the hip
    /// joint, and the depth of the pad's outer face plus the bar.
    let contactAlong: Double
    let contactDepth: Double
    let along: V, out: V
    /// The lever's axle and the handles' distance from it; the Smith rails' line.
    let pivot: V
    let radius: Double
    let kinds: [PropKind]
    let fixed: [PropPiece]

    init?(_ guide: HowToGuide, _ body: Body3D) {
        guard guide.subtypeID == "chest-supported" else { return nil }
        let words = LegLoad.words(guide)
        let load: Load
        switch guide.equipment {
        case "barbell":
            guard words.isSubset(of: ["barbell", "incline", "row", "reverse", "grip", "bench", "bent", "over", "chest",
                                      "supported"]) else { return nil }
            load = .barbell
        case "smith-machine":
            guard words.isSubset(of: ["smith", "bent", "over", "row", "chest", "supported"]) else { return nil }
            load = .smith
        case "machine":
            guard words.contains("lever"),
                  words.isSubset(of: ["lever", "incline", "prone", "row", "neutral", "grip", "lying", "t", "bar", "bent",
                                      "over", "with", "chest", "support", "wide", "banded"]) else { return nil }
            load = .lever
        default: return nil
        }
        self.load = load
        palmsUp = words.contains("reverse")
        neutral = load == .lever && (words.contains("neutral") || words.contains("t"))
        banded = words.contains("banded")
        half = load == .lever ? (neutral ? 0.2 : words.contains("wide") ? 0.33 : 0.25)
            : palmsUp ? 0.2 : words.contains("wide") ? 0.36 : 0.25
        let radius = load == .lever ? 0.016 : LegWeights.barRadius
        let lean = min(60, max(45, guide.keyframes.first?.pose.angles["trunk"] ?? 50))
        var pad = guide
        pad.equipment = nil
        guard let posture = PostureStaging(pad, body, .prone(lean: lean)),
              let first = guide.keyframes.first?.pose,
              let r = body.grip("r", radius: radius, square: palmsUp ? 0.3 : 0.5),
              let l = body.grip("l", radius: radius, square: palmsUp ? 0.3 : 0.5) else { return nil }
        self.body = body
        self.posture = posture
        grips = ["r": r, "l": l]
        progress = PullProgress(guide.keyframes)
        let t = lean * .pi / 180
        along = V(0, -sin(t), cos(t))
        out = V(0, -cos(t), -sin(t))
        // The bar meets the outer face of the pad in front of the bottom of the rib cage.
        let (_, h, _) = posture.settle(first)
        let joint = V(0, 0, PostureStaging.proneHip)
        let ribs = h["thorax"] ?? joint
        contactAlong = (ribs - joint).dot(along)
        contactDepth = MachineFit.front + PostureStaging.padThick + radius + 0.012
        var kinds: [PropKind] = [.bench]
        var p = posture.fixed
        let top = joint + along * contactAlong + out * contactDepth
        switch load {
        case .barbell:
            kinds.append(.barbell)
            pivot = top
            self.radius = 0
        case .smith:
            kinds.append(.smith)
            pivot = top
            self.radius = 0
            p += MachineSmithStaging.rails(x: Self.smithRail, y: top.y)
        case .lever:
            kinds.append(.machine)
            // The axle low behind, the same distance from the hang and from the top.
            let low = Self.hang(body, h, grip: r, half: half)
            let z = Self.axleHeight
            // |P - low| = |P - top| with P = (0, y, z): linear in y.
            let dy = top.y - low.y
            let y = abs(dy) < 1e-6 ? top.y + 0.8
                : ((top.y * top.y - low.y * low.y) + (top.z - z) * (top.z - z) - (low.z - z) * (low.z - z)) / (2 * dy)
            pivot = V(0, y, z)
            self.radius = (top - pivot).length
            for x in [-0.12, 0.12] {
                p.append(Plan.box(V(x, y, (z + 0.04) / 2), (0.06, 0.08, z + 0.04), .metal))
            }
            p.append(Plan.rod(V(-0.15, y, z), V(0.15, y, z), 0.025, .metal))
            p.append(Plan.box(V(0, y, 0.02), (0.4, 0.12, 0.04), .metal))
        }
        self.kinds = kinds
        fixed = p
    }

    /// The bar's middle hanging on straight arms under the middle of the shoulders.
    static func hang(_ body: Body3D, _ h: [String: V], grip: HandGrip, half: Double) -> V {
        let mid = ((h["humerus.r"] ?? V(0, 0, 0)) + (h["humerus.l"] ?? V(0, 0, 0))) * 0.5
        return V(0, mid.y, mid.z - LyingRowStaging.need(body, grip, half: half))
    }

    /// Where the bar's middle is, `u` of the way through the pull.
    func bar(_ h: [String: V], _ u: Double) -> V {
        guard let grip = grips["r"] else { return pivot }
        let joint = V(0, 0, PostureStaging.proneHip)
        let top = joint + along * contactAlong + out * contactDepth
        switch load {
        case .barbell:
            return mix(Self.hang(body, h, grip: grip, half: half), top, u)
        case .smith:
            // Straight arms down to the rails' line, then up it.
            let mid = ((h["humerus.r"] ?? V(0, 0, 0)) + (h["humerus.l"] ?? V(0, 0, 0))) * 0.5
            let lateral = half - abs(mid.x - (h["humerus.r"]?.x ?? 0))
            let arm = body.reach("r", grip, bend: 3)
            let dy = top.y - mid.y
            let down = max(0.05, arm * arm - lateral * lateral - dy * dy).squareRoot()
            let bottom = V(0, top.y, mid.z - down)
            return mix(bottom, top, u)
        case .lever:
            // On the arc about the axle, at the height the straight line would give.
            let target = mix(Self.hang(body, h, grip: grip, half: half), top, u)
            let dz = target.z - pivot.z
            return V(0, pivot.y - max(0.0025, radius * radius - dz * dz).squareRoot(), target.z)
        }
    }

    func frame(_ pose: JointPose) -> (body: BodyFrame, props: [PropPiece]) {
        var (g, h, root) = posture.settle(pose)
        let thorax = g["thorax"] ?? .identity
        let c = bar(h, progress(pose))
        var p: [PropPiece] = []
        for (s, m) in FreeWeightLifter.sides {
            guard let grip = grips[s] else { continue }
            let at = c + V(-m * half, 0, 0)
            let across = neutral ? V(0, 1, 0) : V(palmsUp ? m : -m, 0, 0)
            body.hold(s, grip, at: at, across: across, pole: thorax * V(-m * (palmsUp || neutral ? 0.3 : 0.8), 1, 0), &g, h)
        }
        h = body.place(g, root: root)
        switch load {
        case .barbell:
            p += LegWeights.barbell(c)
        case .smith:
            p.append(Plan.rod(c - V(1.0, 0, 0), c + V(1.0, 0, 0), LegWeights.barRadius, .metal))
            for m in [-1.0, 1.0] {
                p.append(Plan.box(c + V(m * Self.smithRail, 0, 0), (0.08, 0.06, 0.1), .metal))
                p.append(Plan.disc(c + V(m * (Self.smithRail + 0.18), 0, 0), axis: V(1, 0, 0), radius: 0.2, thickness: 0.05, .plate))
            }
        case .lever:
            // The handles, the stem down to the beam, and the beam to the axle: one rigid piece.
            let dir = (c - pivot).unit
            var away = V(0, -dir.z, dir.y)
            if away.z > 0 { away = away * -1 }
            let foot = c + away * Self.stem
            if neutral {
                for (_, m) in FreeWeightLifter.sides {
                    let at = c + V(-m * half, 0, 0)
                    p.append(Plan.rod(at - V(0, 0.07, 0), at + V(0, 0.07, 0), 0.016, .dark))
                }
                p.append(Plan.rod(c - V(half, 0, 0), c + V(half, 0, 0), 0.016, .metal))
            } else {
                p.append(Plan.rod(c - V(half + 0.08, 0, 0), c + V(half + 0.08, 0, 0), 0.016, .dark))
            }
            p.append(Plan.rod(c, foot, 0.02, .metal))
            p.append(Plan.rod(pivot, foot, 0.03, .metal))
            // A horn out to each side under the handles, past the hands, with a plate on it.
            let reachOut = half + 0.2
            p.append(Plan.rod(foot - V(reachOut + 0.05, 0, 0), foot + V(reachOut + 0.05, 0, 0), 0.02, .metal))
            for m in [-1.0, 1.0] {
                p.append(Plan.disc(foot + V(m * reachOut, 0, 0), axis: V(1, 0, 0), radius: 0.13, thickness: 0.05, .plate))
            }
            if banded {
                // A band from each end of the handle bar straight down to a peg on the floor.
                for m in [-1.0, 1.0] {
                    let end = c + V(m * (half + 0.04), 0, 0)
                    p.append(Plan.rod(end, V(end.x, end.y, 0.03), 0.008, .accent))
                    p.append(Plan.box(V(end.x, end.y, 0.015), (0.06, 0.06, 0.03), .metal))
                }
            }
        }
        return (body.made(g, h, floor: 0), p)
    }
}

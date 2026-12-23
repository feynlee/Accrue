import Foundation

// MARK: - Hands on fixed holds

/// Places a posed body on fixed holds: each working hand at its hold with the elbow bend its
/// keyframe asks for, the body's weight straight under (or over) the holds, and the body kept
/// out of the equipment. The keyframe gives the body's shape; this gives only where it is.
enum HoldFit {
    typealias V = Body3D.V
    typealias M = Body3D.M

    /// One hand on a hold: the hold's centre under the palm, and the line the hold runs along
    /// under the hand, from thumb side to little finger.
    struct Hold: Sendable {
        var side: String
        var at: V
        var across: V
    }

    /// A piece of equipment the body must stay out of, as a round rod.
    struct Rod: Sendable {
        var a: V, b: V, radius: Double
    }

    /// The pelvis position (the root) that best meets every equation, by damped least squares
    /// from `start`. Each equation is a residual of the root, zero when met.
    static func solve(_ start: V, _ equations: [(V) -> Double]) -> V {
        guard !equations.isEmpty else { return start }
        var x = start
        var lambda = 1e-3
        func cost(_ p: V) -> Double { equations.reduce(0) { $0 + $1(p) * $1(p) } }
        var c = cost(x)
        let e = 1e-5
        for _ in 0..<60 where c > 1e-14 {
            let r = equations.map { $0(x) }
            let jac = equations.map { f in
                V((f(x + V(e, 0, 0)) - f(x - V(e, 0, 0))) / (2 * e),
                  (f(x + V(0, e, 0)) - f(x - V(0, e, 0))) / (2 * e),
                  (f(x + V(0, 0, e)) - f(x - V(0, 0, e))) / (2 * e))
            }
            // Normal equations (JᵀJ + λ·diag) d = −Jᵀr, as three rows.
            var a0 = V(0, 0, 0), a1 = V(0, 0, 0), a2 = V(0, 0, 0), b = V(0, 0, 0)
            for (j, ri) in zip(jac, r) {
                a0 = a0 + j * j.x
                a1 = a1 + j * j.y
                a2 = a2 + j * j.z
                b = b - j * ri
            }
            var improved = false
            for _ in 0..<8 {
                let r0 = a0 + V(lambda * (a0.x + 1e-9), 0, 0)
                let r1 = a1 + V(0, lambda * (a1.y + 1e-9), 0)
                let r2 = a2 + V(0, 0, lambda * (a2.z + 1e-9))
                let det = r0.dot(r1.cross(r2))
                guard abs(det) > 1e-18 else { lambda *= 10; continue }
                let d = (r1.cross(r2) * b.x + r2.cross(r0) * b.y + r0.cross(r1) * b.z) * (1 / det)
                let next = x + d
                let cn = cost(next)
                if cn < c {
                    x = next
                    c = cn
                    lambda = max(1e-9, lambda * 0.3)
                    improved = true
                    break
                }
                lambda *= 10
            }
            if !improved { break }
        }
        return x
    }

    /// The three unknowns `u` that best meet `count` residuals, by damped least squares.
    static func solve(_ start: V, count: Int, _ f: (V) -> [Double]) -> V {
        var x = start
        var lambda = 1e-3
        func cost(_ r: [Double]) -> Double { r.reduce(0) { $0 + $1 * $1 } }
        var r = f(x)
        var c = cost(r)
        let e = 1e-5
        for _ in 0..<60 where c > 1e-14 {
            let fx = f(x + V(e, 0, 0)), fy = f(x + V(0, e, 0)), fz = f(x + V(0, 0, e))
            let jac: [V] = (0..<r.count).map { (i: Int) -> V in
                let dx: Double = fx[i] - r[i], dy: Double = fy[i] - r[i], dz: Double = fz[i] - r[i]
                return V(dx / e, dy / e, dz / e)
            }
            var a0 = V(0, 0, 0), a1 = V(0, 0, 0), a2 = V(0, 0, 0), b = V(0, 0, 0)
            for (j, ri) in zip(jac, r) {
                a0 = a0 + j * j.x
                a1 = a1 + j * j.y
                a2 = a2 + j * j.z
                b = b - j * ri
            }
            var improved = false
            for _ in 0..<8 {
                let r0 = a0 + V(lambda * (a0.x + 1e-9), 0, 0)
                let r1 = a1 + V(0, lambda * (a1.y + 1e-9), 0)
                let r2 = a2 + V(0, 0, lambda * (a2.z + 1e-9))
                let det = r0.dot(r1.cross(r2))
                guard abs(det) > 1e-18 else { lambda *= 10; continue }
                let d = (r1.cross(r2) * b.x + r2.cross(r0) * b.y + r0.cross(r1) * b.z) * (1 / det)
                let rn = f(x + d)
                let cn = cost(rn)
                if cn < c {
                    x = x + d
                    r = rn
                    c = cn
                    lambda = max(1e-9, lambda * 0.3)
                    improved = true
                    break
                }
                lambda *= 10
            }
            if !improved { break }
        }
        return x
    }

    /// How deep the body's bulk goes into the rods, at most (metres; 0 or less when clear).
    static func depth(_ rods: [Rod], in bulk: [BulkRod], clear: Double) -> Double {
        var worst = -1.0
        for rod in rods {
            for b in bulk {
                let (s, t) = Body3D.nearest(rod.a, rod.b, b.a, b.b)
                let p = rod.a + (rod.b - rod.a) * s, q = b.a + (b.b - b.a) * t
                let room = rod.radius + b.ra + (b.rb - b.ra) * t + clear
                worst = max(worst, room - (p - q).length)
            }
        }
        return worst
    }

    /// The body posed by `pose` and placed so the working hands reach `holds`.
    /// - `bends`: the elbow bend each working side should end with, degrees.
    /// - `balance`: the horizontal ways in which the body's weight sits straight under (or over)
    ///   the middle of the holds.
    /// - `away`: the way the body moves when it is in `rods`; the balance along it then gives way.
    /// - `loose`: sides whose arm may bend more than its keyframe asks (a straight arm that only
    ///   helps, as in an archer pull), so the other arm sets the height.
    /// - `centre`: where the weight goes, if not under the middle of the holds.
    /// - `face`: what the face must stay out of (the rods, and the working fist), if not `rods`.
    /// - `give`: how far the body may move out of the rods, metres.
    /// - `chin`: a height the chin must reach at the top: the working elbows bend further (up to
    ///   `deepest`) until it is there.
    /// Returns the root (before the arms are fitted).
    static func place(_ body: Body3D, _ g: [String: M], holds: [Hold], grips: [String: HandGrip],
                      bends: [String: Double], balance: [V], rods: [Rod], away: V,
                      loose: Set<String> = [], centre: V? = nil, hanging: Bool = false,
                      face: [Rod]? = nil, chin: Chin? = nil, give: Double = 0.12) -> V {
        let rel = body.place(g, root: V(0, 0, 0))
        // The weight without the arms; each working arm adds a twentieth halfway to its hold.
        let w = body.balance(g, rel)
        let centre = centre ?? (holds.isEmpty ? V(0, 0, 0)
            : holds.reduce(V(0, 0, 0)) { $0 + $1.at } * (1 / Double(holds.count)))
        // A start that puts each hand of the keyframe on its hold.
        var guess = V(0, 0, 0)
        var n = 0.0
        for hold in holds {
            guard let posed = PropPlan.grip(g, rel, hold.side)?.point else { continue }
            guess = guess + (hold.at - posed)
            n += 1
        }
        guess = n > 0 ? guess * (1 / n) : V(0, 0, 0)
        // A body that hangs starts with the shoulders well under the holds, so the fit finds
        // the hanging solution, not the one over the bar.
        var under: [(V) -> Double] = []
        if hanging {
            // Only the holds that carry the body: a helping hand well below the others (a
            // towel) does not.
            let highest = holds.map(\.at.z).max() ?? 0
            for hold in holds where hold.at.z > highest - 0.1 {
                guard let shoulder = rel["humerus.\(hold.side)"] else { continue }
                guess.z = min(guess.z, hold.at.z - 0.3 - shoulder.z)
                under.append { r in max(0, shoulder.z + r.z - hold.at.z) * 3 }
            }
        }

        func reach(_ hold: Hold, _ bends: [String: Double]) -> ((V) -> Double)? {
            guard let shoulder = rel["humerus.\(hold.side)"], let grip = grips[hold.side] else { return nil }
            let d = body.reach(hold.side, grip, bend: bends[hold.side] ?? 0)
            // A loose arm only must not be too short: it bends as far as the others need.
            if loose.contains(hold.side) { return { r in max(0, (shoulder + r - hold.at).length - d) } }
            return { r in (shoulder + r - hold.at).length - d }
        }
        func weight(_ r: V) -> V {
            var sum = (w + r) * 0.9, mass = 0.9
            for hold in holds {
                guard let shoulder = rel["humerus.\(hold.side)"] else { continue }
                sum = sum + mix(shoulder + r, hold.at, 0.5) * 0.05
                mass += 0.05
            }
            return sum * (1 / mass)
        }
        func balancing(except: V?) -> [(V) -> Double] {
            balance.filter { except == nil || abs($0.unit.dot(except!.unit)) < 0.5 }
                .map { dir in { r in (weight(r) - centre).dot(dir.unit) } }
        }
        let face = face ?? rods
        func fit(_ bends: [String: Double]) -> V {
            let reaches = holds.compactMap { reach($0, bends) } + under
            var root = solve(guess, reaches + balancing(except: nil))
            guard !rods.isEmpty || !face.isEmpty else { return root }
            var held: Double?
            // The body gives way by `give` at most.
            let limit = root.dot(away.unit) + give
            for _ in 0..<16 {
                let h = body.place(g, root: root)
                let deep = max(depth(rods, in: body.bulk(g, h, walls: false), clear: 0.004),
                               faceDepth(face, g, h, clear: 0.012))
                if deep <= 0 { break }
                let at = root.dot(away.unit) + deep + 0.002
                held = min(limit, max(held ?? at, at))
                let hold = held!
                root = solve(root, reaches + balancing(except: away) + [{ r in (r.dot(away.unit) - hold) * 3 }])
            }
            return root
        }
        let root = fit(bends)
        guard let chin, chin.share > 0 else { return root }
        func height(_ r: V) -> Double { Self.chin(g, body.place(g, root: r))?.z ?? 0 }
        let natural = height(root)
        guard natural < chin.want else { return root }
        let target = natural + (chin.want - natural) * chin.share
        // Bend the working elbows further, as little as reaches the target.
        let working = holds.map(\.side).filter { !loose.contains($0) }
        func bent(_ k: Double) -> [String: Double] {
            var b = bends
            for s in working { let b0 = bends[s] ?? 0; b[s] = b0 + max(0, chin.deepest - b0) * k }
            return b
        }
        let full = fit(bent(1))
        if height(full) <= target { return full }
        var lo = 0.0, hi = 1.0, best = full
        for _ in 0..<10 {
            let k = (lo + hi) / 2
            let r = fit(bent(k))
            if height(r) >= target { hi = k; best = r } else { lo = k }
        }
        return best
    }

    /// Where the chin comes up to at the top of a pull.
    struct Chin: Sendable {
        /// The height the chin should reach (the top of the bar and a little over).
        var want: Double
        /// How far into the top the posture is: 0 below it, 1 at it.
        var share: Double
        /// The most the working elbows may bend, degrees.
        var deepest = PullUpStaging.deepest

        /// The chin over the bar at `top` (the bar's top) by `over`, for a posture whose working
        /// elbows bend `bend` in a pull that ends at `end`: it comes in over the last 40 degrees.
        init(top: Double, over: Double = 0.03, bend: Double, end: Double) {
            want = top + over
            // Only a pull that reaches the top (its keyframes bend the elbows 90 or more).
            let u = end < 90 ? 0 : min(1, max(0, (bend - (end - 40)) / 40))
            share = u * u * (3 - 2 * u)
        }
    }

    /// The chin: in front of and a little above the base of the neck, in the head's own axes.
    static func chin(_ g: [String: M], _ h: [String: V]) -> V? {
        guard let neck = h["neck"] else { return nil }
        return neck + (g["head"] ?? g["thorax"] ?? .identity) * V(0, -0.114, 0.03)
    }

    /// How deep the rods go into the face, from the chin to the brow, at most (metres; 0 or
    /// less when clear by `clear`).
    static func faceDepth(_ rods: [Rod], _ g: [String: M], _ h: [String: V], clear: Double) -> Double {
        guard !rods.isEmpty, let neck = h["neck"] else { return -1 }
        let turn = g["head"] ?? g["thorax"] ?? .identity
        var worst = -1.0
        for (forward, up) in PullUpStaging.face {
            let p = neck + turn * V(0, -forward, up)
            for rod in rods {
                let ab = rod.b - rod.a
                let t = min(1, max(0, (p - rod.a).dot(ab) / max(1e-12, ab.dot(ab))))
                worst = max(worst, rod.radius + clear - (p - (rod.a + ab * t)).length)
            }
        }
        return worst
    }

    /// The fist round a hold, as a rod the face must stay out of.
    static func fist(_ hold: Hold) -> Rod {
        Rod(a: hold.at - hold.across.unit * 0.05 + V(0, 0, 0.015),
            b: hold.at + hold.across.unit * 0.05 + V(0, 0, 0.015), radius: 0.045)
    }

    /// The elbow's way for a hand on a hold: the keyframe's own elbow, square to the line
    /// from the shoulder to the hold; `fallback` when the arm is straight.
    static func pole(_ s: String, _ h: [String: V], hold: V, fallback: V) -> V {
        guard let shoulder = h["humerus.\(s)"], let elbow = h["ulna.\(s)"] else { return fallback }
        let line = (hold - shoulder).unit
        var off = elbow - shoulder
        off = off - line * off.dot(line)
        return off.length > 0.03 ? off.unit + fallback.unit * 0.3 : fallback
    }
}

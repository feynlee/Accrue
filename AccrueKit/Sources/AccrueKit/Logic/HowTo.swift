import Foundation

/// One screen of the step-by-step how-to.
public struct HowToStep: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable { case setup, phase, mistakes }

    public var id: Int
    public var kind: Kind
    /// "SET UP", "LOWER", "CHECK YOUR FORM".
    public var kicker: String
    public var title: String
    public var body: String
    public var breath: String?
    public var cues: [Cue]
    public var mistakes: [Mistake]
    /// The part of the loop the demo plays on this step; a single point holds that pose.
    public var window: ClosedRange<Double>
    /// What to check in this step's posture, and its references.
    public var check: String? = nil
    public var checkRefs: [String] = []
}

/// Everything the how-to shows for one exercise: its family's steps with the subtype's motion.
public struct HowToGuide: Hashable, Sendable {
    public var name: String
    /// The exercise's catalog id.
    public var exerciseID: String = ""
    /// The exercise's catalog name in lower case ("cable bar lateral pulldown"), its own
    /// equipment, its family, subtype and the family's camera views ("side", "front", ...).
    public var exerciseName: String = ""
    public var equipment: String?
    public var familyID: String = ""
    public var subtypeID: String?
    public var familyEquipment: [String] = []
    public var views: [String] = []
    public var keyframes: [Keyframe]
    public var seconds: Double
    public var loop: String
    public var contacts: [String]
    public var muscles: MuscleSet
    /// "anatomy" or "skin" (cardio and general moves show no muscles).
    public var bodyModel: String
    public var steps: [HowToStep]

    /// Recommended ways to do it differently, each with a note (Variation).
    public var variations: [Variation] = []
    /// The variation the guide shows, if any.
    public var variationID: String?
    /// The exercise's demo is not verified yet: show no demo (Exercise.demoPending).
    public var demoPending = false
    /// The keyframes give each arm a rep of its own, the right arm first (`armsInTurn`).
    public internal(set) var takesTurns = false

    /// The same guide done as one of its variations: its postures, and the words its
    /// staging reads added to the exercise name.
    public func with(variation id: String?) -> HowToGuide {
        guard let id, let v = variations.first(where: { $0.id == id }) else {
            var g = self
            g.variationID = nil
            return g
        }
        var g = self
        g.variationID = id
        if let keys = v.keyframes, !keys.isEmpty {
            g.keyframes = keys.sorted { $0.t < $1.t }
            if !FreeWeightArmsStaging.together(g.keyframes) { g.takesTurns = false }
        }
        if let muscles = v.muscles { g.muscles = muscles }
        if let stage = v.stage, !stage.isEmpty { g.exerciseName += " " + stage }
        return g.armsInTurn()
    }

    /// An "alternating" exercise whose keyframes move both arms as one, with the loop changed to a
    /// full rep of the right arm and then a full rep of the left. The arm that waits stays where the
    /// rep starts. The postures are in the keyframes themselves, so every player shows both arms at
    /// work: the held postures, the quick moves and the smooth loop. The loop takes twice as long.
    /// Other guides, and keyframes that already give the left arm its own angles, do not change.
    func armsInTurn() -> HowToGuide {
        guard FreeWeightArmsStaging.takesTurns(self) else { return self }
        var g = self
        g.keyframes = FreeWeightArmsStaging.inTurn(keyframes)
        if !takesTurns { g.seconds *= 2 }
        g.takesTurns = true
        let hold = g.middleHold
        // Each step shows the right arm: its window moves to the first half of the loop.
        if !takesTurns {
            for i in g.steps.indices {
                let w = g.steps[i].window
                g.steps[i].window = g.steps[i].kind == .mistakes ? hold...hold : w.lowerBound / 2...w.upperBound / 2
            }
        }
        return g
    }

    /// The family motion's middle keyframe, where most mistakes show. (The how-to's mistakes
    /// step shows them in the middle posture's hold instead, `middleHold`.)
    public var faultT: Double {
        // With the arms in turn, the working position of the right arm: the middle of the first half.
        let keys = takesTurns ? keyframes.filter { $0.t <= 0.5 } : keyframes
        return keys.isEmpty ? 0 : keys[keys.count / 2].t
    }

    /// The middle of the middle posture's hold: with the arms in turn, the right arm's.
    var middleHold: Double {
        takesTurns ? Self.middleHold(keyframes.filter { $0.t <= 0.5 }, until: 0.5) : Self.middleHold(keyframes)
    }

    /// The hold of the posture with this phase, as a single point in the middle of it (the
    /// demo shows a mistake there). Nil when no keyframe has that phase.
    public func hold(of phase: String?) -> ClosedRange<Double>? {
        guard let phase, let i = keyframes.firstIndex(where: { $0.phase?.lowercased() == phase.lowercased() }) else { return nil }
        let start = keyframes[i].t
        let end = keyframes[(i + 1)...].first { $0.pose != keyframes[i].pose }?.t ?? start
        return (start + end) / 2...(start + end) / 2
    }

    static func middleHold(_ keys: [Keyframe], until close: Double = 1) -> Double {
        let k = KeyPoses(keys, blend: 0)
        guard !k.shots.isEmpty else { return 0 }
        let i = k.shots.count / 2
        let end = i + 1 < k.shots.count ? k.shots[i + 1].start : close
        return (k.shots[i].start + end) / 2
    }
}

extension Catalog {
    public func howTo(for exercise: Exercise) -> HowToGuide? {
        guard let family = family(for: exercise) else { return nil }
        let sub = subtype(for: exercise)
        let keys = (sub?.keyframes ?? family.motion.keyframes).sorted { $0.t < $1.t }
        return HowToGuide(
            name: exercise.displayName,
            exerciseID: exercise.id,
            exerciseName: exercise.name.lowercased(),
            equipment: exercise.equipment,
            familyID: family.id,
            subtypeID: sub?.id,
            familyEquipment: family.equipment,
            views: family.motion.views,
            keyframes: keys,
            seconds: sub?.seconds ?? family.motion.seconds,
            loop: sub?.loop ?? family.motion.loop,
            contacts: Self.contacts(family.motion.contacts, family: family.id, name: exercise.name.lowercased()),
            muscles: muscles(for: exercise),
            bodyModel: family.bodyModel,
            steps: HowToGuide.steps(for: family, subtype: sub, keyframes: keys),
            variations: sub?.variations ?? family.motion.variations,
            demoPending: exercise.demoPending).armsInTurn()
    }
}

extension Catalog {
    /// A bridge or floor version of a bench move lies on the floor, not the bench. A hip thrust
    /// keeps its shoulders on the bench, so only the feet touch the floor.
    static func contacts(_ contacts: [String], family: String, name: String) -> [String] {
        // A bridge rests on the shoulders and feet, with the hips up.
        if name.contains("bridge"), contacts.contains("hips") {
            return contacts.map { $0 == "hips" ? "feet" : $0 }
        }
        guard contacts.contains("bench") else { return contacts }
        if !name.contains("bench"), name.contains("bridge") || name.contains("floor") {
            return contacts.filter { $0 != "bench" }
        }
        if family == "hip-thrust-bridge" { return contacts.filter { $0 != "back" } }
        return contacts
    }
}

extension HowToGuide {
    static func steps(for family: Family, subtype: Subtype? = nil, keyframes keys: [Keyframe]) -> [HowToStep] {
        let setup = subtype?.setup ?? family.setup
        let phaseSteps = subtype?.steps ?? family.steps
        let cues = subtype?.cues ?? family.cues
        let mistakes = subtype?.mistakes ?? family.mistakes
        let breathing = subtype?.breathing ?? family.breathing
        // The set-up holds the first posture, in the middle of its hold (KeyPoses moves into a
        // posture at its own `t`).
        let first = keys.first?.t ?? 0
        let firstEnd = keys.dropFirst().first { $0.pose != keys.first?.pose }?.t ?? first
        let start: ClosedRange<Double> = (first + firstEnd) / 2...(first + firstEnd) / 2
        // A step plays from the named keyframe before its own up to its own; keyframes without
        // a name only shape the movement in between.
        // A step plays the quick move into its posture and the hold there (KeyPoses): from its
        // keyframe to the next keyframe with another pose.
        let found = phaseSteps.map { step in keys.firstIndex { $0.phase?.lowercased() == step.phase.lowercased() } }
        let phases = found.map { at -> ClosedRange<Double> in
            guard let i = at else { return 0...1 }
            let end = keys[(i + 1)...].first { $0.pose != keys[i].pose }?.t ?? keys[i].t
            return keys[i].t...max(keys[i].t, end)
        }

        // Each cue goes with the step it talks about most; the rest stay with the set-up.
        var cuesFor = Array(repeating: [Cue](), count: phaseSteps.count + 1)
        for cue in cues {
            let words = Self.words(cue.joint + " " + cue.cue)
            let scores = phaseSteps.map { Self.words($0.phase + " " + $0.text).intersection(words).count }
            if let best = scores.indices.max(by: { scores[$0] < scores[$1] }), scores[best] > 0 {
                cuesFor[best + 1].append(cue)
            } else {
                cuesFor[0].append(cue)
            }
        }

        var steps: [HowToStep] = []
        if !setup.isEmpty {
            steps.append(HowToStep(id: 0, kind: .setup, kicker: "SET UP", title: "Get in position",
                                   body: setup.joined(separator: " "),
                                   breath: "Breathe normally while you set up.",
                                   cues: cuesFor[0], mistakes: [], window: start))
        }
        for (i, step) in phaseSteps.enumerated() {
            steps.append(HowToStep(id: steps.count, kind: .phase, kicker: step.phase.uppercased(), title: step.phase,
                                   body: step.text, breath: breathing.isEmpty ? nil : breathing,
                                   cues: cuesFor[i + 1] + (setup.isEmpty && i == 0 ? cuesFor[0] : []),
                                   mistakes: [], window: phases[i],
                                   check: found[i].flatMap { keys[$0].note }, checkRefs: found[i].flatMap { keys[$0].refs } ?? []))
        }
        if !mistakes.isEmpty {
            let t = Self.middleHold(keys)
            steps.append(HowToStep(id: steps.count, kind: .mistakes, kicker: "CHECK YOUR FORM", title: "Common mistakes",
                                   body: "If any of these happen, make it easier or lighter and redo the set.",
                                   breath: nil, cues: [], mistakes: mistakes, window: t...t))
        }
        return steps
    }

    /// Lower-case words of four letters or more, for matching cues to steps.
    static func words(_ text: String) -> Set<String> {
        let stop: Set<String> = ["your", "with", "from", "that", "this", "then", "they", "them", "than",
                                 "into", "onto", "over", "keep", "about", "each", "while", "until", "when"]
        let parts = text.lowercased().split { !$0.isLetter }.map(String.init)
        return Set(parts.filter { $0.count >= 4 && !stop.contains($0) }.map { word in
            // "elbows" and "elbow" should match.
            word.hasSuffix("s") ? String(word.dropLast()) : String(word)
        })
    }
}

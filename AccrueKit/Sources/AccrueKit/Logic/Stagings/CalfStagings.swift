import Foundation

/// The calf raises: the subtype of the exercise chooses the staging.
enum CalfStagings {
    static func make(_ guide: HowToGuide, _ body: Body3D) -> (any BodyStaging)? {
        if let made = CalfStandStaging(guide, body) { return made }
        if let made = CalfSeatedStaging(guide, body) { return made }
        if let made = CalfMachineStaging(guide, body) { return made }
        if let made = CalfHackStaging(guide, body) { return made }
        if let made = CalfDonkeyStaging(guide, body) { return made }
        if let made = CalfToesStaging(guide, body) { return made }
        if let made = CalfRotaryStaging(guide, body) { return made }
        if let made = CalfSplitStaging(guide, body) { return made }
        return CalfWalkStaging(guide, body)
    }
}

import Foundation

/// The calf raises: the subtype of the exercise chooses the staging.
enum CalfStagings {
    static func make(_ guide: HowToGuide, _ body: Body3D) -> (any BodyStaging)? {
        if let made = CalfStandStaging(guide, body) { return made }
        if let made = CalfSeatedStaging(guide, body) { return made }
        if let made = CalfMachineStaging(guide, body) { return made }
        return CalfHackStaging(guide, body) ?? CalfDonkeyStaging(guide, body)
    }
}

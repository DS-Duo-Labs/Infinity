import Foundation

struct DesktopPetAnimationClip: Hashable, Sendable {
    let id: String
    let frames: ClosedRange<Double>
    var speed: Float = 1
    var repeatsDuringIdle = true

    var duration: TimeInterval {
        (frames.upperBound - frames.lowerBound) / 30 / Double(speed)
    }
}

enum DesktopPetAnimationPolicy {
    static let idleDelayRange: ClosedRange<Double> = 25...60

    private static let greeting = DesktopPetAnimationClip(id: "greeting", frames: 0...23, repeatsDuringIdle: false)
    private static let begging = DesktopPetAnimationClip(id: "begging", frames: 24...373)
    static let interactionClip = DesktopPetAnimationClip(
        id: "standing-up", frames: 374...454, repeatsDuringIdle: false
    )
    private static let glanceLeft = DesktopPetAnimationClip(
        id: "glance-left", frames: 455...485, repeatsDuringIdle: false
    )
    private static let glanceRight = DesktopPetAnimationClip(
        id: "glance-right", frames: 486...524, repeatsDuringIdle: false
    )
    private static let headTilt = DesktopPetAnimationClip(
        id: "head-tilt", frames: 525...552, repeatsDuringIdle: false
    )
    private static let pawShift = DesktopPetAnimationClip(
        id: "paw-shift", frames: 553...586, repeatsDuringIdle: false
    )
    private static let blink = DesktopPetAnimationClip(
        id: "blink", frames: 587...602, repeatsDuringIdle: false
    )
    private static let eating = DesktopPetAnimationClip(id: "eating", frames: 603...789)

    // The final source variant contains the long lying performance. These
    // loop-safe stretches preserve the authored looking, dozing and resting beats.
    private static let dozing = DesktopPetAnimationClip(id: "dozing", frames: 860...920, speed: 0.5)
    private static let lookingRound = DesktopPetAnimationClip(
        id: "looking-round", frames: 960...1168, repeatsDuringIdle: false
    )
    private static let resting = DesktopPetAnimationClip(id: "resting", frames: 1168...1363)

    static func idleCandidates(for pose: DesktopPetPose) -> [DesktopPetAnimationClip] {
        switch pose {
        case .idle:
            [resting, lookingRound, greeting, glanceLeft, glanceRight, headTilt, pawShift, blink]
        case .happy:
            [resting, lookingRound, greeting, headTilt, pawShift]
        case .eating:
            [eating]
        case .hungry:
            [begging]
        case .sleeping:
            [dozing]
        }
    }

    static func candidates(
        for pose: DesktopPetPose,
        interactionRequested: Bool
    ) -> [DesktopPetAnimationClip] {
        interactionRequested ? [interactionClip] : idleCandidates(for: pose)
    }

    static func baseLoop(for pose: DesktopPetPose) -> DesktopPetAnimationClip {
        switch pose {
        case .idle, .happy: resting
        case .eating: eating
        case .hungry: begging
        case .sleeping: dozing
        }
    }

    static func nextIdle(
        for pose: DesktopPetPose,
        excluding previousID: String?,
        choice: Int
    ) -> DesktopPetAnimationClip {
        let candidates = idleCandidates(for: pose)
        let selectable = candidates.count > 1
            ? candidates.filter { $0.id != previousID }
            : candidates
        let index = ((choice % selectable.count) + selectable.count) % selectable.count
        return selectable[index]
    }
}

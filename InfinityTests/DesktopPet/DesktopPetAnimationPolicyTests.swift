import Testing
@testable import Infinity

struct DesktopPetAnimationPolicyTests {
    @Test func idleCandidatesCoverEveryPose() {
        for pose in DesktopPetPose.allCases {
            #expect(!DesktopPetAnimationPolicy.idleCandidates(for: pose).isEmpty)
        }
    }

    @Test func nextIdleAvoidsImmediateRepeat() throws {
        let candidates = DesktopPetAnimationPolicy.idleCandidates(for: .idle)
        #expect(candidates.count > 1)
        let previous = try #require(candidates.first)

        let selected = DesktopPetAnimationPolicy.nextIdle(for: .idle, excluding: previous.id, choice: 0)

        #expect(selected.id != previous.id)
        #expect(candidates.contains(selected))
    }

    @Test func singleCandidateRemainsPlayable() throws {
        let candidates = DesktopPetAnimationPolicy.idleCandidates(for: .sleeping)
        let only = try #require(candidates.first)
        #expect(candidates.count == 1)

        let selected = DesktopPetAnimationPolicy.nextIdle(for: .sleeping, excluding: only.id, choice: 99)

        #expect(selected == only)
    }

    @Test func interactionAlwaysOutranksIdle() {
        for pose in DesktopPetPose.allCases {
            #expect(
                DesktopPetAnimationPolicy.candidates(for: pose, interactionRequested: true)
                    == [DesktopPetAnimationPolicy.interactionClip]
            )
        }
    }

    @Test func resumeUsesLatestPose() {
        let beforeTouch = DesktopPetAnimationPolicy.candidates(for: .idle, interactionRequested: false)
        let afterTouch = DesktopPetAnimationPolicy.candidates(for: .eating, interactionRequested: false)

        #expect(beforeTouch == DesktopPetAnimationPolicy.idleCandidates(for: .idle))
        #expect(afterTouch == DesktopPetAnimationPolicy.idleCandidates(for: .eating))
        #expect(afterTouch != beforeTouch)
    }

    @Test func transitionActionsArePlayedOnceBeforeReturningToALoop() throws {
        let candidates = DesktopPetAnimationPolicy.idleCandidates(for: .idle)
        let headTilt = try #require(candidates.first { $0.id == "head-tilt" })
        let pawShift = try #require(candidates.first { $0.id == "paw-shift" })

        #expect(!headTilt.repeatsDuringIdle)
        #expect(!pawShift.repeatsDuringIdle)
        #expect(DesktopPetAnimationPolicy.baseLoop(for: .idle).repeatsDuringIdle)
    }
}

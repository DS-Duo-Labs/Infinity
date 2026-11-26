import Foundation
import Testing
@testable import Infinity

struct DesktopPetPlaybackCoordinatorTests {
    @Test func touchingWhileEatingImmediatelyRequestsInteraction() {
        let touch = Date(timeIntervalSinceReferenceDate: 800_000_001)
        var coordinator = DesktopPetPlaybackCoordinator(pose: .eating)

        coordinator.petted(at: touch)

        #expect(coordinator.request == .interaction(touch))
    }

    @Test func feedingDuringInteractionWaitsThenResumesLatestPose() {
        let touch = Date(timeIntervalSinceReferenceDate: 800_000_001)
        var coordinator = DesktopPetPlaybackCoordinator(pose: .idle)
        coordinator.petted(at: touch)

        coordinator.poseChanged(to: .eating)

        #expect(coordinator.request == .interaction(touch))
        coordinator.interactionFinished(for: touch)
        #expect(coordinator.request == .idle(.eating))
    }

    @Test func staleInteractionCompletionCannotCancelANewerTouch() {
        let first = Date(timeIntervalSinceReferenceDate: 800_000_001)
        let second = first.addingTimeInterval(1)
        var coordinator = DesktopPetPlaybackCoordinator(pose: .idle)
        coordinator.petted(at: first)
        coordinator.petted(at: second)

        coordinator.interactionFinished(for: first)

        #expect(coordinator.request == .interaction(second))
    }
}

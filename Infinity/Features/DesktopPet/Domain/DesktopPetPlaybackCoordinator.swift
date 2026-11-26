import Foundation

struct DesktopPetPlaybackCoordinator: Equatable, Sendable {
    enum Request: Equatable, Sendable {
        case idle(DesktopPetPose)
        case interaction(Date)
    }

    private(set) var latestPose: DesktopPetPose
    private(set) var request: Request

    init(pose: DesktopPetPose) {
        latestPose = pose
        request = .idle(pose)
    }

    mutating func poseChanged(to pose: DesktopPetPose) {
        latestPose = pose
        if case .idle = request {
            request = .idle(pose)
        }
    }

    mutating func petted(at date: Date) {
        request = .interaction(date)
    }

    mutating func interactionFinished(for date: Date) {
        guard request == .interaction(date) else { return }
        request = .idle(latestPose)
    }
}

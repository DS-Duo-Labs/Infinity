import Foundation
import Testing
@testable import Infinity

struct DesktopPetYawTests {
    @Test func addingRotationWrapsIntoSignedPiRange() {
        let wrappedForward = DesktopPetYaw.adding(Float.pi - 0.1, deltaRadians: 0.3)
        let wrappedBackward = DesktopPetYaw.adding(-Float.pi + 0.1, deltaRadians: -0.3)

        #expect(wrappedForward >= -Float.pi && wrappedForward <= Float.pi)
        #expect(wrappedBackward >= -Float.pi && wrappedBackward <= Float.pi)
        #expect(abs(wrappedForward - (-Float.pi + 0.2)) < 0.001)
        #expect(abs(wrappedBackward - (Float.pi - 0.2)) < 0.001)
    }

    @Test func cancelledRotationKeepsTheStartingYaw() {
        let startingYaw: Float = 1.25

        let cancelledYaw = DesktopPetYaw.normalized(startingYaw)

        #expect(cancelledYaw == startingYaw)
    }
}

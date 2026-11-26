import RealityKit
import SwiftUI
import Testing
@testable import Infinity

@MainActor
struct DesktopPetModelTests {
    @Test func pbrModelHasVisibleThreeDimensionalBounds() async throws {
        let cat = try await Entity(named: "DesktopPetCat", in: .main)
        let extents = cat.visualBounds(relativeTo: nil).extents

        #expect(extents.x > 0.5)
        #expect(extents.y > 0.5)
        #expect(extents.z > 0.5)
    }

    @Test func modelViewCanBeComposedBeforeAndAfterTouchWithExternalYaw() {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let initial = DesktopPetState.initial(at: now)
        _ = DesktopPetModelView(state: initial, yaw: .constant(-0.6))

        var touched = initial
        touched.pet(at: now.addingTimeInterval(1))
        _ = DesktopPetModelView(state: touched, framing: .overlay, yaw: .constant(0.4))
    }
}

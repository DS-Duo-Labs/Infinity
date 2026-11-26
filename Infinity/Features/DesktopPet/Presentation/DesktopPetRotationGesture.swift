import SwiftUI

private struct DesktopPetRotationModifier: ViewModifier {
    @Binding var yaw: Float
    let isEnabled: Bool

    @State private var rotationStartYaw: Float?

    func body(content: Content) -> some View {
        content.highPriorityGesture(
            RotateGesture(minimumAngleDelta: .degrees(1))
                .onChanged { value in
                    let start = rotationStartYaw ?? yaw
                    if rotationStartYaw == nil { rotationStartYaw = start }
                    yaw = DesktopPetYaw.adding(start, deltaRadians: value.rotation.radians)
                }
                .onEnded { value in
                    let start = rotationStartYaw ?? yaw
                    yaw = DesktopPetYaw.adding(start, deltaRadians: value.rotation.radians)
                    rotationStartYaw = nil
                },
            isEnabled: isEnabled
        )
    }
}

extension View {
    func desktopPetRotation(yaw: Binding<Float>, isEnabled: Bool) -> some View {
        modifier(DesktopPetRotationModifier(yaw: yaw, isEnabled: isEnabled))
    }
}

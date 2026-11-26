import Foundation

enum DesktopPetYaw {
    static func normalized(_ radians: Float) -> Float {
        atan2(sin(radians), cos(radians))
    }

    static func adding(_ radians: Float, deltaRadians: Double) -> Float {
        normalized(radians + Float(deltaRadians))
    }
}

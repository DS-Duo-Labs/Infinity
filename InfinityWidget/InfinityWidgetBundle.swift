import SwiftUI
import WidgetKit

@main
struct InfinityWidgetBundle: WidgetBundle {
    var body: some Widget {
        DesktopPetWidget()
#if canImport(AlarmKit) && canImport(ActivityKit)
        ReminderAlarmLiveActivity()
#endif
    }
}

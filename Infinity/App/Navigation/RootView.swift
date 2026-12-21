import SwiftUI

struct RootView: View {
    @ObservedObject var reminderStore: ReminderStore
#if os(iOS)
    @ObservedObject private var overlay = DesktopPetOverlayController.shared
    @Environment(\.scenePhase) private var scenePhase
#elseif os(macOS)
    @ObservedObject private var desktopWindow = DesktopPetDesktopWindowController.shared
#endif

    var body: some View {
        NavigationStack {
            ReminderListView(store: reminderStore)
        }
#if os(iOS)
        .onAppear {
            overlay.restoreIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                overlay.restoreIfNeeded()
                reminderStore.refreshAuthorizationStatus()
                Task {
                    await reminderStore.syncScheduledAlarmsIfNeeded()
                }
            }
        }
#elseif os(macOS)
        .onAppear {
            desktopWindow.restoreIfNeeded()
        }
#endif
    }
}

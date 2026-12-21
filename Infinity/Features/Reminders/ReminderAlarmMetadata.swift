#if canImport(AlarmKit)
import AlarmKit
import AppIntents
import Foundation

struct ReminderAlarmMetadata: AlarmMetadata {
    let content: String
    let scheduledAt: Date
    let snoozeMinutes: Int
}

struct StopReminderAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "停止提醒闹钟"
    static let isDiscoverable = false

    @Parameter(title: "Alarm ID")
    var alarmID: String

    init() {
        self.alarmID = ""
    }

    init(alarmID: UUID) {
        self.alarmID = alarmID.uuidString
    }

    func perform() async throws -> some IntentResult {
        if let uuid = UUID(uuidString: alarmID) {
            try? AlarmManager.shared.cancel(id: uuid)
        }
        return .result()
    }
}
#endif

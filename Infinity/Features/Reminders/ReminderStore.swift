#if os(iOS) && canImport(AlarmKit)
import AlarmKit
import SwiftUI
#endif
import Combine
import Foundation
import UserNotifications

struct WeeklyPlanEntry: Codable, Equatable, Identifiable, Sendable {
    let timeSeconds: Int
    var content: String

    var id: Int { timeSeconds }
}

struct WeeklyPlanDay: Codable, Equatable, Sendable {
    let weekdayIndex: Int
    let date: Date
    var entries: [WeeklyPlanEntry]
    var legacyContent: String?
    var suppressedTemplateTimes: [Int]

    init(
        weekdayIndex: Int,
        date: Date,
        entries: [WeeklyPlanEntry] = [],
        legacyContent: String? = nil,
        suppressedTemplateTimes: [Int] = []
    ) {
        self.weekdayIndex = weekdayIndex
        self.date = date
        self.entries = entries.sorted { $0.timeSeconds < $1.timeSeconds }
        self.legacyContent = legacyContent
        self.suppressedTemplateTimes = Array(Set(suppressedTemplateTimes)).sorted()
    }
}

extension WeeklyPlanDay {
    private enum CodingKeys: String, CodingKey {
        case weekdayIndex
        case date
        case entries
        case content
        case suppressedTemplateTimes
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        weekdayIndex = try values.decode(Int.self, forKey: .weekdayIndex)
        date = try values.decode(Date.self, forKey: .date)
        entries = try values.decodeIfPresent([WeeklyPlanEntry].self, forKey: .entries) ?? []
        legacyContent = try values.decodeIfPresent(String.self, forKey: .content)
        suppressedTemplateTimes = try values.decodeIfPresent([Int].self, forKey: .suppressedTemplateTimes) ?? []
        entries.sort { $0.timeSeconds < $1.timeSeconds }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(weekdayIndex, forKey: .weekdayIndex)
        try values.encode(date, forKey: .date)
        try values.encode(entries.sorted { $0.timeSeconds < $1.timeSeconds }, forKey: .entries)
        try values.encodeIfPresent(legacyContent, forKey: .content)
        try values.encode(suppressedTemplateTimes.sorted(), forKey: .suppressedTemplateTimes)
    }
}

struct WeeklyPlanArchive: Identifiable, Codable, Equatable, Sendable {
    let weekStart: Date
    let weekEnd: Date
    let days: [WeeklyPlanDay]
    let createdAt: Date
    let updatedAt: Date

    var id: String { ReminderSchedule.weekIdentifier(forMonday: weekStart) }
}

extension WeeklyPlanArchive {
    private enum CodingKeys: String, CodingKey {
        case id
        case weekStart
        case weekEnd
        case days
        case createdAt
        case updatedAt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        weekStart = try values.decode(Date.self, forKey: .weekStart)
        weekEnd = try values.decode(Date.self, forKey: .weekEnd)
        days = try values.decode([WeeklyPlanDay].self, forKey: .days)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(weekStart, forKey: .weekStart)
        try values.encode(weekEnd, forKey: .weekEnd)
        try values.encode(days, forKey: .days)
        try values.encode(createdAt, forKey: .createdAt)
        try values.encode(updatedAt, forKey: .updatedAt)
    }
}

struct WeeklyPlanTemplate: Codable, Equatable, Identifiable, Sendable {
    let timeSeconds: Int
    var content: String
    let effectiveFrom: Date

    var id: Int { timeSeconds }
}

struct WeeklyPlanDayChange: Sendable {
    let date: Date
    let entries: [WeeklyPlanEntry]
    let deletedTimeSeconds: Set<Int>
}

struct InfinityReminder: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let remindAt: Date
    let content: String
    let createdAt: Date

    init(id: UUID = UUID(), remindAt: Date, content: String, createdAt: Date = Date()) {
        self.id = id
        self.remindAt = remindAt
        self.content = content
        self.createdAt = createdAt
    }
}

enum ReminderSchedule {
    static let beijingTimeZone = TimeZone(identifier: "Asia/Shanghai")!
    static let defaultTimes = [
        7 * 3600, 12 * 3600, 14 * 3600, 18 * 3600,
        20 * 3600 + 30 * 60, 21 * 3600 + 30 * 60,
        22 * 3600 + 30 * 60, 23 * 3600 + 30 * 60
    ]

    static var beijingCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = beijingTimeZone
        return calendar
    }

    static func nextWeekDates(from date: Date = Date()) -> [Date] {
        let calendar = beijingCalendar
        let startOfToday = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: startOfToday)
        let distance = (2 - weekday + 7) % 7
        let daysUntilNextMonday = distance == 0 ? 7 : distance
        guard let monday = calendar.date(byAdding: .day, value: daysUntilNextMonday, to: startOfToday) else {
            return []
        }
        return (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: monday) else { return nil }
            return calendar.date(bySettingHour: 7, minute: 30, second: 0, of: day)
        }
    }

    static func nextWeekDays(from date: Date = Date()) -> [Date] {
        let calendar = beijingCalendar
        let dates = nextWeekDates(from: date)
        return dates.map { calendar.startOfDay(for: $0) }
    }

    static func date(for date: Date, timeSeconds: Int) -> Date? {
        guard (0..<86_400).contains(timeSeconds) else { return nil }
        let calendar = beijingCalendar
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return calendar.date(from: DateComponents(
            timeZone: beijingTimeZone,
            year: parts.year,
            month: parts.month,
            day: parts.day,
            hour: timeSeconds / 3600,
            minute: (timeSeconds % 3600) / 60,
            second: timeSeconds % 60
        ))
    }

    static func timeSeconds(for date: Date) -> Int {
        let calendar = beijingCalendar
        return calendar.component(.hour, from: date) * 3600
            + calendar.component(.minute, from: date) * 60
            + calendar.component(.second, from: date)
    }

    static func sameSlot(_ lhs: Date, _ rhs: Date) -> Bool {
        beijingCalendar.startOfDay(for: lhs) == beijingCalendar.startOfDay(for: rhs)
            && timeSeconds(for: lhs) == timeSeconds(for: rhs)
    }

    static func slotIdentifier(for date: Date) -> String {
        "\(Int(beijingCalendar.startOfDay(for: date).timeIntervalSince1970))-\(timeSeconds(for: date))"
    }

    static func weekIdentifier(forMonday monday: Date) -> String {
        let calendar = beijingCalendar
        let date = calendar.startOfDay(for: monday)
        let components = calendar.dateComponents([.year, .month], from: date)
        guard let year = components.year, let month = components.month else { return "" }
        let quarter = (month - 1) / 3 + 1
        let quarterStartMonth = (quarter - 1) * 3 + 1
        guard let quarterStart = calendar.date(from: DateComponents(year: year, month: quarterStartMonth, day: 1)) else { return "" }
        let firstWeekday = calendar.component(.weekday, from: quarterStart)
        let daysToMonday = (2 - firstWeekday + 7) % 7
        guard let firstMonday = calendar.date(byAdding: .day, value: daysToMonday, to: quarterStart) else { return "" }
        let dayDistance = calendar.dateComponents([.day], from: firstMonday, to: date).day ?? 0
        let weekNumber = dayDistance / 7 + 1
        return String(format: "%04dQ%dW%d", year, quarter, weekNumber)
    }

    static func nextWeekWindow(from date: Date = Date()) -> (start: Date, end: Date, cutoff: Date)? {
        let dates = nextWeekDates(from: date)
        guard let first = dates.first,
              let start = beijingCalendar.dateInterval(of: .day, for: first)?.start,
              let nextMondayStart = beijingCalendar.date(
                byAdding: .day,
                value: 7,
                to: beijingCalendar.startOfDay(for: start)
              ),
              let end = beijingCalendar.date(byAdding: .second, value: -1, to: nextMondayStart),
              let currentMondayStart = beijingCalendar.date(
                byAdding: .day,
                value: 0,
                to: beijingCalendar.startOfDay(for: start)
              ),
              let cutoff = beijingCalendar.date(byAdding: .second, value: -1, to: currentMondayStart)
        else { return nil }
        return (start, end, cutoff)
    }

    static func settingSecond(_ second: Int, on date: Date) -> Date? {
        settingTime(
            hour: beijingCalendar.component(.hour, from: date),
            minute: beijingCalendar.component(.minute, from: date),
            second: second,
            on: date
        )
    }

    static func settingTime(hour: Int, minute: Int, second: Int, on date: Date) -> Date? {
        let calendar = beijingCalendar
        let values = calendar.dateComponents([.year, .month, .day], from: date)
        return calendar.date(from: DateComponents(
            timeZone: beijingTimeZone,
            year: values.year,
            month: values.month,
            day: values.day,
            hour: hour,
            minute: minute,
            second: second
        ))
    }
}

enum ReminderAuthorizationStatus: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
}

@MainActor
final class ReminderStore: ObservableObject {
    static let shared = ReminderStore()
    nonisolated static let supportedSnoozeMinutes = [5, 9, 10, 15]
    nonisolated static let defaultSnoozeMinutes = 5

    @Published private(set) var authorizationStatus: ReminderAuthorizationStatus = .notDetermined
    @Published private(set) var weeklyArchives: [WeeklyPlanArchive] = []
    @Published private(set) var templates: [WeeklyPlanTemplate] = []
    @Published private(set) var snoozeMinutes: Int = defaultSnoozeMinutes
    @Published private(set) var lastSubmissionErrorMessage: String?

    private var reminders: [InfinityReminder] = []
    private let defaults: UserDefaults
    private let storageKey = "infinity-reminders-v2"
    private let archiveStorageKey = "infinity-weekly-plan-archives-v1"
    private let templateStorageKey = "infinity-weekly-plan-templates-v1"
    private let snoozeStorageKey = "infinity-reminder-snooze-minutes-v1"
    private let notifications = UNUserNotificationCenter.current()
    private var isApplyingWeeklyPlanChanges = false
    private var isSyncingScheduledAlarms = false
    private let maximumPendingNotificationCount = 64
#if os(iOS) && canImport(AlarmKit)
    private static let debugAlarmID = UUID(uuidString: "00000000-0000-0000-0000-00000000DE89")!
#else
    private static let snoozeCategoryIdentifier = "infinity-reminder-snooze-category"
    private static let snoozeActionIdentifier = "infinity-reminder-snooze-action"
    private let notificationDelegate = ReminderNotificationDelegate()
#endif

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
#if !(os(iOS) && canImport(AlarmKit))
        notifications.delegate = notificationDelegate
        registerNotificationCategories()
#endif
        refreshAuthorizationStatus()
    }

    func setSnoozeMinutes(_ minutes: Int) {
        guard Self.supportedSnoozeMinutes.contains(minutes), minutes != snoozeMinutes else { return }
        snoozeMinutes = minutes
        defaults.set(minutes, forKey: snoozeStorageKey)
#if os(iOS) && canImport(AlarmKit)
        Task {
            await syncScheduledAlarmsIfNeeded(forceReschedule: true)
        }
#else
        registerNotificationCategories()
#endif
    }

    /// Ensures all stored future reminders are registered as AlarmKit strong alarms
    /// (e.g. migrating legacy notifications after upgrading, or updating snooze duration).
    func syncScheduledAlarmsIfNeeded(forceReschedule: Bool = false, now: Date = Date()) async {
#if os(iOS) && canImport(AlarmKit)
        guard !isApplyingWeeklyPlanChanges, !isSyncingScheduledAlarms else { return }
        isSyncingScheduledAlarms = true
        defer { isSyncingScheduledAlarms = false }

        pruneExpiredReminders(referenceDate: now)
        refreshAuthorizationStatus()
        guard authorizationStatus == .authorized else { return }

        let futureReminders = reminders.filter { $0.remindAt > now }
        guard !futureReminders.isEmpty else { return }

        // Clear any legacy local notifications so future reminders only fire via AlarmKit.
        notifications.removePendingNotificationRequests(withIdentifiers: futureReminders.map { $0.id.uuidString })

        let existingAlarms = (try? AlarmManager.shared.alarms) ?? []
        let existingIDs = Set(existingAlarms.map(\.id))

        for reminder in futureReminders {
            let alreadyScheduled = existingIDs.contains(reminder.id)
            if !forceReschedule && alreadyScheduled {
                continue
            }
            if alreadyScheduled {
                try? AlarmManager.shared.cancel(id: reminder.id)
            }
            do {
                try await Self.scheduleAlarm(for: reminder, snoozeMinutes: snoozeMinutes)
            } catch {
                AppLogger.error("同步计划闹钟失败：\(error.localizedDescription)")
            }
        }
#endif
    }

    func requestPermission() async {
#if os(iOS) && canImport(AlarmKit)
        do {
            let state = try await AlarmManager.shared.requestAuthorization()
            authorizationStatus = Self.mapAuthorizationState(state)
        } catch {
            AppLogger.error("闹钟权限申请失败：\(error.localizedDescription)")
            refreshAuthorizationStatus()
        }
#else
        do {
            _ = try await notifications.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            AppLogger.error("提醒通知权限申请失败：\(error.localizedDescription)")
        }
        refreshAuthorizationStatus()
#endif
    }

    private func ensureAuthorized() async -> Bool {
        refreshAuthorizationStatus()
        switch authorizationStatus {
        case .authorized:
            return true
        case .notDetermined:
            await requestPermission()
            return authorizationStatus == .authorized
        case .denied:
            return false
        }
    }

#if DEBUG
    func scheduleDebugAlarm(after delay: TimeInterval = 10) async -> Result<Date, DebugReminderError> {
#if os(iOS) && canImport(AlarmKit)
        let authorized = await ensureAuthorized()
        guard authorized else {
            return .failure(.permissionDenied)
        }

        let fireDate = Date().addingTimeInterval(delay)
        let testReminder = InfinityReminder(
            id: Self.debugAlarmID,
            remindAt: fireDate,
            content: "Infinity 测试闹钟"
        )
        do {
            try? AlarmManager.shared.cancel(id: Self.debugAlarmID)
            try await Self.scheduleAlarm(for: testReminder, snoozeMinutes: snoozeMinutes)
            let alarms = try AlarmManager.shared.alarms
            guard alarms.contains(where: { $0.id == Self.debugAlarmID }) else {
                return .failure(.notRetainedBySystem)
            }
            return .success(fireDate)
        } catch {
            return .failure(.schedulingFailed(error.localizedDescription))
        }
#else
        let settings = await notifications.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            break
        case .notDetermined:
            do {
                guard try await notifications.requestAuthorization(options: [.alert, .sound, .badge]) else {
                    return .failure(.permissionDenied)
                }
            } catch {
                return .failure(.schedulingFailed(error.localizedDescription))
            }
        case .denied:
            return .failure(.permissionDenied)
        @unknown default:
            return .failure(.permissionDenied)
        }

        let fireDate = Date().addingTimeInterval(delay)
        let identifier = "infinity-debug-notification"
        let content = UNMutableNotificationContent()
        content.title = "Infinity 测试提醒"
        content.body = "强提醒链路正常（支持稍后提醒）"
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.categoryIdentifier = Self.snoozeCategoryIdentifier
        content.userInfo = ["snoozeMinutes": snoozeMinutes, "reminderContent": content.body]
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        )
        do {
            notifications.removePendingNotificationRequests(withIdentifiers: [identifier])
            try await notifications.add(request)
            let pending = await notifications.pendingNotificationRequests()
            guard pending.contains(where: { $0.identifier == identifier }) else {
                return .failure(.notRetainedBySystem)
            }
            return .success(fireDate)
        } catch {
            return .failure(.schedulingFailed(error.localizedDescription))
        }
#endif
    }
#endif

    @discardableResult
    func add(_ inputs: [(content: String, remindAt: Date)]) async -> Int {
        guard await ensureAuthorized() else { return 0 }
        let validInputs = inputs.compactMap { input -> InfinityReminder? in
            let content = input.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty, input.remindAt > Date() else { return nil }
            return InfinityReminder(remindAt: input.remindAt, content: content)
        }

        var scheduled: [InfinityReminder] = []
        for reminder in validInputs {
            do {
#if os(iOS) && canImport(AlarmKit)
                try await Self.scheduleAlarm(for: reminder, snoozeMinutes: snoozeMinutes)
#else
                try await notifications.add(notificationRequest(for: reminder))
#endif
                scheduled.append(reminder)
            } catch {
                AppLogger.error("提醒安排失败：\(error.localizedDescription)")
            }
        }

        guard !scheduled.isEmpty else { return 0 }
        reminders.append(contentsOf: scheduled)
        save()
        return scheduled.count
    }

    func setTemplate(_ template: WeeklyPlanTemplate, enabled: Bool) {
        let content = template.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (0..<86_400).contains(template.timeSeconds) else { return }
        if enabled && content.isEmpty { return }
        templates.removeAll { $0.timeSeconds == template.timeSeconds }
        if enabled {
            templates.append(WeeklyPlanTemplate(
                timeSeconds: template.timeSeconds,
                content: content,
                effectiveFrom: ReminderSchedule.beijingCalendar.startOfDay(for: template.effectiveFrom)
            ))
        }
        templates.sort { $0.timeSeconds < $1.timeSeconds }
        saveTemplates()
    }

    func replaceTemplates(_ newTemplates: [WeeklyPlanTemplate]) {
        var byTime: [Int: WeeklyPlanTemplate] = [:]
        for template in newTemplates {
            let content = template.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (0..<86_400).contains(template.timeSeconds), !content.isEmpty else { continue }
            byTime[template.timeSeconds] = WeeklyPlanTemplate(
                timeSeconds: template.timeSeconds,
                content: content,
                effectiveFrom: ReminderSchedule.beijingCalendar.startOfDay(for: template.effectiveFrom)
            )
        }
        templates = byTime.values.sorted { $0.timeSeconds < $1.timeSeconds }
        saveTemplates()
    }

    func pruneExpiredReminders(referenceDate: Date = Date()) {
        let beforeCount = reminders.count
        reminders.removeAll { $0.remindAt <= referenceDate }
        if reminders.count != beforeCount {
            save()
        }
    }

    func isTemplate(timeSeconds: Int, content: String, on date: Date) -> Bool {
        templates.contains {
            $0.timeSeconds == timeSeconds
                && $0.content == content.trimmingCharacters(in: .whitespacesAndNewlines)
                && ReminderSchedule.beijingCalendar.startOfDay(for: date)
                    >= ReminderSchedule.beijingCalendar.startOfDay(for: $0.effectiveFrom)
        }
    }

    func scheduledEntries(for date: Date) -> [WeeklyPlanEntry] {
        reminders
            .filter { ReminderSchedule.beijingCalendar.isDate($0.remindAt, inSameDayAs: date) }
            .map {
                WeeklyPlanEntry(
                    timeSeconds: ReminderSchedule.timeSeconds(for: $0.remindAt),
                    content: $0.content
                )
            }
            .sorted { $0.timeSeconds < $1.timeSeconds }
    }

    /// Merges non-empty slots into the upcoming week's schedule. Empty content is never a deletion.
    func applyWeeklyPlanChanges(_ changes: [WeeklyPlanDayChange], now: Date = Date()) async -> Bool {
        guard !isApplyingWeeklyPlanChanges else { return false }
        isApplyingWeeklyPlanChanges = true
        lastSubmissionErrorMessage = nil
        defer { isApplyingWeeklyPlanChanges = false }

        guard await ensureAuthorized() else {
            lastSubmissionErrorMessage = "闹钟/提醒权限未开启，请前往系统设置允许 Infinity 创建提醒。"
            return false
        }

        guard let window = ReminderSchedule.nextWeekWindow(from: now), now <= window.cutoff else {
            lastSubmissionErrorMessage = "当前已超出下周计划提交截止时间，请重新打开编辑器。"
            return false
        }
        let days = ReminderSchedule.nextWeekDays(from: now)
        guard let monday = days.first, days.count == 7 else {
            lastSubmissionErrorMessage = "无法计算下周日期范围，请稍后重试。"
            return false
        }
        let validDates = Set(days.map { ReminderSchedule.beijingCalendar.startOfDay(for: $0) })
        let normalizedChanges = changes.filter {
            validDates.contains(ReminderSchedule.beijingCalendar.startOfDay(for: $0.date))
        }
        let upserts = normalizedChanges.flatMap { change in
            change.entries.compactMap { entry -> (Date, WeeklyPlanEntry)? in
                let content = entry.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !content.isEmpty,
                      let remindAt = ReminderSchedule.date(for: change.date, timeSeconds: entry.timeSeconds),
                      remindAt > now else { return nil }
                return (remindAt, WeeklyPlanEntry(timeSeconds: entry.timeSeconds, content: content))
            }
        }
        let deletions = normalizedChanges.flatMap { change in
            change.deletedTimeSeconds.compactMap { seconds -> Date? in
                ReminderSchedule.date(for: change.date, timeSeconds: seconds)
            }
        }
        guard !upserts.isEmpty || !deletions.isEmpty else {
            lastSubmissionErrorMessage = "当前没有可提交的未来计划变更（如已跨周，请重新打开编辑器刷新日期）。"
            return false
        }

        let upsertSlots = Set(upserts.map { ReminderSchedule.slotIdentifier(for: $0.0) })
        let deletionSlots = Set(deletions.map(ReminderSchedule.slotIdentifier(for:)))
        let affectedSlots = upsertSlots.union(deletionSlots)
        let old = reminders.filter { affectedSlots.contains(ReminderSchedule.slotIdentifier(for: $0.remindAt)) }
        let oldBySlot = Dictionary(grouping: old) { ReminderSchedule.slotIdentifier(for: $0.remindAt) }
        let scheduled = upserts.map { remindAt, entry in
            let previous = oldBySlot[ReminderSchedule.slotIdentifier(for: remindAt)]?.first
            return InfinityReminder(id: previous?.id ?? UUID(), remindAt: remindAt, content: entry.content)
        }

#if os(iOS) && canImport(AlarmKit)
        let existingAlarms = (try? AlarmManager.shared.alarms) ?? []
        let existingIDs = Set(existingAlarms.map(\.id))
        let originalScheduledAffected = old.filter { existingIDs.contains($0.id) && $0.remindAt > now }

        // Remove any legacy local notifications for affected slots to avoid duplicate weak alerts.
        notifications.removePendingNotificationRequests(withIdentifiers: old.map { $0.id.uuidString })
        for reminder in old where existingIDs.contains(reminder.id) {
            try? AlarmManager.shared.cancel(id: reminder.id)
        }

        var newlyScheduled: [InfinityReminder] = []
        for reminder in scheduled {
            do {
                try await Self.scheduleAlarm(for: reminder, snoozeMinutes: snoozeMinutes)
                newlyScheduled.append(reminder)
            } catch let alarmError as AlarmManager.AlarmError where alarmError == .maximumLimitReached {
                AppLogger.error("系统闹钟数量已达上限，已恢复提交前的闹钟。")
                lastSubmissionErrorMessage = "系统闹钟数量已达上限，原有计划未被覆盖。"
                await restoreScheduledAlarms(originalScheduledAffected, replacing: newlyScheduled)
                return false
            } catch {
                AppLogger.error("周计划闹钟安排失败：\(error.localizedDescription)")
                lastSubmissionErrorMessage = "未能安排闹钟提醒：\(error.localizedDescription)"
                await restoreScheduledAlarms(originalScheduledAffected, replacing: newlyScheduled)
                return false
            }
        }

        let retainedAlarms = (try? AlarmManager.shared.alarms) ?? []
        let retainedIDs = Set(retainedAlarms.map(\.id))
        guard scheduled.allSatisfy({ retainedIDs.contains($0.id) }) else {
            AppLogger.error("系统未保留全部计划闹钟，已恢复提交前的闹钟。")
            lastSubmissionErrorMessage = "系统未保留全部计划闹钟，原有计划未被覆盖。"
            await restoreScheduledAlarms(originalScheduledAffected, replacing: newlyScheduled)
            return false
        }
#else
        let pendingBefore = await notifications.pendingNotificationRequests()
        let pendingIDs = Set(pendingBefore.map(\.identifier))
        let selectedIDsBySlot = Dictionary(uniqueKeysWithValues: scheduled.map {
            (ReminderSchedule.slotIdentifier(for: $0.remindAt), $0.id)
        })
        let deletionOnlySlots = deletionSlots.subtracting(upsertSlots)
        let preRemovedIDs = Set(old.compactMap { reminder -> String? in
            let slot = ReminderSchedule.slotIdentifier(for: reminder.remindAt)
            if deletionOnlySlots.contains(slot) { return reminder.id.uuidString }
            if upsertSlots.contains(slot), selectedIDsBySlot[slot] != reminder.id { return reminder.id.uuidString }
            return nil
        })
        let newPendingCount = scheduled.filter { !pendingIDs.contains($0.id.uuidString) }.count
        let retainedPendingCount = pendingBefore.count - preRemovedIDs.filter(pendingIDs.contains).count
        guard retainedPendingCount + newPendingCount <= maximumPendingNotificationCount else {
            AppLogger.error("待处理通知数量已达系统上限，未修改计划。")
            lastSubmissionErrorMessage = "待处理通知数量已达系统上限，原有计划未被覆盖。"
            return false
        }

        let originalPendingAffected = old.filter { pendingIDs.contains($0.id.uuidString) }
        notifications.removePendingNotificationRequests(withIdentifiers: Array(preRemovedIDs))
        for reminder in scheduled {
            do {
                try await notifications.add(notificationRequest(for: reminder))
            } catch {
                AppLogger.error("周计划通知安排失败：\(error.localizedDescription)")
                lastSubmissionErrorMessage = "未能安排提醒：\(error.localizedDescription)"
                await restorePendingRequests(originalPendingAffected, replacing: scheduled)
                return false
            }
        }

        let pendingAfter = await notifications.pendingNotificationRequests()
        let retainedIDs = Set(pendingAfter.map(\.identifier))
        guard scheduled.allSatisfy({ retainedIDs.contains($0.id.uuidString) }) else {
            AppLogger.error("系统未保留全部计划提醒，已恢复提交前的通知。")
            lastSubmissionErrorMessage = "系统未保留全部计划提醒，原有计划未被覆盖。"
            await restorePendingRequests(originalPendingAffected, replacing: scheduled)
            return false
        }
#endif

        reminders.removeAll { reminder in
            reminder.remindAt <= now || old.contains { $0.id == reminder.id }
        }
        reminders.append(contentsOf: scheduled)
        save()

        let existing = weeklyArchives.first { $0.id == ReminderSchedule.weekIdentifier(forMonday: monday) }
        var mergedDays = existing?.days ?? days.enumerated().map { index, date in
            WeeklyPlanDay(weekdayIndex: index, date: date)
        }
        for change in normalizedChanges {
            let date = ReminderSchedule.beijingCalendar.startOfDay(for: change.date)
            guard let index = mergedDays.firstIndex(where: {
                ReminderSchedule.beijingCalendar.startOfDay(for: $0.date) == date
            }) else { continue }
            var day = mergedDays[index]
            day.entries.removeAll { change.deletedTimeSeconds.contains($0.timeSeconds) }
            day.suppressedTemplateTimes = Array(Set(day.suppressedTemplateTimes + Array(change.deletedTimeSeconds))).sorted()
            for (remindAt, entry) in upserts where ReminderSchedule.beijingCalendar.startOfDay(for: remindAt) == date {
                day.entries.removeAll { $0.timeSeconds == entry.timeSeconds }
                day.entries.append(entry)
                day.suppressedTemplateTimes.removeAll { $0 == entry.timeSeconds }
            }
            day.entries.sort { $0.timeSeconds < $1.timeSeconds }
            mergedDays[index] = day
        }

        let archive = WeeklyPlanArchive(
            weekStart: monday,
            weekEnd: window.end,
            days: mergedDays,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now
        )
        weeklyArchives.removeAll { $0.id == archive.id }
        weeklyArchives.append(archive)
        weeklyArchives.sort { $0.weekStart > $1.weekStart }
        saveArchives()
        return true
    }

    nonisolated static func alarmDisplayContent(for content: String) -> String {
        let normalized = content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return normalized.isEmpty ? "计划提醒" : normalized
    }

#if os(iOS) && canImport(AlarmKit)
    nonisolated private static func scheduleAlarm(
        for reminder: InfinityReminder,
        snoozeMinutes: Int
    ) async throws {
        let configuration = alarmConfiguration(for: reminder, snoozeMinutes: snoozeMinutes)
        _ = try await AlarmManager.shared.schedule(id: reminder.id, configuration: configuration)
    }

    nonisolated private static func alarmConfiguration(
        for reminder: InfinityReminder,
        snoozeMinutes: Int
    ) -> AlarmManager.AlarmConfiguration<ReminderAlarmMetadata> {
        let displayContent = alarmDisplayContent(for: reminder.content)
        let title = LocalizedStringResource("\(displayContent)")
        let snoozeButton = AlarmButton(
            text: "稍后提醒",
            textColor: .white,
            systemImageName: "zzz"
        )
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(
                title: title,
                secondaryButton: snoozeButton,
                secondaryButtonBehavior: .countdown
            )
        } else {
            alert = AlarmPresentation.Alert(
                title: title,
                stopButton: AlarmButton(
                    text: "停止",
                    textColor: .white,
                    systemImageName: "stop.circle"
                ),
                secondaryButton: snoozeButton,
                secondaryButtonBehavior: .countdown
            )
        }
        let countdown = AlarmPresentation.Countdown(
            title: LocalizedStringResource("\(displayContent) · 稍后提醒")
        )
        let presentation = AlarmPresentation(alert: alert, countdown: countdown)
        let attributes = AlarmAttributes(
            presentation: presentation,
            metadata: ReminderAlarmMetadata(
                content: displayContent,
                scheduledAt: reminder.remindAt,
                snoozeMinutes: snoozeMinutes
            ),
            tintColor: .orange
        )
        return AlarmManager.AlarmConfiguration(
            countdownDuration: .init(
                preAlert: nil,
                postAlert: TimeInterval(max(1, snoozeMinutes) * 60)
            ),
            schedule: .fixed(reminder.remindAt),
            attributes: attributes,
            sound: .default
        )
    }

    private func restoreScheduledAlarms(_ old: [InfinityReminder], replacing scheduled: [InfinityReminder]) async {
        for reminder in scheduled {
            try? AlarmManager.shared.cancel(id: reminder.id)
        }
        for reminder in old {
            do {
                try await Self.scheduleAlarm(for: reminder, snoozeMinutes: snoozeMinutes)
            } catch {
                AppLogger.error("周计划闹钟回滚失败：\(error.localizedDescription)")
            }
        }
    }

    private static func mapAuthorizationState(_ state: AlarmManager.AuthorizationState) -> ReminderAuthorizationStatus {
        switch state {
        case .notDetermined: .notDetermined
        case .authorized: .authorized
        case .denied: .denied
        @unknown default: .denied
        }
    }
#else
    private func registerNotificationCategories() {
        let snoozeAction = UNNotificationAction(
            identifier: Self.snoozeActionIdentifier,
            title: "稍后提醒（\(snoozeMinutes) 分钟）",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: Self.snoozeCategoryIdentifier,
            actions: [snoozeAction],
            intentIdentifiers: [],
            options: []
        )
        notifications.setNotificationCategories([category])
    }

    private func restorePendingRequests(_ old: [InfinityReminder], replacing scheduled: [InfinityReminder]) async {
        notifications.removePendingNotificationRequests(withIdentifiers: scheduled.map { $0.id.uuidString })
        for reminder in old {
            do {
                try await notifications.add(notificationRequest(for: reminder))
            } catch {
                AppLogger.error("周计划通知回滚失败：\(error.localizedDescription)")
            }
        }
    }

    private func notificationRequest(for reminder: InfinityReminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Infinity"
        content.body = reminder.content
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.categoryIdentifier = Self.snoozeCategoryIdentifier
        content.userInfo = [
            "snoozeMinutes": snoozeMinutes,
            "reminderContent": reminder.content
        ]

        let calendar = ReminderSchedule.beijingCalendar
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.remindAt)
        components.timeZone = ReminderSchedule.beijingTimeZone
        return UNNotificationRequest(
            identifier: reminder.id.uuidString,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        )
    }
#endif

    private func load() {
        let storedSnooze = defaults.integer(forKey: snoozeStorageKey)
        if Self.supportedSnoozeMinutes.contains(storedSnooze) {
            snoozeMinutes = storedSnooze
        }
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([InfinityReminder].self, from: data) {
            reminders = decoded
            pruneExpiredReminders()
        }
        if let archiveData = defaults.data(forKey: archiveStorageKey),
           let archives = try? JSONDecoder().decode([WeeklyPlanArchive].self, from: archiveData) {
            weeklyArchives = archives.sorted { $0.weekStart > $1.weekStart }
        }
        if let templateData = defaults.data(forKey: templateStorageKey),
           let savedTemplates = try? JSONDecoder().decode([WeeklyPlanTemplate].self, from: templateData) {
            templates = savedTemplates.sorted { $0.timeSeconds < $1.timeSeconds }
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(reminders) else { return }
        defaults.set(data, forKey: storageKey)
    }

    private func saveArchives() {
        guard let data = try? JSONEncoder().encode(weeklyArchives) else { return }
        defaults.set(data, forKey: archiveStorageKey)
    }

    private func saveTemplates() {
        guard let data = try? JSONEncoder().encode(templates) else { return }
        defaults.set(data, forKey: templateStorageKey)
    }

    func refreshAuthorizationStatus() {
#if os(iOS) && canImport(AlarmKit)
        authorizationStatus = Self.mapAuthorizationState(AlarmManager.shared.authorizationState)
#else
        notifications.getNotificationSettings { [weak self] settings in
            let status: ReminderAuthorizationStatus
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                status = .authorized
            case .notDetermined:
                status = .notDetermined
            case .denied:
                status = .denied
            @unknown default:
                status = .denied
            }
            Task { @MainActor in self?.authorizationStatus = status }
        }
#endif
    }
}

#if !(os(iOS) && canImport(AlarmKit))
private final class ReminderNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound, .badge]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == "infinity-reminder-snooze-action" else { return }
        let userInfo = response.notification.request.content.userInfo
        let minutes = (userInfo["snoozeMinutes"] as? Int) ?? ReminderStore.defaultSnoozeMinutes
        let body = (userInfo["reminderContent"] as? String) ?? response.notification.request.content.body

        let content = UNMutableNotificationContent()
        content.title = "Infinity · 稍后提醒"
        content.body = body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.categoryIdentifier = "infinity-reminder-snooze-category"
        content.userInfo = [
            "snoozeMinutes": minutes,
            "reminderContent": body
        ]
        let request = UNNotificationRequest(
            identifier: "infinity-snooze-\(UUID().uuidString)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(max(1, minutes) * 60), repeats: false)
        )
        do {
            try await center.add(request)
        } catch {
            AppLogger.error("稍后提醒安排失败：\(error.localizedDescription)")
        }
    }
}
#endif

#if DEBUG
enum DebugReminderError: LocalizedError {
    case permissionDenied
    case notRetainedBySystem
    case schedulingFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            "闹钟/提醒权限未开启，请前往系统设置允许 Infinity 创建强提醒。"
        case .notRetainedBySystem:
            "系统没有保留测试闹钟请求。"
        case .schedulingFailed(let message):
            "测试闹钟安排失败：\(message)"
        }
    }
}
#endif

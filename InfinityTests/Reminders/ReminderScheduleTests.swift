import Foundation
import Testing
@testable import Infinity

struct ReminderScheduleTests {
    private let calendar = ReminderSchedule.beijingCalendar

    @Test func nextWeekRunsFromFollowingMondayThroughSundayAtSevenThirty() throws {
        let currentMonday = try #require(calendar.date(from: DateComponents(
            timeZone: ReminderSchedule.beijingTimeZone,
            year: 2026,
            month: 11,
            day: 23,
            hour: 8
        )))
        let dates = ReminderSchedule.nextWeekDates(from: currentMonday)

        #expect(dates.count == 7)
        #expect(calendar.component(.day, from: dates[0]) == 30)
        #expect(calendar.component(.weekday, from: dates[0]) == 2)
        #expect(calendar.component(.weekday, from: dates[6]) == 1)
        #expect(dates.allSatisfy {
            calendar.component(.hour, from: $0) == 7
                && calendar.component(.minute, from: $0) == 30
                && calendar.component(.second, from: $0) == 0
        })
    }

    @Test func nextWeekCutoffIsSundayBeforeTheNextMonday() throws {
        let currentMonday = try #require(calendar.date(from: DateComponents(
            timeZone: ReminderSchedule.beijingTimeZone,
            year: 2026, month: 11, day: 23, hour: 8
        )))
        let window = try #require(ReminderSchedule.nextWeekWindow(from: currentMonday))
        let cutoff = calendar.dateComponents([.weekday, .hour, .minute, .second], from: window.cutoff)

        #expect(cutoff.weekday == 1)
        #expect(cutoff.hour == 23)
        #expect(cutoff.minute == 59)
        #expect(cutoff.second == 59)
        #expect(window.end > window.start)
    }

    @Test func dailySchedulePreservesBeijingDateAndSelectedSecond() throws {
        let input = try #require(calendar.date(from: DateComponents(
            timeZone: ReminderSchedule.beijingTimeZone,
            year: 2026,
            month: 12,
            day: 8,
            hour: 14,
            minute: 35,
            second: 11
        )))
        let result = try #require(ReminderSchedule.settingSecond(47, on: input))
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: result)

        #expect(components.year == 2026)
        #expect(components.month == 12)
        #expect(components.day == 8)
        #expect(components.hour == 14)
        #expect(components.minute == 35)
        #expect(components.second == 47)
    }

    @MainActor
    @Test func snoozeMinutesDefaultsToFiveAndPersistsSupportedSelection() throws {
        let suiteName = "infinity.tests.snooze.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ReminderStore(defaults: defaults)
        #expect(store.snoozeMinutes == 5)

        store.setSnoozeMinutes(9)
        #expect(store.snoozeMinutes == 9)

        store.setSnoozeMinutes(999)
        #expect(store.snoozeMinutes == 9)

        let reloaded = ReminderStore(defaults: defaults)
        #expect(reloaded.snoozeMinutes == 9)
    }

    @MainActor
    @Test func replaceTemplatesDeduplicatesSortsAndPersists() throws {
        let suiteName = "infinity.tests.templates.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let day = try #require(calendar.date(from: DateComponents(
            timeZone: ReminderSchedule.beijingTimeZone,
            year: 2026, month: 12, day: 14, hour: 10
        )))
        let earlierDay = try #require(calendar.date(byAdding: .day, value: -1, to: day))
        let laterDay = try #require(calendar.date(byAdding: .day, value: 1, to: day))

        let store = ReminderStore(defaults: defaults)
        store.replaceTemplates([
            WeeklyPlanTemplate(timeSeconds: 18 * 3600, content: "  复盘  ", effectiveFrom: day),
            WeeklyPlanTemplate(timeSeconds: 7 * 3600, content: "晨读", effectiveFrom: day),
            WeeklyPlanTemplate(timeSeconds: 12 * 3600, content: "   ", effectiveFrom: day),
            WeeklyPlanTemplate(timeSeconds: 7 * 3600, content: "晨跑", effectiveFrom: day)
        ])

        #expect(store.templates.count == 2)
        #expect(store.templates[0].timeSeconds == 7 * 3600)
        #expect(store.templates[0].content == "晨跑")
        #expect(store.templates[1].timeSeconds == 18 * 3600)
        #expect(store.templates[1].content == "复盘")
        #expect(store.isTemplate(timeSeconds: 7 * 3600, content: "晨跑", on: day))
        #expect(store.isTemplate(timeSeconds: 7 * 3600, content: "晨跑", on: laterDay))
        #expect(!store.isTemplate(timeSeconds: 7 * 3600, content: "晨跑", on: earlierDay))

        let reloaded = ReminderStore(defaults: defaults)
        #expect(reloaded.templates == store.templates)
    }

    @MainActor
    @Test func loadPrunesExpiredRemindersWhileKeepingFutureOnes() throws {
        let suiteName = "infinity.tests.prune.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let pastDate = Date().addingTimeInterval(-3600)
        let futureDate = Date().addingTimeInterval(3600 * 24)
        let seeded = [
            InfinityReminder(remindAt: pastDate, content: "已过期计划"),
            InfinityReminder(remindAt: futureDate, content: "未来计划")
        ]
        defaults.set(try JSONEncoder().encode(seeded), forKey: "infinity-reminders-v2")

        let store = ReminderStore(defaults: defaults)
        #expect(store.scheduledEntries(for: pastDate).isEmpty)
        #expect(store.scheduledEntries(for: futureDate).map(\.content) == ["未来计划"])
    }

    @Test func modifyingTemplateSyncsSubsequentDaysWithoutChangingEarlierDays() throws {
        let baseDate = try #require(calendar.date(from: DateComponents(
            timeZone: ReminderSchedule.beijingTimeZone,
            year: 2026, month: 11, day: 25, hour: 10
        )))
        let days = ReminderSchedule.nextWeekDays(from: baseDate)
        #expect(days.count == 7)

        let slot = 7 * 3600
        var rowsByDay: [Date: [PlanDraftRow]] = [:]
        for (index, date) in days.enumerated() {
            if index == 4 {
                // Friday has an independent non-template plan
                rowsByDay[date] = [PlanDraftRow(timeSeconds: slot, content: "周五例会", originalContent: "周五例会", isPersisted: true)]
            } else {
                rowsByDay[date] = [PlanDraftRow(timeSeconds: slot)]
            }
        }

        var draft = WeeklyPlanDraftState(weekDates: days, rowsByDay: rowsByDay, templates: [])

        // 1. Write Monday 07:00 = "晨读" and mark as template -> fills Tue/Wed/Thu/Sat/Sun (not Fri)
        let mondayRowID = try #require(draft.rowsByDay[days[0]]?.first?.id)
        draft.updateContent(rowID: mondayRowID, dayIndex: 0, to: "晨读")
        draft.toggleTemplate(rowID: mondayRowID, dayIndex: 0)

        #expect(draft.rowsByDay[days[0]]?.first?.content == "晨读")
        #expect(draft.rowsByDay[days[1]]?.first?.content == "晨读")
        #expect(draft.rowsByDay[days[2]]?.first?.content == "晨读")
        #expect(draft.rowsByDay[days[3]]?.first?.content == "晨读")
        #expect(draft.rowsByDay[days[4]]?.first?.content == "周五例会")
        #expect(draft.rowsByDay[days[5]]?.first?.content == "晨读")
        #expect(draft.rowsByDay[days[6]]?.first?.content == "晨读")

        // 2. Edit Wednesday (dayIndex 2) template row: "晨读" -> "晨跑"
        //    Mon & Tue MUST stay "晨读"; Wed, Thu, Sat, Sun MUST sync to "晨跑"; Fri stays "周五例会".
        let wednesdayRowID = try #require(draft.rowsByDay[days[2]]?.first?.id)
        draft.updateContent(rowID: wednesdayRowID, dayIndex: 2, to: "晨跑")

        #expect(draft.rowsByDay[days[0]]?.first?.content == "晨读")
        #expect(draft.rowsByDay[days[1]]?.first?.content == "晨读")
        #expect(draft.rowsByDay[days[2]]?.first?.content == "晨跑")
        #expect(draft.rowsByDay[days[3]]?.first?.content == "晨跑")
        #expect(draft.rowsByDay[days[4]]?.first?.content == "周五例会")
        #expect(draft.rowsByDay[days[5]]?.first?.content == "晨跑")
        #expect(draft.rowsByDay[days[6]]?.first?.content == "晨跑")

        // Template effectiveFrom is updated to Wednesday so future weeks inherit "晨跑"
        let persistedTemplates = draft.normalizedTemplatesForPersistence()
        #expect(persistedTemplates.count == 1)
        #expect(persistedTemplates[0].content == "晨跑")
        #expect(persistedTemplates[0].effectiveFrom == calendar.startOfDay(for: days[2]))
    }

    @Test func clearingAndRetypingTemplateRowKeepsTimelineSyncAlive() throws {
        let baseDate = try #require(calendar.date(from: DateComponents(
            timeZone: ReminderSchedule.beijingTimeZone,
            year: 2026, month: 11, day: 25, hour: 10
        )))
        let days = ReminderSchedule.nextWeekDays(from: baseDate)
        let slot = 12 * 3600
        let rowsByDay = Dictionary(uniqueKeysWithValues: days.map {
            ($0, [PlanDraftRow(timeSeconds: slot, content: "午休", originalContent: "午休", isPersisted: true, followsTemplate: true)])
        })
        let initialTemplate = WeeklyPlanTemplate(timeSeconds: slot, content: "午休", effectiveFrom: days[0])
        var draft = WeeklyPlanDraftState(weekDates: days, rowsByDay: rowsByDay, templates: [initialTemplate])

        let thursdayRowID = try #require(draft.rowsByDay[days[3]]?.first?.id)
        draft.updateContent(rowID: thursdayRowID, dayIndex: 3, to: "")
        draft.updateContent(rowID: thursdayRowID, dayIndex: 3, to: "午间散步")

        // Mon-Wed untouched
        #expect(draft.rowsByDay[days[0]]?.first?.content == "午休")
        #expect(draft.rowsByDay[days[1]]?.first?.content == "午休")
        #expect(draft.rowsByDay[days[2]]?.first?.content == "午休")
        // Thu-Sun synced
        #expect(draft.rowsByDay[days[3]]?.first?.content == "午间散步")
        #expect(draft.rowsByDay[days[4]]?.first?.content == "午间散步")
        #expect(draft.rowsByDay[days[5]]?.first?.content == "午间散步")
        #expect(draft.rowsByDay[days[6]]?.first?.content == "午间散步")
    }

    @Test func alarmDisplayContentNormalizesWhitespaceAndPreservesContent() {
        #expect(ReminderStore.alarmDisplayContent(for: "  背单词 50%  ") == "背单词 50%")
        #expect(ReminderStore.alarmDisplayContent(for: "第一行\n\n  第二行  \n第三行") == "第一行 第二行 第三行")
        #expect(ReminderStore.alarmDisplayContent(for: "   \n  ") == "计划提醒")
    }
}

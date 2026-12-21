import Foundation

struct PlanDraftRow: Identifiable, Equatable, Sendable {
    let id: UUID
    let timeSeconds: Int
    var content: String
    var originalContent: String?
    var isPersisted: Bool
    var followsTemplate: Bool

    init(
        id: UUID = UUID(),
        timeSeconds: Int,
        content: String = "",
        originalContent: String? = nil,
        isPersisted: Bool = false,
        followsTemplate: Bool = false
    ) {
        self.id = id
        self.timeSeconds = timeSeconds
        self.content = content
        self.originalContent = originalContent
        self.isPersisted = isPersisted
        self.followsTemplate = followsTemplate
    }
}

/// Manages weekly plan editor draft rows and template timeline rules without scheduling alarms.
struct WeeklyPlanDraftState: Sendable {
    let weekDates: [Date]
    var rowsByDay: [Date: [PlanDraftRow]]
    var deletedSlotsByDay: [Date: Set<Int>]
    var draftTemplates: [WeeklyPlanTemplate]
    let initialTemplates: [WeeklyPlanTemplate]

    init(
        weekDates: [Date],
        rowsByDay: [Date: [PlanDraftRow]],
        deletedSlotsByDay: [Date: Set<Int>] = [:],
        templates: [WeeklyPlanTemplate]
    ) {
        self.weekDates = weekDates
        self.rowsByDay = rowsByDay
        self.deletedSlotsByDay = deletedSlotsByDay
        self.draftTemplates = templates
        self.initialTemplates = templates
    }

    var hasPlanChanges: Bool {
        weekDates.contains { date in
            if !(deletedSlotsByDay[date] ?? []).isEmpty { return true }
            return (rowsByDay[date] ?? []).contains { row in
                let content = row.content.trimmingCharacters(in: .whitespacesAndNewlines)
                return !content.isEmpty && (!row.isPersisted || content != row.originalContent)
            }
        }
    }

    var hasTemplateChanges: Bool {
        normalizedTemplatesForPersistence() != initialTemplates
    }

    var canSubmit: Bool {
        hasPlanChanges || hasTemplateChanges
    }

    func isTemplateRow(_ row: PlanDraftRow, on date: Date) -> Bool {
        if row.followsTemplate {
            return true
        }
        let trimmed = row.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let targetDay = ReminderSchedule.beijingCalendar.startOfDay(for: date)
        return draftTemplates.contains {
            $0.timeSeconds == row.timeSeconds
                && $0.content == trimmed
                && targetDay >= ReminderSchedule.beijingCalendar.startOfDay(for: $0.effectiveFrom)
        }
    }

    /// Updates a row's content on `dayIndex`.
    /// If the row is a template row, all subsequent days on the timeline that follow the template
    /// are synced to the new content, while days before `dayIndex` are never modified.
    mutating func updateContent(rowID: UUID, dayIndex: Int, to value: String) {
        guard weekDates.indices.contains(dayIndex) else { return }
        let selectedDate = weekDates[dayIndex]
        guard var rows = rowsByDay[selectedDate],
              let index = rows.firstIndex(where: { $0.id == rowID }) else { return }

        let oldRow = rows[index]
        guard oldRow.content != value else { return }
        let wasTemplate = isTemplateRow(oldRow, on: selectedDate)

        rows[index].content = value
        rows[index].followsTemplate = wasTemplate
        rowsByDay[selectedDate] = rows

        guard wasTemplate else { return }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let oldTrimmed = oldRow.content.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveDay = ReminderSchedule.beijingCalendar.startOfDay(for: selectedDate)

        // Update template definition starting from selectedDate so future weeks also inherit it.
        draftTemplates.removeAll { $0.timeSeconds == oldRow.timeSeconds }
        if !trimmed.isEmpty {
            draftTemplates.append(WeeklyPlanTemplate(
                timeSeconds: oldRow.timeSeconds,
                content: trimmed,
                effectiveFrom: effectiveDay
            ))
            draftTemplates.sort { $0.timeSeconds < $1.timeSeconds }
        }

        // Days BEFORE dayIndex are intentionally untouched; disconnect their template link
        // since the template timeline now starts at selectedDate.
        for earlierDate in weekDates[..<dayIndex] {
            guard var earlierRows = rowsByDay[earlierDate],
                  let earlierIndex = earlierRows.firstIndex(where: { $0.timeSeconds == oldRow.timeSeconds }) else {
                continue
            }
            if earlierRows[earlierIndex].followsTemplate {
                earlierRows[earlierIndex].followsTemplate = false
                rowsByDay[earlierDate] = earlierRows
            }
        }

        // Sync days AFTER dayIndex that belong to the template timeline.
        for laterDate in weekDates.dropFirst(dayIndex + 1) {
            guard !(deletedSlotsByDay[laterDate] ?? []).contains(oldRow.timeSeconds) else { continue }
            guard var laterRows = rowsByDay[laterDate],
                  let laterIndex = laterRows.firstIndex(where: { $0.timeSeconds == oldRow.timeSeconds }) else {
                continue
            }
            let laterTrimmed = laterRows[laterIndex].content.trimmingCharacters(in: .whitespacesAndNewlines)
            if laterRows[laterIndex].followsTemplate || (!oldTrimmed.isEmpty && laterTrimmed == oldTrimmed) {
                laterRows[laterIndex].content = value
                laterRows[laterIndex].followsTemplate = true
                rowsByDay[laterDate] = laterRows
            }
        }
    }

    /// Toggles template status on `dayIndex`. Only pre-fills subsequent draft rows in memory;
    /// never schedules alarms or reminders.
    mutating func toggleTemplate(rowID: UUID, dayIndex: Int) {
        guard weekDates.indices.contains(dayIndex) else { return }
        let selectedDate = weekDates[dayIndex]
        guard var rows = rowsByDay[selectedDate],
              let index = rows.firstIndex(where: { $0.id == rowID }) else { return }

        let row = rows[index]
        let currentlyTemplate = isTemplateRow(row, on: selectedDate)
        let enable = !currentlyTemplate
        let trimmed = row.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if enable && trimmed.isEmpty { return }

        let previousTemplateContent = draftTemplates
            .first(where: { $0.timeSeconds == row.timeSeconds })?.content

        draftTemplates.removeAll { $0.timeSeconds == row.timeSeconds }
        if enable {
            let effectiveDay = ReminderSchedule.beijingCalendar.startOfDay(for: selectedDate)
            draftTemplates.append(WeeklyPlanTemplate(
                timeSeconds: row.timeSeconds,
                content: trimmed,
                effectiveFrom: effectiveDay
            ))
            draftTemplates.sort { $0.timeSeconds < $1.timeSeconds }
        }

        rows[index].followsTemplate = enable
        rowsByDay[selectedDate] = rows

        if !enable {
            // Unlink template on and after selectedDate without wiping user text.
            for laterDate in weekDates.dropFirst(dayIndex + 1) {
                guard var laterRows = rowsByDay[laterDate],
                      let laterIndex = laterRows.firstIndex(where: { $0.timeSeconds == row.timeSeconds }) else {
                    continue
                }
                laterRows[laterIndex].followsTemplate = false
                rowsByDay[laterDate] = laterRows
            }
            return
        }

        // Disconnect earlier days so they remain frozen before the new effectiveFrom.
        for earlierDate in weekDates[..<dayIndex] {
            guard var earlierRows = rowsByDay[earlierDate],
                  let earlierIndex = earlierRows.firstIndex(where: { $0.timeSeconds == row.timeSeconds }) else {
                continue
            }
            if earlierRows[earlierIndex].followsTemplate {
                earlierRows[earlierIndex].followsTemplate = false
                rowsByDay[earlierDate] = earlierRows
            }
        }

        // Auto-fill subsequent days' empty slots (or slots following a prior template at this time).
        for laterDate in weekDates.dropFirst(dayIndex + 1) {
            guard !(deletedSlotsByDay[laterDate] ?? []).contains(row.timeSeconds) else { continue }
            var laterRows = rowsByDay[laterDate] ?? []
            if let laterIndex = laterRows.firstIndex(where: { $0.timeSeconds == row.timeSeconds }) {
                let existingTrimmed = laterRows[laterIndex].content.trimmingCharacters(in: .whitespacesAndNewlines)
                let isPreviousTemplate = laterRows[laterIndex].followsTemplate
                    || (previousTemplateContent != nil && existingTrimmed == previousTemplateContent)
                let isEmptyUnpersisted = !laterRows[laterIndex].isPersisted && existingTrimmed.isEmpty
                guard isEmptyUnpersisted || isPreviousTemplate else { continue }
                laterRows[laterIndex].content = trimmed
                laterRows[laterIndex].followsTemplate = true
            } else {
                laterRows.append(PlanDraftRow(
                    timeSeconds: row.timeSeconds,
                    content: trimmed,
                    followsTemplate: true
                ))
            }
            laterRows.sort { $0.timeSeconds < $1.timeSeconds }
            rowsByDay[laterDate] = laterRows
        }
    }

    mutating func delete(rowID: UUID, dayIndex: Int) {
        guard weekDates.indices.contains(dayIndex) else { return }
        let selectedDate = weekDates[dayIndex]
        var rows = rowsByDay[selectedDate] ?? []
        guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
        let row = rows.remove(at: index)
        rowsByDay[selectedDate] = rows
        if row.isPersisted || isTemplateRow(row, on: selectedDate) {
            deletedSlotsByDay[selectedDate, default: []].insert(row.timeSeconds)
        }
    }

    mutating func addCustomTime(_ timeSeconds: Int, dayIndex: Int) -> Bool {
        guard weekDates.indices.contains(dayIndex) else { return false }
        let selectedDate = weekDates[dayIndex]
        guard !(rowsByDay[selectedDate] ?? []).contains(where: { $0.timeSeconds == timeSeconds }) else {
            return false
        }
        rowsByDay[selectedDate, default: []].append(PlanDraftRow(timeSeconds: timeSeconds))
        rowsByDay[selectedDate]?.sort { $0.timeSeconds < $1.timeSeconds }
        return true
    }

    func normalizedTemplatesForPersistence() -> [WeeklyPlanTemplate] {
        draftTemplates
            .compactMap { template -> WeeklyPlanTemplate? in
                let trimmed = template.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard (0..<86_400).contains(template.timeSeconds), !trimmed.isEmpty else { return nil }
                return WeeklyPlanTemplate(
                    timeSeconds: template.timeSeconds,
                    content: trimmed,
                    effectiveFrom: ReminderSchedule.beijingCalendar.startOfDay(for: template.effectiveFrom)
                )
            }
            .sorted { $0.timeSeconds < $1.timeSeconds }
    }

    func makeSubmissionChanges() -> [WeeklyPlanDayChange] {
        weekDates.map { date in
            let changedEntries = (rowsByDay[date] ?? []).compactMap { row -> WeeklyPlanEntry? in
                let content = row.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !content.isEmpty, (!row.isPersisted || content != row.originalContent) else { return nil }
                return WeeklyPlanEntry(timeSeconds: row.timeSeconds, content: content)
            }
            return WeeklyPlanDayChange(
                date: date,
                entries: changedEntries,
                deletedTimeSeconds: deletedSlotsByDay[date] ?? []
            )
        }
    }
}

import SwiftUI
import UniformTypeIdentifiers

struct ReminderListView: View {
    @ObservedObject var store: ReminderStore
    @State private var presentedSheet: ReminderSheet?
#if DEBUG
    @State private var debugNotificationMessage: String?
#endif

    init(store: ReminderStore = .shared) {
        self.store = store
    }

    var body: some View {
        Color.clear
            .ignoresSafeArea()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("新增计划", systemImage: "plus") {
                            presentedSheet = .editor
                        }
                        Button("计划存档", systemImage: "archivebox") {
                            presentedSheet = .archive
                        }
                        Button("桌面宠物", systemImage: "pawprint") {
                            presentedSheet = .pet
                        }
                        Menu("稍后提醒 · \(store.snoozeMinutes) 分钟", systemImage: "zzz") {
                            ForEach(ReminderStore.supportedSnoozeMinutes, id: \.self) { minutes in
                                Button {
                                    store.setSnoozeMinutes(minutes)
                                } label: {
                                    if store.snoozeMinutes == minutes {
                                        Label("\(minutes) 分钟", systemImage: "checkmark")
                                    } else {
                                        Text("\(minutes) 分钟")
                                    }
                                }
                            }
                        }
#if DEBUG
                        Divider()
                        Button("10 秒测试闹钟", systemImage: "alarm") {
                            scheduleDebugAlarm()
                        }
#endif
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("计划选项")
                }
            }
            .task {
                if store.authorizationStatus == .notDetermined {
                    await store.requestPermission()
                }
                await store.syncScheduledAlarmsIfNeeded()
            }
            .sheet(item: $presentedSheet) { sheet in
                switch sheet {
                case .editor:
                    ReminderEditor(store: store)
                case .archive:
                    WeeklyPlanArchiveView(store: store)
                case .pet:
                    NavigationStack {
                        DesktopPetView()
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("完成") { presentedSheet = nil }
                                }
                            }
                    }
                }
            }
#if DEBUG
            .alert("测试闹钟", isPresented: Binding(
                get: { debugNotificationMessage != nil },
                set: { if !$0 { debugNotificationMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(debugNotificationMessage ?? "")
            }
#endif
    }

#if DEBUG
    private func scheduleDebugAlarm() {
        Task {
            switch await store.scheduleDebugAlarm() {
            case .success(let fireDate):
                debugNotificationMessage = "已注册测试闹钟，将在约 10 秒后响铃（\(fireDate.formatted(date: .omitted, time: .standard))），支持 \(store.snoozeMinutes) 分钟稍后提醒。"
            case .failure(let error):
                debugNotificationMessage = error.localizedDescription
            }
        }
    }
#endif
}

private enum ReminderSheet: String, Identifiable {
    case editor
    case archive
    case pet
    var id: String { rawValue }
}

private struct ReminderEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: ReminderStore
    @State private var selectedDayIndex = 0
    @State private var draft: WeeklyPlanDraftState
    @State private var isChoosingCustomTime = false
    @State private var customTime = Date()
    @State private var showsDuplicateTime = false
    @State private var isSubmitting = false
    @State private var showsSubmissionError = false

    private static let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    init(store: ReminderStore) {
        self.store = store
        let dates = ReminderSchedule.nextWeekDays()
        let initialRows = Self.makeInitialRows(store: store, dates: dates)
        _draft = State(initialValue: WeeklyPlanDraftState(
            weekDates: dates,
            rowsByDay: initialRows,
            templates: store.templates
        ))
    }

    private var weekDates: [Date] { draft.weekDates }
    private var selectedDate: Date { weekDates[selectedDayIndex] }
    private var selectedRows: [PlanDraftRow] { draft.rowsByDay[selectedDate] ?? [] }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Button {
                            selectedDayIndex -= 1
                        } label: {
                            Image(systemName: "chevron.left")
                                .frame(minWidth: 40, minHeight: 40)
                        }
                        .disabled(selectedDayIndex == 0 || isSubmitting)
                        .accessibilityLabel("前一天")

                        Spacer()
                        VStack(spacing: 3) {
                            Text(Self.weekdays[selectedDayIndex])
                                .font(.headline)
                            Text(selectedDate, format: .dateTime.year().month().day())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()

                        Button {
                            selectedDayIndex += 1
                        } label: {
                            Image(systemName: "chevron.right")
                                .frame(minWidth: 40, minHeight: 40)
                        }
                        .disabled(selectedDayIndex == weekDates.count - 1 || isSubmitting)
                        .accessibilityLabel("后一天")
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                }

                Section("提醒时间 · 北京时间") {
                    ForEach(selectedRows) { row in
                        planRow(row)
                    }
                    Button("添加自定义时间", systemImage: "plus") {
                        customTime = ReminderSchedule.date(for: selectedDate, timeSeconds: 9 * 3600) ?? Date()
                        isChoosingCustomTime = true
                    }
                }
            }
            .environment(\.timeZone, ReminderSchedule.beijingTimeZone)
            .disabled(isSubmitting)
            .navigationTitle("新增计划")
            .interactiveDismissDisabled(isSubmitting)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(isSubmitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("提交") { submit() }
                        .disabled(!canSubmit || isSubmitting)
                }
            }
            .sheet(isPresented: $isChoosingCustomTime) {
                NavigationStack {
                    Form {
                        DatePicker("提醒时间", selection: $customTime, displayedComponents: .hourAndMinute)
#if os(iOS)
                            .datePickerStyle(.wheel)
#endif
                    }
                    .environment(\.timeZone, ReminderSchedule.beijingTimeZone)
                    .navigationTitle("自定义时间")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { isChoosingCustomTime = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("添加") { addCustomTime() }
                        }
                    }
                }
                .presentationDetents([.medium])
            }
            .alert("该时间已存在", isPresented: $showsDuplicateTime) {
                Button("好", role: .cancel) {}
            } message: {
                Text("同一天的同一时刻只保留一个计划。")
            }
            .alert("未能保存计划", isPresented: $showsSubmissionError) {
                Button("好", role: .cancel) {}
            } message: {
                Text(store.lastSubmissionErrorMessage ?? "请检查闹钟权限和提醒时间。原有计划未被覆盖。")
            }
        }
    }

    private var canSubmit: Bool {
        draft.canSubmit
    }

    private func planRow(_ row: PlanDraftRow) -> some View {
        let isTemplate = draft.isTemplateRow(row, on: selectedDate)
        return HStack(alignment: .top, spacing: 12) {
            Text(Self.timeLabel(row.timeSeconds))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .leading)
                TextField("计划内容", text: contentBinding(for: row), axis: .vertical)
                    .lineLimit(1...3)
            if isTemplate {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .foregroundStyle(.tint)
                    .accessibilityLabel("固定模板")
            }
        }
        .padding(.vertical, 3)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                delete(row)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                toggleTemplate(row)
            } label: {
                Label(isTemplate ? "取消模板" : "固定模板", systemImage: isTemplate ? "pin.slash" : "pin")
            }
            .tint(.orange)
            .disabled(!isTemplate && row.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .contextMenu {
            Button(isTemplate ? "取消固定模板" : "设为固定模板", systemImage: isTemplate ? "pin.slash" : "pin") {
                toggleTemplate(row)
            }
            .disabled(!isTemplate && row.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("删除计划", systemImage: "trash", role: .destructive) {
                delete(row)
            }
        }
    }

    private func contentBinding(for row: PlanDraftRow) -> Binding<String> {
        Binding(
            get: { draft.rowsByDay[selectedDate]?.first(where: { $0.id == row.id })?.content ?? "" },
            set: { value in
                draft.updateContent(rowID: row.id, dayIndex: selectedDayIndex, to: value)
            }
        )
    }

    private func delete(_ row: PlanDraftRow) {
        draft.delete(rowID: row.id, dayIndex: selectedDayIndex)
    }

    private func toggleTemplate(_ row: PlanDraftRow) {
        draft.toggleTemplate(rowID: row.id, dayIndex: selectedDayIndex)
    }

    private func addCustomTime() {
        let seconds = ReminderSchedule.timeSeconds(for: customTime) / 60 * 60
        guard draft.addCustomTime(seconds, dayIndex: selectedDayIndex) else {
            showsDuplicateTime = true
            return
        }
        isChoosingCustomTime = false
    }

    private func submit() {
        let templateSnapshot = draft.normalizedTemplatesForPersistence()
        if !draft.hasPlanChanges {
            if draft.hasTemplateChanges {
                store.replaceTemplates(templateSnapshot)
            }
            dismiss()
            return
        }

        isSubmitting = true
        let changes = draft.makeSubmissionChanges()

        Task {
            let saved = await store.applyWeeklyPlanChanges(changes)
            isSubmitting = false
            if saved {
                store.replaceTemplates(templateSnapshot)
                dismiss()
            } else {
                showsSubmissionError = true
            }
        }
    }

    private static func makeInitialRows(store: ReminderStore, dates: [Date]) -> [Date: [PlanDraftRow]] {
        let monday = dates.first ?? Date()
        let archiveID = ReminderSchedule.weekIdentifier(forMonday: monday)
        let archive = store.weeklyArchives.first { $0.id == archiveID }
        let calendar = ReminderSchedule.beijingCalendar
        var result: [Date: [PlanDraftRow]] = [:]

        for date in dates {
            var rows = ReminderSchedule.defaultTimes.map { PlanDraftRow(timeSeconds: $0) }
            let archivedDay = archive?.days.first {
                calendar.startOfDay(for: $0.date) == calendar.startOfDay(for: date)
            }
            let savedEntries = (archivedDay?.entries ?? []) + store.scheduledEntries(for: date)
            for entry in savedEntries {
                let matchesTemplate = store.isTemplate(
                    timeSeconds: entry.timeSeconds,
                    content: entry.content,
                    on: date
                )
                if let existingIndex = rows.firstIndex(where: { $0.timeSeconds == entry.timeSeconds }) {
                    rows[existingIndex].content = entry.content
                    rows[existingIndex].originalContent = entry.content
                    rows[existingIndex].isPersisted = true
                    rows[existingIndex].followsTemplate = matchesTemplate
                } else {
                    rows.append(PlanDraftRow(
                        timeSeconds: entry.timeSeconds,
                        content: entry.content,
                        originalContent: entry.content,
                        isPersisted: true,
                        followsTemplate: matchesTemplate
                    ))
                }
            }

            for template in store.templates {
                guard calendar.startOfDay(for: date) >= calendar.startOfDay(for: template.effectiveFrom) else { continue }
                guard !(archivedDay?.suppressedTemplateTimes.contains(template.timeSeconds) ?? false) else { continue }
                if let rowIndex = rows.firstIndex(where: { $0.timeSeconds == template.timeSeconds }) {
                    if !rows[rowIndex].isPersisted,
                       rows[rowIndex].content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        rows[rowIndex].content = template.content
                        rows[rowIndex].followsTemplate = true
                    }
                } else {
                    rows.append(PlanDraftRow(
                        timeSeconds: template.timeSeconds,
                        content: template.content,
                        followsTemplate: true
                    ))
                }
            }
            rows.sort { $0.timeSeconds < $1.timeSeconds }
            result[date] = rows
        }
        return result
    }

    private static func timeLabel(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 3600, (seconds % 3600) / 60)
    }
}

private struct WeeklyPlanArchiveView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: ReminderStore
    @State private var isExporting = false

    private let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    var body: some View {
        NavigationStack {
            Group {
                if store.weeklyArchives.isEmpty {
                    ContentUnavailableView("暂无计划存档", systemImage: "archivebox", description: Text("提交计划后会自动保存。"))
                } else {
                    List {
                        ForEach(groupedYears, id: \.year) { yearGroup in
                            DisclosureGroup("\(yearGroup.year) 年") {
                                ForEach(yearGroup.quarters, id: \.quarter) { quarterGroup in
                                    DisclosureGroup("Q\(quarterGroup.quarter)") {
                                        ForEach(quarterGroup.archives) { archive in
                                            DisclosureGroup(archive.id) {
                                                ForEach(archive.days, id: \.weekdayIndex) { day in
                                                    DisclosureGroup(dayTitle(for: day)) {
                                                        if let legacyContent = day.legacyContent, !legacyContent.isEmpty {
                                                            LabeledContent("旧版记录（时间未记录）", value: legacyContent)
                                                        }
                                                        ForEach(day.entries.sorted { $0.timeSeconds < $1.timeSeconds }) { entry in
                                                            HStack(alignment: .top, spacing: 12) {
                                                                Text(Self.timeLabel(entry.timeSeconds))
                                                                    .font(.subheadline.monospacedDigit())
                                                                    .foregroundStyle(.secondary)
                                                                    .frame(width: 54, alignment: .leading)
                                                                Text(entry.content)
                                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                            }
                                                        }
                                                        if day.entries.isEmpty && (day.legacyContent?.isEmpty ?? true) {
                                                            Text("暂无计划")
                                                                .foregroundStyle(.tertiary)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("计划存档")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导出存档", systemImage: "square.and.arrow.up") { isExporting = true }
                }
            }
            .fileExporter(
                isPresented: $isExporting,
                document: WeeklyArchiveDocument(archives: store.weeklyArchives),
                contentType: .json,
                defaultFilename: "Infinity-计划存档"
            ) { result in
                if case let .failure(error) = result {
                    AppLogger.error("计划存档导出失败：\(error.localizedDescription)")
                }
            }
        }
    }

    private var groupedYears: [ArchiveYearGroup] {
        let calendar = ReminderSchedule.beijingCalendar
        func quarter(for archive: WeeklyPlanArchive) -> (year: Int, quarter: Int) {
            let parts = calendar.dateComponents([.year, .month], from: archive.weekStart)
            let month = parts.month ?? 1
            return (parts.year ?? 0, (month - 1) / 3 + 1)
        }
        let years = Set(store.weeklyArchives.map { quarter(for: $0).year })
        return years.sorted(by: >).map { year in
            let yearArchives = store.weeklyArchives.filter { quarter(for: $0).year == year }
            let quarterNumbers = Set(yearArchives.map { quarter(for: $0).quarter })
            let quarters = quarterNumbers.sorted(by: >).map { quarterNumber in
                ArchiveQuarterGroup(
                    quarter: quarterNumber,
                    archives: yearArchives
                        .filter { quarter(for: $0).quarter == quarterNumber }
                        .sorted { $0.weekStart > $1.weekStart }
                )
            }
            return ArchiveYearGroup(year: year, quarters: quarters)
        }
    }

    private static func timeLabel(_ seconds: Int) -> String {
        String(format: "%02d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
    }

    private static let dayDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ReminderSchedule.beijingCalendar
        formatter.timeZone = ReminderSchedule.beijingTimeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter
    }()

    private func dayTitle(for day: WeeklyPlanDay) -> String {
        let date = Self.dayDateFormatter.string(from: day.date)
        return "\(weekdays[day.weekdayIndex]) · \(date)"
    }
}

private struct ArchiveYearGroup {
    let year: Int
    let quarters: [ArchiveQuarterGroup]
}

private struct ArchiveQuarterGroup {
    let quarter: Int
    let archives: [WeeklyPlanArchive]
}

private struct WeeklyArchiveDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    private let data: Data

    init(archives: [WeeklyPlanArchive]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let ordered = archives.sorted { $0.weekStart < $1.weekStart }.map { archive in
            WeeklyPlanArchive(
                weekStart: archive.weekStart,
                weekEnd: archive.weekEnd,
                days: archive.days.sorted { $0.date < $1.date }.map { day in
                    WeeklyPlanDay(
                        weekdayIndex: day.weekdayIndex,
                        date: day.date,
                        entries: day.entries.sorted { $0.timeSeconds < $1.timeSeconds },
                        legacyContent: day.legacyContent,
                        suppressedTemplateTimes: day.suppressedTemplateTimes
                    )
                },
                createdAt: archive.createdAt,
                updatedAt: archive.updatedAt
            )
        }
        data = (try? encoder.encode(ordered)) ?? Data("[]".utf8)
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

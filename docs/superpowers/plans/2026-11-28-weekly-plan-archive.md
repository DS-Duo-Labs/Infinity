# Weekly Plan Archive Implementation Plan

> **For agentic workers:** Use `superpowers:executing-plans` to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make weekly plans the only creation flow, keep a read-only quarterly archive with one refreshable snapshot per not-yet-started week, and export archives as JSON.

**Architecture:** Add a Codable weekly snapshot model and calendar-derived identifier to the reminder domain. `ReminderStore.replaceNextWeek` will update scheduled notifications and the corresponding snapshot for the same week, while archive presentation reads snapshots without mutation. The reminder screen will use a three-dot menu to present the weekly editor or archive, and JSON export will use a system share sheet.

**Tech Stack:** SwiftUI, Foundation `Calendar`/`JSONEncoder`, UserDefaults, UserNotifications, `ShareLink` or a file exporter supported by the app's deployment targets.

**Spec:** `docs/superpowers/specs/2026-11-28-weekly-plan-archive-design.md`

## Global Constraints

- Use the existing `Asia/Shanghai` Gregorian calendar and Monday-Sunday week boundaries.
- A week belongs to the quarter containing its Monday; a week spanning a quarter boundary stays with that quarter.
- Number weeks in a quarter from W1, producing identifiers such as `2026Q1W1`.
- A weekly snapshot may be refreshed only before its Monday start; after start it is immutable from the UI and submission flow.
- Archive view is read-only and has no delete or edit affordance.
- Do not add JSON import or archive deletion.

## Review Focus

- The first Monday of a quarter can belong to a week that starts in the preceding quarter; derive W numbering by Monday date and group by that same Monday.
- A resubmission must replace only the matching future week's pending requests and snapshot; previous or in-progress weeks stay intact.
- A failed notification scheduling attempt must not persist a misleading archive snapshot.
- An empty day must remain an empty entry in the full seven-day snapshot, while blank entries do not schedule notifications.
- Export must include the archive records and use a stable, readable JSON schema.

---

### Task 1: Add weekly archive model and quarter-week identity

**Files:**
- Modify: `Infinity/Features/Reminders/ReminderStore.swift`

**Interfaces:**
- Produces `WeeklyPlanArchive: Identifiable, Codable, Equatable, Sendable` with `id`, `weekStart`, `weekEnd`, `days: [WeeklyPlanDay]`, and `createdAt`/`updatedAt` dates.
- Produces `WeeklyPlanDay: Codable, Equatable, Sendable` with weekday index, date, and content.
- Produces `ReminderSchedule.weekIdentifier(forMonday:)`, `quarterStart(containing:)`, and `weekNumberInQuarter(containingMonday:)`.

- [ ] Add the Codable archive types with stable coding keys and an identifier computed from the Monday date.
- [ ] Implement quarter/week identity using the existing Beijing Gregorian calendar; keep a cross-quarter week grouped by its Monday.
- [ ] Keep snapshots as a separate persisted collection, defaulting to empty when older installations have no archive data.

### Task 2: Refresh future weekly snapshots with notification submissions

**Files:**
- Modify: `Infinity/Features/Reminders/ReminderStore.swift`

**Interfaces:**
- `ReminderStore` exposes read-only `@Published private(set) var weeklyArchives: [WeeklyPlanArchive]`.
- `replaceNextWeek(_:now:)` remains the submission entry point and updates the pending notifications and archive record for the exact scheduled week.

- [ ] Publish loaded snapshots for SwiftUI archive rendering.
- [ ] On a successful weekly submission, replace the same week's snapshot with all seven submitted contents, including blank days.
- [ ] Permit refresh only before that week's Monday start; leave started weeks and their notifications untouched.
- [ ] Persist reminders and snapshots after successful scheduling; preserve the previous snapshot if scheduling fails.

### Task 3: Make weekly plan creation the only editor flow and add the menu

**Files:**
- Modify: `Infinity/Features/Reminders/ReminderListView.swift`

**Interfaces:**
- Top-right ellipsis menu presents `ReminderEditor` or `WeeklyPlanArchiveView` as separate sheets.
- `ReminderEditor` contains only the seven weekday inputs and submits to `replaceNextWeek`.

- [ ] Replace the plus button with `ellipsis` and menu items “新增计划” and “计划存档”.
- [ ] Remove the plan type picker, day state, day picker controls, and daily submission branch.
- [ ] Keep the existing seven weekday fields and Beijing schedule behavior.
- [ ] Create a read-only archive view grouped by year, quarter, and week ID; year/quarter/week sections start collapsed and week details show all seven days.
- [ ] Ensure no archive view action can edit, remove, or resubmit an archive.

### Task 4: Export archive JSON

**Files:**
- Create: `Infinity/Features/Reminders/WeeklyArchiveExport.swift` (only if a dedicated export wrapper is needed)
- Modify: `Infinity/Features/Reminders/ReminderListView.swift`

**Interfaces:**
- Export serializes `[WeeklyPlanArchive]` with sorted keys, ISO-8601 dates, and stable seven-day ordering.
- Archive screen offers an “导出存档” action using the system share sheet/file exporter.

- [ ] Add export availability for empty and non-empty archives.
- [ ] Export the complete archive collection as one `.json` file with a readable filename.
- [ ] Handle serialization and share presentation without adding archive mutation operations.

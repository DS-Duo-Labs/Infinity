# Daily Multi-Time Reminders Implementation Plan

> **For agentic workers:** Use `superpowers:executing-plans` to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Enable day-by-day editing of multiple reminders per day, fixed templates, blank-safe merging, and readable weekly archives.

**Architecture:** Store each day's plans by seconds since midnight and merge submitted non-empty slots into the existing weekly archive. Explicit swipe deletions are separate from upserts; fixed templates persist independently and seed empty future slots. Legacy one-string-per-day archive data remains decodable and visible.

**Tech Stack:** SwiftUI, Foundation Calendar/Codable/UserDefaults, UserNotifications, UniformTypeIdentifiers.

**Spec:** `docs/superpowers/specs/2026-11-29-daily-multi-time-reminders-design.md`

## Global Constraints

- Use `Asia/Shanghai` Gregorian calendar, Monday-Sunday week boundaries, and the existing quarter-week ID.
- The editor changes the upcoming complete week, one day at a time.
- Persist only non-empty reminder content; empty inputs never replace an existing slot.
- Only explicit row deletion cancels a saved reminder and removes its archive slot.
- Templates fill blank slots for remaining days in the current plan week and future new weeks.
- Explicitly deleted template slots stay suppressed for the current week across editor reopen; new weeks still use the template.
- Started week archives remain locked; archive browse remains read-only.
- Preserve the existing JSON file export and include date/time for new multi-plan records.
- Serialize submissions and keep the final pending notification request count within 64.

## Review Focus

- Submitting a blank slot beside an existing same-time reminder leaves the existing reminder intact.
- A notification scheduling failure leaves both old reminders and the old archive unchanged.
- Deleting an unsaved blank default slot does not delete a different saved slot.
- Applying a template does not overwrite non-empty content on a later day.
- Legacy `weekdayIndex/date/content` archives decode and remain visible after adding multi-plan data.

---

### Task 1: Model daily plan slots, legacy archives, and templates

**Files:**
- Modify: `Infinity/Features/Reminders/ReminderStore.swift`

**Interfaces:**
- Add `WeeklyPlanEntry(timeSeconds: Int, content: String)` with a stable ID derived from its time.
- Change `WeeklyPlanDay` to store sorted entries and template suppressions while decoding the legacy `content` key into a retained legacy display field.
- Add `WeeklyPlanTemplate(timeSeconds: Int, content: String, effectiveFrom: Date)` and `WeeklyPlanDayChange(date: Date, entries: [WeeklyPlanEntry], deletedTimeSeconds: Set<Int>)`.
- Add `ReminderSchedule.defaultTimes`, `date(for:timeSeconds:)`, and helpers to normalize a date/time slot.
- Add `ReminderStore.templates`, live `isTemplate(timeSeconds:content:on:)`, `setTemplate(_:enabled:)`, and `applyWeeklyPlanChanges(_:now:) -> Bool`.

- [x] Add Codable models, stable keys, and legacy archive decoding.
- [x] Add the eight default times and seconds-since-midnight conversion helpers in Beijing time.
- [x] Persist templates independently from archives.
- [x] Merge only non-empty changed slots; process explicit deletions separately; preserve other days and legacy content.
- [x] Serialize submissions, reuse matching notification identifiers, preflight the 64-request queue, and confirm that all submitted IDs remain pending.
- [x] On scheduling failure restore affected notifications and preserve old reminder/archive state.
- [x] Save the merged weekly archive only when at least one upsert or explicit deletion succeeds.

### Task 2: Build the day navigator and multi-time editor

**Files:**
- Modify: `Infinity/Features/Reminders/ReminderListView.swift`

**Interfaces:**
- `ReminderEditor` owns one upcoming Monday-Sunday draft week and the selected day index.
- Each day displays the eight default time rows, saved/custom rows, and matching fixed templates.
- Add custom time using hour/minute selection; seconds are always `00`.

- [x] Replace the seven-field form with weekday/date header and previous/next day arrows bounded to the upcoming week.
- [x] Render one content input per time slot and allow custom-time rows.
- [x] Add leading-edge swipe action to remove a row and trailing-edge swipe action to pin/unpin a non-empty row as a template.
- [x] Apply templates only to blank, unsaved, non-deleted slots on later dates; keep existing content unchanged.
- [x] Submit all seven day changes through `applyWeeklyPlanChanges`; no-op on only blank rows and dismiss on successful persist.

### Task 3: Show multi-plan archives and preserve export compatibility

**Files:**
- Modify: `Infinity/Features/Reminders/ReminderListView.swift`

**Interfaces:**
- `WeeklyPlanArchiveView` remains grouped by year, quarter, and week ID.
- Each expanded day shows all entries sorted by time; legacy text appears with a clear legacy label.
- `WeeklyArchiveDocument` exports week ID, dates, times, contents, and legacy text with ISO-8601 dates.

- [x] Update archive day rendering for multiple time/content entries.
- [x] Keep legacy text records readable without inventing a reminder time.
- [x] Update JSON export to include stable week IDs and multi-time entries in chronological order.
- [x] Run `git diff --check` and build macOS and iOS simulator targets; do not add or run tests.

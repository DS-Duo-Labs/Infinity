#if canImport(AlarmKit) && canImport(ActivityKit)
import ActivityKit
import AlarmKit
import AppIntents
import SwiftUI
import WidgetKit

struct ReminderAlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<ReminderAlarmMetadata>.self) { context in
            lockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.85))
                .activitySystemActionForegroundColor(.orange)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(statusLabel(mode: context.state.mode), systemImage: "alarm.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    countdownText(mode: context.state.mode)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.orange)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(planTitle(context: context))
                        .font(.subheadline.weight(.medium))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Button(intent: StopReminderAlarmIntent(alarmID: context.state.alarmID)) {
                        Label(stopButtonLabel(mode: context.state.mode), systemImage: "xmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                }
            } compactLeading: {
                Image(systemName: "alarm.fill")
                    .foregroundStyle(.orange)
            } compactTrailing: {
                countdownText(mode: context.state.mode)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.orange)
                    .frame(maxWidth: 48)
            } minimal: {
                Image(systemName: "alarm.fill")
                    .foregroundStyle(.orange)
            }
            .keylineTint(.orange)
        }
    }

    private func lockScreenView(context: ActivityViewContext<AlarmAttributes<ReminderAlarmMetadata>>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "alarm.fill")
                .font(.title2)
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 4) {
                Text(planTitle(context: context))
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(statusLabel(mode: context.state.mode))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                    countdownText(mode: context.state.mode)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.orange)
                }
            }

            Spacer(minLength: 8)

            Button(intent: StopReminderAlarmIntent(alarmID: context.state.alarmID)) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.18), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("取消稍后提醒")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func planTitle(context: ActivityViewContext<AlarmAttributes<ReminderAlarmMetadata>>) -> String {
        if let content = context.attributes.metadata?.content, !content.isEmpty {
            return content
        }
        return String(localized: context.attributes.presentation.alert.title)
    }

    private func statusLabel(mode: AlarmPresentationState.Mode) -> String {
        switch mode {
        case .countdown:
            return "稍后提醒"
        case .paused:
            return "已暂停"
        case .alert:
            return "计划提醒"
        @unknown default:
            return "计划提醒"
        }
    }

    private func stopButtonLabel(mode: AlarmPresentationState.Mode) -> String {
        switch mode {
        case .alert:
            return "停止提醒"
        case .countdown, .paused:
            return "取消提醒"
        @unknown default:
            return "取消提醒"
        }
    }

    @ViewBuilder
    private func countdownText(mode: AlarmPresentationState.Mode) -> some View {
        switch mode {
        case .countdown(let countdown):
            Text(timerInterval: countdown.startDate...countdown.fireDate, countsDown: true)
        case .paused(let paused):
            let remaining = max(0, Int(paused.totalCountdownDuration - paused.previouslyElapsedDuration))
            Text(String(format: "%02d:%02d", remaining / 60, remaining % 60))
        case .alert(let alert):
            Text(String(format: "%02d:%02d", alert.time.hour, alert.time.minute))
        @unknown default:
            EmptyView()
        }
    }
}
#endif

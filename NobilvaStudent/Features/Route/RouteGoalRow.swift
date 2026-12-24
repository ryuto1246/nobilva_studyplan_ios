import SwiftUI

/// 目標 1 行。文・残りの問題数・入れた予定・「予定に入れる」。
/// 単元のある目標は行をタップするとその問題集を開く。
struct RouteGoalRow: View {
    let goal: RouteGoal
    var forecast = false
    var onOpen: (() -> Void)?
    var onSchedule: (() -> Void)?

    private var pendingSchedules: [ScheduledTask] { goal.scheduled.filter { !$0.isDone } }

    private var summary: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(goal.text)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(forecast ? .secondary : .primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if forecast { ForecastTag() }
                }
                if let p = goal.progress {
                    RouteProgressBar(progress: p)
                        .opacity(forecast ? 0.5 : 1)
                    HStack(spacing: 10) {
                        RemainingLabel(progress: p, kind: goal.kind)
                        FlaggedBadge(count: p.flagged)
                    }
                }
            }
            Spacer(minLength: 0)
            if onOpen != nil {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
        }
        .contentShape(Rectangle())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let onOpen {
                Button(action: onOpen) { summary }
                    .buttonStyle(.plain)
            } else {
                summary
            }

            if !pendingSchedules.isEmpty || onSchedule != nil {
                HStack(alignment: .center, spacing: 6) {
                    FlowChips(pendingSchedules, id: \.taskId) { ScheduledChip(task: $0) }
                    Spacer(minLength: 0)
                    if let onSchedule {
                        Button(action: onSchedule) {
                            Label("予定に入れる", systemImage: "calendar.badge.plus")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }
}

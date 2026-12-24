import SwiftUI

/// 今日の画面の先頭に出す「今週の目標」(ルートプランの生徒だけ)。
/// 何をやるかは目標で見せ、ルートを見る入口と、今日の予定がなければ ○△× をつける入口を置く。
struct TodayRouteCard: View {
    let overview: RouteOverview
    let onOpen: (RouteDestination) -> Void
    let onSchedule: (RouteGoal) -> Void

    @State private var pickingWorkbook = false

    private var goals: [RouteGoal] { overview.thisWeekGoals }

    /// カードに出す目標。終わっていないものを先に、2 件まで。
    private var shownGoals: [RouteGoal] {
        let open = goals.filter { $0.progress?.remaining != 0 }
        let done = goals.filter { $0.progress?.remaining == 0 }
        return Array((open + done).prefix(2))
    }

    /// ○△× をつける先の候補。今週の目標の問題集を先に、残りの問題集を後に。
    private var workbookChoices: [WorkbookSummary] {
        let goalIds = goals.compactMap(\.workbookId)
        let first = goalIds.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            .compactMap { overview.workbook($0) }
        return first + overview.workbooks.filter { !goalIds.contains($0.id) }
    }

    /// 今日やる予定があるか (今日にやる / 今日以降までに)。あればその「取り組む」から入れるので、入口を 2 つ並べない
    private var hasTodayTask: Bool {
        let today = overview.today
        return goals.contains { g in
            g.scheduled.contains { $0.isOpen && ($0.mode == "on" ? $0.date == today : $0.date >= today) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("今週の目標") {
                Text(RouteDate.weekRange(overview.thisWeek))
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 0) {
                if let test = overview.plan?.test {
                    Label(RouteCountdown.text(test: test, today: overview.today), systemImage: "flag.checkered")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                        .padding(.bottom, 4)
                }
                if goals.isEmpty {
                    Text("今週の目標はまだありません。面談で決めます。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(16)
                } else {
                    ForEach(Array(shownGoals.enumerated()), id: \.element.id) { i, goal in
                        if i > 0 { Divider().padding(.leading, 16) }
                        RouteGoalRow(
                            goal: goal,
                            onOpen: goal.workbookId.map { wb in { onOpen(.workbook(id: wb, unitId: goal.unitId)) } },
                            onSchedule: goal.canSchedule ? { onSchedule(goal) } : nil)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                    }
                    if goals.count > shownGoals.count {
                        Divider().padding(.leading, 16)
                        Button { onOpen(.plan) } label: {
                            HStack {
                                Text("ほか \(goals.count - shownGoals.count) 件")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.accent)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Divider()
                HStack(spacing: 10) {
                    if !hasTodayTask {
                        PrimaryButton("○△×をつける", systemImage: "checklist") { record() }
                            .disabled(workbookChoices.isEmpty)
                    }
                    SecondaryButton("ルートを見る", systemImage: "map") {
                        onOpen(.plan)
                    }
                }
                .padding(12)
            }
            .routeCard()
        }
        .confirmationDialog("どの問題集？", isPresented: $pickingWorkbook, titleVisibility: .visible) {
            ForEach(workbookChoices) { wb in
                Button(wb.title) { onOpen(.workbook(id: wb.id, unitId: unitForThisWeek(wb.id))) }
            }
        }
    }

    private func unitForThisWeek(_ workbookId: String) -> String? {
        goals.first { $0.workbookId == workbookId && ($0.progress?.remaining ?? 0) > 0 }?.unitId
            ?? goals.first { $0.workbookId == workbookId }?.unitId
    }

    private func record() {
        let choices = workbookChoices
        if choices.count == 1, let wb = choices.first {
            onOpen(.workbook(id: wb.id, unitId: unitForThisWeek(wb.id)))
        } else {
            pickingWorkbook = true
        }
    }
}

/// テストまでの日数。日程に幅があるときは「2月下旬ごろ・早ければあと N 日」。
enum RouteCountdown {
    static func text(test: RouteTest, today: String) -> String {
        let days = RouteDate.days(from: today, to: test.date) ?? 0
        if let label = test.dateLabel, !label.isEmpty {
            return days > 0 ? "\(test.title) \(label)・早ければあと \(days) 日" : "\(test.title) \(label)"
        }
        if days > 0 { return "\(test.title)まであと \(days) 日（\(RouteDate.short(test.date))）" }
        if days == 0 { return "今日から\(test.title)" }
        return test.title
    }
}

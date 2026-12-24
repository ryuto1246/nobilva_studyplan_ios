import SwiftUI

/// ルートプラン。テストまでの週ごとの目標 (今週 → 来週 → 先の週は予想 → テストの後) と問題集の一覧。
/// 何をいつまでにやるかは講師が決め、いつやるかは生徒が「予定に入れる」で決める。
struct RoutePlanView: View {
    @EnvironmentObject var auth: AuthStore
    @EnvironmentObject var toast: ToastCenter

    @State private var overview: RouteOverview?
    @State private var failed = false
    @State private var scheduling: RouteGoal?
    @State private var opening: WorkbookTarget?
    @State private var showAfterTest = false
    @State private var showAddWorkbook = false

    struct WorkbookTarget: Hashable {
        let id: String
        let unitId: String?
        /// フォーカスする番号 (3回続けて× から開いたとき)
        var start: Int?
    }

    var body: some View {
        Group {
            if let overview {
                content(overview)
            } else if failed {
                ScrollView { RetryStateView { await load() }.padding(.top, 80) }
            } else {
                LoadingStateView()
            }
        }
        .background(Theme.groupedBackground.ignoresSafeArea())
        .navigationTitle("ルートプラン")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .routeDataDidChange)) { _ in
            Task { await load() }
        }
        .navigationDestination(compatItem: $opening) { t in
            WorkbookView(workbookId: t.id, focusUnitId: t.unitId, focusStart: t.start)
        }
        .sheet(item: $scheduling) { goal in
            ScheduleGoalSheet(goal: goal, weekEnd: goal.weekStart.map { RouteDate.addDays($0, 6) })
                .environmentObject(auth)
                .environmentObject(toast)
        }
        .sheet(isPresented: $showAddWorkbook) {
            AddWorkbookView { id in opening = WorkbookTarget(id: id, unitId: nil) }
                .environmentObject(auth)
                .environmentObject(toast)
        }
        .onAppear {
            #if DEBUG
            if ScreenshotMode.routeScreen == "schedule", scheduling == nil, let o = overview {
                scheduling = o.thisWeekGoals.first(where: \.canSchedule) ?? o.thisWeekGoals.first
            }
            #endif
        }
    }

    private func load() async {
        do {
            let o = try await RouteRepository(api: auth.api).overview()
            overview = o
            failed = false
            #if DEBUG
            if ScreenshotMode.routeScreen == "schedule", scheduling == nil { scheduling = o.thisWeekGoals.first(where: \.canSchedule) ?? o.thisWeekGoals.first }
            #endif
        } catch {
            if (error as? APIError)?.isCancelled == true { return }
            if overview == nil { failed = true } else { toast.showError("最新の情報を読み込めませんでした") }
        }
    }

    // MARK: - Content

    private struct WeekGroup: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let goals: [RouteGoal]
        let forecast: Bool
    }

    private func weekGroups(_ o: RouteOverview) -> [WeekGroup] {
        let goals = (o.plan?.goals ?? []).filter { !$0.afterTest }
        let byWeek = Dictionary(grouping: goals) { $0.weekStart ?? "" }
        var groups: [WeekGroup] = []
        let past = goals.filter { ($0.weekStart ?? "") < o.thisWeek && ($0.progress?.remaining ?? 1) > 0 }
        if !past.isEmpty {
            groups.append(WeekGroup(id: "past", title: "前の週の残り", subtitle: "", goals: past, forecast: false))
        }
        for week in byWeek.keys.sorted() where week >= o.thisWeek {
            let list = byWeek[week]!.sorted { $0.sortOrder < $1.sortOrder }
            let title: String
            if week == o.thisWeek { title = "今週" }
            else if week == o.nextWeek { title = "来週" }
            else { title = "\(((RouteDate.days(from: o.thisWeek, to: week) ?? 0) / 7))週間後" }
            groups.append(WeekGroup(id: week, title: title, subtitle: RouteDate.weekRange(week),
                                    goals: list, forecast: list.allSatisfy { !$0.confirmed }))
        }
        return groups
    }

    @ViewBuilder
    private func content(_ o: RouteOverview) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(o)
                if o.plan == nil {
                    InlineEmptyState(title: "ルートはまだありません",
                                     message: "面談で、テストまでのルートを一緒に作ります。",
                                     systemImage: "map")
                        .routeCard()
                }
                let groups = weekGroups(o)
                let firstForecast = groups.first(where: \.forecast)?.id
                ForEach(groups) { group in
                    weekSection(group, showForecastNote: group.id == firstForecast)
                }
                afterTestSection(o)
                if !o.flagged.isEmpty { flaggedSection(o) }
                workbooksSection(o)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
            .readableWidth()
        }
    }

    private func header(_ o: RouteOverview) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let test = o.plan?.test {
                Text(test.title)
                    .font(.title2.bold())
                let days = RouteDate.days(from: o.today, to: test.date) ?? 0
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let label = test.dateLabel, !label.isEmpty {
                        Text(label).font(.subheadline.weight(.semibold))
                        if days > 0 {
                            Text("・早ければあと").font(.subheadline).foregroundStyle(.secondary)
                            Text("\(days)").font(.title3.bold().monospacedDigit())
                            Text("日").font(.subheadline).foregroundStyle(.secondary)
                        }
                    } else if days > 0 {
                        Text("あと").font(.subheadline).foregroundStyle(.secondary)
                        Text("\(days)").font(.title3.bold().monospacedDigit())
                        Text("日（\(JSTDate.monthDay(test.date))）").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if test.dateLabel != nil {
                    Text("日程が決まるまでは、早いほうの日に間に合うように進めます。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let plan = o.plan {
                Text(plan.title).font(.title2.bold())
            }
        }
        .padding(.top, 8)
        .padding(.horizontal, 4)
    }

    private func weekSection(_ group: WeekGroup, showForecastNote: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(group.title) {
                    HStack(spacing: 6) {
                        if group.forecast { ForecastTag() }
                        Text(group.subtitle).foregroundStyle(.secondary)
                    }
                }
                if showForecastNote {
                    Text("予想の週です。面談で確定したら予定に入れられます。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
            }
            goalsCard(group.goals, forecast: group.forecast)
        }
    }

    private func goalsCard(_ goals: [RouteGoal], forecast: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(goals.enumerated()), id: \.element.id) { i, goal in
                if i > 0 { Divider().padding(.leading, 16) }
                RouteGoalRow(
                    goal: goal,
                    forecast: !goal.confirmed,
                    onOpen: goal.workbookId.map { wb in { opening = WorkbookTarget(id: wb, unitId: goal.unitId) } },
                    onSchedule: goal.canSchedule ? { scheduling = goal } : nil)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
        }
        .routeCard(forecast: forecast)
    }

    @ViewBuilder
    private func afterTestSection(_ o: RouteOverview) -> some View {
        let goals = (o.plan?.goals ?? []).filter(\.afterTest)
        if !goals.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(.snappy) { showAfterTest.toggle() }
                    Haptics.tap()
                } label: {
                    HStack {
                        Text("テストの後").font(.title3.bold()).foregroundStyle(Color.primary)
                        Text("\(goals.count)").font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .rotationEffect(.degrees(showAfterTest ? 0 : -90))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showAfterTest {
                    goalsCard(goals, forecast: true)
                    Text("範囲に入らなかった単元です。テストが終わったら続けます。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    private func flaggedSection(_ o: RouteOverview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("3回続けて×") {
                Text("面談で一緒に見ます").foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(Array(o.flagged.enumerated()), id: \.element.id) { i, f in
                    if i > 0 { Divider().padding(.leading, 16) }
                    Button {
                        // その単元を開き、旗の問題にフォーカスする
                        let unitId = f.unitId ?? o.workbook(f.workbookId)?.units.first {
                            guard let s = $0.problemStart, let e = $0.problemEnd else { return false }
                            return (s...e).contains(f.no)
                        }?.id
                        opening = WorkbookTarget(id: f.workbookId, unitId: unitId, start: f.no)
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(f.no)")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(.red)
                                .frame(minWidth: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.unitTitle).font(.subheadline.weight(.semibold))
                                Text(f.workbookTitle).font(.caption).foregroundStyle(.secondary)
                            }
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
            .routeCard()
        }
    }

    private func workbooksSection(_ o: RouteOverview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("問題集") {
                Button { showAddWorkbook = true } label: {
                    Label("問題集を足す", systemImage: "plus")
                }
            }
            if o.workbooks.isEmpty {
                InlineEmptyState(title: "問題集がまだありません",
                                 message: "使っている問題集を足すと、○△× をつけられます。",
                                 systemImage: "books.vertical")
                    .routeCard()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(o.workbooks.enumerated()), id: \.element.id) { i, wb in
                        if i > 0 { Divider().padding(.leading, 16) }
                        Button { opening = WorkbookTarget(id: wb.id, unitId: nil) } label: {
                            HStack(spacing: 12) {
                                Circle().fill(Theme.subjectColor(wb.subject)).frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(wb.title).font(.subheadline.weight(.semibold))
                                    RouteProgressBar(progress: wb.progress)
                                    HStack(spacing: 10) {
                                        RemainingLabel(progress: wb.progress)
                                        FlaggedBadge(count: wb.progress.flagged)
                                    }
                                }
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .routeCard()
            }
        }
    }
}

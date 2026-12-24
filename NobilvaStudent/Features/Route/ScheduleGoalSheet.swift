import SwiftUI

/// 目標を「いつやるか」決めるシート。日付は選ぶだけで済むよう、今日・明日・あさってを先に並べる。
struct ScheduleGoalSheet: View {
    @EnvironmentObject var auth: AuthStore
    @EnvironmentObject var toast: ToastCenter
    @Environment(\.dismiss) private var dismiss

    let goal: RouteGoal
    /// 目標の週の日曜日 (「この日までに」の既定)
    let weekEnd: String?

    private enum Quick: Hashable { case today, tomorrow, dayAfter, weekEnd, custom }

    /// 「どこまで」で選んだ問題数。nil は既定 (いちばん少ない選択肢)
    @State private var count: Int?
    @State private var mode: RouteRepository.ScheduleMode = .on
    @State private var quick: Quick = .today
    @State private var customDate = Date()
    @State private var saving = false
    @State private var errorMessage: String?

    private var today: String { JSTDate.todayString() }

    private var selectedDate: String {
        switch quick {
        case .today: return today
        case .tomorrow: return JSTDate.todayString(offsetDays: 1)
        case .dayAfter: return JSTDate.todayString(offsetDays: 2)
        case .weekEnd: return weekEnd ?? today
        case .custom: return JSTDate.iso.string(from: customDate)
        }
    }

    /// 「どこまで」の選択肢 (問題数)。残りがこれより少ないときは出さない
    private static let rangeCounts = [5, 10]

    private var openNos: [Int] { goal.openProblems ?? [] }

    private var countChoices: [Int] {
        Self.rangeCounts.filter { $0 < openNos.count } + [openNos.count]
    }

    private var selectedCount: Int { count ?? countChoices.first ?? openNos.count }

    /// 予定に入れる問題番号の範囲。ほかに範囲の予定がなく残り全部なら、単元全部の予定にするので nil
    private var range: ClosedRange<Int>? {
        guard goal.openProblems != nil else { return nil }
        if selectedCount >= openNos.count && !goal.hasOpenRangedSchedule { return nil }
        let picked = openNos.prefix(max(1, selectedCount))
        guard let first = picked.first, let last = picked.last else { return nil }
        return first...last
    }

    private var rangeText: String? {
        guard let range else { return nil }
        return range.lowerBound == range.upperBound ? "\(range.lowerBound)" : "\(range.lowerBound)〜\(range.upperBound)"
    }

    private var showsWeekEnd: Bool {
        guard let weekEnd else { return false }
        return weekEnd > JSTDate.todayString(offsetDays: 2)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(goal.text)
                        .font(.headline)
                    if let p = goal.progress { RemainingLabel(progress: p, kind: goal.kind) }
                    if !goal.scheduled.isEmpty {
                        FlowChips(goal.scheduled, id: \.taskId) { ScheduledChip(task: $0) }
                    }
                }

                if !openNos.isEmpty {
                    Section {
                        HStack(spacing: 8) {
                            ForEach(countChoices, id: \.self) { n in
                                choiceChip(n >= openNos.count ? "残り全部（\(openNos.count)問）" : "\(n)問",
                                           selected: selectedCount == n) { count = n }
                            }
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text("どこまで")
                    } footer: {
                        if let rangeText { Text("\(rangeText) の残りの問題").monospacedDigit() }
                    }
                }

                Section {
                    Picker("やり方", selection: $mode) {
                        ForEach(RouteRepository.ScheduleMode.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .onChangeCompat(of: mode) { _, _ in Haptics.selection() }
                } footer: {
                    Text(mode == .on ? "その日の「やること」に出ます。" : "その日までに終わらせる予定として出ます。どの日にやるかは決めなくて大丈夫です。")
                }

                Section("日付") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                        chip("今日", .today)
                        chip("明日", .tomorrow)
                        chip("あさって", .dayAfter)
                        if showsWeekEnd, let weekEnd { chip("週末 \(RouteDate.short(weekEnd))", .weekEnd) }
                        chip("日付を選ぶ", .custom)
                    }
                    .padding(.vertical, 4)
                    if quick == .custom {
                        DatePicker("日付", selection: $customDate, in: Date()..., displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .environment(\.locale, Locale(identifier: "ja_JP"))
                            .environment(\.timeZone, JSTDate.timeZone)
                    }
                }
            }
            .navigationTitle("予定に入れる")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(confirmTitle, isLoading: saving) { Task { await save() } }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.bar)
            }
            .errorAlert($errorMessage)
        }
        .presentationDetents([.large])
        .onAppear {
            // 今日の分がもう入っていれば明日を選んでおく
            if goal.scheduled.contains(where: { $0.date == today && $0.mode == "on" }) { quick = .tomorrow }
        }
    }

    private var confirmTitle: String {
        let d = RouteDate.short(selectedDate)
        return mode == .on ? "\(d) にやる" : "\(d) までにやる"
    }

    private func chip(_ title: String, _ value: Quick) -> some View {
        choiceChip(title, selected: quick == value) { quick = value }
    }

    private func choiceChip(_ title: String, selected: Bool, _ select: @escaping () -> Void) -> some View {
        Button {
            select()
            Haptics.selection()
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? Theme.accent : Color(UIColor.tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            _ = try await RouteRepository(api: auth.api).schedule(goalId: goal.id, date: selectedDate, mode: mode, range: range)
            let what = rangeText.map { "\($0) を " } ?? ""
            toast.show(mode == .on ? "\(what)\(RouteDate.short(selectedDate)) の予定に入れました" : "\(what)\(RouteDate.short(selectedDate)) までの予定に入れました")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 折り返して並べるチップ。
struct FlowChips<Item, ID: Hashable, Content: View>: View {
    let items: [Item]
    let id: KeyPath<Item, ID>
    let content: (Item) -> Content

    init(_ items: [Item], id: KeyPath<Item, ID>, @ViewBuilder content: @escaping (Item) -> Content) {
        self.items = items
        self.id = id
        self.content = content
    }

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(items, id: id) { content($0) }
        }
    }
}

/// 横に並べて、はみ出したら次の行へ送る。
struct FlowLayout: SwiftUI.Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, width: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}

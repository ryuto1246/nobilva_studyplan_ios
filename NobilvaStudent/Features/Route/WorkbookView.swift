import SwiftUI

/// 問題集の進行表。単元ごとに問題番号のマス (最後の結果の記号と色) を並べ、
/// 下の欄で ○ △ × を押した順に「512, 513, ...」と続けて記録する。
struct WorkbookView: View {
    @EnvironmentObject var auth: AuthStore
    @EnvironmentObject var toast: ToastCenter

    let workbookId: String
    /// 開いたときに見せる単元 (目標から開いたとき)
    var focusUnitId: String?
    /// 最初に入れ始める番号 (予定の範囲の始まり)。単元に入っていなければ使わない
    var focusStart: Int?

    @State private var detail: WorkbookDetail?
    @State private var failed = false
    /// 続けて入れる最初の番号
    @State private var start: Int?
    /// 押した順の ○△× (start から順に当てる)
    @State private var marks: [AttemptResult] = []
    /// 記録を見ている問題
    @State private var inspected: Int?
    @State private var day: DayChoice = .today
    @State private var pickingDate = false
    @State private var customDate = Date()
    @State private var saving = false
    @State private var errorMessage: String?
    @State private var undoingBatch: AttemptBatch?
    @State private var didScroll = false

    enum DayChoice: Hashable {
        case today, yesterday, twoDaysAgo, custom(String)

        var ymd: String {
            switch self {
            case .today: return JSTDate.todayString()
            case .yesterday: return JSTDate.todayString(offsetDays: -1)
            case .twoDaysAgo: return JSTDate.todayString(offsetDays: -2)
            case .custom(let d): return d
            }
        }

        var label: String {
            switch self {
            case .today: return "今日"
            case .yesterday: return "昨日"
            case .twoDaysAgo: return "おととい"
            case .custom(let d): return RouteDate.short(d)
            }
        }
    }

    var body: some View {
        Group {
            if let detail {
                content(detail)
            } else if failed {
                ScrollView { RetryStateView { await load() }.padding(.top, 80) }
            } else {
                LoadingStateView()
            }
        }
        .background(Theme.groupedBackground.ignoresSafeArea())
        .navigationTitle(detail?.title ?? "問題集")
        .navigationBarTitleDisplayMode(.inline)
        .task { if detail == nil { await load() } }
        .errorAlert($errorMessage)
        .sheet(isPresented: $pickingDate) { datePickerSheet }
        .confirmationDialog(undoingBatch.map { "\($0.label) \($0.marks) を取り消しますか？" } ?? "",
                            isPresented: Binding(get: { undoingBatch != nil }, set: { if !$0 { undoingBatch = nil } }),
                            titleVisibility: .visible) {
            Button("取り消す", role: .destructive) {
                if let b = undoingBatch { Task { await undo(b, restore: false) } }
            }
        }
    }

    // MARK: - Loading

    private func load() async {
        do {
            let d = try await RouteRepository(api: auth.api).workbook(workbookId)
            detail = d
            failed = false
            if start == nil {
                start = initialStart(in: d)
                #if DEBUG
                if ScreenshotMode.routeScreen == "entry" { marks = [.correct, .correct, .wrong, .wrong] }
                if ScreenshotMode.routeScreen == "recorded" {
                    marks = [.correct, .unsure, .wrong]
                    await save()
                }
                #endif
            }
        } catch {
            if (error as? APIError)?.isCancelled == true { return }
            if detail == nil { failed = true } else { toast.showError("最新の情報を読み込めませんでした") }
        }
    }

    private func initialStart(in d: WorkbookDetail) -> Int? {
        if let focusStart {
            let unit = focusUnitId.flatMap { id in d.units.first { $0.id == id } } ?? d.unit(containing: focusStart)
            if unit?.problems.contains(where: { $0.no == focusStart }) == true { return focusStart }
        }
        return defaultStart(in: d, unitId: focusUnitId)
    }

    /// 始める番号の既定: 単元の最初の「まだ」→ 最初の残り (△ か ×) → 単元の最初。
    private func defaultStart(in d: WorkbookDetail, unitId: String?, after: Int? = nil) -> Int? {
        let ordered: [WorkbookUnitDetail]
        if let unitId, let i = d.units.firstIndex(where: { $0.id == unitId }) {
            ordered = Array(d.units[i...]) + Array(d.units[..<i])
        } else {
            ordered = d.units
        }
        let problems = ordered.flatMap(\.problems).filter { after == nil || $0.no > after! }
        if let unitId, after == nil, let unit = d.units.first(where: { $0.id == unitId }) {
            if let n = unit.problems.first(where: { $0.latest == nil })?.no { return n }
            if let n = unit.problems.first(where: \.isRemaining)?.no { return n }
            return unit.problemStart
        }
        return problems.first(where: { $0.latest == nil })?.no
            ?? problems.first(where: \.isRemaining)?.no
            ?? d.units.first?.problemStart
    }

    // MARK: - Content

    private func content(_ d: WorkbookDetail) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header(d)
                    ForEach(chapters(d), id: \.0) { chapter, units in
                        VStack(alignment: .leading, spacing: 10) {
                            if !chapter.isEmpty {
                                Text(chapter)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4)
                            }
                            ForEach(units) { unit in
                                unitCard(unit).id(unit.id)
                            }
                        }
                    }
                    recentSection(d)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .readableWidth()
            }
            .safeAreaInset(edge: .bottom) { entryBar(d) }
            .onAppear {
                guard !didScroll, let target = focusUnitId else { return }
                didScroll = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    withAnimation { proxy.scrollTo(target, anchor: .top) }
                }
            }
        }
    }

    private func chapters(_ d: WorkbookDetail) -> [(String, [WorkbookUnitDetail])] {
        var out: [(String, [WorkbookUnitDetail])] = []
        for u in d.units {
            let key = u.chapter ?? ""
            if let last = out.last, last.0 == key {
                out[out.count - 1].1.append(u)
            } else {
                out.append((key, [u]))
            }
        }
        return out
    }

    private func header(_ d: WorkbookDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            RouteProgressBar(progress: d.progress, height: 8)
            HStack(spacing: 12) {
                RemainingLabel(progress: d.progress)
                FlaggedBadge(count: d.progress.flagged)
                Spacer()
                legend
            }
        }
        .padding(.top, 8)
        .padding(.horizontal, 4)
    }

    private var legend: some View {
        HStack(spacing: 8) {
            ForEach(AttemptResult.allCases, id: \.self) { r in
                Text(r.mark).font(.caption.weight(.bold)).foregroundStyle(r.color)
            }
            Text("まだ").font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }

    private var pendingRange: Range<Int>? {
        guard let start, !marks.isEmpty else { return nil }
        return start..<(start + marks.count)
    }

    private var cursor: Int? {
        guard let start else { return nil }
        return start + marks.count
    }

    private func unitCard(_ unit: WorkbookUnitDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(unit.title).font(.headline)
                if unit.inRange == false {
                    Text("範囲外").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
                Spacer()
                FlaggedBadge(count: unit.progress.flagged)
                RemainingLabel(progress: unit.progress)
            }
            HStack(spacing: 8) {
                if let s = unit.pageStart {
                    Text(unit.pageEnd.map { "p.\(s)〜\($0)" } ?? "p.\(s)")
                }
                if let r = unit.rangeLabel { Text(r) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if unit.problems.isEmpty {
                Text("問題番号の範囲がまだ入っていません")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44, maximum: 60), spacing: 6)], spacing: 6) {
                    ForEach(unit.problems) { p in
                        ProblemCell(problem: p,
                                    pending: pendingMark(p.no),
                                    isCursor: cursor == p.no,
                                    isInspected: inspected == p.no)
                            .onTapGesture { tapCell(p.no) }
                    }
                }
            }
        }
        .padding(14)
        .routeCard()
    }

    private func pendingMark(_ no: Int) -> AttemptResult? {
        guard let r = pendingRange, r.contains(no), let start else { return nil }
        return marks[no - start]
    }

    private func tapCell(_ no: Int) {
        Haptics.selection()
        inspected = no
        if marks.isEmpty { start = no }
    }

    // MARK: - Recent

    @ViewBuilder
    private func recentSection(_ d: WorkbookDetail) -> some View {
        if !d.recentBatches.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader("最近の記録")
                VStack(spacing: 0) {
                    ForEach(Array(d.recentBatches.enumerated()), id: \.element.id) { i, b in
                        if i > 0 { Divider().padding(.leading, 16) }
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(RouteDate.short(b.on)).font(.caption).foregroundStyle(.secondary)
                                    Text(b.label).font(.subheadline.weight(.semibold).monospacedDigit())
                                }
                                MarksText(marks: b.marks)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Button("取り消す") { undoingBatch = b }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
                .routeCard()
            }
        }
    }

    // MARK: - Entry

    private func entryBar(_ d: WorkbookDetail) -> some View {
        let canAdd = cursor.map { d.isRecordable($0) } ?? false
        // 余白は「どこから・何を入れたか」と「押すところ」の 2 つのまとまりで分ける
        return VStack(spacing: 16) {
            if let no = inspected, let p = d.problem(no) {
                historyLine(p)
            }
            VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                startStepper(d)
                Spacer(minLength: 4)
                Menu {
                    Picker("解いた日", selection: $day) {
                        Text("今日").tag(DayChoice.today)
                        Text("昨日").tag(DayChoice.yesterday)
                        Text("おととい").tag(DayChoice.twoDaysAgo)
                        if case .custom = day { Text(day.label).tag(day) }
                    }
                    Button("日付を選ぶ…") { pickingDate = true }
                } label: {
                    Label(day.label, systemImage: "calendar")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 10)
                        .frame(minHeight: 36)
                        .background(Color(UIColor.tertiarySystemFill), in: Capsule())
                }
            }
            preview
            }
            VStack(spacing: 10) {
            HStack(spacing: 10) {
                ForEach(AttemptResult.allCases, id: \.self) { r in
                    Button { add(r) } label: {
                        Text(r.mark)
                            .font(.system(size: 30, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .foregroundStyle(canAdd ? r.color : Color.secondary)
                            .background(r.color.opacity(canAdd ? 0.14 : 0.05),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canAdd)
                    .accessibilityLabel("\(r.mark) \(r.label)")
                }
                Button {
                    if !marks.isEmpty { marks.removeLast(); Haptics.tap() }
                } label: {
                    Image(systemName: "delete.left")
                        .font(.title3.weight(.semibold))
                        .frame(width: 54, height: 54)
                        .foregroundStyle(marks.isEmpty ? Color.secondary : Color.primary)
                        .background(Color(UIColor.tertiarySystemFill),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(marks.isEmpty)
                .accessibilityLabel("1つ消す")
            }
            PrimaryButton(marks.isEmpty ? "記録する" : "記録する（\(marks.count)問）",
                          systemImage: "square.and.pencil", isLoading: saving) {
                Task { await save() }
            }
            .disabled(marks.isEmpty)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 16)
        // 下の表と混ざらないよう、不透明な面を上の角を丸めて影で浮かせる
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20, style: .continuous)
                .fill(Color(UIColor.systemBackground))
                .shadow(color: .black.opacity(0.12), radius: 12, y: -4)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func startStepper(_ d: WorkbookDetail) -> some View {
        HStack(spacing: 2) {
            Button { shiftStart(-1, d) } label: {
                Image(systemName: "minus").frame(width: 32, height: 36)
            }
            .disabled(start.map { !d.isRecordable($0 - 1) } ?? true)
            VStack(spacing: 0) {
                Text(start.map { "\($0)" } ?? "—")
                    .font(.title3.bold().monospacedDigit())
                Text("から").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(minWidth: 52)
            Button { shiftStart(1, d) } label: {
                Image(systemName: "plus").frame(width: 32, height: 36)
            }
            .disabled(start.map { !d.isRecordable($0 + 1) } ?? true)
        }
        .font(.subheadline.weight(.semibold))
        .background(Color(UIColor.tertiarySystemFill), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("始める番号 \(start.map(String.init) ?? "なし")")
    }

    private func shiftStart(_ delta: Int, _ d: WorkbookDetail) {
        guard let s = start, d.isRecordable(s + delta) else { return }
        start = s + delta
        inspected = nil
        Haptics.selection()
    }

    @ViewBuilder
    private var preview: some View {
        HStack(spacing: 8) {
            if let start, !marks.isEmpty {
                let last = start + marks.count - 1
                Text(marks.count == 1 ? "\(start)" : "\(start)〜\(last)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                MarksText(marks: marks.map(\.mark).joined())
            } else if let start {
                Text("\(start) から ○ △ × を解いた順に押す")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("マスをタップして始める番号を選ぶ")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 22)
    }

    private func historyLine(_ p: ProblemRecord) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(p.no)")
                .font(.subheadline.weight(.bold).monospacedDigit())
            if p.attempts.isEmpty {
                Text("まだ解いていません").font(.caption).foregroundStyle(.secondary)
            } else {
                FlowLayout(spacing: 6) {
                    ForEach(Array(p.attempts.enumerated()), id: \.element.id) { i, a in
                        HStack(spacing: 3) {
                            Text("\(i + 1)回目").foregroundStyle(.secondary)
                            Text(a.result.mark).fontWeight(.bold).foregroundStyle(a.result.color)
                            Text(RouteDate.short(a.on)).foregroundStyle(.secondary)
                        }
                        .font(.caption)
                    }
                }
            }
            Spacer(minLength: 0)
            if p.flagged {
                Label("3回続けて×", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.red)
            }
            Button { inspected = nil } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("閉じる")
        }
        .padding(10)
        .background(Color(UIColor.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var datePickerSheet: some View {
        NavigationStack {
            DatePicker("解いた日", selection: $customDate, in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.locale, Locale(identifier: "ja_JP"))
                .environment(\.timeZone, JSTDate.timeZone)
                .padding()
                .navigationTitle("解いた日")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("やめる") { pickingDate = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("決める") {
                            let ymd = JSTDate.iso.string(from: customDate)
                            day = ymd == JSTDate.todayString() ? .today : .custom(ymd)
                            pickingDate = false
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Actions

    private func add(_ r: AttemptResult) {
        guard let d = detail, let c = cursor, d.isRecordable(c) else { return }
        marks.append(r)
        inspected = nil
        Haptics.tap()
    }

    private func save() async {
        guard let s = start, !marks.isEmpty else { return }
        let sent = marks
        let date = day.ymd
        saving = true
        defer { saving = false }
        do {
            let r = try await RouteRepository(api: auth.api).recordAttempts(
                workbookId: workbookId, startNo: s, results: sent,
                on: date == JSTDate.todayString() ? nil : date)
            detail = r.workbook
            marks = []
            let next = s + r.count
            let untouched = r.workbook.unit(containing: s)?.problems.first { $0.latest == nil }?.no
            start = untouched ?? (r.workbook.isRecordable(next) ? next : defaultStart(in: r.workbook, unitId: nil, after: s))
            let label = sent.count == 1 ? "\(s)" : "\(s)〜\(s + sent.count - 1)"
            let batch = AttemptBatch(batchId: r.batchId, on: date, label: label,
                                     marks: sent.map(\.mark).joined(), createdAt: "")
            let completed = r.completedTasks ?? 0
            let message = completed > 0 ? "\(label) を記録しました。予定を \(completed) 件完了にしました" : "\(label) を記録しました"
            toast.show(message, actionTitle: "取り消す") {
                Task { await undo(batch, restore: true, start: s, marks: sent) }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// まとめて入れた分を取り消す。直後の取り消しは、押した ○△× を欄に戻して直せるようにする。
    private func undo(_ batch: AttemptBatch, restore: Bool, start s: Int? = nil, marks m: [AttemptResult] = []) async {
        do {
            try await RouteRepository(api: auth.api).undoBatch(batch.batchId)
            if restore, let s {
                start = s
                marks = m
            } else if marks.isEmpty, let first = Int(batch.label.prefix(while: \.isNumber)),
                      detail?.isRecordable(first) == true {
                start = first
            }
            toast.show("\(batch.label) を取り消しました", systemImage: "arrow.uturn.backward.circle.fill", tint: .secondary, feel: .neutral)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 問題 1 マス。最後の結果の記号と色、2 回目以降は回数、3 回続けて × は赤い輪と「!」。
/// これから記録する分 (pending) は点線の枠で記号を薄く重ねる。
struct ProblemCell: View {
    let problem: ProblemRecord
    var pending: AttemptResult?
    var isCursor = false
    var isInspected = false

    var body: some View {
        let shown = pending ?? problem.latest
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                Text("\(problem.no)")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                Text(shown?.mark ?? " ")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(shown?.color ?? .clear)
                    .opacity(pending != nil ? 0.75 : 1)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(border)

            if problem.attempts.count > 1, pending == nil {
                Text("\(problem.attempts.count)")
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(minWidth: 14, minHeight: 14)
                    .background(problem.flagged ? Color.red : Color.secondary, in: Circle())
                    .offset(x: 4, y: -4)
            }
            if problem.flagged, pending == nil {
                Text("!")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(.red)
                    .padding(.leading, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }

    private var background: Color {
        if let pending { return pending.color.opacity(0.08) }
        guard let latest = problem.latest else { return .clear }
        return latest.color.opacity(0.14)
    }

    @ViewBuilder
    private var border: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        if isCursor {
            // 次に入る番号。△ の黄やブランドの橙と見分けがつくよう、文字色で囲む
            shape.strokeBorder(Color.primary, lineWidth: 2.5)
        } else if pending != nil {
            shape.strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])).foregroundStyle(Color.primary.opacity(0.55))
        } else if isInspected {
            shape.strokeBorder(Color.primary.opacity(0.6), lineWidth: 2)
        } else if problem.flagged {
            shape.strokeBorder(Color.red, lineWidth: 2)
        } else if problem.latest == nil {
            shape.strokeBorder(Color(UIColor.systemGray3), lineWidth: 1)
        }
    }

    private var accessibilityText: String {
        var s = "\(problem.no)番 "
        if let latest = problem.latest {
            s += "\(latest.mark) \(problem.attempts.count)回目"
        } else {
            s += "まだ"
        }
        if problem.flagged { s += " 3回続けて×" }
        if let pending { s += "、これから \(pending.mark) を記録" }
        return s
    }
}

/// 「○○××○」を記号ごとの色で。
struct MarksText: View {
    let marks: String

    var body: some View {
        marks.reduce(Text("")) { text, ch in
            let r = AttemptResult.allCases.first { $0.mark == String(ch) }
            return text + Text(String(ch)).foregroundColor(r?.color ?? .secondary)
        }
        .font(.subheadline.weight(.bold))
    }
}

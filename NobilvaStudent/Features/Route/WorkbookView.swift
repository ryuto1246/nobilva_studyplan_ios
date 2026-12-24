import SwiftUI

/// 問題集の進行表。単元ごとに問題番号のマス (最後の結果の記号と色) を並べ、
/// 下の欄で ○ △ × を押すと、フォーカスしている問題にすぐ保存して次の番号へ進む。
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
    /// 次に ○△× を付ける問題 (フォーカス)
    @State private var start: Int?
    /// 保存の返事を待っている印。返るまでマスにそのまま見せる
    @State private var optimistic: [Int: AttemptResult] = [:]
    /// この画面で付けた印 (1 つ戻るの対象)
    @State private var history: [Entered] = []
    /// 印 (key) ごとの、保存された記録の batchId
    @State private var savedBatch: [Int: String] = [:]
    @State private var nextKey = 0
    /// 保存・取り消しを 1 つずつ順に流す列の最後
    @State private var queue: Task<Void, Never>?
    @State private var inFlight = 0
    /// 記録を見ている問題
    @State private var inspected: Int?
    @State private var day: DayChoice = .today
    @State private var pickingDate = false
    @State private var customDate = Date()
    @State private var errorMessage: String?
    @State private var undoingBatch: AttemptBatch?
    @State private var didScroll = false
    /// カルーセルに出している単元
    @State private var shownUnitId: String?
    /// 単元カードの高さ (カルーセルの高さを見えているカードに合わせる)
    @State private var cardHeights: [String: CGFloat] = [:]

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
                if let b = undoingBatch { Task { await undo(b) } }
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
                if ScreenshotMode.routeScreen == "entry" { push(.correct) }
                if ScreenshotMode.routeScreen == "recorded" { [.correct, .unsure, .wrong].forEach(push) }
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
                    // 単元は横にめくるカルーセル。上のタブで今どの単元かが分かり、押すとその単元へ移る
                    VStack(alignment: .leading, spacing: 12) {
                        unitTabs(d)
                        unitCarousel(d)
                    }
                    .id(Self.unitsAnchor)
                    recentSection(d)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .readableWidth()
            }
            .safeAreaInset(edge: .bottom) { entryBar(d) }
            .onAppear {
                guard !didScroll else { return }
                didScroll = true
                // 開いた直後は、次に ○△× を付ける問題の単元をアニメーションなしで出す
                shownUnitId = cursorUnitId(in: d) ?? d.units.first?.id
                guard focusUnitId != nil else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    proxy.scrollTo(Self.unitsAnchor, anchor: .top)
                }
            }
            // フォーカスが次の単元に進んでも、その単元へついていく
            .onChangeCompat(of: cursorUnitId(in: d)) { _, id in
                guard let id, didScroll else { return }
                withAnimation(.easeInOut(duration: 0.3)) { shownUnitId = id }
            }
        }
    }

    private static let unitsAnchor = "units"

    /// 次に ○△× を付ける問題の単元
    private func cursorUnitId(in d: WorkbookDetail) -> String? {
        start.flatMap { d.unit(containing: $0)?.id }
    }

    private func unitTabs(_ d: WorkbookDetail) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(d.units) { unit in
                        unitTab(unit).id(unit.id)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
            .onChangeCompat(of: shownUnitId) { _, id in
                guard let id else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) }
            }
            .onAppear {
                if let id = shownUnitId { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func unitTab(_ unit: WorkbookUnitDetail) -> some View {
        let active = unit.id == shownUnitId
        let allCorrect = unit.progress.total > 0 && unit.progress.remaining == 0
        return Button {
            Haptics.selection()
            withAnimation(.easeInOut(duration: 0.3)) { shownUnitId = unit.id }
        } label: {
            HStack(spacing: 5) {
                Text(unit.title).lineLimit(1)
                if allCorrect {
                    Image(systemName: "checkmark").font(.caption.weight(.bold))
                } else if unit.progress.flagged > 0 {
                    Image(systemName: "flag.fill")
                        .font(.caption2)
                        .foregroundStyle(active ? Color.white : Color.red)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(active ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(Capsule().fill(active ? Theme.accent : Color.clear))
            .overlay(Capsule().strokeBorder(active ? Color.clear : Color(UIColor.separator), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(unit.title + (allCorrect ? " 全問○" : unit.progress.flagged > 0 ? " 3回続けて×あり" : ""))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    /// 1 枚ずつ横にめくり、次のカードの端を少し見せる。高さは見えているカードに合わせる。
    @ViewBuilder
    private func unitCarousel(_ d: WorkbookDetail) -> some View {
        let height = shownUnitId.flatMap { cardHeights[$0] }
        if #available(iOS 17.0, *) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 8) {
                    ForEach(Array(d.units.enumerated()), id: \.element.id) { i, unit in
                        carouselCard(unit, previous: i > 0 ? d.units[i - 1] : nil)
                            .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            // 左右の余白をカードの間より広くし、となりのカードの端を 12pt 見せる
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $shownUnitId)
            .frame(height: height, alignment: .top)
            .animation(.easeInOut(duration: 0.2), value: height)
            .padding(.horizontal, -16)
        } else {
            // iOS 16: めくりの吸着は無く、タブと自動の移動だけで単元を出す
            GeometryReader { geo in
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 8) {
                            ForEach(Array(d.units.enumerated()), id: \.element.id) { i, unit in
                                carouselCard(unit, previous: i > 0 ? d.units[i - 1] : nil)
                                    .frame(width: max(geo.size.width - 40, 0))
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .onChangeCompat(of: shownUnitId) { _, id in
                        guard let id else { return }
                        withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(id, anchor: .leading) }
                    }
                    .onAppear {
                        if let id = shownUnitId { proxy.scrollTo(id, anchor: .leading) }
                    }
                }
            }
            .frame(height: height ?? 240, alignment: .top)
            .padding(.horizontal, -16)
        }
    }

    private func carouselCard(_ unit: WorkbookUnitDetail, previous: WorkbookUnitDetail?) -> some View {
        unitCard(unit, chapter: unit.chapter != previous?.chapter ? unit.chapter : nil)
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { g in
                Color.clear.preference(key: CardHeightKey.self, value: [unit.id: g.size.height])
            })
            .onPreferenceChange(CardHeightKey.self) { cardHeights.merge($0) { _, new in new } }
            .id(unit.id)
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

    private func unitCard(_ unit: WorkbookUnitDetail, chapter: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let chapter, !chapter.isEmpty {
                Text(chapter)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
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
                                    pending: optimistic[p.no],
                                    isCursor: start == p.no,
                                    isInspected: inspected == p.no)
                            .onTapGesture { tapCell(p.no) }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .routeCard()
    }

    private func tapCell(_ no: Int) {
        Haptics.selection()
        inspected = no
        start = no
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
        let canAdd = start.map { d.isRecordable($0) } ?? false
        // 余白は「どの問題か」と「押すところ」の 2 つのまとまりで分ける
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
            status
            }
            HStack(spacing: 10) {
                ForEach(AttemptResult.allCases, id: \.self) { r in
                    Button { push(r) } label: {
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
                Button { undoLast() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.title3.weight(.semibold))
                        .frame(width: 54, height: 54)
                        .foregroundStyle(history.isEmpty ? Color.secondary : Color.primary)
                        .background(Color(UIColor.tertiarySystemFill),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(history.isEmpty)
                .accessibilityLabel("1つ戻る")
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
            .accessibilityLabel("1つ前の番号にする")
            (Text("次は ").font(.caption).foregroundColor(.secondary)
             + Text(start.map { "\($0)" } ?? "—").font(.title3.bold().monospacedDigit())
             + Text("番").font(.caption).foregroundColor(.secondary))
                .lineLimit(1)
                .frame(minWidth: 84)
            Button { shiftStart(1, d) } label: {
                Image(systemName: "plus").frame(width: 32, height: 36)
            }
            .disabled(start.map { !d.isRecordable($0 + 1) } ?? true)
            .accessibilityLabel("1つ後の番号にする")
        }
        .font(.subheadline.weight(.semibold))
        .background(Color(UIColor.tertiarySystemFill), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("次の番号 \(start.map(String.init) ?? "なし")")
    }

    private func shiftStart(_ delta: Int, _ d: WorkbookDetail) {
        guard let s = start, d.isRecordable(s + delta) else { return }
        start = s + delta
        inspected = nil
        Haptics.selection()
    }

    private var status: some View {
        HStack(spacing: 6) {
            if let last = history.last {
                Text("\(last.no)番 に").font(.subheadline.monospacedDigit())
                Text(last.result.mark).font(.subheadline.weight(.bold)).foregroundStyle(last.result.color)
                Text(inFlight > 0 ? "保存中…" : "保存しました").font(.subheadline)
            } else if start != nil {
                Text("○△× を押すと保存して、次の番号へ進みます").font(.subheadline)
            } else {
                Text("マスを押して、○△× を付ける問題を選ぶ").font(.subheadline)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.secondary)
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

    /// 保存・取り消しを、前に積んだ分が終わってから順に流す
    private func enqueue(_ op: @escaping @MainActor () async -> Void) {
        let previous = queue
        queue = Task { @MainActor in
            await previous?.value
            await op()
        }
    }

    /// フォーカスしている問題に印を付けて保存し、フォーカスを次の番号へ動かす
    private func push(_ r: AttemptResult) {
        guard let d = detail, let no = start, d.isRecordable(no) else { return }
        let entry = Entered(key: nextKey, no: no, result: r)
        nextKey += 1
        optimistic[no] = r
        history.append(entry)
        start = d.isRecordable(no + 1) ? no + 1 : nil
        inspected = nil
        Haptics.tap()
        let date = day.ymd
        inFlight += 1
        enqueue {
            defer { inFlight -= 1 }
            do {
                let res = try await RouteRepository(api: auth.api).recordAttempts(
                    workbookId: workbookId, startNo: no, results: [r],
                    on: date == JSTDate.todayString() ? nil : date)
                savedBatch[entry.key] = res.batchId
                detail = res.workbook
                optimistic[no] = nil
                if let completed = res.completedTasks, completed > 0 {
                    toast.show("予定を \(completed) 件完了にしました")
                }
            } catch {
                // 続けて押した分がずれないよう、フォーカスは戻さずに知らせるだけにする
                optimistic[no] = nil
                history.removeAll { $0.key == entry.key }
                toast.showError("\(no)番を保存できませんでした。マスを押して入れ直してください")
            }
        }
    }

    /// 1 つ戻る: 最後に付けた印を消して (保存済みなら記録を取り消して)、その問題にフォーカスを戻す
    private func undoLast() {
        guard let entry = history.popLast() else { return }
        optimistic[entry.no] = nil
        start = entry.no
        inspected = nil
        Haptics.tap()
        inFlight += 1
        // 保存より先に消さないよう、保存のあとに順番に取り消す
        enqueue {
            defer { inFlight -= 1 }
            guard let batchId = savedBatch.removeValue(forKey: entry.key) else { return }
            do {
                try await RouteRepository(api: auth.api).undoBatch(batchId)
                if let d = try? await RouteRepository(api: auth.api).workbook(workbookId) { detail = d }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// 最近の記録から 1 回分を取り消す
    private func undo(_ batch: AttemptBatch) async {
        do {
            try await RouteRepository(api: auth.api).undoBatch(batch.batchId)
            let undone = Set(savedBatch.filter { $0.value == batch.batchId }.keys)
            history.removeAll { undone.contains($0.key) }
            undone.forEach { savedBatch[$0] = nil }
            if let first = Int(batch.label.prefix(while: \.isNumber)), detail?.isRecordable(first) == true {
                start = first
            }
            toast.show("\(batch.label) を取り消しました", systemImage: "arrow.uturn.backward.circle.fill", tint: .secondary, feel: .neutral)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// この画面で付けた印。1 つ戻るときに、保存した記録 (batchId) を取り消す
private struct Entered {
    let key: Int
    let no: Int
    let result: AttemptResult
}

/// 問題 1 マス。最後の結果の記号と色、2 回目以降は回数、3 回続けて × は赤い輪と「!」。
/// 保存の返事を待っている印 (pending) は記号を少し薄く見せる。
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
        if let pending { s += "、\(pending.mark) を保存中" }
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

private struct CardHeightKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

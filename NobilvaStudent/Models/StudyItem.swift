import Foundation

/// 計画アイテム (PlanItem) とタスク (StudentTask) を、画面上は同じ「やること」として
/// 扱うための表示用モデル。行・フォーカスカード・タイマー・相談シートはすべてこれを受け取る。
struct StudyItem: Identifiable, Hashable {
    enum Kind: Hashable { case planItem, task }

    let id: String
    let kind: Kind
    let title: String
    let subject: String
    let minutes: Int
    /// 片付いたか (完了 or スキップ)。「やること」一覧から外すかどうかはこれで決める。
    let isDone: Bool
    /// 生徒が「やらない」を選んだもの。isDone も true になる。
    let isSkipped: Bool
    let skipReason: String?
    /// スキップ・相談中のものに先生が対応したときの一言 (「先生が 11/20 の計画に入れ直しました」)。
    let teacherFollowup: String?
    /// 計画アイテムの plan_date。タスクでは nil。
    let date: String?
    let startTime: String?
    let dueDate: String?
    /// 締切 / 実施予定日のうち、遅れが大きい方の日数 (Web taskToActionable と同じ)。
    let overdueDays: Int
    let rationale: String?
    let sortOrder: Int
    /// 計画アイテムの元になったタスク。タスク自身では nil。
    let taskId: String?
    /// タスクに設定された「やりたい時間帯」。計画アイテムは startTime から決まるので nil。
    let preferredTimeOfDay: TimeOfDay?
    /// 宿題で使う教材の名前 (「1(2)」だけではどの教材か分からないので出す)。
    let materialTitle: String?

    init(planItem p: PlanItem, date: String?) {
        id = p.id
        kind = .planItem
        title = p.title
        subject = p.subject
        minutes = p.durationMinutes
        isDone = p.status.isDone
        isSkipped = p.status == .skipped
        skipReason = p.status == .skipped ? p.skipReason : nil
        teacherFollowup = p.status == .skipped ? Self.followupText(p.skipFollowup, date: p.skipFollowupDate) : nil
        self.date = date
        startTime = p.startTime
        dueDate = nil
        // 前日までの計画は「N日遅れ」を出す (今日・先の日は 0)。
        overdueDays = date.map(JSTDate.daysOverdue) ?? 0
        // Web と同じく AI の「優先度」系の理由は出さない。
        rationale = (p.rationale?.contains("優先度") ?? true) ? nil : p.rationale
        sortOrder = p.sortOrder
        taskId = p.taskId
        preferredTimeOfDay = nil
        materialTitle = p.materialTitle
    }

    init(task t: StudentTask) {
        id = t.id
        kind = .task
        title = t.title
        subject = t.subject
        minutes = t.estimatedMinutes
        isDone = t.status == .completed || t.status == .skipped
        isSkipped = t.status == .skipped
        skipReason = nil
        teacherFollowup = nil
        date = nil
        startTime = nil
        dueDate = t.dueDate
        overdueDays = [t.dueDate, t.scheduledDate].compactMap { $0 }.map(JSTDate.daysOverdue).max() ?? 0
        rationale = nil
        sortOrder = 0
        taskId = nil
        preferredTimeOfDay = t.preferredTimeOfDay
        materialTitle = t.materialTitle
    }

    /// 楽観的更新で使う、手元で切り替えた状態。
    enum Resolution: Equatable {
        case open, done
        case skipped(reason: String?)
    }

    var resolution: Resolution {
        if isSkipped { return .skipped(reason: skipReason) }
        return isDone ? .done : .open
    }

    private init(copying o: StudyItem, resolution: Resolution) {
        id = o.id; kind = o.kind; title = o.title; subject = o.subject; minutes = o.minutes
        switch resolution {
        case .open: isDone = false; isSkipped = false; skipReason = nil
        case .done: isDone = true; isSkipped = false; skipReason = nil
        case .skipped(let reason): isDone = true; isSkipped = true; skipReason = reason
        }
        // 手元で状態を変えたら、先生の対応はもう当てはまらない (サーバーでも消える)。
        teacherFollowup = resolution == o.resolution ? o.teacherFollowup : nil
        date = o.date; startTime = o.startTime; dueDate = o.dueDate; overdueDays = o.overdueDays
        rationale = o.rationale; sortOrder = o.sortOrder; taskId = o.taskId; preferredTimeOfDay = o.preferredTimeOfDay
        materialTitle = o.materialTitle
    }

    /// 楽観的更新用。完了状態だけ差し替えたコピー。
    func withDone(_ done: Bool) -> StudyItem { with(done ? .done : .open) }

    func with(_ resolution: Resolution) -> StudyItem { StudyItem(copying: self, resolution: resolution) }

    /// 計画もタスクも、まだ片付いていなければ「やらない (スキップ)」にできる。
    /// タスクは削除できず、スキップで先生に伝える (先生が期限を決め直すか、やらないで確定する)。
    var canSkip: Bool { !isDone }

    /// セッション開始 API に渡す plan_item_id。タスクは紐付けない。
    var planItemId: String? { kind == .planItem ? id : nil }

    /// Web `startTimeToTimeOfDay` と同じ境界 (null は 9:00 扱い)。
    var timeOfDay: TimeOfDay {
        let value = String((startTime ?? "09:00").prefix(5))
        if value >= "17:00" { return .evening }
        if value >= "12:00" { return .afternoon }
        return .morning
    }

    /// 「（20問）」のような分量表記がタイトルにあればそれ、無ければ所要時間。
    /// 「（追加）」のように数字を含まない括弧は分量ではないので使わない。
    var amountLabel: String {
        if let range = title.range(of: #"（[^）]*[0-9０-９][^）]*）"#, options: .regularExpression) {
            return String(title[range].dropFirst().dropLast())
        }
        return formatMinutes(minutes)
    }

    /// 行に出す時間帯。計画アイテムは開始時刻から、タスクは設定されていればその時間帯。
    var timeOfDayLabel: String? {
        switch kind {
        case .planItem: return timeOfDay.label
        case .task: return preferredTimeOfDay?.label
        }
    }

    /// 行の 2 行目のうち科目以外 (時間帯・分量・期限)。科目は色付きバッジで別に出す。
    var detailText: String {
        var parts: [String] = [timeOfDayLabel, amountLabel].compactMap { $0 }
        if let dueDate, overdueDays == 0 { parts.append("期限 \(JSTDate.monthDay(dueDate))") }
        if let materialTitle, !materialTitle.isEmpty { parts.append("教材：\(materialTitle)") }
        return parts.joined(separator: " · ")
    }

    var overdueLabel: String? { overdueDays > 0 ? "\(overdueDays)日遅れ" : nil }

    private static func followupText(_ kind: String?, date: String?) -> String? {
        switch kind {
        case "rescheduled":
            guard let date else { return "先生が計画に入れ直しました" }
            return "先生が\(JSTDate.monthDay(date))の計画に入れ直しました"
        case "task": return "先生がタスクにしました"
        case "dropped": return "先生がやらないことにしました"
        default: return nil
        }
    }

    /// 相談を送ったので、先生の返事を待っているもの (スキップの一種として保存している)。
    var isWaitingForTeacher: Bool { isSkipped && skipReason == SkipReason.consultedReason }

    /// スキップした行の 2 行目。「スキップ · 時間が足りなかった」。
    var skippedLabel: String? {
        guard isSkipped else { return nil }
        if let teacherFollowup { return teacherFollowup }
        if isWaitingForTeacher { return "先生に相談中" }
        guard let skipReason, !skipReason.isEmpty else { return "スキップ" }
        return "スキップ · \(skipReason)"
    }

    var consultCard: ChatTaskCard {
        switch kind {
        case .planItem: return .fromPlanItem(title: title, subject: subject, durationMinutes: minutes)
        case .task: return .fromTask(title: title, subject: subject, estimatedMinutes: minutes)
        }
    }

    /// 朝 → 昼 → 夜、同じ時間帯は sort_order の順 (Web slotOrder と同じ)。
    static func byTimeOfDay(_ a: StudyItem, _ b: StudyItem) -> Bool {
        let order: [TimeOfDay] = [.morning, .afternoon, .evening]
        let sa = order.firstIndex(of: a.timeOfDay) ?? 0
        let sb = order.firstIndex(of: b.timeOfDay) ?? 0
        return sa != sb ? sa < sb : a.sortOrder < b.sortOrder
    }
}

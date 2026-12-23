import Foundation

// ルートプランと問題集の進行表 (`/api/v1/student/route/**`)。wire は camelCase なので CodingKeys は要らない。

/// ○ 自力で解けた / △ 解説を見て分かった・自信がない / × 解けなかった
enum AttemptResult: String, Codable, CaseIterable, Hashable {
    case correct, unsure, wrong

    var mark: String {
        switch self {
        case .correct: return "○"
        case .unsure: return "△"
        case .wrong: return "×"
        }
    }

    var label: String {
        switch self {
        case .correct: return "自力で解けた"
        case .unsure: return "解説を見て分かった"
        case .wrong: return "解けなかった"
        }
    }
}

/// 単元・問題集・目標の進み具合。
struct RouteProgress: Codable, Hashable {
    /// 問題数 (範囲が入っていなければ 0)
    let total: Int
    let correct: Int
    let unsure: Int
    let wrong: Int
    /// まだ解いていない
    let untouched: Int
    /// 残り = 最後が △ か × + まだ
    let remaining: Int
    /// 3 回続けて × の問題の数
    let flagged: Int

    var done: Int { total - remaining }
    var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }
}

struct WorkbookUnitSummary: Codable, Hashable, Identifiable {
    let id: String
    let sortOrder: Int
    let chapter: String?
    let title: String
    let pageStart: Int?
    let pageEnd: Int?
    let problemStart: Int?
    let problemEnd: Int?
    let progress: RouteProgress
    /// テスト範囲に入っているか。範囲が分からないあいだは nil
    let inRange: Bool?

    var rangeLabel: String? {
        guard let s = problemStart, let e = problemEnd else { return nil }
        return "\(s)〜\(e)"
    }
}

struct WorkbookSummary: Codable, Hashable, Identifiable {
    let id: String
    let title: String
    let subject: String
    let publisher: String?
    let units: [WorkbookUnitSummary]
    let progress: RouteProgress
    let sharedCount: Int
    let canEdit: Bool
}

struct ProblemAttempt: Codable, Hashable, Identifiable {
    let id: String
    let result: AttemptResult
    /// 解いた日 (YYYY-MM-DD)
    let on: String
    let batchId: String
}

struct ProblemRecord: Codable, Hashable, Identifiable {
    let no: Int
    /// 古い順。1 回目, 2 回目, ...
    let attempts: [ProblemAttempt]
    let latest: AttemptResult?
    let flagged: Bool

    var id: Int { no }
    /// 残りに数えるか (最後が △ か × / まだ)
    var isRemaining: Bool { latest != .correct }
}

struct WorkbookUnitDetail: Codable, Hashable, Identifiable {
    let id: String
    let sortOrder: Int
    let chapter: String?
    let title: String
    let pageStart: Int?
    let pageEnd: Int?
    let problemStart: Int?
    let problemEnd: Int?
    let progress: RouteProgress
    let inRange: Bool?
    let problems: [ProblemRecord]

    var rangeLabel: String? {
        guard let s = problemStart, let e = problemEnd else { return nil }
        return "\(s)〜\(e)"
    }

    func contains(_ no: Int) -> Bool {
        guard let s = problemStart, let e = problemEnd else { return false }
        return (s...e).contains(no)
    }
}

struct AttemptBatch: Codable, Hashable, Identifiable {
    let batchId: String
    let on: String
    /// "512〜516"
    let label: String
    let marks: String
    let createdAt: String

    var id: String { batchId }
}

struct WorkbookDetail: Codable, Hashable, Identifiable {
    let id: String
    let title: String
    let subject: String
    let publisher: String?
    let units: [WorkbookUnitDetail]
    let progress: RouteProgress
    let sharedCount: Int
    let canEdit: Bool
    /// 新しい順
    let recentBatches: [AttemptBatch]

    func problem(_ no: Int) -> ProblemRecord? {
        for u in units where u.contains(no) {
            return u.problems.first { $0.no == no }
        }
        return nil
    }

    func unit(containing no: Int) -> WorkbookUnitDetail? {
        units.first { $0.contains(no) }
    }

    /// 記録できる番号か (どれかの単元の範囲に入っている)
    func isRecordable(_ no: Int) -> Bool { unit(containing: no) != nil }
}

struct ScheduledTask: Codable, Hashable {
    let taskId: String
    /// on = この日にやる / by = この日までに
    let mode: String
    let date: String
    let status: String

    var isDone: Bool { status == "completed" }

    /// 「1/27 にやる」「1/30 までに」
    var label: String {
        let d = RouteDate.short(date)
        return mode == "by" ? "\(d) までに" : "\(d) にやる"
    }
}

/// 目標の種類。master = 全問○にする (△ と × も残りに数える) / lap = 1周する (目標を立ててから解いた問題を進みに数える)
enum RouteGoalKind: String, Codable, Hashable {
    case master, lap

    /// 知らない値は master として扱う。
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = RouteGoalKind(rawValue: raw) ?? .master
    }
}

extension KeyedDecodingContainer {
    /// `kind` が無い・null のときは master。
    func decode(_ type: RouteGoalKind.Type, forKey key: Key) throws -> RouteGoalKind {
        try decodeIfPresent(type, forKey: key) ?? .master
    }
}

struct RouteGoal: Codable, Hashable, Identifiable {
    let id: String
    /// 週の月曜日。テストの後へ送ったものは nil
    let weekStart: String?
    let afterTest: Bool
    let workbookId: String?
    let unitId: String?
    let text: String
    let kind: RouteGoalKind
    /// false = 予想 (授業の進み具合で変わる)
    let confirmed: Bool
    let sortOrder: Int
    let review: String?
    /// lap の目標では remaining = 目標を立ててからまだ解いていない問題
    let progress: RouteProgress?
    let scheduled: [ScheduledTask]

    /// 「予定に入れる」を出すか。確定した今のルートの目標で、問題が残っていて、まだ終わっていない予定がないとき。
    var canSchedule: Bool {
        if afterTest || !confirmed { return false }
        if let progress, progress.remaining == 0 { return false }
        return !scheduled.contains { $0.status != "completed" && $0.status != "skipped" }
    }
}

struct RouteTest: Codable, Hashable {
    let id: String
    let title: String
    /// 初日。日程に幅があるときは早いほうの日
    let date: String
    let endDate: String?
    /// "2月下旬ごろ"
    let dateLabel: String?
    let dateLatest: String?
}

struct RoutePlan: Codable, Hashable {
    let id: String
    let title: String
    let test: RouteTest?
    let rangeUnitIds: [String]?
    let goals: [RouteGoal]
}

struct FlaggedProblem: Codable, Hashable, Identifiable {
    let workbookId: String
    let workbookTitle: String
    let unitTitle: String
    let no: Int

    var id: String { "\(workbookId)-\(no)" }
}

struct RouteOverview: Codable, Hashable {
    let planStyle: String
    let today: String
    /// 今週の月曜日
    let thisWeek: String
    let plan: RoutePlan?
    let workbooks: [WorkbookSummary]
    let flagged: [FlaggedProblem]

    var isRouteStyle: Bool { planStyle == "route" }

    var nextWeek: String { RouteDate.addDays(thisWeek, 7) }

    var thisWeekGoals: [RouteGoal] {
        (plan?.goals ?? []).filter { !$0.afterTest && $0.weekStart == thisWeek }.sorted { $0.sortOrder < $1.sortOrder }
    }

    func workbook(_ id: String?) -> WorkbookSummary? {
        guard let id else { return nil }
        return workbooks.first { $0.id == id }
    }
}

struct CatalogWorkbook: Codable, Hashable, Identifiable {
    let id: String
    let title: String
    let subject: String
    let publisher: String?
    let unitCount: Int
    let usedBy: Int
    let added: Bool
}

struct CatalogResponse: Codable {
    let workbooks: [CatalogWorkbook]
}

/// 目次の 1 行 (登録・編集の入力)
struct UnitInput: Codable, Hashable {
    var id: String?
    var chapter: String?
    var title: String
    var pageStart: Int?
    var pageEnd: Int?
    var problemStart: Int?
    var problemEnd: Int?
}

struct TocDraft: Codable {
    let title: String?
    let subject: String?
    let units: [UnitInput]
    let notes: String?
}

struct RecordAttemptsResponse: Codable {
    let batchId: String
    let count: Int
    let workbook: WorkbookDetail
}

struct ScheduleGoalResponse: Codable {
    let taskId: String
}

struct WorkbookIdResponse: Codable {
    let workbookId: String
}

/// ルートプランの日付表示。
enum RouteDate {
    /// "2027-01-27" → "1/27"
    static func short(_ ymd: String) -> String {
        let parts = ymd.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) else { return ymd }
        return "\(m)/\(d)"
    }

    static func addDays(_ ymd: String, _ days: Int) -> String {
        guard let d = JSTDate.date(from: ymd),
              let shifted = JSTDate.calendar.date(byAdding: .day, value: days, to: d) else { return ymd }
        return JSTDate.iso.string(from: shifted)
    }

    /// from から to まで何日か (to が過去なら負)
    static func days(from: String, to: String) -> Int? {
        guard let a = JSTDate.date(from: from), let b = JSTDate.date(from: to) else { return nil }
        return JSTDate.calendar.dateComponents([.day], from: a, to: b).day
    }

    /// 週の見出し: "1/25〜1/31"
    static func weekRange(_ monday: String) -> String {
        "\(short(monday))〜\(short(addDays(monday, 6)))"
    }
}

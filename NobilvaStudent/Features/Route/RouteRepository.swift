import Foundation

extension Notification.Name {
    /// ○△× の記録・目標の予定・問題集の一覧が変わった。ルートプランと今日のカードが読み直す。
    static let routeDataDidChange = Notification.Name("routeDataDidChange")
}

struct RouteRepository {
    let api: APIClient

    private static let base = "/api/v1/student/route"

    func overview() async throws -> RouteOverview {
        try await api.get(Self.base)
    }

    func workbook(_ id: String) async throws -> WorkbookDetail {
        try await api.get("\(Self.base)/workbooks/\(id)")
    }

    private struct AttemptsBody: Encodable {
        let startNo: Int
        let results: [AttemptResult]
        let attemptedOn: String?
    }

    /// startNo から順に results を入れる。attemptedOn を省くと今日 (JST)。
    func recordAttempts(workbookId: String, startNo: Int, results: [AttemptResult], on date: String?) async throws -> RecordAttemptsResponse {
        let r: RecordAttemptsResponse = try await api.post(
            "\(Self.base)/workbooks/\(workbookId)/attempts",
            body: AttemptsBody(startNo: startNo, results: results, attemptedOn: date))
        Self.notifyChanged()
        // 範囲の問題がそろった予定はサーバーで完了になるので、今日の画面も読み直す
        if (r.completedTasks ?? 0) > 0 {
            DispatchQueue.main.async { NotificationCenter.default.post(name: .studyDataDidChange, object: nil) }
        }
        return r
    }

    private struct CountResponse: Decodable { let count: Int }

    /// まとめて入れた分を取り消す。
    func undoBatch(_ batchId: String) async throws {
        let _: CountResponse = try await api.delete("\(Self.base)/attempts/\(batchId)")
        Self.notifyChanged()
    }

    enum ScheduleMode: String, Encodable, CaseIterable, Hashable {
        /// この日にやる
        case on
        /// この日までに
        case by

        var label: String { self == .on ? "この日にやる" : "この日までに" }
    }

    private struct ScheduleBody: Encodable {
        let date: String
        let mode: ScheduleMode
        /// 省くと目標の単元全部
        let problemStart: Int?
        let problemEnd: Int?
    }

    /// 目標から tasks を作る。今日の画面の「やること」にもそのまま出る。
    /// range を渡すとその問題番号だけの予定にする。
    func schedule(goalId: String, date: String, mode: ScheduleMode, range: ClosedRange<Int>? = nil) async throws -> String {
        let r: ScheduleGoalResponse = try await api.post(
            "\(Self.base)/goals/\(goalId)/schedule",
            body: ScheduleBody(date: date, mode: mode, problemStart: range?.lowerBound, problemEnd: range?.upperBound))
        Self.notifyChanged()
        NotificationCenter.default.post(name: .studyDataDidChange, object: nil)
        return r.taskId
    }

    func catalog(query: String) async throws -> [CatalogWorkbook] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let r: CatalogResponse = try await api.get("\(Self.base)/catalog", query: q.isEmpty ? [:] : ["q": q])
        return r.workbooks
    }

    private struct AddExistingBody: Encodable { let workbookId: String }

    private struct CreateBody: Encodable {
        let title: String
        let subject: String?
        let publisher: String?
        let units: [UnitInput]
    }

    /// 登録済みの問題集を自分の一覧に足す (目次はそのまま使える)。
    func addExisting(_ workbookId: String) async throws -> String {
        let r: WorkbookIdResponse = try await api.post("\(Self.base)/workbooks", body: AddExistingBody(workbookId: workbookId))
        Self.notifyChanged()
        return r.workbookId
    }

    func create(title: String, subject: String?, publisher: String?, units: [UnitInput]) async throws -> String {
        let r: WorkbookIdResponse = try await api.post(
            "\(Self.base)/workbooks",
            body: CreateBody(title: title, subject: subject, publisher: publisher, units: units))
        Self.notifyChanged()
        return r.workbookId
    }

    struct TocImage: Encodable {
        let mediaType: String
        let data: String
    }

    private struct TocBody: Encodable {
        let images: [TocImage]
        let hint: String?
    }

    /// 目次の写真から単元とページを読み取る (保存はしない)。
    func readToc(images: [TocImage], hint: String?) async throws -> TocDraft {
        try await api.post("\(Self.base)/toc", body: TocBody(images: images, hint: hint))
    }

    private static func notifyChanged() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .routeDataDidChange, object: nil)
        }
    }
}

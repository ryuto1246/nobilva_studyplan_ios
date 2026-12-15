import Foundation

struct LessonSurveyRepository {
    let api: APIClient

    private struct ListResponse: Decodable { let surveys: [PendingLessonSurvey] }

    /// 答えられるアンケート (古い順)。
    func pending() async throws -> [PendingLessonSurvey] {
        let res: ListResponse = try await api.get("/api/v1/student/lesson-surveys")
        return res.surveys
    }

    struct AnswerBody: Encodable {
        let understanding: String
        let comment: String?
        let ask_ease: String?
        let continue_intent: String?
    }

    func answer(_ id: String, body: AnswerBody) async throws {
        let _: EmptyResponse = try await api.post("/api/v1/student/lesson-surveys/\(id)", body: body)
    }
}

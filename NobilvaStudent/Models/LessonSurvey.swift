import Foundation

/// 授業のあとのアンケート 1 回分 (`GET /api/v1/student/lesson-surveys`)。
/// 答えは運営だけが見る。過去に答えたものはサーバが返さない。
struct PendingLessonSurvey: Decodable, Identifiable, Equatable {
    let id: String
    let meetingId: String
    /// 例: 個別指導（数学）
    let lessonTitle: String
    let teacherName: String?
    let lessonStartAt: String
    let lessonEndAt: String
    let isToday: Bool
    /// 授業が今日なら「今日の授業、わかった？」、違う日なら「12/15(月)の授業、わかった？」
    let question: String
    /// 月 1 回の 2 問も聞く回か
    let includeMonthly: Bool
    let closesAt: String
}

/// 選択肢。`rawValue` はサーバに送る値。並びは画面に出す順。
enum SurveyUnderstanding: String, CaseIterable, Identifiable {
    case clear, mostly, unclear
    var id: String { rawValue }
    var label: String {
        switch self {
        case .clear: "よくわかった"
        case .mostly: "だいたいわかった"
        case .unclear: "あまりわからなかった"
        }
    }
}

enum SurveyAskEase: String, CaseIterable, Identifiable {
    case easy, okay, hard
    var id: String { rawValue }
    var label: String {
        switch self {
        case .easy: "しやすい"
        case .okay: "まあまあ"
        case .hard: "しにくい"
        }
    }
}

enum SurveyContinueIntent: String, CaseIterable, Identifiable {
    case yes, neutral, no
    var id: String { rawValue }
    var label: String {
        switch self {
        case .yes: "続けたい"
        case .neutral: "どちらでもない"
        case .no: "あまり続けたくない"
        }
    }
}

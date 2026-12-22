import Foundation

/// 公式 LINE の友だち 1 人分 (受信箱の 1 行)。/api/v1/staff/line/contacts
struct LineContact: Decodable, Identifiable, Hashable {
    let contactId: String
    let lineDisplayName: String
    let linePictureUrl: String?
    let userId: String?
    let userDisplayName: String?
    let userRole: String?
    /// 保護者のとき、その子どもの名前 (「、」区切り)。
    let studentNames: String?
    /// 紐づけた生徒。relation は student (本人) / parent (保護者)。保護者はアカウントがなくてもよい。
    let studentId: String?
    let studentName: String?
    let relation: String?
    let isFollowing: Bool
    let lastMessageAt: String?
    let lastMessagePreview: String?
    let unreadCount: Int

    var id: String { contactId }

    /// 生徒本人は生徒名、保護者は「〇〇の保護者」、まだ紐づいていなければ LINE の表示名。
    var title: String {
        guard let studentName else { return lineDisplayName }
        return relation == "parent" ? "\(studentName)の保護者" : studentName
    }

    var isLinked: Bool { studentId != nil }

    var lastMessageDate: Date? { lastMessageAt.flatMap(JSTDate.parseTimestamp) }

    enum CodingKeys: String, CodingKey {
        case contactId = "contact_id"
        case lineDisplayName = "line_display_name"
        case linePictureUrl = "line_picture_url"
        case userId = "user_id"
        case userDisplayName = "user_display_name"
        case userRole = "user_role"
        case studentNames = "student_names"
        case studentId = "student_id"
        case studentName = "student_name"
        case relation
        case isFollowing = "is_following"
        case lastMessageAt = "last_message_at"
        case lastMessagePreview = "last_message_preview"
        case unreadCount = "unread_count"
    }
}

struct LineContactsResponse: Decodable {
    let contacts: [LineContact]
}

/// トークの 1 メッセージ。direction は in (生徒・保護者から) / out (こちらから)。
struct LineMessage: Decodable, Identifiable, Hashable {
    let id: String
    let direction: String
    let messageType: String
    let text: String?
    /// 画像・動画・音声・ファイルの URL (1 時間で切れる署名付き URL)。
    let mediaUrl: String?
    let payload: Payload
    /// out のとき: staff / broadcast / bot / notification
    let source: String
    let sentByName: String?
    let status: String
    let error: String?
    let createdAt: String

    var isMine: Bool { direction == "out" }
    var failed: Bool { status == "failed" }
    var date: Date { JSTDate.parseTimestamp(createdAt) ?? Date() }

    /// 送り手の見出し。講師の返信は送った講師名、それ以外は種類。
    var sourceLabel: String? {
        guard isMine else { return nil }
        switch source {
        case "broadcast": return "一斉配信"
        case "bot": return "自動返信"
        case "notification": return "アプリ通知"
        default: return sentByName
        }
    }

    struct Payload: Decodable, Hashable {
        let stickerId: String?
        let latitude: Double?
        let longitude: Double?
        let unsent: Bool?
    }

    enum CodingKeys: String, CodingKey {
        case id, direction, text, payload, source, status, error
        case messageType = "message_type"
        case mediaUrl = "media_url"
        case sentByName = "sent_by_name"
        case createdAt = "created_at"
    }
}

struct LineMessagesPage: Decodable {
    struct Contact: Decodable {
        let id: String
        let isFollowing: Bool
        let userId: String?
        enum CodingKeys: String, CodingKey {
            case id
            case isFollowing = "is_following"
            case userId = "user_id"
        }
    }
    let contact: Contact
    let messages: [LineMessage]
    let hasMore: Bool

    enum CodingKeys: String, CodingKey {
        case contact, messages
        case hasMore = "has_more"
    }
}

/// 友だちに紐づけられる生徒・保護者。
struct LineLinkCandidate: Decodable, Identifiable, Hashable {
    let userId: String
    let displayName: String
    let role: String
    let studentNames: String?
    /// 別の LINE 友だちに紐づいていれば、その contact_id。
    let linkedContactId: String?

    var id: String { userId }

    enum CodingKeys: String, CodingKey {
        case role
        case userId = "user_id"
        case displayName = "display_name"
        case studentNames = "student_names"
        case linkedContactId = "linked_contact_id"
    }
}

struct LineLinkCandidatesResponse: Decodable {
    let candidates: [LineLinkCandidate]
}

/// 友だちを本人・保護者として紐づけられる生徒。
struct LineLinkStudent: Decodable, Identifiable, Hashable {
    let studentId: String
    let displayName: String

    var id: String { studentId }

    enum CodingKeys: String, CodingKey {
        case studentId = "student_id"
        case displayName = "display_name"
    }
}

struct LineLinkStudentsResponse: Decodable {
    let students: [LineLinkStudent]
}

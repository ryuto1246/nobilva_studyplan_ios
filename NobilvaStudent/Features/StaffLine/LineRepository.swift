import UIKit

/// 講師・管理者用の公式 LINE 受信箱 API (/api/v1/staff/line/**)。
struct LineRepository {
    let api: APIClient

    func contacts() async throws -> [LineContact] {
        let r: LineContactsResponse = try await api.get("/api/v1/staff/line/contacts")
        return r.contacts
    }

    func messages(contactId: String, before: String? = nil) async throws -> LineMessagesPage {
        try await api.get(
            "/api/v1/staff/line/contacts/\(contactId)/messages",
            query: before.map { ["before": $0] } ?? [:]
        )
    }

    private struct TextBody: Encodable { let text: String }
    private struct ImageBody: Encodable {
        let image_base64: String
        let content_type: String
    }

    func send(contactId: String, text: String) async throws {
        let _: OKBody = try await api.post(
            "/api/v1/staff/line/contacts/\(contactId)/messages", body: TextBody(text: text))
    }

    func send(contactId: String, jpeg: Data) async throws {
        let _: OKBody = try await api.post(
            "/api/v1/staff/line/contacts/\(contactId)/messages",
            body: ImageBody(image_base64: jpeg.base64EncodedString(), content_type: "image/jpeg"))
    }

    func markRead(contactId: String) async throws {
        let _: OKBody = try await api.postVoid("/api/v1/staff/line/contacts/\(contactId)/read")
    }

    private struct LinkBody: Encodable {
        let student_id: String
        let relation: String
    }

    private struct UnlinkBody: Encodable {
        // null を送るため、nil でもキーを書く。
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeNil(forKey: .user_id)
        }
        enum CodingKeys: String, CodingKey { case user_id }
    }

    /// relation は student (本人) / parent (保護者)。
    func link(contactId: String, studentId: String, relation: String) async throws {
        let _: OKBody = try await api.post(
            "/api/v1/staff/line/contacts/\(contactId)/link",
            body: LinkBody(student_id: studentId, relation: relation))
    }

    func unlink(contactId: String) async throws {
        let _: OKBody = try await api.post("/api/v1/staff/line/contacts/\(contactId)/link", body: UnlinkBody())
    }

    func linkStudents() async throws -> [LineLinkStudent] {
        let r: LineLinkStudentsResponse = try await api.get("/api/v1/staff/line/link-students")
        return r.students
    }

    private struct CountResponse: Decodable { let count: Int }

    func broadcastCount(target: String, grade: String?) async throws -> Int {
        var q = ["target": target]
        if let grade { q["grade"] = grade }
        let r: CountResponse = try await api.get("/api/v1/staff/line/broadcasts", query: q)
        return r.count
    }

    private struct BroadcastBody: Encodable {
        let target: String
        let grade: String?
        let text: String
    }

    struct BroadcastResult: Decodable {
        let recipientCount: Int
        let failedCount: Int
        enum CodingKeys: String, CodingKey {
            case recipientCount = "recipient_count"
            case failedCount = "failed_count"
        }
    }

    func broadcast(target: String, grade: String?, text: String) async throws -> BroadcastResult {
        try await api.post("/api/v1/staff/line/broadcasts",
                           body: BroadcastBody(target: target, grade: grade, text: text))
    }

    private struct OKBody: Decodable { let ok: Bool? }

    /// LINE はプレビュー画像が 1MB を超えると受け付けないので、長辺 1600px の JPEG にし、
    /// まだ大きければ画質と大きさを下げていく。
    static func jpegForLine(_ image: UIImage) -> Data? {
        var edge: CGFloat = 1600
        for _ in 0..<5 {
            let scale = min(1, edge / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            if let data = resized.jpegData(compressionQuality: 0.8), data.count <= 1_000_000 { return data }
            edge *= 0.75
        }
        return nil
    }
}

extension Notification.Name {
    /// 公式 LINE の新着通知をアプリを開いたまま受け取った。
    static let lineMessageArrived = Notification.Name("lineMessageArrived")
}

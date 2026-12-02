import Foundation

/// 先生が共有した教材 1 単元。Web の lib/materials/kinds.ts の StudentMaterial と同じ形。
/// kinds は見てよい種類だけ (解答は先生が公開するまで入らない)。
struct StudentMaterial: Codable, Identifiable, Hashable {
    let id: String
    let code: String
    let title: String
    let subject: String
    let level: String
    let grade: String
    let isVertical: Bool
    let addedAt: String
    let contentUpdatedAt: String
    let kinds: [String]
    let sharedAt: String
    let answersReleased: Bool
    let isNew: Bool
    let answersPending: Bool

    /// 「解説プリント・問題プリント」のような種類の並び。
    var kindsSummary: String { kinds.map(MaterialKind.label).joined(separator: "・") }
}

struct MaterialsList: Codable {
    let materials: [StudentMaterial]
    let newCount: Int
}

struct MaterialFileLink: Codable, Hashable, Identifiable {
    let kind: String
    let label: String
    /// スマホ幅で組み直した版。スライド・ドリル・縦組みの国語にはない。
    let phoneUrl: String?
    /// 印刷用の原寸。
    let originalUrl: String
    let fileName: String

    var id: String { kind }
}

struct MaterialDetail: Codable {
    struct Info: Codable {
        let id: String
        let code: String
        let title: String
        let subject: String
    }
    let material: Info
    let files: [MaterialFileLink]
}

enum MaterialKind {
    static func label(_ kind: String) -> String {
        switch kind {
        case "textbook": return "解説プリント"
        case "kakikomi": return "解説プリント（書き込み用）"
        case "slide": return "授業スライド"
        case "print": return "問題プリント"
        case "answer": return "解答"
        case "anshou": return "暗唱プリント"
        case "drill": return "ドリル"
        case "drill_answer": return "ドリル解答"
        default: return kind
        }
    }
}

import Foundation

struct MaterialsRepository {
    let api: APIClient

    func list() async throws -> MaterialsList {
        let list: MaterialsList = try await api.get("/api/v1/student/materials")
        DiskCache.write(list, key: .materials)
        return list
    }

    static func cachedList() -> MaterialsList? {
        DiskCache.read(MaterialsList.self, key: .materials)
    }

    /// URL は署名付きで 1 時間有効。開くたびに取り直す。初めて開くと「新着」から外れる。
    func detail(_ id: String) async throws -> MaterialDetail {
        try await api.get("/api/v1/student/materials/\(id)")
    }

    /// PDF を一時フォルダに落とす。共有・印刷にもこのファイルを渡す。
    static func download(_ url: URL, fileName: String) async throws -> URL {
        let (tmp, response) = try await URLSession.shared.download(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("materials", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        return dest
    }
}

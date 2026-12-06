import Foundation

extension Notification.Name {
    /// 教材一覧のキャッシュが書き換わった (新着の数が変わったかもしれない)。タブのバッジが読み直す。
    static let materialsDidChange = Notification.Name("materialsDidChange")
}

struct MaterialsRepository {
    let api: APIClient

    func list() async throws -> MaterialsList {
        do {
            let list: MaterialsList = try await api.get("/api/v1/student/materials")
            Self.saveCache(list)
            return list
        } catch {
            Log.net.error("materials list failed: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
            throw error
        }
    }

    static func cachedList() -> MaterialsList? {
        DiskCache.read(MaterialsList.self, key: .materials)
    }

    static func saveCache(_ list: MaterialsList) {
        DiskCache.write(list, key: .materials)
        // 受け取る側 (タブのバッジ) は画面の状態を書き換えるので、メインスレッドで知らせる
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .materialsDidChange, object: nil)
        }
    }

    /// URL は署名付きで 1 時間有効。開くたびに取り直す。初めて開くと「新着」から外れる。
    func detail(_ id: String) async throws -> MaterialDetail {
        do {
            return try await api.get("/api/v1/student/materials/\(id)")
        } catch {
            Log.net.error("material detail failed: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
            throw error
        }
    }

    /// PDF を一時フォルダに落とす。共有・印刷にもこのファイルを渡す。
    static func download(_ url: URL, fileName: String) async throws -> URL {
        let (tmp, response) = try await URLSession.shared.download(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            Log.net.error("material pdf download failed: HTTP \(http.statusCode, privacy: .public)")
            throw URLError(.badServerResponse)
        }
        // 200 でもエラーの説明 (HTML・JSON) が返ることがある。PDF でなければ失敗にして、真っ白な画面を出さない
        let handle = try FileHandle(forReadingFrom: tmp)
        let head = try handle.read(upToCount: 5) ?? Data()
        try? handle.close()
        guard head.starts(with: Data("%PDF".utf8)) else {
            Log.net.error("material pdf download is not a PDF (\(head.count, privacy: .public) bytes head)")
            throw URLError(.cannotDecodeContentData)
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("materials", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // 名前はサーバーが返すもの。フォルダの外を指さないよう、最後の部分だけを使う
        let safeName = URL(fileURLWithPath: fileName).lastPathComponent
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        let dest = dir.appendingPathComponent(safeName.isEmpty || safeName.hasPrefix(".") ? "material.pdf" : safeName)
        // standardizedFileURL は使わない。実機の /private/var は、すでにあるフォルダだけ /var に縮められ、
        // まだないファイルは縮められないので、正しい保存先でも「外を指している」と誤判定していた
        guard dest.deletingLastPathComponent().path == dir.path, !safeName.contains("..") else {
            Log.net.error("material pdf dest rejected: \(safeName, privacy: .public)")
            throw URLError(.cannotCreateFile)
        }
        // 同じ名前のファイルがあれば置き換える (同じファイルを同時に落とさないよう、呼ぶ側でまとめる)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        return dest
    }
}

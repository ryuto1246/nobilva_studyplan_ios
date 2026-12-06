import SwiftUI

/// 1 単元の PDF を種類ごとに並べる。タップでアプリの中で開く。
struct MaterialDetailView: View {
    @EnvironmentObject var auth: AuthStore
    let material: StudentMaterial

    @State private var files: [MaterialFileLink] = []
    @State private var isLoading = true
    @State private var loadFailed = false

    var body: some View {
        List {
            Section {
                ForEach(files) { f in
                    NavigationLink {
                        MaterialPDFView(file: f, title: "\(material.title) \(f.label)")
                    } label: {
                        LabeledContent {
                            if f.phoneUrl == nil { Text("プリント版のみ").foregroundStyle(.secondary) }
                        } label: {
                            Label(f.label, systemImage: "doc.text")
                        }
                    }
                }
            } header: {
                // 単元コード (E503 など) は教材を管理するための番号なので、生徒には見せない
                Text(material.subject)
            } footer: {
                if material.answersPending {
                    Text("解答は、先生が公開するとここに出てきます。")
                }
            }
        }
        .navigationTitle(material.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .overlay {
            if isLoading && files.isEmpty { LoadingStateView() }
            else if loadFailed && files.isEmpty { RetryStateView { await load() } }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            files = try await MaterialsRepository(api: auth.api).detail(material.id).files
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }
}

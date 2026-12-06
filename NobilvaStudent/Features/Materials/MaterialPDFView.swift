import PDFKit
import SwiftUI

/// 教材の PDF をアプリの中で読む。
/// - スマホ版 (画面の幅で組み直した PDF) があればそれを既定で出し、上で「プリント版」に切り替えられる。
/// - 印刷・共有はいつもプリント版 (配るプリントと同じ A4・A5 の原寸) を渡す。
struct MaterialPDFView: View {
    let file: MaterialFileLink
    let title: String

    enum Variant: String, CaseIterable, Identifiable {
        case phone = "スマホ版"
        case original = "プリント版"
        var id: String { rawValue }
    }

    @State private var variant: Variant
    @State private var localFiles: [Variant: URL] = [:]
    /// 落としている途中のもの。同じファイルを二重に落とすと置き換えがぶつかるので、後から来た方はこれを待つ。
    @State private var downloads: [Variant: Task<URL, Error>] = [:]
    @State private var loadFailed = false
    /// 調査用: 最後に失敗した理由 (DEBUG ビルドだけ画面に出す)
    @State private var lastError: String?

    init(file: MaterialFileLink, title: String) {
        self.file = file
        self.title = title
        _variant = State(initialValue: file.phoneUrl == nil ? .original : .phone)
    }

    var body: some View {
        Group {
            if let url = localFiles[variant] {
                PDFKitView(url: url)
                    .ignoresSafeArea(edges: .bottom)
            } else if loadFailed {
                RetryStateView { await load(variant) }
                    #if DEBUG
                    .overlay(alignment: .bottom) {
                        if let lastError {
                            Text(lastError).font(.caption2.monospaced()).textSelection(.enabled)
                                .padding().background(.yellow.opacity(0.3))
                        }
                    }
                    #endif
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(file.label)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if file.phoneUrl != nil {
                ToolbarItem(placement: .principal) {
                    Picker("表示", selection: $variant) {
                        ForEach(Variant.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { Task { await printOriginal() } } label: {
                        Label("印刷", systemImage: "printer")
                    }
                    if let original = localFiles[.original] {
                        ShareLink(item: original) { Label("共有・保存", systemImage: "square.and.arrow.up") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("印刷・共有")
            }
        }
        .task(id: variant) { await load(variant) }
        // 共有メニューにすぐ出せるよう、印刷用も裏で落としておく
        .task { await load(.original) }
    }

    private func remoteURL(_ v: Variant) -> URL? {
        URL(string: v == .phone ? (file.phoneUrl ?? file.originalUrl) : file.originalUrl)
    }

    private func load(_ v: Variant) async {
        guard localFiles[v] == nil, let url = remoteURL(v) else { return }
        if v == variant { loadFailed = false }
        let task: Task<URL, Error>
        if let running = downloads[v] {
            task = running
        } else {
            let name = v == .phone ? "スマホ版_\(file.fileName)" : file.fileName
            task = Task { try await MaterialsRepository.download(url, fileName: name) }
            downloads[v] = task
        }
        do {
            localFiles[v] = try await task.value
        } catch {
            // 説明文には署名付き URL (トークン入り) が含まれるので、ログにはエラーの種類とコードだけ残す
            let ns = error as NSError
            Log.net.error("material pdf (\(v.rawValue, privacy: .public)) failed: \(ns.domain, privacy: .public) \(ns.code, privacy: .public)")
            #if DEBUG
            lastError = "\(v.rawValue): \(String(describing: error))"
            #endif
            if v == variant { loadFailed = true }
        }
        downloads[v] = nil
    }

    @MainActor
    private func printOriginal() async {
        await load(.original)
        guard let url = localFiles[.original] else { return }
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = file.fileName
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = url
        controller.present(animated: true)
    }
}

/// PDFKit の表示。縦に続けてスクロールし、幅に合わせて拡大する。
private struct PDFKitView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.pageShadowsEnabled = false
        view.backgroundColor = .secondarySystemBackground
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
            view.autoScales = true
        }
    }
}

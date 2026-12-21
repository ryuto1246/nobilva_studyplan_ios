import SwiftUI

/// 紐づけ済みで友だちの生徒・保護者に同じ文章を送る。送る前に届く人数 (= 使う通数) を見せる。
struct LineBroadcastView: View {
    @EnvironmentObject var auth: AuthStore
    @EnvironmentObject var toast: ToastCenter
    @State private var target = "all"
    @State private var grade = ""
    @State private var text = ""
    @State private var count: Int?
    @State private var confirming = false
    @State private var sending = false
    @State private var errorMessage: String?
    @FocusState private var editorFocused: Bool

    private static let targets = [("all", "生徒と保護者"), ("students", "生徒だけ"), ("parents", "保護者だけ")]
    private static let grades = [("", "全学年"), ("elementary", "小学生"), ("middle", "中学生"), ("high", "高校生"), ("ronin", "浪人生")]

    private var repo: LineRepository { LineRepository(api: auth.api) }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                Picker("送り先", selection: $target) {
                    ForEach(Self.targets, id: \.0) { Text($0.1).tag($0.0) }
                }
                .pickerStyle(.segmented)
                Picker("学年", selection: $grade) {
                    ForEach(Self.grades, id: \.0) { Text($0.1).tag($0.0) }
                }
            } header: {
                Text("送り先")
            } footer: {
                Text(count.map { "紐づけ済みで友だちの \($0)人 に届きます" } ?? "人数を数えています…")
            }
            Section("本文") {
                TextField("お知らせの本文", text: $text, axis: .vertical)
                    .lineLimit(6...16)
                    .focused($editorFocused)
            }
            Section {
                Button {
                    editorFocused = false
                    confirming = true
                } label: {
                    Text(count.map { "\($0)人に送る" } ?? "送る").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(trimmed.isEmpty || (count ?? 0) == 0 || sending)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle("一斉配信")
        .scrollDismissesKeyboard(.interactively)
        .errorAlert($errorMessage)
        .task(id: "\(target):\(grade)") {
            count = nil
            do {
                count = try await repo.broadcastCount(target: target, grade: grade.isEmpty ? nil : grade)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        .confirmationDialog(
            "\(count ?? 0)人に送ります",
            isPresented: $confirming,
            titleVisibility: .visible
        ) {
            Button("送る") { Task { await send() } }
        } message: {
            Text("LINEの送信数を\(count ?? 0)通使います。送った後は取り消せません。")
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            let r = try await repo.broadcast(target: target, grade: grade.isEmpty ? nil : grade, text: trimmed)
            text = ""
            Haptics.success()
            toast.show(r.failedCount > 0
                ? "\(r.recipientCount)人中 \(r.failedCount)人に送れませんでした"
                : "\(r.recipientCount)人に送りました")
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}

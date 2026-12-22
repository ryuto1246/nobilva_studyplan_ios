import SwiftUI

/// LINE の友だちを「どの生徒の、本人か保護者か」で紐づける (または外す)。
/// 保護者はアプリのアカウントがなくてよい。生徒を探して「本人」「保護者」を押すだけで済む。
struct LineLinkSheet: View {
    let contact: LineContact
    let onDone: () -> Void

    @EnvironmentObject var auth: AuthStore
    @Environment(\.dismiss) private var dismiss
    @State private var students: [LineLinkStudent]?
    @State private var query = ""
    @State private var saving = false
    @State private var errorMessage: String?
    @State private var confirmingUnlink = false

    private var repo: LineRepository { LineRepository(api: auth.api) }

    private var filtered: [LineLinkStudent] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let all = students ?? []
        guard !q.isEmpty else { return all }
        return all.filter { $0.displayName.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let students {
                    List {
                        Section {
                            HStack(spacing: 12) {
                                LineAvatar(url: contact.linePictureUrl, name: contact.lineDisplayName, size: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(contact.lineDisplayName).font(.body.weight(.semibold))
                                    Text(contact.isLinked ? "今: \(contact.title)" : "まだ誰ともつながっていません")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        } footer: {
                            Text("生徒を探して、その生徒本人か保護者かを選んでください。")
                        }
                        Section("生徒") {
                            if students.isEmpty {
                                Text("紐づけられる生徒がいません").foregroundStyle(.secondary)
                            }
                            ForEach(filtered) { s in
                                StudentLinkRow(
                                    student: s,
                                    current: s.studentId == contact.studentId ? contact.relation : nil,
                                    disabled: saving
                                ) { relation in
                                    Task { await save(studentId: s.studentId, relation: relation) }
                                }
                            }
                        }
                        if contact.isLinked {
                            Section {
                                Button("紐づけを外す", role: .destructive) { confirmingUnlink = true }
                            }
                        }
                    }
                    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "生徒の名前で探す")
                } else {
                    LoadingStateView()
                }
            }
            .navigationTitle("誰のLINEか選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } }
            }
            .errorAlert($errorMessage)
            .confirmationDialog("紐づけを外しますか？", isPresented: $confirmingUnlink, titleVisibility: .visible) {
                Button("外す", role: .destructive) { Task { await unlink() } }
            }
            .task {
                do { students = try await repo.linkStudents() } catch { errorMessage = error.localizedDescription }
            }
        }
    }

    private func save(studentId: String, relation: String) async {
        saving = true
        defer { saving = false }
        do {
            try await repo.link(contactId: contact.contactId, studentId: studentId, relation: relation)
            Haptics.success()
            onDone()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func unlink() async {
        saving = true
        defer { saving = false }
        do {
            try await repo.unlink(contactId: contact.contactId)
            onDone()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 生徒 1 人分の行。今つながっている関係のボタンを塗りつぶして見せる。
private struct StudentLinkRow: View {
    let student: LineLinkStudent
    let current: String?
    let disabled: Bool
    let onSelect: (String) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(student.displayName)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            relationButton("本人", value: "student")
            relationButton("保護者", value: "parent")
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func relationButton(_ label: String, value: String) -> some View {
        let selected = current == value
        Button { onSelect(value) } label: {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .foregroundStyle(selected ? Color.white : Theme.accent)
                .background(selected ? Theme.accent : Theme.accent.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.borderless)
        .disabled(disabled || selected)
    }
}

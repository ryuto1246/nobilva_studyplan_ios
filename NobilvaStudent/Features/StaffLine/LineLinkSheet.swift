import SwiftUI

/// LINE の友だちを生徒・保護者に紐づける (または外す)。候補から選ぶだけで済むようにしている。
struct LineLinkSheet: View {
    let contact: LineContact
    let onDone: () -> Void

    @EnvironmentObject var auth: AuthStore
    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [LineLinkCandidate]?
    @State private var query = ""
    @State private var saving = false
    @State private var errorMessage: String?
    @State private var confirmingUnlink = false

    private var repo: LineRepository { LineRepository(api: auth.api) }

    private func filtered(_ role: String) -> [LineLinkCandidate] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return (candidates ?? []).filter { c in
            c.role == role && (q.isEmpty
                || c.displayName.lowercased().contains(q)
                || (c.studentNames?.lowercased().contains(q) ?? false))
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let candidates {
                    List {
                        Section {
                            HStack(spacing: 12) {
                                LineAvatar(url: contact.linePictureUrl, name: contact.lineDisplayName, size: 40)
                                VStack(alignment: .leading) {
                                    Text("LINE名「\(contact.lineDisplayName)」")
                                    if contact.isLinked {
                                        Text("今の紐づけ先: \(contact.title)").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        if candidates.isEmpty {
                            InlineEmptyState(title: "紐づけられる生徒・保護者がいません")
                        }
                        candidateSection("生徒", rows: filtered("student"))
                        candidateSection("保護者", rows: filtered("parent"))
                        if contact.isLinked {
                            Section {
                                Button("紐づけを外す", role: .destructive) { confirmingUnlink = true }
                            }
                        }
                    }
                    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "名前で探す")
                } else {
                    LoadingStateView()
                }
            }
            .navigationTitle("誰のLINEか選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } }
            }
            .disabled(saving)
            .errorAlert($errorMessage)
            .confirmationDialog("紐づけを外しますか？", isPresented: $confirmingUnlink, titleVisibility: .visible) {
                Button("外す", role: .destructive) { Task { await save(nil) } }
            }
            .task {
                do { candidates = try await repo.linkCandidates() } catch { errorMessage = error.localizedDescription }
            }
        }
    }

    @ViewBuilder
    private func candidateSection(_ title: String, rows: [LineLinkCandidate]) -> some View {
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows) { c in
                    Button { Task { await save(c.userId) } } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.displayName).foregroundStyle(.primary)
                                if c.role == "parent", let names = c.studentNames {
                                    Text("\(names)の保護者").font(.caption).foregroundStyle(.secondary)
                                }
                                if let other = c.linkedContactId, other != contact.contactId {
                                    Text("別のLINEと紐づけ済み (選ぶと付け替えます)").font(.caption).foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            if c.userId == contact.userId {
                                Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                            }
                        }
                    }
                }
            }
        }
    }

    private func save(_ userId: String?) async {
        saving = true
        defer { saving = false }
        do {
            try await repo.link(contactId: contact.contactId, userId: userId)
            Haptics.success()
            onDone()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

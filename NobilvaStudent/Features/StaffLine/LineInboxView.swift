import SwiftUI

/// 公式 LINE の受信箱。新しいトーク順。講師は担当生徒とその保護者、管理者は全員が出る。
struct LineInboxView: View {
    @EnvironmentObject var auth: AuthStore
    @ObservedObject private var router = LineInboxRouter.shared
    @Environment(\.scenePhase) private var scenePhase
    @Binding var unread: Int

    @State private var contacts: [LineContact]?
    @State private var loadFailed = false
    @State private var filter: Filter = .all
    @State private var query = ""
    @State private var path: [String] = []

    enum Filter: String, CaseIterable, Identifiable {
        case all = "すべて", unread = "未読", unlinked = "未紐づけ"
        var id: String { rawValue }
    }

    private var repo: LineRepository { LineRepository(api: auth.api) }

    private var visible: [LineContact] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return (contacts ?? []).filter { c in
            switch filter {
            case .all: break
            case .unread: if c.unreadCount == 0 { return false }
            case .unlinked: if c.isLinked { return false }
            }
            guard !q.isEmpty else { return true }
            return [c.userDisplayName, c.lineDisplayName, c.studentNames]
                .compactMap { $0?.lowercased() }
                .contains { $0.contains(q) }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("公式LINE")
                .searchable(text: $query, prompt: "名前で探す")
                .safeAreaInset(edge: .top, spacing: 0) {
                    Picker("絞り込み", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                    .background(.bar)
                }
                .navigationDestination(for: String.self) { id in
                    LineConversationView(contactId: id, contact: contacts?.first { $0.contactId == id }) {
                        Task { await load() }
                    }
                }
        }
        .task { await load() }
        // 開いている間は 20 秒ごとに読み直す (新着は通知でも知らせる)。
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                await load()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .lineMessageArrived)) { _ in
            Task { await load() }
        }
        .onChangeCompat(of: router.openContactId) { _, id in openFromPush(id) }
        .onAppear { openFromPush(router.openContactId) }
    }

    @ViewBuilder
    private var content: some View {
        if let contacts {
            List {
                if visible.isEmpty {
                    InlineEmptyState(
                        title: contacts.isEmpty ? "まだトークはありません" : "該当するトークはありません",
                        message: contacts.isEmpty ? "生徒や保護者が公式LINEにメッセージを送ると、ここに出ます。" : nil,
                        systemImage: "bubble.left.and.bubble.right"
                    )
                    .listRowBackground(Color.clear)
                }
                ForEach(visible) { c in
                    NavigationLink(value: c.contactId) { LineContactRow(contact: c) }
                }
            }
            .listStyle(.plain)
            .refreshable { await load() }
        } else if loadFailed {
            RetryStateView { await load() }
        } else {
            LoadingStateView()
        }
    }

    private func load() async {
        do {
            let list = try await repo.contacts()
            contacts = list
            unread = list.reduce(0) { $0 + $1.unreadCount }
            loadFailed = false
        } catch {
            if contacts == nil { loadFailed = true }
        }
    }

    private func openFromPush(_ id: String?) {
        guard let id else { return }
        router.openContactId = nil
        path = [id]
    }
}

struct LineContactRow: View {
    let contact: LineContact

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            LineAvatar(url: contact.linePictureUrl, name: contact.title, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(contact.title).font(.body.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 8)
                    if let d = contact.lastMessageDate {
                        Text(JSTDate.listTimestamp(d)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack(alignment: .top) {
                    Group {
                        if contact.isLinked {
                            Text(contact.lastMessagePreview ?? "").foregroundStyle(.secondary)
                        } else {
                            Text("未紐づけ・LINE名「\(contact.lineDisplayName)」").foregroundStyle(Theme.accent)
                        }
                    }
                    .font(.subheadline)
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    if contact.unreadCount > 0 {
                        Text("\(contact.unreadCount)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.accent, in: Capsule())
                    }
                }
                if contact.userRole == "parent", let names = contact.studentNames {
                    Text("\(names)の保護者").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// LINE のプロフィール画像。無ければ名前の頭文字。
struct LineAvatar: View {
    let url: String?
    let name: String
    var size: CGFloat = 36

    var body: some View {
        if let url, let u = URL(string: url) {
            AsyncImage(url: u) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                ChatAvatar(name: name, size: size)
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        } else {
            ChatAvatar(name: name, size: size)
        }
    }
}

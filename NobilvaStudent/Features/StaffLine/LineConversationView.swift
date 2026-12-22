import PhotosUI
import SwiftUI

/// 1 人の友だちとのトーク。開いたら既読にし (相手の LINE にも「既読」が付く)、開いている間は読み直し続ける。
struct LineConversationView: View {
    let contactId: String
    let contact: LineContact?
    /// 既読・紐づけで受信箱の表示が変わったときに呼ぶ。
    let onChanged: () -> Void

    @EnvironmentObject var auth: AuthStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var messages: [LineMessage] = []
    @State private var hasMore = false
    @State private var isFollowing = true
    @State private var loaded = false
    @State private var loadFailed = false
    @State private var draft = ""
    @State private var sending = false
    @State private var errorMessage: String?
    @State private var photoItem: PhotosPickerItem?
    @State private var linking = false
    @FocusState private var composerFocused: Bool

    private var repo: LineRepository { LineRepository(api: auth.api) }
    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSend: Bool { !trimmedDraft.isEmpty && !sending }

    var body: some View {
        content
            .navigationTitle(contact?.title ?? "トーク")
            .navigationBarTitleDisplayMode(.inline)
            // iPhone では下のタブを隠して、入力欄を画面の下に置く (生徒のチャットと同じ)。
            .toolbar(sizeClass == .regular ? .automatic : .hidden, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { linking = true } label: { Image(systemName: "link") }
                        .accessibilityLabel("紐づけ")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .sheet(isPresented: $linking) {
                if let contact {
                    LineLinkSheet(contact: contact) { onChanged() }
                }
            }
            .errorAlert($errorMessage)
            .task {
                await load()
                await markRead()
            }
            // 開いている間は 5 秒ごとに新着を見る。
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    await refreshNew()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .lineMessageArrived)) { _ in
                Task { await refreshNew() }
            }
            .onChangeCompat(of: photoItem) { _, item in
                if let item { Task { await sendPhoto(item) } }
            }
    }

    @ViewBuilder
    private var content: some View {
        if !loaded {
            if loadFailed { RetryStateView { await load() } } else { LoadingStateView() }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if contact?.isLinked == false {
                            unlinkedBanner
                        }
                        if hasMore {
                            Button("前のメッセージを読み込む") { Task { await loadOlder() } }
                                .font(.footnote)
                                .padding(.vertical, 4)
                        }
                        if messages.isEmpty {
                            InlineEmptyState(title: "まだメッセージはありません", systemImage: "bubble.left")
                        }
                        let placements = MessengerLayout.placements(messages.map {
                            MessengerLayout.Entry(isMine: $0.isMine, date: $0.date)
                        })
                        ForEach(Array(messages.enumerated()), id: \.element.id) { i, m in
                            LineMessageBubble(message: m, placement: placements[i], contact: contact).id(m.id)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .readableWidth(Layout.readableWidth + 120)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(MessengerColors.background.ignoresSafeArea())
                .onAppear { scrollToBottom(proxy, animated: false) }
                .onChangeCompat(of: messages.last?.id) { _, _ in scrollToBottom(proxy, animated: true) }
            }
        }
    }

    private var unlinkedBanner: some View {
        Button { linking = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.circle.badge.questionmark")
                    .font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("「\(contact?.lineDisplayName ?? "")」さんは誰のLINEですか？")
                        .font(.subheadline.weight(.semibold))
                    Text("生徒本人か保護者として紐づけると、名前で表示され一斉配信にも入ります")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(Theme.secondaryBackground, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var composer: some View {
        if !isFollowing {
            Text("ブロックされているか友だち解除されているため送れません")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding()
                .background(.bar)
        } else if loaded {
            HStack(alignment: .bottom, spacing: 8) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Image(systemName: "photo")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .disabled(sending)
                .accessibilityLabel("画像を送る")

                HStack(alignment: .bottom, spacing: 4) {
                    TextField("メッセージ", text: $draft, axis: .vertical)
                        .chatBodyFont()
                        .lineLimit(1...6)
                        .focused($composerFocused)
                        .padding(.leading, 14)
                        .padding(.vertical, 10)
                    Button { Task { await sendText() } } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(canSend ? Theme.accent : Color.gray.opacity(0.4))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .accessibilityLabel("送信")
                }
                .background(Theme.secondaryBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Theme.separator.opacity(0.4), lineWidth: 0.5))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .readableWidth(Layout.readableWidth + 120)
            .background(.bar)
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let last = messages.last?.id else { return }
        if animated {
            withAnimation { proxy.scrollTo(last, anchor: .bottom) }
        } else {
            proxy.scrollTo(last, anchor: .bottom)
        }
    }

    private func load() async {
        do {
            let page = try await repo.messages(contactId: contactId)
            messages = page.messages
            hasMore = page.hasMore
            isFollowing = page.contact.isFollowing
            loaded = true
            loadFailed = false
        } catch {
            if !loaded { loadFailed = true }
        }
    }

    /// 最新の 1 ページを取り直し、手元の古いページと合わせる。届いていれば既読にする。
    private func refreshNew() async {
        guard loaded, let page = try? await repo.messages(contactId: contactId) else { return }
        let newestIds = Set(page.messages.map(\.id))
        let older = messages.filter { !newestIds.contains($0.id) && $0.date < (page.messages.first?.date ?? .distantPast) }
        let hadIncoming = page.messages.contains { !$0.isMine && !messages.map(\.id).contains($0.id) }
        messages = older + page.messages
        isFollowing = page.contact.isFollowing
        if hadIncoming { await markRead() }
    }

    private func loadOlder() async {
        guard let oldest = messages.first else { return }
        do {
            let page = try await repo.messages(contactId: contactId, before: oldest.createdAt)
            messages = page.messages + messages
            hasMore = page.hasMore
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func markRead() async {
        try? await repo.markRead(contactId: contactId)
        onChanged()
    }

    private func sendText() async {
        let text = trimmedDraft
        guard !text.isEmpty else { return }
        sending = true
        defer { sending = false }
        do {
            try await repo.send(contactId: contactId, text: text)
            draft = ""
            Haptics.tap()
            await refreshNew()
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }

    private func sendPhoto(_ item: PhotosPickerItem) async {
        defer { photoItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = LineRepository.jpegForLine(image) else {
            errorMessage = "この画像は送れませんでした。別の写真を選んでください。"
            return
        }
        sending = true
        defer { sending = false }
        do {
            try await repo.send(contactId: contactId, jpeg: jpeg)
            Haptics.tap()
            await refreshNew()
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}

/// 吹き出し。こちらから送ったものは右に accent 色、失敗したものは赤枠。
/// 講師の返信以外 (一斉配信・自動返信・アプリ通知) は、まとまりの先頭に種類を出す。
struct LineMessageBubble: View {
    let message: LineMessage
    let placement: MessengerLayout.Placement
    let contact: LineContact?
    @Environment(\.openURL) private var openURL

    var body: some View {
        MessengerRow(
            isMine: message.isMine,
            placement: placement,
            footnote: message.failed ? "送信失敗" : nil,
            footnoteIsError: true
        ) {
            LineAvatar(url: contact?.linePictureUrl, name: contact?.title ?? "", size: MessengerLayout.avatarSize)
        } content: {
            VStack(alignment: .trailing, spacing: 2) {
                if placement.isFirstInRun, let label = message.sourceLabel {
                    Text(label).font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 4)
                }
                bubble
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(JSTDate.time.string(from: message.date))
    }

    @ViewBuilder
    private var bubble: some View {
        if message.payload.unsent == true {
            textBubble(Text("送信取り消しされました").italic())
        } else {
            switch message.messageType {
            case "image":
                mediaImage(message.mediaUrl, maxHeight: 260)
            case "sticker":
                if let id = message.payload.stickerId {
                    mediaImage("https://stickershop.line-scdn.net/stickershop/v1/sticker/\(id)/iPhone/sticker@2x.png", maxHeight: 120)
                } else {
                    textBubble(Text("[スタンプ]"))
                }
            case "video", "audio", "file":
                linkBubble(
                    icon: message.messageType == "video" ? "play.rectangle" : message.messageType == "audio" ? "waveform" : "doc",
                    title: message.text ?? (message.messageType == "video" ? "動画" : message.messageType == "audio" ? "音声" : "ファイル"),
                    url: message.mediaUrl.flatMap(URL.init(string:))
                )
            case "location":
                linkBubble(
                    icon: "mappin.and.ellipse",
                    title: message.text ?? "位置情報",
                    url: mapURL
                )
            default:
                textBubble(Text(message.text ?? ""))
            }
        }
    }

    private var mapURL: URL? {
        guard let lat = message.payload.latitude, let lng = message.payload.longitude else { return nil }
        return URL(string: "https://maps.apple.com/?ll=\(lat),\(lng)&q=\(lat),\(lng)")
    }

    @ViewBuilder
    private func textBubble(_ text: Text) -> some View {
        if message.failed {
            text
                .chatBodyFont()
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.red))
        } else {
            text
                .chatBodyFont()
                .textSelection(.enabled)
                .messengerBubble(isMine: message.isMine, isFirst: placement.isFirstInRun, isLast: placement.isLastInRun)
        }
    }

    private func linkBubble(icon: String, title: String, url: URL?) -> some View {
        Button { if let url { openURL(url) } } label: {
            textBubble(Text("\(Image(systemName: icon)) \(title)"))
        }
        .buttonStyle(.plain)
        .disabled(url == nil)
    }

    @ViewBuilder
    private func mediaImage(_ urlString: String?, maxHeight: CGFloat) -> some View {
        if let s = urlString, let url = URL(string: s) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFit()
                        .frame(maxWidth: 220, maxHeight: maxHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .onTapGesture { openURL(url) }
                case .failure:
                    textBubble(Text("[画像を表示できません]"))
                default:
                    ProgressView().frame(width: 120, height: 120)
                }
            }
        } else {
            textBubble(Text("[画像]"))
        }
    }
}

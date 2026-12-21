import SwiftUI

/// 通知タップで開くトークを受け渡す。アプリが閉じた状態からのタップでも、
/// 画面ができる前に PushService から書き込めるよう単独のオブジェクトにしている。
@MainActor
final class LineInboxRouter: ObservableObject {
    static let shared = LineInboxRouter()
    @Published var openContactId: String?
}

/// 講師・管理者がログインしたときのメイン画面。公式 LINE のトーク・一斉配信・アカウントの 3 タブ。
struct StaffRootView: View {
    @EnvironmentObject var auth: AuthStore
    @ObservedObject private var router = LineInboxRouter.shared
    @State private var tab: Tab = .talks
    @State private var unread = 0

    enum Tab: Hashable { case talks, broadcast, account }

    var body: some View {
        TabView(selection: $tab) {
            LineInboxView(unread: $unread)
                .tabBarBackgroundAlwaysVisibleBeforeiOS18()
                .tabItem { Label("トーク", systemImage: "bubble.left.and.bubble.right.fill") }
                .badge(unread)
                .tag(Tab.talks)

            NavigationStack { LineBroadcastView() }
                .tabBarBackgroundAlwaysVisibleBeforeiOS18()
                .tabItem { Label("一斉配信", systemImage: "megaphone.fill") }
                .tag(Tab.broadcast)

            NavigationStack { StaffAccountView() }
                .tabBarBackgroundAlwaysVisibleBeforeiOS18()
                .tabItem { Label("アカウント", systemImage: "person.crop.circle.fill") }
                .tag(Tab.account)
        }
        .onChangeCompat(of: router.openContactId) { _, id in
            if id != nil { tab = .talks }
        }
        .task {
            await PushService.shared.requestAuthorizationAndRegister()
        }
    }
}

private struct StaffAccountView: View {
    @EnvironmentObject var auth: AuthStore
    @State private var confirmingLogout = false

    var body: some View {
        List {
            Section {
                Text(auth.currentRole == "admin" ? "管理者としてログイン中" : "講師としてログイン中")
                    .foregroundStyle(.secondary)
            } footer: {
                Text("生徒・保護者から公式LINEにメッセージが届くと、このiPhoneに通知します。授業の記録や生徒の管理はWeb版を使ってください。")
            }
            Section {
                Button("ログアウト", role: .destructive) { confirmingLogout = true }
            }
        }
        .navigationTitle("アカウント")
        .confirmationDialog("ログアウトしますか？", isPresented: $confirmingLogout, titleVisibility: .visible) {
            Button("ログアウト", role: .destructive) { Task { await auth.logout() } }
        }
    }
}

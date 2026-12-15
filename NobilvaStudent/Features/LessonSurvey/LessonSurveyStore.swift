import Foundation

extension Notification.Name {
    /// 授業のアンケートのプッシュがタップされた。userInfo["surveyId"] に id。
    static let lessonSurveyPushOpened = Notification.Name("lessonSurveyPushOpened")
}

/// 答えられる授業のアンケートを持ち、1 件ずつ MainTabView のシートに出す。
///
/// 読み直すのは、メイン画面が出たとき・バックグラウンドから戻ったとき・
/// アンケートのプッシュをタップしたとき。「あとで」で閉じたものは、次に
/// アプリへ戻ってくるまで出さない。
@MainActor
final class LessonSurveyStore: ObservableObject {
    /// いまシートに出す 1 件。
    @Published private(set) var current: PendingLessonSurvey?

    private var queue: [PendingLessonSurvey] = []
    private var snoozed: Set<String> = []
    /// タップされたプッシュのアンケート。次の読み直しで先頭に出す。
    private var preferredId: String?
    private var api: APIClient?
    private var loading = false

    init() {
        NotificationCenter.default.addObserver(forName: .lessonSurveyPushOpened, object: nil, queue: .main) { [weak self] note in
            let id = note.userInfo?["surveyId"] as? String
            MainActor.assumeIsolated {
                guard let self else { return }
                if let id {
                    self.preferredId = id
                    self.snoozed.remove(id)
                }
                Task { await self.refresh() }
            }
        }
        NotificationCenter.default.addObserver(forName: .userDidSignOut, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.api = nil
                self?.queue = []
                self?.snoozed = []
                self?.preferredId = nil
                self?.current = nil
            }
        }
    }

    /// メイン画面が出たときに呼ぶ。
    func start(api: APIClient) async {
        self.api = api
        await refresh()
    }

    /// バックグラウンドから戻ってきたときに呼ぶ。「あとで」にしたものもまた出す。
    func appDidReturn() async {
        snoozed.removeAll()
        await refresh()
    }

    func refresh() async {
        guard let api, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            var list = try await LessonSurveyRepository(api: api).pending()
                .filter { !snoozed.contains($0.id) }
            if let preferredId, let i = list.firstIndex(where: { $0.id == preferredId }) {
                list.insert(list.remove(at: i), at: 0)
            }
            preferredId = nil
            // 出している最中のものは、答える前に入れ替えない
            if let current, let i = list.firstIndex(of: current) {
                list.insert(list.remove(at: i), at: 0)
            }
            queue = list
            current = list.first
        } catch {
            Log.ui.error("lesson surveys load failed: \(String(describing: error))")
        }
    }

    /// 「あとで」。この 1 件は次にアプリへ戻ってくるまで出さない。
    func later() {
        guard let current else { return }
        snoozed.insert(current.id)
        advance()
    }

    /// 答え終わった・もう答えられなかったとき。
    func finish() {
        advance()
    }

    private func advance() {
        if let current { queue.removeAll { $0.id == current.id } }
        current = queue.first
    }
}

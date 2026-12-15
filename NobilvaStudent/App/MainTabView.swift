import SwiftUI

/// メイン画面のタブ。生徒が日常的に使うのは「今日やること」「先生とのやり取り」と、
/// 授業や宿題で開く「教材」なので、今日 / チャット / 教材 / マイページの 4 つにする。
/// 計画一覧・学習記録・面談・設定はマイページ (と今日画面のリンク) から辿る。
struct MainTabView: View {
    @EnvironmentObject var auth: AuthStore
    @EnvironmentObject var chatUnread: ChatUnreadStore
    @EnvironmentObject var router: AppRouter
    @EnvironmentObject var timer: StudyTimer
    @EnvironmentObject var toast: ToastCenter
    @EnvironmentObject var tour: TourController
    @EnvironmentObject var lessonSurveys: LessonSurveyStore
    @Environment(\.scenePhase) private var scenePhase
    /// 一度バックグラウンドに入ったか。復帰は background → inactive → active と
    /// 段階を踏むので、直前の値ではなくこのフラグで「戻ってきた」を判定する。
    @State private var wentToBackground = false
    /// まだ開いていない共有教材の数。教材タブのバッジに出す。
    @State private var newMaterials = MaterialsRepository.cachedList()?.newCount ?? 0

    enum Tab: Hashable {
        case today, chat, materials, myPage
    }

    var body: some View {
        TabView(selection: $router.selectedTab) {
            TodayView()
                .tabBarBackgroundAlwaysVisibleBeforeiOS18()
                .tabItem { Label("今日", systemImage: "checklist") }
                .tag(Tab.today)

            ChatThreadListView()
                .tabBarBackgroundAlwaysVisibleBeforeiOS18()
                .tabItem { Label("チャット", systemImage: "bubble.left.and.bubble.right.fill") }
                .badge(chatUnread.totalUnread)
                .tag(Tab.chat)

            MaterialsTab()
                .tabBarBackgroundAlwaysVisibleBeforeiOS18()
                .tabItem { Label("教材", systemImage: "books.vertical.fill") }
                .badge(newMaterials)
                .tag(Tab.materials)

            MyPageView()
                .tabBarBackgroundAlwaysVisibleBeforeiOS18()
                .tabItem { Label("マイページ", systemImage: "person.crop.circle.fill") }
                .tag(Tab.myPage)
        }
        .onChangeCompat(of: router.selectedTab) { _, new in
            if new == .chat { Task { await chatUnread.refresh() } }
        }
        // 一覧を読み直したり、教材を開いて新着から外れたりしたらバッジを合わせる
        .onReceive(NotificationCenter.default.publisher(for: .materialsDidChange)) { _ in
            newMaterials = MaterialsRepository.cachedList()?.newCount ?? 0
        }
        .task { await refreshMaterials() }
        .task {
            chatUnread.start(api: auth.api)
            timer.attach(api: auth.api)
            // メイン画面が出た = ログイン済みでアプリを開いた。講師側で確認できるよう記録する。
            await AppOpenTracker.shared.record(api: auth.api)
        }
        .task { await lessonSurveys.start(api: auth.api) }
        // バックグラウンドから戻ってきたときも「開いた」として記録する。
        // (通知センターを下ろしただけの inactive → active は数えない)
        .onChangeCompat(of: scenePhase) { _, new in
            switch new {
            case .background:
                wentToBackground = true
            case .active where wentToBackground:
                wentToBackground = false
                guard auth.phase == .authenticated else { return }
                Task { await AppOpenTracker.shared.record(api: auth.api) }
                // 離れている間に先生が教材を共有したかもしれない
                Task { await refreshMaterials() }
                Task { await lessonSurveys.appDidReturn() }
            default:
                break
            }
        }
        .onDisappear { chatUnread.stop() }
        // 使い方ツアー。タブバーごと覆うので TabView の上に重ねる。
        .overlay { TourOverlay(tour: tour) }
        .onChangeCompat(of: tour.index) { _, _ in
            router.selectedTab = tour.current?.tab ?? .today
        }
        // 通知の許可はツアーが終わってから聞く (システムのダイアログで案内を遮らない)。
        .onChangeCompat(of: tour.isActive) { _, active in
            if !active, auth.phase == .authenticated { Task { await PushService.shared.requestAuthorizationAndRegister() } }
        }
        .task {
            tour.userId = auth.currentUser?.id
            #if DEBUG
            // 撮影モードではツアーも通知許可のダイアログも出さない。
            if ScreenshotMode.isEnabled { return }
            #endif
            guard !tour.hasCompleted else {
                await PushService.shared.requestAuthorizationAndRegister()
                return
            }
            // 初回ログイン後に一度だけ自動で開始。今日画面の読み込みを少し待つ。
            try? await Task.sleep(nanoseconds: 800_000_000)
            if !tour.isActive { tour.start() }
        }
        // タイマーで記録できたら、シートを閉じてトーストで知らせる (アラートで止めない)。
        .onChangeCompat(of: timer.lastRecord) { _, record in
            guard let record else { return }
            router.timerPresented = false
            // シートが閉じきってから出す (閉じるアニメーションの下に隠れないように)。
            Task {
                try? await Task.sleep(nanoseconds: 450_000_000)
                toast.show("\(record.label)の学習を記録しました")
            }
        }
        .sheet(isPresented: $router.timerPresented) {
            TimerView()
                .environmentObject(auth)
                .environmentObject(timer)
                .environmentObject(toast)
        }
        .sheet(item: $router.completing) { req in
            RecordOnCompleteSheet(item: req.item, onChoose: req.onChoose)
        }
        .sheet(item: $router.consulting) { req in
            TaskChatSheet(card: req.card, onSuccess: { holdForConsultation(req.item) })
                .environmentObject(auth)
        }
        .sheet(item: lessonSurveyBinding) { survey in
            LessonSurveySheet(survey: survey,
                              onLater: { lessonSurveys.later() },
                              onFinish: { lessonSurveys.finish() })
                .environmentObject(auth)
                .environmentObject(toast)
        }
    }

    /// 授業のアンケート。ほかのシートや使い方ツアーの最中は出さず、終わってから出す。
    /// 閉じるのはシートの「あとで」「送る」だけなので、set では何もしない。
    private var lessonSurveyBinding: Binding<PendingLessonSurvey?> {
        Binding(
            get: {
                let busy = router.timerPresented || router.completing != nil
                    || router.consulting != nil || tour.isActive
                return busy ? nil : lessonSurveys.current
            },
            set: { _ in }
        )
    }

    private func refreshMaterials() async {
        _ = try? await MaterialsRepository(api: auth.api).list()
    }

    /// 相談を送ったら、返事を待つ間その計画・タスクを「先生に相談中」(スキップ扱い) にして、
    /// 「まずはこれ」を次のやることに進める。先生は返事のあとで計画に戻す・期限を決め直すなどで対応する。
    /// 片付いたもの (とツアーの見本) は状態を変えない。
    private func holdForConsultation(_ item: StudyItem?) {
        guard let item, item.canSkip else {
            toast.show("先生に相談を送りました")
            return
        }
        toast.show("先生に相談を送りました。返事が来るまで、この\(item.kind == .task ? "タスク" : "計画")はいったん外しておきます",
                   systemImage: "bubble.left.fill", tint: Theme.accent, feel: .success)
        let held = StudyItem.Resolution.skipped(reason: SkipReason.consultedReason)
        NotificationCenter.default.post(name: .studyItemResolutionDidChange,
                                        object: StudyItemResolutionChange(itemId: item.id, resolution: held))
        Task {
            do {
                try await TodayRepository(api: auth.api).skip(item, reason: SkipReason.consultedReason)
                NotificationCenter.default.post(name: .studyDataDidChange, object: nil)
            } catch {
                NotificationCenter.default.post(name: .studyItemResolutionDidChange,
                                                object: StudyItemResolutionChange(itemId: item.id, resolution: item.resolution))
                // 相談自体は届いているので、外せなかったことだけ控えめに伝える。
                toast.showError("相談は送りましたが、\(item.kind == .task ? "タスク" : "計画")を外せませんでした")
            }
        }
    }
}

import SwiftUI

/// 先生から共有された教材の一覧。ふだんは「最近もらったもの」を探すので新着順を既定にし、
/// 前の単元を見返すときのために教科別にも切り替えられる。
struct MaterialListView: View {
    @EnvironmentObject var auth: AuthStore
    /// iPad: 右側に出している単元。iPhone では nil (NavigationLink で push する)。
    var selection: Binding<StudentMaterial?>? = nil

    enum Order: String, CaseIterable, Identifiable {
        case recent = "新着順"
        case subject = "教科別"
        var id: String { rawValue }
    }

    @State private var materials: [StudentMaterial] = MaterialsRepository.cachedList()?.materials ?? []
    @State private var order: Order = .recent
    @State private var isLoading = true
    @State private var loadFailed = false

    var body: some View {
        List {
            if !materials.isEmpty {
                Picker("並べ方", selection: $order) {
                    ForEach(Order.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                ForEach(groups, id: \.label) { g in
                    Section(g.label) {
                        ForEach(g.items) { row($0) }
                    }
                }
            } else if !isLoading && !loadFailed {
                ContentUnavailableView("まだ教材はありません", systemImage: "books.vertical",
                                       description: Text("先生が教材を共有すると、ここに届きます。"))
            }
        }
        .navigationTitle("教材")
        .task { await load() }
        .refreshable { await load() }
        .overlay {
            if isLoading && materials.isEmpty { LoadingStateView() }
            else if loadFailed && materials.isEmpty { RetryStateView { await load() } }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            materials = try await MaterialsRepository(api: auth.api).list().materials
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }

    private struct Group { let label: String; let items: [StudentMaterial] }

    private var groups: [Group] {
        switch order {
        case .recent: return byRecency
        case .subject: return bySubject
        }
    }

    /// 共有された日で「今日 / この1週間 / 〇月」にまとめる (Web の groupByRecency と同じ区切り)。
    private var byRecency: [Group] {
        let cal = JSTDate.calendar
        let now = Date()
        let today = cal.startOfDay(for: now)
        let weekAgo = cal.date(byAdding: .day, value: -6, to: today) ?? today
        let thisYear = cal.component(.year, from: now)
        var out: [Group] = []
        for m in materials {
            let date = JSTDate.parseTimestamp(m.sharedAt) ?? now
            let label: String
            if cal.isDate(date, inSameDayAs: now) {
                label = "今日"
            } else if date >= weekAgo {
                label = "この1週間"
            } else {
                let c = cal.dateComponents([.year, .month], from: date)
                label = c.year == thisYear ? "\(c.month ?? 0)月" : "\(c.year ?? 0)年\(c.month ?? 0)月"
            }
            if let last = out.last, last.label == label {
                out[out.count - 1] = Group(label: label, items: last.items + [m])
            } else {
                out.append(Group(label: label, items: [m]))
            }
        }
        return out
    }

    /// 教科ごと (件数の多い順)、教科の中は単元コード順。
    private var bySubject: [Group] {
        Dictionary(grouping: materials, by: \.subject)
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .map { Group(label: $0.key, items: $0.value.sorted { $0.code.localizedStandardCompare($1.code) == .orderedAscending }) }
    }

    @ViewBuilder
    private func row(_ m: StudentMaterial) -> some View {
        if let selection {
            let isSelected = selection.wrappedValue?.id == m.id
            Button {
                selection.wrappedValue = m
                markOpened(m.id)
            } label: {
                HStack {
                    rowLabel(m)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowBackground(isSelected ? Theme.accent.opacity(0.18) : Theme.secondaryBackground)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            NavigationLink {
                MaterialDetailView(material: m)
                    .environmentObject(auth)
                    .onDisappear { markOpened(m.id) }
            } label: {
                rowLabel(m)
            }
        }
    }

    private func rowLabel(_ m: StudentMaterial) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .fill(Theme.subjectColor(m.subject))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(m.title).font(.body)
                    if m.isNew {
                        Text("NEW")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(Color.accentColor))
                            .foregroundStyle(.white)
                    }
                }
                Text(m.answersPending ? "\(m.kindsSummary)（解答はあとで届きます）" : m.kindsSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    /// 開いたものは次の読み込みを待たずに NEW を外す。
    private func markOpened(_ id: String) {
        guard let i = materials.firstIndex(where: { $0.id == id }), materials[i].isNew else { return }
        let m = materials[i]
        materials[i] = StudentMaterial(
            id: m.id, code: m.code, title: m.title, subject: m.subject, level: m.level, grade: m.grade,
            isVertical: m.isVertical, addedAt: m.addedAt, contentUpdatedAt: m.contentUpdatedAt, kinds: m.kinds,
            sharedAt: m.sharedAt, answersReleased: m.answersReleased, isNew: false, answersPending: m.answersPending
        )
        MaterialsRepository.saveCache(MaterialsList(materials: materials, newCount: materials.filter(\.isNew).count))
    }
}

/// 「教材」タブ。iPhone は一覧から push、iPad は左に一覧・右に選んだ単元 (チャット・マイページと同じ形)。
/// push 先 (単元・PDF) でも計測バーを出すため、計測バーは外側に付ける。
struct MaterialsTab: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selection: StudentMaterial?

    var body: some View {
        Group {
            if sizeClass == .regular {
                TwoColumnLayout {
                    MaterialListView(selection: $selection)
                } detail: {
                    Group {
                        if let selection {
                            MaterialDetailView(material: selection)
                        } else {
                            ContentUnavailableView("教材を選んでください", systemImage: "books.vertical")
                        }
                    }
                    // 別の単元を選んだら右側を作り直す (前の単元の PDF を持ち越さない)
                    .id(selection?.id)
                }
            } else {
                NavigationStack { MaterialListView() }
            }
        }
        .timerAccessory()
    }
}

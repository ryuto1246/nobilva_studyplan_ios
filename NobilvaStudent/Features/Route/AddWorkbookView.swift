import PhotosUI
import SwiftUI
import UIKit

/// 問題集を足す。登録済みから選ぶ (目次はそのまま使える) / 目次の写真から作る / 手で入れる。
struct AddWorkbookView: View {
    @EnvironmentObject var auth: AuthStore
    @EnvironmentObject var toast: ToastCenter
    @Environment(\.dismiss) private var dismiss

    /// 足した問題集を開く
    let onAdded: (String) -> Void

    private enum Mode: Hashable { case catalog, photo, manual }

    @State private var mode: Mode = .catalog
    @State private var query = ""
    @State private var catalog: [CatalogWorkbook] = []
    @State private var searching = false
    @State private var adding: String?
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var reading = false
    @State private var notes: String?
    @State private var draft = WorkbookDraft()
    @State private var showEditor = false
    @State private var saving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if showEditor {
                    WorkbookDraftEditor(draft: $draft, notes: notes)
                } else {
                    chooser
                }
            }
            .navigationTitle(showEditor ? "目次を確かめる" : "問題集を足す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(showEditor ? "戻る" : "やめる") {
                        if showEditor { showEditor = false } else { dismiss() }
                    }
                }
                if showEditor {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("登録する") { Task { await create() } }
                            .disabled(!draft.isValid || saving)
                    }
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private var chooser: some View {
        List {
            Section {
                Picker("足し方", selection: $mode) {
                    Text("登録済みから").tag(Mode.catalog)
                    Text("写真から").tag(Mode.photo)
                    Text("手で入れる").tag(Mode.manual)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            switch mode {
            case .catalog: catalogSection
            case .photo: photoSection
            case .manual:
                Section {
                    Button {
                        draft = WorkbookDraft()
                        notes = nil
                        showEditor = true
                    } label: {
                        Label("目次を入れはじめる", systemImage: "square.and.pencil")
                    }
                } footer: {
                    Text("単元の名前と問題番号の範囲を入れます。次の行の始まりは、前の行の終わり + 1 が自動で入ります。")
                }
            }
        }
        .listStyle(.insetGrouped)
        .task { await search() }
        .onChangeCompat(of: query) { _, _ in Task { await search() } }
    }

    @ViewBuilder
    private var catalogSection: some View {
        Section {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("問題集の名前（例: 4STEP）", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if searching { ProgressView() }
            }
        } footer: {
            Text("ほかの生徒や先生が登録した問題集は、目次をそのまま使えます。○△× の記録は自分だけのものです。")
        }
        Section {
            if catalog.isEmpty, !searching {
                Text("見つかりませんでした。写真から、または手で登録できます。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(catalog) { wb in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(wb.title).font(.subheadline.weight(.semibold))
                        Text([wb.subject, wb.publisher, "\(wb.unitCount)単元", "\(wb.usedBy)人が使用中"]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if wb.added {
                        Text("追加済み").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    } else {
                        Button {
                            Task { await addExisting(wb) }
                        } label: {
                            if adding == wb.id { ProgressView() } else { Text("足す") }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(adding != nil)
                    }
                }
            }
        }
    }

    private var photoSection: some View {
        Section {
            PhotosPicker(selection: $photoItems, maxSelectionCount: 4, matching: .images) {
                Label(photoItems.isEmpty ? "目次の写真を選ぶ（4枚まで）" : "\(photoItems.count)枚 選びました",
                      systemImage: "photo.on.rectangle")
            }
            if !photoItems.isEmpty {
                Button {
                    Task { await readToc() }
                } label: {
                    HStack {
                        Label("目次を読み取る", systemImage: "text.viewfinder")
                        if reading { Spacer(); ProgressView() }
                    }
                }
                .disabled(reading)
            }
        } footer: {
            Text("AI が単元とページを読み取ります。問題番号の範囲は、読み取ったあとに手で入れます。")
        }
    }

    // MARK: - Actions

    private func search() async {
        searching = true
        defer { searching = false }
        let q = query
        try? await Task.sleep(nanoseconds: 250_000_000)
        guard q == query else { return }
        if let list = try? await RouteRepository(api: auth.api).catalog(query: q) { catalog = list }
    }

    private func addExisting(_ wb: CatalogWorkbook) async {
        adding = wb.id
        defer { adding = nil }
        do {
            let id = try await RouteRepository(api: auth.api).addExisting(wb.id)
            toast.show("\(wb.title) を足しました")
            dismiss()
            onAdded(id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func readToc() async {
        reading = true
        defer { reading = false }
        var images: [RouteRepository.TocImage] = []
        for item in photoItems {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let jpeg = image.downscaled(maxSide: 1600).jpegData(compressionQuality: 0.8) else { continue }
            images.append(.init(mediaType: "image/jpeg", data: jpeg.base64EncodedString()))
        }
        guard !images.isEmpty else {
            errorMessage = "写真を読み込めませんでした。"
            return
        }
        do {
            let toc = try await RouteRepository(api: auth.api).readToc(images: images, hint: nil)
            draft = WorkbookDraft(title: toc.title ?? "", subject: toc.subject ?? "数学",
                                  rows: toc.units.isEmpty ? [UnitInput(title: "")] : toc.units)
            notes = toc.notes
            showEditor = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func create() async {
        saving = true
        defer { saving = false }
        do {
            let id = try await RouteRepository(api: auth.api).create(
                title: draft.title.trimmingCharacters(in: .whitespaces),
                subject: draft.subject, publisher: draft.publisher.isEmpty ? nil : draft.publisher,
                units: draft.rows.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty })
            toast.show("\(draft.title) を登録しました")
            dismiss()
            onAdded(id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct WorkbookDraft {
    var title = ""
    var subject = "数学"
    var publisher = ""
    var rows: [UnitInput] = [UnitInput(title: "")]

    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && rows.contains { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

/// 目次の下書きを直す。問題番号の範囲は数字だけ入れればよく、次の行の始まりは前の行の終わり + 1 を入れる。
struct WorkbookDraftEditor: View {
    @Binding var draft: WorkbookDraft
    let notes: String?

    private static let subjects = ["数学", "英語", "国語", "理科", "社会", "その他"]

    var body: some View {
        Form {
            if let notes, !notes.isEmpty {
                Section { Label(notes, systemImage: "info.circle").font(.footnote) }
            }
            Section("問題集") {
                TextField("名前（例: 4STEP 数学II）", text: $draft.title)
                Picker("教科", selection: $draft.subject) {
                    ForEach(Self.subjects, id: \.self) { Text($0).tag($0) }
                }
                TextField("出版社（なくてもよい）", text: $draft.publisher)
            }
            ForEach(draft.rows.indices, id: \.self) { i in
                Section {
                    TextField("章（例: 第3章 図形と方程式）", text: Binding(
                        get: { draft.rows[i].chapter ?? "" },
                        set: { draft.rows[i].chapter = $0.isEmpty ? nil : $0 }))
                    TextField("単元（例: 円の方程式）", text: $draft.rows[i].title)
                    HStack {
                        Text("ページ").foregroundStyle(.secondary)
                        numberField("始め", value: $draft.rows[i].pageStart)
                        Text("〜")
                        numberField("終わり", value: $draft.rows[i].pageEnd)
                    }
                    HStack {
                        Text("問題番号").foregroundStyle(.secondary)
                        numberField("始め", value: $draft.rows[i].problemStart)
                        Text("〜")
                        numberField("終わり", value: Binding(
                            get: { draft.rows[i].problemEnd },
                            set: { v in
                                draft.rows[i].problemEnd = v
                                if let v, i + 1 < draft.rows.count, draft.rows[i + 1].problemStart == nil {
                                    draft.rows[i + 1].problemStart = v + 1
                                }
                            }))
                    }
                } header: {
                    HStack {
                        Text("\(i + 1)")
                        Spacer()
                        if draft.rows.count > 1 {
                            Button(role: .destructive) { draft.rows.remove(at: i) } label: {
                                Image(systemName: "trash")
                            }
                        }
                    }
                }
            }
            Section {
                Button {
                    let last = draft.rows.last
                    draft.rows.append(UnitInput(chapter: last?.chapter, title: "",
                                                pageStart: last?.pageEnd.map { $0 + 1 },
                                                problemStart: last?.problemEnd.map { $0 + 1 }))
                } label: {
                    Label("単元を足す", systemImage: "plus")
                }
            }
        }
    }

    private func numberField(_ placeholder: String, value: Binding<Int?>) -> some View {
        TextField(placeholder, text: Binding(
            get: { value.wrappedValue.map(String.init) ?? "" },
            set: { value.wrappedValue = Int($0.filter(\.isNumber)) }))
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 80)
    }
}

extension UIImage {
    /// 長辺を maxSide 以下に縮める (送る本文を小さくするため)。
    func downscaled(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return self }
        let scale = maxSide / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

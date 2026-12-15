import SwiftUI

/// 授業のあとのアンケート。選ぶだけで答えられるようにし、一言は任意。
/// 月 1 回の回だけ、先生への質問しやすさと続けたいかも聞く。
struct LessonSurveySheet: View {
    let survey: PendingLessonSurvey
    /// 「あとで」
    let onLater: () -> Void
    /// 送れた、またはもう答えられなかった
    let onFinish: () -> Void

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var toast: ToastCenter

    @State private var understanding: SurveyUnderstanding?
    @State private var comment = ""
    @State private var askEase: SurveyAskEase?
    @State private var continueIntent: SurveyContinueIntent?
    @State private var sending = false
    @State private var errorMessage: String?
    @FocusState private var commentFocused: Bool

    private static let commentMax = 300

    private var canSend: Bool {
        guard understanding != nil else { return false }
        return !survey.includeMonthly || (askEase != nil && continueIntent != nil)
    }

    private var lessonCaption: String {
        guard let teacher = survey.teacherName, !teacher.isEmpty else { return survey.lessonTitle }
        return "\(survey.lessonTitle)・\(teacher)先生"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(survey.question)
                            .font(.title2.bold())
                        Text(lessonCaption)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(spacing: 8) {
                        ForEach(SurveyUnderstanding.allCases) { option in
                            OptionRow(label: option.label, selected: understanding == option) {
                                understanding = option
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("わからなかったところがあれば書いてね")
                            .font(.subheadline.weight(.semibold))
                        TextField("なくても大丈夫", text: $comment, axis: .vertical)
                            .lineLimit(2...5)
                            .focused($commentFocused)
                            .padding(12)
                            .background(Color(UIColor.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
                            .onChangeCompat(of: comment) { _, new in
                                if new.count > Self.commentMax { comment = String(new.prefix(Self.commentMax)) }
                            }
                    }

                    if survey.includeMonthly {
                        VStack(alignment: .leading, spacing: 20) {
                            Text("月に1回の質問")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ChipQuestion(title: "この先生に質問しやすい？",
                                         options: SurveyAskEase.allCases,
                                         label: \.label,
                                         selection: $askEase)
                            ChipQuestion(title: "この授業を続けたい？",
                                         options: SurveyContinueIntent.allCases,
                                         label: \.label,
                                         selection: $continueIntent)
                        }
                    }

                    Label("答えは担当の先生には見えません", systemImage: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                PrimaryButton("送る", systemImage: "paperplane.fill", isLoading: sending) {
                    Task { await send() }
                }
                .disabled(!canSend)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("あとで") { onLater() }
                        .disabled(sending)
                }
            }
        }
        // 閉じるのは「あとで」か「送る」だけにして、どちらにしたかをはっきりさせる
        .interactiveDismissDisabled()
        .presentationDetents([.large])
    }

    private func send() async {
        guard let understanding, canSend else { return }
        commentFocused = false
        sending = true
        errorMessage = nil
        defer { sending = false }
        let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = LessonSurveyRepository.AnswerBody(
            understanding: understanding.rawValue,
            comment: trimmed.isEmpty ? nil : trimmed,
            ask_ease: survey.includeMonthly ? askEase?.rawValue : nil,
            continue_intent: survey.includeMonthly ? continueIntent?.rawValue : nil
        )
        do {
            try await LessonSurveyRepository(api: auth.api).answer(survey.id, body: body)
            Haptics.success()
            toast.show("答えを送りました。ありがとう！")
            onFinish()
        } catch let error as APIError {
            if case .server(status: 400, _, let message) = error, message.contains("もう答えられません") {
                // 次の授業が始まって締め切られた。もう出さない。
                toast.showError(message)
                onFinish()
                return
            }
            Haptics.error()
            errorMessage = error.errorDescription
        } catch {
            Haptics.error()
            errorMessage = "送れませんでした。もう一度お試しください。"
        }
    }
}

/// 縦に並べる大きめの選択肢 (今日の授業、わかった？)。
private struct OptionRow: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack {
                Text(label)
                    .font(.body.weight(.semibold))
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : Theme.tertiaryLabel)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(selected ? Theme.accent.opacity(0.12) : Color(UIColor.tertiarySystemFill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(selected ? Theme.accent : .clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 横に並べる 3 択 (月 1 回の質問)。
private struct ChipQuestion<Option: Identifiable & Hashable>: View {
    let title: String
    let options: [Option]
    let label: KeyPath<Option, String>
    @Binding var selection: Option?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                ForEach(options) { option in
                    Button {
                        Haptics.selection()
                        selection = option
                    } label: {
                        Text(option[keyPath: label])
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                    .tint(selection == option ? Theme.accent : .secondary)
                    .accessibilityAddTraits(selection == option ? .isSelected : [])
                }
            }
        }
    }
}

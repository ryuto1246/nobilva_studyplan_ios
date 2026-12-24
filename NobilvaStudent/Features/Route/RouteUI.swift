import SwiftUI

// ルートプランの画面で共通に使う部品。色は ○ = 緑 (成功) / △ = 黄 (注意) / × = 赤 (エラー) / まだ = 灰の枠。

extension AttemptResult {
    /// ○△× のボタンに添える短い説明
    var shortLabel: String {
        switch self {
        case .correct: return "自力で"
        case .unsure: return "解説で"
        case .wrong: return "解けず"
        }
    }

    var color: Color {
        switch self {
        case .correct: return .green
        case .unsure: return Color(red: 0.93, green: 0.62, blue: 0.0)
        case .wrong: return .red
        }
    }
}

/// 進み具合の帯。○ △ × の順に色を並べ、まだの分は灰色のまま残す。
struct RouteProgressBar: View {
    let progress: RouteProgress
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let total = max(progress.total, 1)
            let w = geo.size.width
            HStack(spacing: 0) {
                segment(AttemptResult.correct.color, Double(progress.correct) / Double(total) * w)
                segment(AttemptResult.unsure.color, Double(progress.unsure) / Double(total) * w)
                segment(AttemptResult.wrong.color, Double(progress.wrong) / Double(total) * w)
                Spacer(minLength: 0)
            }
            .frame(width: w, height: height)
            .background(Color(UIColor.systemFill))
            .clipShape(Capsule())
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("○ \(progress.correct)問、△ \(progress.unsure)問、× \(progress.wrong)問、まだ \(progress.untouched)問")
    }

    private func segment(_ color: Color, _ width: Double) -> some View {
        Rectangle().fill(color).frame(width: max(0, width))
    }
}

/// 「残り17問 / 20問」。残りが 0 なら「全問○」。
/// 「1周する」目標では「解いた 8問 / 20問」、残りが 0 なら「1周した」。
struct RemainingLabel: View {
    let progress: RouteProgress
    var kind: RouteGoalKind = .master

    var body: some View {
        if progress.total == 0 {
            Text("問題番号がまだ入っていません")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if progress.remaining == 0 {
            Label(kind == .lap ? "1周した" : "全問○", systemImage: "checkmark.seal.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AttemptResult.correct.color)
        } else if kind == .lap {
            (Text("解いた ").foregroundColor(.secondary)
             + Text("\(progress.done)").font(.subheadline.weight(.bold).monospacedDigit())
             + Text("問 / \(progress.total)問").foregroundColor(.secondary))
                .font(.caption)
        } else {
            (Text("残り ").foregroundColor(.secondary)
             + Text("\(progress.remaining)").font(.subheadline.weight(.bold).monospacedDigit())
             + Text("問 / \(progress.total)問").foregroundColor(.secondary))
                .font(.caption)
        }
    }
}

/// 3 回続けて × の数。
struct FlaggedBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Label("\(count)", systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.red)
                .accessibilityLabel("3回続けて× \(count)問")
        }
    }
}

/// 入れた予定 (「今日 503〜507」「12/26まで」)。
struct ScheduledChip: View {
    let task: ScheduledTask

    var body: some View {
        Text(task.label)
        .font(.caption.weight(.semibold).monospacedDigit())
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .foregroundStyle(task.isDone ? Color.secondary : Theme.accent)
        .background((task.isDone ? Color.secondary : Theme.accent).opacity(0.12), in: Capsule())
    }
}

/// 先の週の目標に添える「予想」。
struct ForecastTag: View {
    var body: some View {
        Text("予想")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(.secondary)
            .overlay(Capsule().strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 2])).foregroundStyle(.secondary))
    }
}

/// カードの背景。予想の週は破線で囲んで薄くする。
struct RouteCardBackground: ViewModifier {
    var forecast = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous)
                    .fill(forecast ? Theme.secondaryBackground.opacity(0.5) : Theme.secondaryBackground)
            )
            .overlay {
                if forecast {
                    RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [6, 4]))
                        .foregroundStyle(Theme.separator)
                }
            }
    }
}

extension View {
    func routeCard(forecast: Bool = false) -> some View { modifier(RouteCardBackground(forecast: forecast)) }
}

/// ルートプランの中で開く画面。
enum RouteDestination: Hashable {
    case plan
    /// start〜end: 予定の問題番号の範囲 (取り組むから開いたとき)。start だけなら入れ始める番号
    case workbook(id: String, unitId: String?, start: Int? = nil, end: Int? = nil)
}

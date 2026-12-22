import SwiftUI

/// チャットの並べ方 (生徒と先生のチャット、講師の公式LINEのトークで共通)。
/// インスタの DM やメッセンジャーと同じく、
/// - 同じ人が続けて送ったものは詰めて 1 つのまとまりにし、内側の角を小さくする
/// - 時刻はメッセージごとに出さず、日付が変わったときと間が空いたときだけ真ん中に出す
/// - 相手のアイコンはまとまりの一番下にだけ出す
enum MessengerLayout {
    /// これより間が空いたら別のまとまりにする。
    static let runGap: TimeInterval = 3 * 60
    /// これより間が空いたら、真ん中に時刻を出す。
    static let timeGap: TimeInterval = 15 * 60
    static let avatarSize: CGFloat = 28

    struct Entry {
        let isMine: Bool
        let date: Date
        /// お知らせなど、前後とまとめないもの。
        var standalone = false
    }

    struct Placement: Equatable {
        /// このメッセージの上に出す時刻 (「今日 17:22」「17:52」)。なければ出さない。
        let header: String?
        let isFirstInRun: Bool
        let isLastInRun: Bool
    }

    static func placements(_ entries: [Entry], now: Date = Date()) -> [Placement] {
        var headers: [String?] = []
        for (i, e) in entries.enumerated() {
            let time = JSTDate.time.string(from: e.date)
            if i == 0 || !JSTDate.calendar.isDate(entries[i - 1].date, inSameDayAs: e.date) {
                headers.append("\(JSTDate.dayHeader(e.date, now: now)) \(time)")
            } else if e.date.timeIntervalSince(entries[i - 1].date) > timeGap {
                headers.append(time)
            } else {
                headers.append(nil)
            }
        }
        func joins(_ a: Int, _ b: Int) -> Bool {
            let x = entries[a], y = entries[b]
            return !x.standalone && !y.standalone && x.isMine == y.isMine
                && headers[b] == nil && y.date.timeIntervalSince(x.date) <= runGap
        }
        return entries.indices.map { i in
            Placement(
                header: headers[i],
                isFirstInRun: i == 0 || !joins(i - 1, i),
                isLastInRun: i == entries.count - 1 || !joins(i, i + 1)
            )
        }
    }
}

/// 吹き出しの形。まとまりの内側 (前後に同じ人のメッセージが続く側) の角だけ小さくする。
struct MessengerBubbleShape: Shape {
    let isMine: Bool
    let isFirst: Bool
    let isLast: Bool
    var large: CGFloat = 20
    var small: CGFloat = 6

    func path(in rect: CGRect) -> Path {
        let tl = isMine ? large : (isFirst ? large : small)
        let bl = isMine ? large : (isLast ? large : small)
        let tr = isMine ? (isFirst ? large : small) : large
        let br = isMine ? (isLast ? large : small) : large
        let limit = min(rect.width, rect.height) / 2
        let (a, b, c, d) = (min(tl, limit), min(tr, limit), min(br, limit), min(bl, limit))
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + a, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - b, y: rect.minY))
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY + b), radius: b)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - c))
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX - c, y: rect.maxY), radius: c)
        p.addLine(to: CGPoint(x: rect.minX + d, y: rect.maxY))
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY - d), radius: d)
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + a))
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX + a, y: rect.minY), radius: a)
        p.closeSubpath()
        return p
    }
}

enum MessengerColors {
    /// 会話の背景。白 (ダークモードでは黒) にして、相手の灰色の吹き出しと見分けやすくする。
    static let background = Color(UIColor.systemBackground)
    static let theirs = Color(UIColor.systemGray6)
}

extension View {
    /// 文字の吹き出し。自分は accent 色、相手は薄い灰色。
    func messengerBubble(isMine: Bool, isFirst: Bool = true, isLast: Bool = true) -> some View {
        let shape = MessengerBubbleShape(isMine: isMine, isFirst: isFirst, isLast: isLast)
        return self
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(isMine ? Theme.accent : MessengerColors.theirs, in: shape)
            .foregroundStyle(isMine ? Color.white : Color.primary)
            .contentShape(shape)
    }
}

/// 1 行分。相手のメッセージは左にアイコンの場所を取り、まとまりの最後にだけアイコンを出す。
struct MessengerRow<Content: View, Avatar: View>: View {
    let isMine: Bool
    let placement: MessengerLayout.Placement
    /// 吹き出しの下に出す小さな文字 (「既読」「送信失敗」など)。
    var footnote: String? = nil
    var footnoteIsError = false
    @ViewBuilder let avatar: () -> Avatar
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            if let header = placement.header {
                Text(header)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 14)
                    .padding(.bottom, 6)
                    .accessibilityAddTraits(.isHeader)
            }
            HStack(alignment: .bottom, spacing: 8) {
                if isMine {
                    Spacer(minLength: 56)
                } else {
                    Group {
                        if placement.isLastInRun { avatar() } else { Color.clear }
                    }
                    .frame(width: MessengerLayout.avatarSize, height: MessengerLayout.avatarSize)
                }
                VStack(alignment: isMine ? .trailing : .leading, spacing: 3) {
                    content()
                    if let footnote {
                        Text(footnote)
                            .font(.caption2)
                            .foregroundStyle(footnoteIsError ? Color.red : .secondary)
                            .padding(.horizontal, 4)
                    }
                }
                if !isMine { Spacer(minLength: 56) }
            }
            .padding(.top, placement.isFirstInRun && placement.header == nil ? 10 : 2)
        }
        .frame(maxWidth: .infinity)
    }
}

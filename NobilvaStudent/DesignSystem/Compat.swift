import SwiftUI

// iOS 16 (古い iPad / iPhone 8・X) でも動かすための、iOS 17 以降の API の代替。
// iOS 17 以降では元の API をそのまま使い、見た目や動きを変えない。

extension View {
    /// `onChange(of:) { old, new in }` (iOS 17+) の代替。
    /// iOS 16 では body を評価した時点の値を capture して「変更前の値」として渡す。
    @ViewBuilder
    func onChangeCompat<V: Equatable>(of value: V, perform: @escaping (_ old: V, _ new: V) -> Void) -> some View {
        if #available(iOS 17.0, *) {
            onChange(of: value) { old, new in perform(old, new) }
        } else {
            onChange(of: value) { [value] new in perform(value, new) }
        }
    }

    /// `.scrollBounceBehavior(.basedOnSize)` (iOS 16.4+) の代替。それより前は常に弾む。
    @ViewBuilder
    func scrollBouncesOnlyWhenOverflowing() -> some View {
        if #available(iOS 16.4, *) {
            scrollBounceBehavior(.basedOnSize)
        } else {
            self
        }
    }

    /// `navigationDestination(item:)` (iOS 17+) の代替。
    func navigationDestination<Item: Hashable, Destination: View>(
        compatItem item: Binding<Item?>,
        @ViewBuilder destination: @escaping (Item) -> Destination
    ) -> some View {
        modifier(ItemNavigationDestination(item: item, destination: destination))
    }

    /// `.symbolEffect(.pulse, isActive:)` (iOS 17+) の代替。iOS 16 では効果なし。
    @ViewBuilder
    func pulseSymbolEffect(isActive: Bool) -> some View {
        if #available(iOS 17.0, *) {
            symbolEffect(.pulse, isActive: isActive)
        } else {
            self
        }
    }
}

private struct ItemNavigationDestination<Item: Hashable, Destination: View>: ViewModifier {
    @Binding var item: Item?
    let destination: (Item) -> Destination

    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.navigationDestination(item: $item, destination: destination)
        } else {
            content.navigationDestination(isPresented: Binding(
                get: { item != nil },
                set: { if !$0 { item = nil } }
            )) {
                // 戻る操作の途中で item が nil になっても落ちないようにする。
                if let item { destination(item) }
            }
        }
    }
}

/// `ContentUnavailableView(_:systemImage:description:)` (iOS 17+) の代替。
struct UnavailableView: View {
    let title: String
    let systemImage: String
    var description: Text? = nil

    init(_ title: String, systemImage: String, description: Text? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.description = description
    }

    var body: some View {
        if #available(iOS 17.0, *) {
            ContentUnavailableView(title, systemImage: systemImage, description: description)
        } else {
            VStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                if let description {
                    description
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension View {
    /// `.defaultScrollAnchor(.bottom)` (iOS 17+) の代替。iOS 16 では呼び出し側で初回に一番下へスクロールする。
    @ViewBuilder
    func defaultScrollAnchorBottom() -> some View {
        if #available(iOS 17.0, *) {
            defaultScrollAnchor(.bottom)
        } else {
            self
        }
    }
}

extension View {
    /// iPadOS 17 以前の下タブバーは、追従しているスクロールビューが末尾にあると背景が透明になる。
    /// 2 列表示 (マイページ・チャット) では右列の短い一覧が基準になり、左列の内容とタブが重なるため、
    /// 背景を常に出す。iOS 18 以降 (iPad は上部タブ、iOS 26 は Liquid Glass) の見た目は変えない。
    @ViewBuilder
    func tabBarBackgroundAlwaysVisibleBeforeiOS18() -> some View {
        if #available(iOS 18.0, *) {
            self
        } else {
            toolbarBackground(.visible, for: .tabBar)
        }
    }
}

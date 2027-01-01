import SwiftUI

private struct CategoryChipsContentWidthKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct CategoryChipsViewportWidthKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct CategoryChipsCell: View {
    let categories: [String]
    private let overflowOverride: Bool?
    private let trailingOverflowOverride: Bool?
    @State private var viewportWidth: CGFloat = 0
    @State private var contentWidth: CGFloat = 0
    @State private var isTrailingEndRevealed = false

    private let overflowInset: CGFloat = 20

    init(
        categories: [String],
        overflowOverride: Bool? = nil,
        trailingOverflowOverride: Bool? = nil
    ) {
        self.categories = categories
        self.overflowOverride = overflowOverride
        self.trailingOverflowOverride = trailingOverflowOverride
    }

    private var hasOverflow: Bool {
        if let overflowOverride {
            return overflowOverride
        }
        return viewportWidth > 0 && contentWidth > viewportWidth + 0.5
    }

    private var showsTrailingOverflow: Bool {
        if let trailingOverflowOverride {
            return trailingOverflowOverride
        }
        return hasOverflow && !isTrailingEndRevealed
    }

    static func trailingEndRevealed(
        contentOffsetX: CGFloat,
        viewportWidth: CGFloat,
        contentWidth: CGFloat
    ) -> Bool {
        guard viewportWidth > 0, contentWidth > 0 else { return false }
        return contentOffsetX + viewportWidth >= contentWidth - 0.5
    }

    var body: some View {
        Group {
            if categories.isEmpty {
                Text("—")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    StyleChipsView(styles: categories)
                        .fixedSize(horizontal: true, vertical: false)
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(
                                    key: CategoryChipsContentWidthKey.self,
                                    value: proxy.size.width
                                )
                            }
                        )
                        .padding(.trailing, hasOverflow ? overflowInset : 0)
                }
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    Self.trailingEndRevealed(
                        contentOffsetX: geometry.contentOffset.x,
                        viewportWidth: geometry.containerSize.width,
                        contentWidth: geometry.contentSize.width
                    )
                } action: { _, isRevealed in
                    isTrailingEndRevealed = isRevealed
                }
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: CategoryChipsViewportWidthKey.self,
                            value: proxy.size.width
                        )
                    }
                )
                .mask {
                    if hasOverflow {
                        HStack(spacing: 0) {
                            Color.black
                            LinearGradient(
                                colors: [.black, .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: overflowInset)
                        }
                    } else {
                        Color.black
                    }
                }
                .overlay(alignment: .trailing) {
                    if showsTrailingOverflow {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                            .padding(.trailing, 2)
                            .frame(maxHeight: .infinity, alignment: .center)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .accessibilityIdentifier("categoryOverflowChevron")
                    }
                }
            }
        }
        .onPreferenceChange(CategoryChipsContentWidthKey.self) { width in
            contentWidth = width
        }
        .onPreferenceChange(CategoryChipsViewportWidthKey.self) { width in
            viewportWidth = width
        }
    }
}

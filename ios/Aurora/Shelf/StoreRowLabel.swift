import SwiftUI

/// One store in a list of stores ("Get a copy", "Pick how to give it"): its letters, what it
/// sells and a note, and the arrow that says it opens the store's site. The same row as the
/// website's StoreRow (src/components/store-row.tsx).
struct StoreRowLabel<Badge: View>: View {
    let monogram: String
    let name: Text
    let detail: String
    @ViewBuilder var badge: Badge
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let ax = typeSize.isAccessibilitySize
        HStack(alignment: ax ? .top : .center, spacing: 12) {
            Text(monogram)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.ink)
                .rowTile()
            VStack(alignment: .leading, spacing: 2) {
                name
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.inkMuted)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                // At accessibility sizes the tag goes under the words, which get the width.
                if ax { badge.padding(.top, 4) }
            }
            Spacer(minLength: 4)
            if !ax { badge }
            Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkFaint)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

extension View {
    /// The small square at the start of a row: a store's letters, or a symbol.
    func rowTile() -> some View {
        dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: 36, height: 36)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surfaceSunken))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line))
    }
}

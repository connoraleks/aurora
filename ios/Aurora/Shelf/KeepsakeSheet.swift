import SwiftUI

/// A keepsake up close, from a tap on it in a bookcase: its name, the stamp it came with and
/// what earning it takes. Moving it and putting it away are in its menu (KeepsakeMenu.swift).
/// The sheet is a card, with your accent as a soft light behind the keepsake.
/// Matches the website's KeepsakeCard (src/components/keepsake-card.tsx).
struct KeepsakeSheet: View {
    let keepsake: Keepsake
    let style: ShelfLook.Style

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    // In the middle of the sheet: a folded Duo has no bar above it to hold it off the
                    // edge, and as much room is left free on the left as its side column takes.
                    header.padding(.horizontal, 20).padding(.vertical, 12)
                        .frame(minHeight: proxy.size.height)
                        .padding(.leading, max(0, proxy.safeAreaInsets.trailing - proxy.safeAreaInsets.leading))
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(fill.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing, onCard: true)
            .onCard()
        }
        .sheetClose("Done")
    }

    /// The color of your cards, solid: over a color you picked, cards themselves are see-through.
    private var fill: Color {
        let store = AppThemeStore.shared
        return (store.side == nil ? store.card : nil) ?? Theme.surfaceRaised
    }

    private var header: some View {
        VStack(spacing: 6) {
            ShelfSample(style: style) {
                // The drawing stands on the bottom of its 72 by 108 box; only its own height
                // takes room, so the picture sits just under the bar.
                KeepsakeView(keepsake: keepsake, decorative: true).frame(width: 72, height: 108)
                    .frame(height: 72 * keepsake.height, alignment: .bottom)
            }
            .frame(width: 140)
            .background { glow }
            .padding(.bottom, 4)
            Text(keepsake.name).font(Theme.display(26)).foregroundStyle(Theme.ink)
            Text("A keepsake from the \(Text(keepsake.stampName).fontWeight(.semibold).foregroundStyle(Theme.accent)) stamp")
                .font(.subheadline).foregroundStyle(Theme.ink)
            Text("Earned by: \(keepsake.goal.lowercased())")
                .font(.subheadline).foregroundStyle(Theme.inkMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    /// Your accent behind the keepsake, wider than its bit of shelf and nearly gone by the words
    /// (`.keepsake-glow` in globals.css).
    private var glow: some View {
        EllipticalGradient(stops: Self.light.map { .init(color: Theme.accent.opacity($0.0), location: $0.1) },
                           center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
            .frame(width: 320, height: 190)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private static let light: [(Double, Double)] = [(0.28, 0), (0.19, 0.3), (0.08, 0.6), (0.02, 0.85), (0, 1)]
}

import SwiftUI

/// A keepsake up close, from a tap on it in a bookcase: its name, the stamp it came with and
/// what earning it takes. Moving it and putting it away are in its menu (KeepsakeMenu.swift).
/// Matches the website's KeepsakeCard (src/components/keepsake-card.tsx).
struct KeepsakeSheet: View {
    let keepsake: Keepsake
    let style: ShelfLook.Style
    var back: ShelfLook.Back = .plain

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    // In the middle of the sheet: a folded Duo has no bar above it to hold it off the edge.
                    header.padding(.horizontal, 20).padding(.vertical, 12)
                        .frame(minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
        }
        .sheetClose("Done")
    }

    private var header: some View {
        VStack(spacing: 6) {
            ShelfSample(style: style, back: back) {
                // The drawing stands on the bottom of its 72 by 108 box; only its own height
                // takes room, so the picture sits just under the bar.
                KeepsakeView(keepsake: keepsake, decorative: true).frame(width: 72, height: 108)
                    .frame(height: 72 * keepsake.height, alignment: .bottom)
            }
            .frame(width: 140)
            .padding(.bottom, 4)
            Text(keepsake.name).font(Theme.display(26)).foregroundStyle(Theme.ink)
            Text("A keepsake from the \(keepsake.stampName) stamp")
                .font(.subheadline).foregroundStyle(Theme.ink)
            Text("Earned by: \(keepsake.goal.lowercased())")
                .font(.subheadline).foregroundStyle(Theme.inkMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

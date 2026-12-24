import SwiftUI

/// A page while it loads: its cards, empty, with soft bars where the words will be, so the page
/// has its shape before it has its words (the website's loading page does the same,
/// src/app/(app)/loading.tsx). For a whole page that is waiting; a button or a row that is
/// busy keeps its small spinner.
///
/// `heights` are the cards the page will show, top to bottom.
struct LoadingPanels: View {
    var heights: [CGFloat] = [160, 112, 112]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    var body: some View {
        VStack(spacing: 16) {
            ForEach(Array(heights.enumerated()), id: \.offset) { _, height in
                VStack(alignment: .leading, spacing: 12) {
                    bar.frame(width: 110, height: 12)
                    bar.frame(height: 18)
                    bar.frame(height: 18).padding(.trailing, 60)
                }
                .opacity(dimmed ? 0.55 : 1)
                // The card's own padding is 20 on each side.
                .frame(maxWidth: .infinity, minHeight: max(height - 40, 0), alignment: .topLeading)
                .glassPanel()
            }
        }
        .animation(reduceMotion ? nil : Motion.pulse, value: dimmed)
        .onAppear { dimmed = !reduceMotion }
        .accessibilityElement()
        .accessibilityLabel("Loading")
    }

    private var bar: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.lineStrong)
    }
}

#Preview {
    ScrollView { LoadingPanels().padding(20) }.ambientBackground()
}

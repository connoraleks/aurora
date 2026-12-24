import SwiftUI

/// A page while it loads: soft blocks where its cards will be, as the website's loading page
/// shows (src/app/(app)/loading.tsx), so the page has its shape before it has its words. For a
/// whole page that is waiting; a button or a row that is busy keeps its small spinner.
///
/// `heights` are the cards the page will show, top to bottom.
struct LoadingPanels: View {
    var heights: [CGFloat] = [160, 112, 112]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    var body: some View {
        VStack(spacing: 16) {
            ForEach(Array(heights.enumerated()), id: \.offset) { _, height in
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Theme.surfaceSunken)
                    .frame(height: height)
            }
        }
        .frame(maxWidth: .infinity)
        .opacity(dimmed ? 0.5 : 1)
        .animation(reduceMotion ? nil : Motion.pulse, value: dimmed)
        .onAppear { dimmed = !reduceMotion }
        .accessibilityElement()
        .accessibilityLabel("Loading")
    }
}

#Preview {
    ScrollView { LoadingPanels().padding(20) }.ambientBackground()
}

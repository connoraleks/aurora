import SwiftUI

/// Asks once whether to keep your ebooks and comics in your iCloud. Settings has the same switch.
struct CloudLibraryCard: View {
    private let cloud = CloudLibrary.shared

    init() {}

    var body: some View {
        if cloud.asks {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "icloud")
                        .font(.title3)
                        .foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Keep your books in your iCloud?")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text(CloudLibrary.pitch)
                            .font(.footnote)
                            .foregroundStyle(Theme.inkMuted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { choices }
                    VStack(alignment: .leading, spacing: 8) { choices }
                }
            }
            .glassPanel()
        }
    }

    @ViewBuilder
    private var choices: some View {
        Button("Keep in iCloud") { Motion.run { cloud.choose(true) } }
            .buttonStyle(.pill)
        Button("Not now") { Motion.run { cloud.choose(false) } }
            .buttonStyle(.pillSecondary)
            .accessibilityHint("You can turn it on in Settings later")
    }
}

extension CloudLibrary {
    static let pitch = "Your ebooks and comics will be on every iPhone and iPad you use, in the Book Worms folder in iCloud Drive. Only you can see them, and they count toward your iCloud storage. Change this any time in Settings."
}

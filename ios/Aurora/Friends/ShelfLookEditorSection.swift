import SwiftUI

/// "Bookcase look" in Customize your page: the boards your books stand on and the keepsakes
/// set out among them. The website's section has the same choices in the same order
/// (src/app/(app)/profile/customize/shelf-look-editor.tsx).
struct ShelfLookEditorSection: View {
    @Binding var look: ShelfLook
    /// The keepsakes your stamps came with.
    let earned: [Keepsake]
    /// False where the screen's own title already says "Bookcase look" (a step of Customize your page).
    var showsTitle = true
    /// False until the shelf back migration is live: the choice is left out.
    var backReady = true
    /// False until the shelf edge migration is live: the choice is left out.
    var edgeReady = true
    /// Why the last tap did nothing (a keepsake not earned yet, or six already out).
    @State private var note: String?

    private static let hint = "The boards your books stand on, their front edge, what's behind them, and small keepsakes set out among them. They show on your profile and in your own Library. Each keepsake comes with a stamp."
    private static let how = "Tap a keepsake to set it out, and again to put it away. Each finds a shelf of its own at the end of a section; tap one on your bookcase to see it up close or move it to another shelf."

    var body: some View {
        Section {
            preview
            ShelfStyleChoices(look: $look)
            if edgeReady, look.shelf != .plain { ShelfEdgeChoices(look: $look) }
            if backReady, look.shelf != .plain { ShelfBackChoices(look: $look) }
            keepsakes
        } header: {
            if showsTitle { Text("Bookcase look") }
        } footer: {
            Text(Self.hint)
        }
    }

    /// A run of shelf with what you've set out standing on it.
    private var preview: some View {
        ShelfSample(style: look.shelf, back: backReady ? look.back : .plain, label: ShelfLabel.sample(look), labelAlignment: .leading) {
            ShelfSpines()
            ForEach(look.keepsakes) { keepsake in
                KeepsakeView(keepsake: keepsake).frame(width: 34, height: 51)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 64, alignment: .bottom)
        .padding(.horizontal, 6)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }

    private var keepsakes: some View {
        ChoiceGroup(title: "Keepsakes", detail: "\(look.keepsakes.count) of \(ShelfLook.maxKeepsakes) set out") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 2), spacing: 8) {
                ForEach(Keepsake.allCases) { keepsake in
                    let has = earned.contains(keepsake)
                    let at = look.keepsakes.firstIndex(of: keepsake)
                    OutlinedChoice(label: label(keepsake, has: has, at: at), selected: at != nil, action: { toggle(keepsake) }) {
                        VStack(spacing: 2) {
                            KeepsakeView(keepsake: keepsake, decorative: true)
                                .frame(width: 44, height: 66)
                                .saturation(has ? 1 : 0)
                                .opacity(has ? 1 : 0.35)
                            Text(keepsake.name).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                            Text(has ? "\(keepsake.stampName) stamp" : "Not yet: \(keepsake.goal.lowercased())")
                                .font(.caption).foregroundStyle(Theme.inkMuted)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .topTrailing) {
                            if let at {
                                Text("\(at + 1)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.baseBg)
                                    .frame(width: 20, height: 20)
                                    .background(Circle().fill(Theme.ink))
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
            Text(note ?? Self.how)
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// What VoiceOver says for a keepsake's button.
    private func label(_ keepsake: Keepsake, has: Bool, at: Int?) -> String {
        var parts = [keepsake.name, has ? "\(keepsake.stampName) stamp" : "Not yet: \(keepsake.goal.lowercased())"]
        if let at { parts.append("Number \(at + 1) on the shelf") }
        return parts.joined(separator: ", ")
    }

    private func toggle(_ keepsake: Keepsake) {
        switch look.toggling(keepsake, on: !look.keepsakes.contains(keepsake), earned: earned) {
        case .success(let next):
            note = nil
            look = next
        case .failure(let why):
            note = why.message
            UIAccessibility.post(notification: .announcement, argument: why.message)
        }
    }
}

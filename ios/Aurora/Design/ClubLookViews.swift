import SwiftUI

/// A club's emblem, or nothing when the club has none. Decorative when the club's name sits
/// right beside it. The website's is `ClubEmblem` (src/components/club-look.tsx).
struct ClubEmblemView: View {
    let look: ClubLook
    var clubName: String? = nil
    var size: CGFloat = 56
    var decorative = false

    var body: some View {
        if let emblem = look.emblem {
            BookplateView(plate: emblem, decorative: decorative, label: ClubLook.emblemLabel(emblem, clubName: clubName))
                .frame(width: size, height: size)
        }
    }
}

/// A club's motto, printed like a label: the plate's paper with the club's ink on it, so the
/// color reads the same on Night and Paper. Nothing when the club has none.
struct ClubMottoView: View {
    let look: ClubLook

    var body: some View {
        if !look.motto.isEmpty {
            Text(look.motto)
                .font(Theme.display(15, weight: .medium, design: .serif))
                .italic()
                .foregroundStyle(Color(UIColor(hex: look.ink.hex)))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .background(Color(UIColor(hex: Bookplate.paperHex)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityLabel("Motto: \(look.motto)")
        }
    }
}

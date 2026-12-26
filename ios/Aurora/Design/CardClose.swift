import SwiftUI

/// The ✕ in a card's top corner. The mark itself ends exactly on the card's content edge,
/// under or over whatever else ends there (a button, a row's chevron), while its 44pt tap
/// area reaches into the card's padding. Hand-placed ones each sat a few points off.
///
/// Put it last in the header row, beside the title: `HStack(alignment: .firstTextBaseline)`.
struct CardCloseButton: View {
    /// What it does, for VoiceOver ("Not now", "Hide invite card").
    let label: String
    let action: () -> Void

    var body: some View { CardCornerButton(symbol: "xmark", label: label, action: action) }
}

/// A mark in a card's top right corner that does one thing to the card: close it, share it.
/// Placed as `CardCloseButton` says.
struct CardCornerButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.inkFaint)
                // 12pt of tap area past the mark on the outer side and above and below it,
                // more on the inner side. The negative padding gives that room back to the row.
                .padding(.trailing, 12)
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, -12)
        .padding(.vertical, -14)
        .accessibilityLabel(label)
    }
}

/// The choices at the foot of a card that asks something, on a grid: two equal columns, the
/// buttons in the first row and the quieter ways out under them, each centered under the
/// button above it. With large text it's one column, so no label is cut.
///
/// Every edge is then shared with something: the columns end where the card's text starts and
/// where its ✕ or title ends. (Home's "Listening to …?" card had a pill, a link and a second
/// link in a loose row, and "Don't show again" lined up with nothing.)
struct CardChoices: View {
    struct Choice: Identifiable {
        let title: String
        let action: () -> Void
        var id: String { title }
    }

    /// The main choice, filled; the other button; and the ways out.
    let primary: Choice
    let secondary: Choice
    let dismissals: (Choice, Choice)
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Past this the buttons stop growing, so a wide card doesn't get two foot-long pills.
    static let maxWidth: CGFloat = 440

    var body: some View {
        Group {
            if typeSize >= .xxLarge {
                VStack(spacing: 8) {
                    pill(primary, filled: true)
                    pill(secondary, filled: false)
                    quiet(dismissals.0)
                    quiet(dismissals.1)
                }
            } else {
                // Two rows that split the width the same way, so the columns match.
                VStack(spacing: 2) {
                    HStack(spacing: 10) { pill(primary, filled: true); pill(secondary, filled: false) }
                    HStack(spacing: 10) { quiet(dismissals.0); quiet(dismissals.1) }
                }
            }
        }
        .frame(maxWidth: Self.maxWidth)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pill(_ choice: Choice, filled: Bool) -> some View {
        Button(action: choice.action) {
            Text(choice.title)
                .font(.footnote.weight(.semibold))
                .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 36)
                .foregroundStyle(filled ? AnyShapeStyle(.pagePrimaryInk) : AnyShapeStyle(Theme.ink))
                .background(Capsule().fill(filled ? AnyShapeStyle(.pagePrimary) : AnyShapeStyle(Theme.surface)))
                .overlay { if !filled { Capsule().stroke(Theme.line) } }
                .modifier(OnCardWhen(filled: !filled))
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func quiet(_ choice: Choice) -> some View {
        Button(action: choice.action) {
            Text(choice.title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.inkMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A label whose icon sits in a column of one width, so the text of labels stacked outside a
/// list starts on one line whatever the icon's shape (a pin is narrower than a book). Inside a
/// Form or List the system already does this.
struct IconColumnLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        IconColumnLabel(configuration: configuration)
    }

    private struct IconColumnLabel: View {
        let configuration: LabelStyleConfiguration
        @ScaledMetric(relativeTo: .body) private var column: CGFloat = 22

        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                configuration.icon.frame(width: column)
                configuration.title
            }
        }
    }
}

extension LabelStyle where Self == IconColumnLabelStyle {
    static var iconColumn: IconColumnLabelStyle { IconColumnLabelStyle() }
}

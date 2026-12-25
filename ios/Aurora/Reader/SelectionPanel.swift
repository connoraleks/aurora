import SwiftUI

/// What a selection offers when one of the reader's clubs is on this book: an emoji to leave on
/// the words in one tap, a comment, and what the system's menu had. It floats by the words.
struct SelectionPanel: View {
    enum Choice {
        case react(String)
        case comment
        /// Nil is the color used last.
        case highlight(HighlightColour?)
        case quote, copy, lookUp, shareText, sharePicture
    }

    let isDarkPage: Bool
    /// The picture is drawn by the website, so it's only offered when signed in.
    let canSharePicture: Bool
    let act: (Choice) -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(PassageReaction.panel) { reaction in
                    Button { act(.react(reaction.kind)) } label: {
                        Text(reaction.emoji)
                            .font(.system(size: 28))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("React: \(reaction.label)")
                }
                ReactionPlus(onReact: { kind, _ in act(.react(kind)) }) {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.surfaceSunken))
                        .contentShape(Circle())
                }
                .frame(maxWidth: .infinity)
            }
            Divider().overlay(Theme.line)
            HStack(spacing: 0) {
                Button { act(.comment) } label: {
                    Label("Comment", systemImage: "bubble.left")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accentInk)
                        .padding(.horizontal, 15)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Theme.accent))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                word("Highlight", .highlight(nil))
                Spacer(minLength: 0)
                word("Quote", .quote)
                    .accessibilityHint("Saves the words to your quotes")
                Spacer(minLength: 0)
                word("Copy", .copy)
                Spacer(minLength: 0)
                more
            }
            .lineLimit(1)
        }
        .foregroundStyle(Theme.ink)
        .padding(8)
        .readerGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .onReaderPage(isDark: isDarkPage)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Selected text")
    }

    private func word(_ title: String, _ choice: Choice) -> some View {
        Button { act(choice) } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 6)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var more: some View {
        Menu {
            Button("Look Up", systemImage: "character.book.closed") { act(.lookUp) }
            Menu("Highlight color", systemImage: "paintpalette") {
                ForEach(HighlightColour.allCases) { colour in
                    Button { act(.highlight(colour)) } label: {
                        Label { Text(colour.label) } icon: {
                            Image(uiImage: UIImage(systemName: "circle.fill")?.withTintColor(colour.swatch, renderingMode: .alwaysOriginal) ?? UIImage())
                        }
                    }
                }
            }
            Button(canSharePicture ? "Share Text" : "Share", systemImage: "square.and.arrow.up") { act(.shareText) }
            if canSharePicture { Button("Share as Picture", systemImage: "photo") { act(.sharePicture) } }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More")
    }
}

/// Where the panel floats: just under the words, over them where there's no room below, and at
/// the foot of the page when they fill it.
enum SelectionPanelPlace {
    static let width: CGFloat = 376
    static let margin: CGFloat = 10
    /// Clear of the handle at the selection's end.
    static let gap: CGFloat = 16

    static func frame(size: CGSize, selection: CGRect, in bounds: CGRect, insets: UIEdgeInsets) -> CGRect {
        let top = bounds.minY + max(margin, insets.top)
        let bottom = bounds.maxY - max(margin, insets.bottom)
        let left = bounds.minX + margin
        let right = max(left, bounds.maxX - margin - size.width)
        let x = min(max(selection.midX - size.width / 2, left), right)
        let y: CGFloat
        if selection.maxY + gap + size.height <= bottom {
            y = selection.maxY + gap
        } else if selection.minY - gap - size.height >= top {
            y = selection.minY - gap - size.height
        } else {
            y = bottom - size.height
        }
        return CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }
}

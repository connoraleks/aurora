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

    /// One word: Look Up takes Quote's place in the row, and Quote goes under More.
    let isWord: Bool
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
                if isWord {
                    word("Look Up", .lookUp)
                } else {
                    word("Quote", .quote)
                        .accessibilityHint("Saves the words to your quotes")
                }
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
            if isWord {
                Button("Save Quote", systemImage: "quote.opening") { act(.quote) }
            } else {
                Button("Look Up", systemImage: "character.book.closed") { act(.lookUp) }
            }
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
/// the foot of the page when they fill it. A single word is usually the start of a sentence, so
/// there it's the other way around: over the word, clear of the lines to drag on to.
enum SelectionPanelPlace {
    static let width: CGFloat = 376
    static let margin: CGFloat = 10
    /// Clear of the handles at the selection's ends, with the room a finger needs to take hold.
    static let gap: CGFloat = 24

    /// `camera` is the corner the folded Duo's camera takes (`DuoFrontCamera`), in the same
    /// coordinates: a panel level with it slides sideways until it's clear.
    static func frame(
        size: CGSize, selection: CGRect, isWord: Bool = false, in bounds: CGRect, insets: UIEdgeInsets, camera: CGRect? = nil
    ) -> CGRect {
        let top = bounds.minY + max(margin, insets.top)
        let bottom = bounds.maxY - max(margin, insets.bottom)
        let left = bounds.minX + margin
        let right = max(left, bounds.maxX - margin - size.width)
        let x = min(max(selection.midX - size.width / 2, left), right)
        let under = selection.maxY + gap, over = selection.minY - gap - size.height
        let fitsUnder = under + size.height <= bottom, fitsOver = over >= top
        let y = fitsUnder && !(isWord && fitsOver) ? under : fitsOver ? over : bottom - size.height
        let frame = CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
        guard let camera, frame.intersects(camera.insetBy(dx: -DuoFrontCamera.gap, dy: -DuoFrontCamera.gap)) else { return frame }
        let clear = camera.midX > bounds.midX ? camera.minX - DuoFrontCamera.gap - size.width : camera.maxX + DuoFrontCamera.gap
        return CGRect(origin: CGPoint(x: min(max(clear, left), right).rounded(), y: frame.minY), size: size)
    }
}

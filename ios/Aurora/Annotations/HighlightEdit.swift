import Foundation
import ReaderKit

/// Highlight as a toggle: whether the selected words are all highlighted already, and what
/// taking the highlight off them does to the highlights they are in. Ranges are canonical, in
/// one chapter; `text` is that chapter's text (nil: not at hand, so spaces and punctuation
/// can't be told from words).
enum HighlightEdit {
    /// What has to change in the store, saved in one go.
    struct Change: Equatable {
        var changed: [Annotation] = []
        var removed: [Annotation] = []
        var added: [Annotation] = []

        /// Taking these off deletes something the reader wrote.
        var losesNote: Bool { removed.contains { $0.note?.isEmpty == false } }
    }

    static func range(of highlight: Annotation) -> NSRange {
        NSRange(location: highlight.position.offset, length: highlight.length)
    }

    /// Whether every word of `range` is highlighted. The spaces and punctuation between two
    /// highlights, or at the ends, don't make it a mix.
    static func covers(_ range: NSRange, with highlights: [NSRange], in text: NSString?) -> Bool {
        guard highlights.contains(where: { NSIntersectionRange($0, range).length > 0 }) else { return false }
        return highlights
            .reduce([range]) { left, highlight in left.flatMap { pieces(of: $0, without: highlight) } }
            .allSatisfy { !hasWords($0, in: text) }
    }

    /// Takes the highlight off `range`: a highlight inside it goes, one that runs on past it
    /// keeps the rest. A highlight cut in two keeps its note on the first part.
    static func clear(_ range: NSRange, from highlights: [Annotation], in text: NSString?) -> Change {
        var change = Change()
        for highlight in highlights where NSIntersectionRange(self.range(of: highlight), range).length > 0 {
            let left = pieces(of: self.range(of: highlight), without: range)
                .map { tidied($0, cutBy: range, in: text) }
                .filter { hasWords($0, in: text) }
            guard let first = left.first else {
                change.removed.append(highlight)
                continue
            }
            change.changed.append(moved(highlight, to: first, in: text))
            for piece in left.dropFirst() {
                var other = moved(highlight, to: piece, in: text)
                other.id = UUID()
                other.note = nil
                change.added.append(other)
            }
        }
        return change
    }

    /// Gives a highlight new ends (its handles were dragged). Highlights it now runs into become
    /// part of it; it keeps its own color, and everyone's notes.
    static func resize(_ highlight: Annotation, to range: NSRange, words: String, among others: [Annotation], in text: NSString?) -> Change {
        let met = others.filter { $0.id != highlight.id && NSIntersectionRange(self.range(of: $0), range).length > 0 }
        var mark = highlight
        mark.position.offset = range.location
        mark.length = range.length
        mark.excerpt = words
        if !met.isEmpty {
            mark = moved(mark, to: met.reduce(range) { NSUnionRange($0, self.range(of: $1)) }, in: text)
            mark.note = note(joining: [mark] + met)
        }
        return Change(changed: [mark], removed: met)
    }

    /// The notes of highlights that become one, in reading order.
    static func note(joining highlights: [Annotation]) -> String? {
        let notes = highlights
            .sorted { $0.position.offset < $1.position.offset }
            .compactMap(\.note)
            .filter { !$0.isEmpty }
        return notes.isEmpty ? nil : notes.joined(separator: "\n\n")
    }

    // MARK: - Ranges

    /// What is left of `range` once `cut` is out of it: nothing, one stretch or two.
    private static func pieces(of range: NSRange, without cut: NSRange) -> [NSRange] {
        guard NSIntersectionRange(range, cut).length > 0 else { return [range] }
        return [
            NSRange(location: range.location, length: max(0, cut.location - range.location)),
            NSRange(location: NSMaxRange(cut), length: max(0, NSMaxRange(range) - NSMaxRange(cut))),
        ].filter { $0.length > 0 }
    }

    /// The piece without the space beside the cut, or the punctuation that belonged to the words
    /// taken out: a comma after them, a quotation mark before them.
    private static func tidied(_ piece: NSRange, cutBy cut: NSRange, in text: NSString?) -> NSRange {
        guard let text, NSMaxRange(piece) <= text.length else { return piece }
        var start = piece.location, end = NSMaxRange(piece)
        if start == NSMaxRange(cut) {
            while start < end, isOne(start, in: closing, of: text) { start += 1 }
        } else {
            while end > start, isOne(end - 1, in: opening, of: text) { end -= 1 }
        }
        return NSRange(location: start, length: end - start)
    }

    private static let closing = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.;:!?)]\u{2019}\u{201D}\u{2026}"))
    private static let opening = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "([\u{2018}\u{201C}"))

    private static func isOne(_ index: Int, in set: CharacterSet, of text: NSString) -> Bool {
        Unicode.Scalar(text.character(at: index)).map(set.contains) ?? false
    }

    private static func hasWords(_ range: NSRange, in text: NSString?) -> Bool {
        guard range.length > 0 else { return false }
        guard let text, NSMaxRange(range) <= text.length else { return true }
        return text.rangeOfCharacter(from: .alphanumerics, options: [], range: range).location != NSNotFound
    }

    private static func moved(_ highlight: Annotation, to range: NSRange, in text: NSString?) -> Annotation {
        var highlight = highlight
        highlight.position.offset = range.location
        highlight.length = range.length
        if let text, NSMaxRange(range) <= text.length { highlight.excerpt = QuoteText.clean(text.substring(with: range)) }
        return highlight
    }
}

import Foundation
import NaturalLanguage
import ReaderKit

/// What reading along needs from a whole book at once. Chapters are read off the main thread
/// and not kept: the reader only holds the ones around the page.
enum ReadAlongBook {
    /// Every word of the book, with where it is.
    static func words(of document: EPUBDocument) async -> BookWords {
        await Task.detached(priority: .userInitiated) {
            BookWords(chapters: document.readingOrder.indices.compactMap { index in
                autoreleasepool {
                    content(of: document, at: index).map { content in
                        (index: index, words: SpokenText.words(in: content.canonicalText, paragraphs: content.blocks.map(\.canonicalRange)))
                    }
                }
            })
        }.value
    }

    /// One chapter's words, read there and then. Call it off the main thread.
    nonisolated static func words(of document: EPUBDocument, in chapter: Int) -> [SpokenWord]? {
        autoreleasepool {
            content(of: document, at: chapter).map { SpokenText.words(in: $0.canonicalText, paragraphs: $0.blocks.map(\.canonicalRange)) }
        }
    }

    /// The language to listen for, told from the book's own text. What the file says about itself
    /// can be missing or simply wrong: a copy of Stoner in English, labeled Russian, stopped
    /// Listening before a word was played (2026-12-29).
    static func language(of document: EPUBDocument) async -> String? {
        await Task.detached(priority: .userInitiated) {
            let chapters = document.readingOrder.count
            var read: (index: Int, text: String)?
            // A dozen places spread evenly over the book, whatever its chapters are.
            let samples = (0 ..< 12).map { sample -> String in
                let place = (Double(sample) + 0.5) / 12 * Double(chapters)
                let index = Int(place)
                if read?.index != index {
                    read = (index, autoreleasepool { content(of: document, at: index)?.canonicalText ?? "" })
                }
                let text = read?.text ?? ""
                let start = min(Int((place - Double(index)) * Double(text.count)), max(0, text.count - sampleLength))
                return String(text.dropFirst(start).prefix(sampleLength))
            }
            return language(saying: document.metadata.language, samples: samples)
        }.value
    }

    private static let sampleLength = 1000

    /// The language most of the samples are in: a letter or a conversation in another one
    /// (Connor asked about a French character in an English book) is outvoted. The file's word
    /// is kept where the two agree, since it can also say which English, and where the text
    /// doesn't settle it.
    nonisolated static func language(saying tag: String?, samples: [String]) -> String? {
        var votes: [String: Int] = [:]
        for sample in samples where sample.count >= 200 {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(sample)
            guard let (heard, sureness) = recognizer.languageHypotheses(withMaximum: 1).first, sureness >= 0.9 else { continue }
            votes[heard.rawValue, default: 0] += 1
        }
        guard let most = votes.max(by: { $0.value < $1.value }), most.value * 2 > votes.values.reduce(0, +) else { return tag }
        func code(_ tag: String) -> Locale.LanguageCode? { Locale(identifier: tag).language.languageCode }
        if let tag, code(tag) == code(most.key) { return tag }
        return most.key
    }

    /// Why Listening can't hear a book in this language. It names the language, so a reader can
    /// see when the book was taken for another one (Connor, 2026-12-29).
    nonisolated static func cannotListen(in language: String?) -> String {
        let code = language.flatMap { Locale(identifier: $0).language.languageCode?.identifier } ?? ""
        let unnamed = ["", "und", "mul", "mis", "zxx"].contains(code)
        guard !unnamed, let name = Locale(identifier: "en_US").localizedString(forLanguageCode: code), name.lowercased() != code.lowercased() else {
            return "Listening can't tell which language this book is in."
        }
        return "This book looks to be in \(name), which Listening can't follow yet."
    }

    /// Where the named places (contents entries) in these chapters are.
    static func anchors(of document: EPUBDocument, in chapters: Set<Int>) async -> [Int: [String: Int]] {
        guard !chapters.isEmpty else { return [:] }
        return await Task.detached(priority: .userInitiated) {
            var found: [Int: [String: Int]] = [:]
            for index in chapters {
                found[index] = autoreleasepool { content(of: document, at: index)?.anchors }
            }
            return found
        }.value
    }

    private nonisolated static func content(of document: EPUBDocument, at index: Int) -> ChapterContent? {
        guard document.readingOrder.indices.contains(index), let dom = try? document.chapter(at: index) else { return nil }
        return ChapterParser.parse(dom, resolver: StyleResolver(stylesheets: dom.stylesheets), chapterIndex: index)
    }
}

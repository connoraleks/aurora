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
    /// can be missing, misspelled or simply wrong: Connor's copy of Stoner, in English, stopped
    /// Listening before a word was played (2026-12-29).
    static func language(of document: EPUBDocument) async -> String? {
        await Task.detached(priority: .userInitiated) {
            // From the middle on: the front pages can hold other languages, or next to no words.
            let chapters = document.readingOrder.indices
            var text = ""
            for index in chapters.dropFirst(chapters.count / 2) + chapters.prefix(chapters.count / 2) where text.count < 2000 {
                text += autoreleasepool { String((content(of: document, at: index)?.canonicalText ?? "").prefix(4000)) } + "\n"
            }
            return language(saying: document.metadata.language, text: text)
        }.value
    }

    /// The text decides when it's clear about it. The file's word is kept where the two agree,
    /// since it can also say which English, and where the text is too short to tell.
    nonisolated static func language(saying tag: String?, text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard text.count >= 200, let (heard, sureness) = recognizer.languageHypotheses(withMaximum: 1).first, sureness >= 0.9 else { return tag }
        func code(_ tag: String) -> Locale.LanguageCode? { Locale(identifier: tag).language.languageCode }
        if let tag, code(tag) == code(heard.rawValue) { return tag }
        return heard.rawValue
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

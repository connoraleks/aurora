import Foundation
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

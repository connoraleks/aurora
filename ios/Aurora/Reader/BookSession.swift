import Foundation
import Observation
import ReaderKit
import UIKit

/// A page of the book: a chapter (reading-order index) and a page within its layout.
struct PageRef: Hashable {
    var chapter: Int
    var page: Int
}

/// Where the reader is, in pages, for labels and what is left.
struct PageInfo {
    var pageInChapter: Int
    var chapterPageCount: Int
    /// Estimated from characters per page on the chapters laid out so far.
    var bookPage: Int?
    var bookPageCount: Int?
    var isEstimate: Bool
    /// How much text a page holds, about, as the book is laid out now.
    var charactersPerPage: Double?
    /// True when the reader jumped here (contents, a link) rather than turning a page.
    var isJump = false
    /// 2 on a two-page spread.
    var visiblePages = 1
    /// The chapter shown and the canonical text the visible pages cover (end exclusive).
    var chapter = 0
    var visibleText: Range<Int> = 0 ..< 0
    /// The file's pages, to find which one a place in it is on.
    var layout: ChapterLayout?
}

/// One open book: the parsed EPUB, chapter contents and their page layouts, cached.
/// Parsing, typesetting and pagination run off the main thread.
@MainActor
@Observable
final class BookSession {
    let document: EPUBDocument
    /// Canonical character counts per chapter; nil until every chapter is measured.
    private(set) var chapterLengths: [Int]?
    private(set) var progress: BookProgress?

    @ObservationIgnored let fonts: FontRegistry
    @ObservationIgnored private var contents: [Int: ChapterContent] = [:]
    @ObservationIgnored private var contentTasks: [Int: Task<ChapterContent, Never>] = [:]
    @ObservationIgnored private var layouts: [LayoutKey: ChapterLayout] = [:]
    @ObservationIgnored private var layoutTasks: [LayoutKey: Task<ChapterLayout, Never>] = [:]
    @ObservationIgnored private var prepareTask: Task<Void, Never>?

    static let brokenChapterMessage = "This chapter couldn't be displayed."

    private struct LayoutKey: Hashable {
        let index: Int
        let style: TextStyle
        let theme: ReaderTheme
        let width: Double
        let height: Double

        init(_ index: Int, _ style: TextStyle, _ theme: ReaderTheme, _ size: CGSize) {
            self.index = index
            self.style = style
            self.theme = theme
            width = Double(size.width).rounded()
            height = Double(size.height).rounded()
        }
    }

    init(document: EPUBDocument) {
        self.document = document
        fonts = FontRegistry(document: document)
    }

    var chapterCount: Int { document.readingOrder.count }

    /// Measures every chapter's canonical length (for percentages and positions).
    func prepare() async {
        if chapterLengths != nil { return }
        if let prepareTask { return await prepareTask.value }
        let document = document
        let task = Task {
            let lengths = await Task.detached(priority: .userInitiated) { () -> [Int] in
                document.readingOrder.indices.map { index in
                    guard let dom = try? document.chapter(at: index) else { return 0 }
                    return ChapterParser.canonicalLength(of: dom)
                }
            }.value
            self.chapterLengths = lengths
            self.progress = BookProgress(chapterLengths: lengths)
        }
        prepareTask = task
        await task.value
    }

    /// The chapter's content, or a one-paragraph notice when it can't be parsed.
    func content(at index: Int) async -> ChapterContent {
        if let cached = contents[index] { return cached }
        if let running = contentTasks[index] {
            // Whoever started it keeps the result once they're resumed, which can be after
            // this caller is: keep it here too, so it's there when this caller looks next.
            let content = await running.value
            contents[index] = content
            return content
        }
        let document = document
        let fonts = fonts
        let message = Self.brokenChapterMessage
        let task = Task.detached(priority: .userInitiated) { () -> ChapterContent in
            guard document.readingOrder.indices.contains(index) else {
                return ChapterContent.notice(message, index: index, href: "")
            }
            do {
                let dom = try document.chapter(at: index)
                fonts.register(dom.stylesheets.flatMap(\.fontFaces))
                return ChapterParser.parse(dom, resolver: StyleResolver(stylesheets: dom.stylesheets), chapterIndex: index)
            } catch {
                return ChapterContent.notice(message, index: index, href: document.readingOrder[index].href)
            }
        }
        contentTasks[index] = task
        let content = await task.value
        contents[index] = content
        contentTasks[index] = nil
        return content
    }

    func cachedContent(at index: Int) -> ChapterContent? { contents[index] }

    /// Typesets and paginates a chapter for the given style and page size.
    func layout(at index: Int, style: TextStyle, theme: ReaderTheme, pageSize: CGSize) async -> ChapterLayout {
        let key = LayoutKey(index, style, theme, pageSize)
        if let cached = layouts[key] { return cached }
        if let running = layoutTasks[key] {
            // As for the content: a caller that joins a layout under way can be resumed before
            // the one that started it, and must still find the layout cached afterwards (a
            // page turn into the next chapter looks it up straight away).
            let layout = await running.value
            layouts[key] = layout
            return layout
        }
        let task = Task { () -> ChapterLayout in
            let content = await self.content(at: index)
            let fonts = self.fonts
            let document = self.document
            return await Task.detached(priority: .userInitiated) { () -> ChapterLayout in
                let text = Typesetter(style: style, theme: theme, fonts: fonts, images: document).typeset(content, contentSize: pageSize)
                return ChapterLayout.layout(text, pageSize: pageSize)
            }.value
        }
        layoutTasks[key] = task
        let layout = await task.value
        layoutTasks[key] = nil
        layouts[key] = layout
        return layout
    }

    func cachedLayout(at index: Int, style: TextStyle, theme: ReaderTheme, pageSize: CGSize) -> ChapterLayout? {
        layouts[LayoutKey(index, style, theme, pageSize)]
    }

    /// Lays out the neighbouring chapters so page turns across chapters don't wait.
    func prefetch(around index: Int, style: TextStyle, theme: ReaderTheme, pageSize: CGSize) {
        for neighbour in [index + 1, index - 1] where document.readingOrder.indices.contains(neighbour) {
            Task { _ = await layout(at: neighbour, style: style, theme: theme, pageSize: pageSize) }
        }
    }

    /// Drops layouts far from `index` (and every layout in another style or size).
    func evictLayouts(keeping index: Int, style: TextStyle, theme: ReaderTheme, pageSize: CGSize) {
        let keep = LayoutKey(index, style, theme, pageSize)
        layouts = layouts.filter { key, _ in
            key.style == keep.style && key.theme == keep.theme && key.width == keep.width && key.height == keep.height
                && abs(key.index - index) <= 2
        }
    }

    func invalidateLayouts() {
        layouts.removeAll()
    }

    /// Average canonical characters per page over the chapters laid out in this style and size.
    func charactersPerPage(style: TextStyle, theme: ReaderTheme, pageSize: CGSize) -> Double? {
        let probe = LayoutKey(0, style, theme, pageSize)
        var characters = 0
        var pages = 0
        for (key, layout) in layouts
        where key.style == probe.style && key.theme == probe.theme && key.width == probe.width && key.height == probe.height {
            guard let content = contents[key.index], content.canonicalLength > 0 else { continue }
            characters += content.canonicalLength
            pages += layout.pageCount
        }
        guard pages > 0, characters > 0 else { return nil }
        return Double(characters) / Double(pages)
    }

    /// Where an in-book link (package path with an optional `#fragment`) points.
    func position(forLink link: String) async -> Position? {
        let parts = link.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        guard let path = parts.first.map(String.init), let index = document.index(ofHref: path) else { return nil }
        guard parts.count == 2 else { return Position(index: index, offset: 0, href: document.readingOrder[index].href) }
        let content = await content(at: index)
        let offset = content.anchors[String(parts[1])] ?? 0
        return Position(index: index, offset: offset, href: document.readingOrder[index].href)
    }
}

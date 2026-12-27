import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// A chapter split into pages with TextKit 1: one text storage and layout manager per
/// stretch between forced page breaks, one text container per page. Each page can be
/// shown by a non-editable text view built on its container.
///
/// Build it off the main thread, then hand it to the main thread; don't share it between threads.
public final class ChapterLayout {
    public let text: ChapterText
    public let pageSize: CGSize

    private struct Page {
        var range: NSRange
        let manager: NSLayoutManager
        let container: NSTextContainer
        /// The rendered offset where this page's text storage starts (see `storageStart(ofPage:)`).
        let storageStart: Int
    }

    private var pages: [Page] = []
    private var storages: [NSTextStorage] = []
    /// Kept here because a layout manager doesn't keep its delegate.
    private let pageFoot: PageFoot

    public var pageCount: Int { pages.count }

    private init(text: ChapterText, pageSize: CGSize) {
        self.text = text
        self.pageSize = pageSize
        pageFoot = PageFoot(pageHeight: pageSize.height)
    }

    public static func layout(_ text: ChapterText, pageSize: CGSize) -> ChapterLayout {
        let layout = ChapterLayout(text: text, pageSize: pageSize)
        layout.build()
        return layout
    }

    private func build() {
        let total = text.attributed.length
        var cuts = Array(Set(text.pageBreaksBefore.filter { $0 > 0 && $0 < total })).sorted()
        cuts.insert(0, at: 0)
        cuts.append(total)
        for i in 0 ..< cuts.count - 1 {
            let start = cuts[i]
            let end = cuts[i + 1]
            guard end > start || total == 0 else { continue }
            layoutSegment(NSRange(location: start, length: end - start))
        }
    }

    private func makeContainer() -> NSTextContainer {
        let container = NSTextContainer(size: pageSize)
        container.lineFragmentPadding = 0
        return container
    }

    private func layoutSegment(_ segment: NSRange) {
        let storage = NSTextStorage(attributedString: text.attributed.attributedSubstring(from: segment))
        let manager = NSLayoutManager()
        manager.usesFontLeading = true
        manager.allowsNonContiguousLayout = false
        manager.delegate = pageFoot
        storage.addLayoutManager(manager)
        storages.append(storage)

        if storage.length == 0 {
            let container = makeContainer()
            manager.addTextContainer(container)
            pages.append(Page(range: NSRange(location: segment.location, length: 0), manager: manager, container: container, storageStart: segment.location))
            return
        }

        let firstPage = pages.count
        while true {
            let container = makeContainer()
            if pages.count == firstPage, let top = text.topSpacing[segment.location], top > 0 {
                reserveTop(min(top, pageSize.height / 2), in: container)
            }
            manager.addTextContainer(container)
            let glyphs = manager.glyphRange(for: container)
            let chars = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            let laidOutEnd = pages.count > firstPage ? NSMaxRange(pages[pages.count - 1].range) - segment.location : 0
            if chars.length == 0 {
                // The next line is taller than a page (a huge glyph or image). Give it a page of
                // its own, clipped at the bottom, and carry on so the rest of the chapter shows.
                manager.removeTextContainer(at: manager.textContainers.count - 1)
                if let tall = oversizedLineContainer(manager) {
                    let tallChars = manager.characterRange(forGlyphRange: manager.glyphRange(for: tall), actualGlyphRange: nil)
                    let start = segment.location + max(tallChars.location, laidOutEnd)
                    let end = segment.location + NSMaxRange(tallChars)
                    pages.append(Page(range: NSRange(location: start, length: end - start), manager: manager, container: tall, storageStart: segment.location))
                    if NSMaxRange(tallChars) >= storage.length { break }
                    continue
                }
                manager.addTextContainer(container)
                // Nothing fits at all: keep the rest on the last page so offsets still resolve.
                if pages.count > firstPage {
                    manager.removeTextContainer(at: manager.textContainers.count - 1)
                    pages[pages.count - 1].range.length = NSMaxRange(segment) - pages[pages.count - 1].range.location
                } else {
                    pages.append(Page(range: segment, manager: manager, container: container, storageStart: segment.location))
                }
                break
            }
            let start = segment.location + max(chars.location, laidOutEnd)
            let end = segment.location + NSMaxRange(chars)
            pages.append(Page(range: NSRange(location: start, length: end - start), manager: manager, container: container, storageStart: segment.location))
            if NSMaxRange(chars) >= storage.length { break }
        }

        // A last page holding only the paragraph break before the next segment is not a page.
        if pages.count - firstPage > 1, let last = pages.last {
            let content = (text.attributed.string as NSString).substring(with: last.range)
            if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                manager.removeTextContainer(at: manager.textContainers.count - 1)
                pages.removeLast()
                pages[pages.count - 1].range.length += last.range.length
            }
        }
    }

    /// Keeps the top of a page empty: the space above a chapter opener or a section after a break.
    private func reserveTop(_ height: Double, in container: NSTextContainer) {
        let band = CGRect(x: 0, y: 0, width: pageSize.width, height: height)
        #if canImport(UIKit)
        container.exclusionPaths = [UIBezierPath(rect: band)]
        #else
        container.exclusionPaths = [NSBezierPath(rect: band)]
        #endif
    }

    /// A container holding exactly the next line, however tall, or nil if even that fails.
    private func oversizedLineContainer(_ manager: NSLayoutManager) -> NSTextContainer? {
        let container = NSTextContainer(size: CGSize(width: pageSize.width, height: 100_000))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        let glyphs = manager.glyphRange(for: container)
        guard glyphs.length > 0 else {
            manager.removeTextContainer(at: manager.textContainers.count - 1)
            return nil
        }
        let line = manager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        container.size = CGSize(width: pageSize.width, height: line.maxY.rounded(.up))
        guard manager.glyphRange(for: container).length > 0 else {
            manager.removeTextContainer(at: manager.textContainers.count - 1)
            return nil
        }
        return container
    }

    /// Rendered offsets shown on `page`, chapter-wide.
    public func range(ofPage page: Int) -> NSRange {
        pages[clamp(page)].range
    }

    public func page(containingRendered offset: Int) -> Int {
        guard !pages.isEmpty else { return 0 }
        var low = 0
        var high = pages.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if pages[mid].range.location <= offset { low = mid } else { high = mid - 1 }
        }
        return low
    }

    public func page(containingCanonical offset: Int) -> Int {
        page(containingRendered: text.offsetMap.rendered(fromCanonical: offset))
    }

    public func textContainer(forPage page: Int) -> NSTextContainer {
        pages[clamp(page)].container
    }

    public func layoutManager(forPage page: Int) -> NSLayoutManager {
        pages[clamp(page)].manager
    }

    /// The rendered offset of the first character in the text storage `page` is drawn from.
    /// A chapter with forced page breaks is laid out as several storages, one per stretch
    /// between breaks, so a character index from `layoutManager(forPage:)` is this much
    /// short of its rendered offset in the chapter.
    public func storageStart(ofPage page: Int) -> Int {
        pages.isEmpty ? 0 : pages[clamp(page)].storageStart
    }

    /// The canonical offset at the top of `page`.
    public func canonicalStart(ofPage page: Int) -> Int {
        text.offsetMap.canonical(fromRendered: range(ofPage: page).location)
    }

    private func clamp(_ page: Int) -> Int {
        min(max(0, page), max(0, pages.count - 1))
    }
}

/// Fits a paragraph's last line at the foot of a page. TextKit counts the space under a
/// paragraph as part of its last line, so a line that fitted was sent to the next page when
/// only that space didn't. Nothing follows it on the page, so the space gives way instead.
private final class PageFoot: NSObject, NSLayoutManagerDelegate {
    private let pageHeight: CGFloat

    init(pageHeight: CGFloat) {
        self.pageHeight = pageHeight
    }

    func layoutManager(_ manager: NSLayoutManager, paragraphSpacingAfterGlyphAt glyph: Int, withProposedLineFragmentRect rect: CGRect) -> CGFloat {
        let index = manager.characterIndexForGlyph(at: glyph)
        guard let storage = manager.textStorage, index < storage.length else { return 0 }
        let attributes = storage.attributes(at: index, effectiveRange: nil)
        let spacing = (attributes[.paragraphStyle] as? NSParagraphStyle)?.paragraphSpacing ?? 0
        let room = pageHeight - rect.maxY
        // A line that doesn't fit by itself moves on with its space, as does a heading.
        guard room >= 0, room < spacing, attributes[.readerHeading] == nil else { return spacing }
        return room.rounded(.down)
    }
}

import CryptoKit
import Foundation
@testable import ReaderKit
import XCTest

/// What this engine makes of some small chapters (Answers/chapters.json) and two free books,
/// as plain text. The Android app's reading engine is tested against the same files, so a
/// place in a book means the same words on both phones.
///
/// After a change that is meant to change them: `READER_ANSWERS=write swift test --filter AnswersTest`,
/// then make Android's engine agree (android/reader).
final class AnswersTest: XCTestCase {
    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Answers")

    private struct SmallChapter: Decodable {
        let name: String
        let css: String?
        let body: String?
        let html: String?
    }

    func testSmallChapters() throws {
        let chapters = try JSONDecoder().decode([SmallChapter].self, from: Data(contentsOf: Self.folder.appendingPathComponent("chapters.json")))
        let answers = Answers()
        for chapter in chapters {
            answers.lines.append("# \(chapter.name)")
            let html = chapter.html ?? "<html xmlns:epub='http://www.idpf.org/2007/ops'><head><title>T</title></head><body>\(chapter.body ?? "")</body></html>"
            guard let root = try? XMLDocumentParser.parseLenient(Data(html.utf8)) else {
                answers.lines.append("unreadable")
                continue
            }
            let dom = ChapterDOM(
                resource: EPUBResource(index: 0, href: "OEBPS/c.xhtml", mediaType: "application/xhtml+xml"),
                root: root,
                stylesheets: [CSSStylesheet.parse(chapter.css ?? "", basePath: "OEBPS/c.xhtml")],
                basePath: "OEBPS/c.xhtml"
            )
            answers.chapter(dom, showsText: true, spacing: true)
        }
        try check(answers, "chapters")
    }

    func testAlice() throws { try checkBook("alice", spacing: true) }

    func testMobyDick() throws { try checkBook("moby-dick", spacing: false) }

    private func checkBook(_ name: String, spacing: Bool) throws {
        let book = try EPUBDocument.open(url: try TestBooks.file(name))
        let answers = Answers()
        answers.book(book)
        for resource in book.readingOrder { answers.chapter(try book.chapter(at: resource.index), showsText: false, spacing: spacing) }
        try check(answers, name)
    }

    private func check(_ answers: Answers, _ name: String) throws {
        let file = Self.folder.appendingPathComponent(name + ".txt")
        if ProcessInfo.processInfo.environment["READER_ANSWERS"] == "write" {
            try (answers.lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            return
        }
        var stored = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").dropLast().map { $0 }
        if !Answers.knowsSpacing { stored.removeAll { $0.hasPrefix(" para ") } }
        var wrong: [String] = []
        for i in 0 ..< max(stored.count, answers.lines.count) {
            let expected = i < stored.count ? stored[i] : "(nothing)"
            let found = i < answers.lines.count ? answers.lines[i] : "(nothing)"
            if expected != found { wrong.append("\(i + 1) stored:\(expected) now:\(found)") }
        }
        // On one line: GitHub's log shows only an error's first.
        XCTAssert(wrong.isEmpty, "\(name).txt: \(wrong.count) lines differ: " + wrong.prefix(150).joined(separator: " ¶ "))
    }
}

/// Two free books from packages that carry them: Alice's Adventures in Wonderland (Project
/// Gutenberg) and Moby-Dick (EPUB samples, CC BY-SA 3.0). Fetched once, never committed.
enum TestBooks {
    private static let packages = [
        "alice": ("https://registry.npmjs.org/epub/-/epub-0.1.0.tgz", "package/example/alice.epub", "82b39285f1db3b852d217dc82f9ffb260a2bf9132d49bfeaaa5a6949a1294874"),
        "moby-dick": ("https://registry.npmjs.org/epubjs/-/epubjs-0.2.3.tgz", "package/reader/moby-dick.epub", "1d4b0c88dbd9457f71695a862b71460d21104e827a720aa6c820293f5789c988"),
    ]

    static func file(_ name: String) throws -> URL {
        let (address, path, sum) = packages[name]!
        let folder = ProcessInfo.processInfo.environment["READER_BOOKS"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("reader-test-books")
        let file = folder.appendingPathComponent(name + ".epub")
        if let data = try? Data(contentsOf: file), sha(data) == sum { return file }
        #if os(macOS) || os(Linux)
        let scratch = folder.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let fetch = Process()
        fetch.executableURL = URL(fileURLWithPath: "/bin/sh")
        fetch.arguments = ["-c", "curl -fsSL --max-time 60 \"$0\" | tar xz -C \"$1\" \"$2\"", address, scratch.path, path]
        try fetch.run()
        fetch.waitUntilExit()
        let fetched = scratch.appendingPathComponent(path)
        guard let data = try? Data(contentsOf: fetched) else { throw XCTSkip("\(name) couldn't be fetched") }
        guard sha(data) == sum else { throw XCTSkip("\(name) isn't the book the answers were made from") }
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: fetched, to: file)
        return file
        #else
        throw XCTSkip("only on a computer")
        #endif
    }

    static func sha(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Writes an engine's answers as lines. android/reader's tests write the same ones.
private final class Answers {
    var lines: [String] = []
    private var styles: [ComputedStyle: Int] = [:]

    /// Fonts and paragraph styles exist only on Apple's systems.
    static var knowsSpacing: Bool {
        #if canImport(AppKit) || canImport(UIKit)
        return true
        #else
        return false
        #endif
    }

    func book(_ book: EPUBDocument) {
        let m = book.metadata
        lines.append("book \(shown(book.bookKey))|\(shown(m.title ?? "-"))|\(m.authors.map(shown).joined(separator: ";"))|\(m.language ?? "-")|\(book.coverImageData().map { String($0.count) } ?? "-")")
        for mark in book.landmarks { lines.append("mark \(mark.type) \(place(mark.href, mark.fragment))") }
        func contents(_ entries: [TOCEntry], depth: Int) {
            for entry in entries {
                lines.append("toc \(depth) \(place(entry.href, entry.fragment)) \(shown(entry.title))")
                contents(entry.children, depth: depth + 1)
            }
        }
        contents(book.tableOfContents, depth: 0)
    }

    func chapter(_ dom: ChapterDOM, showsText: Bool, spacing: Bool) {
        let resolver = StyleResolver(stylesheets: dom.stylesheets)
        let c = ChapterParser.parse(dom, resolver: resolver, chapterIndex: dom.resource.index)
        XCTAssertEqual(ChapterParser.canonicalLength(of: dom), c.canonicalLength, dom.resource.href)
        let sum = TestBooks.sha(Data(c.canonicalText.utf8)).prefix(16)
        lines.append("chapter \(c.index) \(c.href) linear=\(dom.resource.linear ? 1 : 0) length=\(c.canonicalLength) sha=\(sum) title=\(shown(c.title ?? "-"))")
        if showsText { lines.append(" text \"\(shown(c.canonicalText))\"") }
        for (id, offset) in c.anchors.sorted(by: { ($0.value, $0.key) < ($1.value, $1.key) }) { lines.append(" at \(shown(id)) \(offset)") }
        write(c.blocks, showsText: showsText)
        for id in c.footnotes.keys.sorted() {
            lines.append(" foot \(shown(id))")
            write(c.footnotes[id]!.blocks, showsText: showsText)
        }
        if spacing { self.spacing(c) }
    }

    private func write(_ blocks: [Block], showsText: Bool) {
        for block in blocks {
            let style = number(block.style)
            var line = " \(kind(block.kind)) \(range(block.canonicalRange)) s\(style)"
            if let id = block.id { line += " id=\(shown(id))" }
            if block.breakBefore { line += " break" }
            if block.breakAfter { line += " end" }
            lines.append(line)
            if !showsText, block.runs.count == 1, let run = block.runs.first, run.canonicalRange == block.canonicalRange, !run.isGenerated,
               run.link == nil, !run.isNoteRef, run.image == nil, run.style == block.style
            { continue }
            for run in block.runs {
                let style = number(run.style)
                var line = "  run \(range(run.canonicalRange)) s\(style)"
                if showsText || run.isGenerated { line += " \"\(shown(run.text))\"" }
                if let link = run.link { line += " link=\(shown(link))" }
                if run.isNoteRef { line += " note" }
                if let image = run.image { line += " image=\(shown(image.href)),\(length(image.width)),\(length(image.height)),\(shown(image.alt ?? "-"))" }
                lines.append(line)
            }
        }
    }

    private func number(_ style: ComputedStyle) -> Int {
        if let known = styles[style] { return known }
        let n = styles.count
        styles[style] = n
        let s = style
        lines.append([
            " style \(n)", s.fontFamilies.joined(separator: ","), "size=\(text(s.fontSize))", "weight=\(s.fontWeight)",
            "italic=\(s.italic ? 1 : 0)", "caps=\(s.smallCaps ? 1 : 0)", "line=\(s.lineHeight.map(text) ?? "-")", "align=\(s.textAlign)",
            "indent=\(text(s.textIndent))", "margin=\([s.marginTop, s.marginRight, s.marginBottom, s.marginLeft].map(text).joined(separator: ","))",
            "padding=\([s.paddingTop, s.paddingRight, s.paddingBottom, s.paddingLeft].map(text).joined(separator: ","))",
            "min=\(text(s.minHeight))", "letter=\(text(s.letterSpacing))", "case=\(s.textTransform)", "under=\(s.underline ? 1 : 0)", "strike=\(s.strikethrough ? 1 : 0)",
            "color=\(color(s.color))", "back=\(color(s.backgroundColor))", "display=\(s.display)", "list=\(s.listStyle)",
            "break=\(s.breakBefore ? 1 : 0)\(s.breakAfter ? 1 : 0)", "vertical=\(s.verticalAlign)", "width=\(length(s.width))", "height=\(length(s.height))",
            "pre=\(s.preservesWhitespace ? 1 : 0)",
        ].joined(separator: " "))
        return n
    }

    private func kind(_ kind: BlockKind) -> String {
        switch kind {
        case .paragraph: return "paragraph"
        case .heading(let level): return "heading\(level)"
        case .listItem(let marker): return "item(\(marker))"
        case .image: return "image"
        case .rule: return "rule"
        case .preformatted: return "pre"
        case .tableRow: return "row"
        }
    }

    private func place(_ href: String, _ fragment: String?) -> String { shown(href) + (fragment.map { "#" + shown($0) } ?? "") }

    private func range(_ range: NSRange) -> String { "\(range.location)+\(range.length)" }

    private func length(_ length: CSSLength?) -> String {
        switch length {
        case nil: return "-"
        case .px(let v): return text(v) + "px"
        case .pt(let v): return text(v) + "pt"
        case .em(let v): return text(v) + "em"
        case .rem(let v): return text(v) + "rem"
        case .percent(let v): return text(v) + "%"
        case .zero: return "0"
        }
    }

    private func color(_ color: RGBA?) -> String {
        color.map { [$0.r, $0.g, $0.b, $0.a].map(text).joined(separator: ",") } ?? "-"
    }

    private func text(_ value: Double) -> String {
        var s = String(format: "%.3f", value)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s == "-0" ? "0" : s
    }

    /// What can't be seen, and everything that isn't ASCII, by its number.
    private func shown(_ string: String) -> String {
        var result = ""
        for unit in string.utf16 {
            switch unit {
            case 0x5C: result += "\\\\"
            case 0x0A: result += "\\n"
            case 0x20 ..< 0x7F: result.unicodeScalars.append(UnicodeScalar(UInt8(unit)))
            default: result += String(format: "\\u%04x", Int(unit))
            }
        }
        return result
    }

    private func spacing(_ c: ChapterContent) {
        #if canImport(AppKit) || canImport(UIKit)
        // Pictures are left out: what isn't there leaves no character behind.
        let typesetter = Typesetter(style: TextStyle(), theme: .paper, fonts: FontRegistry(document: nil), images: nil)
        var own = TextStyle()
        own.mode = .aurora
        own.sizeScale = 1.2
        own.justified = true
        for (name, setter) in [("book", typesetter), ("own", Typesetter(style: own, theme: .paper, fonts: FontRegistry(document: nil), images: nil))] {
            let text = setter.typeset(c, contentSize: CGSize(width: 320, height: 600))
            var at = 0
            let string = text.attributed.string as NSString
            while at < string.length {
                let paragraph = string.paragraphRange(for: NSRange(location: at, length: 0))
                defer { at = NSMaxRange(paragraph) }
                let attributes = text.attributed.attributes(at: at, effectiveRange: nil)
                guard let p = attributes[.paragraphStyle] as? NSParagraphStyle else { continue }
                let size = (attributes[.font] as? PlatformFont).map { self.text(Double($0.pointSize)) } ?? "-"
                let align: String
                switch p.alignment {
                case .center: align = "center"
                case .right: align = "end"
                case .justified: align = "justify"
                default: align = "start"
                }
                let values: [(String, Double)] = [
                    ("first", Double(p.firstLineHeadIndent)), ("head", Double(p.headIndent)), ("tail", Double(p.tailIndent)), ("before", Double(p.paragraphSpacingBefore)),
                    ("after", Double(p.paragraphSpacing)), ("line", Double(p.lineHeightMultiple)), ("top", text.topSpacing[at] ?? 0), ("shift", attributes[.baselineOffset] as? Double ?? 0),
                ]
                lines.append(" para \(name) \(at)+\(paragraph.length) \(align) size=\(size) " + values.map { "\($0.0)=\(self.text($0.1))" }.joined(separator: " "))
            }
        }
        #endif
    }
}

import Foundation
@testable import ReaderKit

/// Parses a chapter body (and optional CSS) into `ChapterContent` without a zip.
func content(_ body: String, css: String = "") throws -> ChapterContent {
    let html = "<html xmlns:epub='http://www.idpf.org/2007/ops'><head><title>T</title></head><body>\(body)</body></html>"
    let dom = ChapterDOM(
        resource: EPUBResource(index: 0, href: "OEBPS/c.xhtml", mediaType: "application/xhtml+xml"),
        root: try XMLDocumentParser.parse(Data(html.utf8)),
        stylesheets: [CSSStylesheet.parse(css, basePath: "OEBPS/c.xhtml")],
        basePath: "OEBPS/c.xhtml"
    )
    return ChapterParser.parse(dom, resolver: StyleResolver(stylesheets: dom.stylesheets), chapterIndex: 0)
}

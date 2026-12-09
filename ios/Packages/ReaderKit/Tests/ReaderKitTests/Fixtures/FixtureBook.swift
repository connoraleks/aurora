import Foundation
import ZIPFoundation

/// Builds small EPUB files on disk for tests. No real books are committed.
struct FixtureBook {
    var files: [String: String]
    var binaryFiles: [String: Data] = [:]

    func write(name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderKitFixtures", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name)-\(UUID().uuidString).epub")
        let archive = try Archive(url: url, accessMode: .create)

        func add(_ path: String, _ data: Data) throws {
            try archive.addEntry(
                with: path,
                type: .file,
                uncompressedSize: Int64(data.count),
                compressionMethod: path == "mimetype" ? .none : .deflate,
                provider: { position, size in
                    data.subdata(in: Int(position) ..< Int(position) + size)
                }
            )
        }

        // The mimetype entry comes first and uncompressed, as EPUB requires.
        try add("mimetype", Data("application/epub+zip".utf8))
        for (path, text) in files.sorted(by: { $0.key < $1.key }) where path != "mimetype" {
            try add(path, Data(text.utf8))
        }
        for (path, data) in binaryFiles.sorted(by: { $0.key < $1.key }) {
            try add(path, data)
        }
        return url
    }

    /// A valid EPUB 3 with the given chapters (zip paths under OEBPS/) in reading order,
    /// a nav listing them as "Chapter 1", "Chapter 2"..., and any extra files.
    static func minimal(chapters: [(href: String, html: String)], extra: [String: String] = [:]) -> FixtureBook {
        func relative(_ path: String) -> String {
            path.hasPrefix("OEBPS/") ? String(path.dropFirst("OEBPS/".count)) : path
        }
        var manifest = #"<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>"#
        var spine = ""
        var navItems = ""
        for (index, chapter) in chapters.enumerated() {
            let id = "c\(index + 1)"
            manifest += #"<item id="\#(id)" href="\#(relative(chapter.href))" media-type="application/xhtml+xml"/>"#
            spine += #"<itemref idref="\#(id)"/>"#
            navItems += #"<li><a href="\#(relative(chapter.href))">Chapter \#(index + 1)</a></li>"#
        }
        let opf = """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="pub-id">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:title>Fixture</dc:title>
            <dc:creator>Test Author</dc:creator>
            <dc:identifier id="pub-id">urn:uuid:fixture-1</dc:identifier>
            <dc:language>en</dc:language>
          </metadata>
          <manifest>\(manifest)</manifest>
          <spine>\(spine)</spine>
        </package>
        """
        let nav = """
        <?xml version="1.0" encoding="UTF-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
        <head><title>Contents</title></head>
        <body><nav epub:type="toc"><ol>\(navItems)</ol></nav></body>
        </html>
        """
        var files: [String: String] = [
            "META-INF/container.xml": """
            <?xml version="1.0"?>
            <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
              <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
            </container>
            """,
            "OEBPS/content.opf": opf,
            "OEBPS/nav.xhtml": nav,
        ]
        for chapter in chapters { files[chapter.href] = chapter.html }
        for (path, text) in extra { files[path] = text }
        return FixtureBook(files: files)
    }
}

#if DEBUG
import Foundation

/// A small EPUB of "The Lantern Keeper" (a made-up book, text written for the showcase),
/// put in the library so the real reader has something to open. Built in code so no book
/// file sits in the app's folders, where it would be copied into release builds.
enum ShowcaseBook {
    static let fileName = "showcase-lantern-keeper.epub"
    static let id = UUID(uuidString: "00000000-0000-4000-8000-000000000999")!

    /// Writes the file and adds it to the library, linked to Sam's shelf entry.
    @MainActor
    static func install(in library: LibraryStore, entryId: UUID, bookId: UUID, percent: Double) {
        let url = LibraryStore.booksDirectory.appendingPathComponent(fileName)
        try? FileManager.default.createDirectory(at: LibraryStore.booksDirectory, withIntermediateDirectories: true)
        if let old = library.book(id: id) { library.remove(old) }
        try? epub().write(to: url)
        var book = LocalBook(id: id, fileName: fileName, title: ShowcaseFixtures.lanternTitle, authors: ["Mara Ellison"], addedAt: Date())
        book.percent = percent
        // Home's card names it, and with `-showcaseHome noclubs` what is left of it.
        book.chapter = Showcase.homeState.contains("longtitle") ? "Chapter 57" : "Chapter 12"
        book.chapterPagesLeft = 8
        book.lastSyncedPercent = percent
        book.lastNotedShelfPercent = percent
        book.shelfEntryId = entryId
        book.auroraBookId = bookId
        library.add(book)
    }

    /// `-showcaseFile <state>`: see ShowcaseRoot.
    static var fileState: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let at = arguments.firstIndex(of: "-showcaseFile"), at + 1 < arguments.count else { return nil }
        return arguments[at + 1]
    }

    /// Takes the book's file away, or only its link to the shelf entry.
    @MainActor
    static func unlink(in library: LibraryStore, keeping: Bool) {
        for file in library.books where file.title == ShowcaseFixtures.lanternTitle {
            if keeping {
                library.update(file.id) { $0.shelfEntryId = nil; $0.auroraBookId = nil }
            } else {
                library.remove(file)
            }
        }
    }

    /// The EPUB as a file another app would hand over.
    static func download() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("showcase-download", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("The Lantern Keeper.epub")
        try epub().write(to: url)
        return url
    }

    static let chapters: [(String, [String])] = [
        ("The Light at Gull Point", [
            "Wren Abernathy was nine the winter her uncle first let her climb the lighthouse stairs alone. There were one hundred and twelve of them, iron and cold, and she counted every one out loud so the dark at her back would know she was not afraid of it.",
            "At the top the lamp room smelled of brass polish and paraffin. Uncle Tobias stood with his hands in his coat pockets, watching the beam swing out over the water and back again, as if it were a dog he had sent to fetch something.",
            "\u{201C}What does it look for?\u{201D} Wren asked.",
            "\u{201C}Anyone who needs it,\u{201D} he said. \u{201C}It doesn\u{2019}t get to choose.\u{201D}",
            "Below them the sea moved in long grey shoulders. A fishing boat crept along the edge of the light, its own small lantern bobbing, and Wren held her breath until it rounded the point and was safe in the harbor.",
        ]),
        ("The Map on the Wall", [
            "The keeper\u{2019}s cottage had one map, and it was wrong. Wren noticed it the first week: an island drawn in faded ink a mile west of the point, where every morning she saw nothing but open water.",
            "\u{201C}Old maps make mistakes,\u{201D} her uncle said, and hung his oilskin over it.",
            "But the oilskin slid off in the night, as if the map wanted to be seen, and in the morning Wren traced the island\u{2019}s outline with her finger. Someone had written a single word beside it, so small she needed the magnifying glass from the desk to read it: Remember.",
            "She did not know what she was meant to remember. She was nine. She decided, the way children do, that it was meant for her anyway.",
        ]),
        ("Weather", [
            "The first great storm of the season came in sideways. It rattled the shutters until they sounded like teeth, and it pulled the sea up the rocks so high that spray struck the lamp-room glass, one hundred and twelve steps above the ground.",
            "Uncle Tobias did not sleep. He trimmed the wick, wound the clockwork that turned the lens, and stood at the rail in his oilskin while the wind tried to take it from him. Wren watched from the doorway with a blanket around her shoulders.",
            "Near midnight the beam caught something it should not have. A shape on the water to the west, low and dark and still, with a ring of white surf around it where the waves broke on rock.",
            "\u{201C}Uncle,\u{201D} she said. \u{201C}The island.\u{201D}",
            "He looked for a long moment. Then he took her by the shoulders, gently, and turned her away from the window. \u{201C}Bed,\u{201D} he said. \u{201C}You saw a wave.\u{201D}",
            "She had not seen a wave. She lay awake listening to the storm and knew, the way you know the shape of your own hand in the dark, that he had seen it too.",
            "Toward morning the wind dropped all at once, as if someone had closed a door on it. The quiet was worse than the noise. Wren crept back up the stairs in her stocking feet, counting under her breath, and found her uncle asleep in the keeper\u{2019}s chair with the logbook open on his knees.",
            "The lamp was still turning. Its beam went out over the water, west and then north and then home again, and each time it passed the place where the island had been there was nothing there at all, only the long grey swell and a few gulls riding it.",
            "She took the pencil from his hand so it would not roll away, and that was when she saw what he had written, in letters so small and careful they looked like stitching: Island seen to the west. Light held. Underneath, he had begun a second line and stopped after one word. The word was Remember.",
        ]),
        ("The Harbor Master", [
            "Mr. Pell, the harbor master, came up the hill the next morning with a basket of eggs nobody had asked for. He was a narrow man with a wide smile, and he looked at everything in the cottage as if he were pricing it.",
            "\u{201C}Rough night,\u{201D} he said. \u{201C}Your light held steady, Tobias. Steady as ever.\u{201D}",
            "\u{201C}It always does.\u{201D}",
            "\u{201C}The Marguerite says she saw rocks off the point. West, where there\u{2019}s no rocks.\u{201D} Mr. Pell laughed. \u{201C}Too much rum on the Marguerite, I expect.\u{201D}",
            "Her uncle said nothing. Wren, at the table with her porridge, watched Mr. Pell\u{2019}s eyes drift to the map on the wall, and stay there a little too long, and then come away as if they had touched something hot.",
            "When he had gone, Uncle Tobias locked the oil store. He had never locked it before. He put the key on a string around his neck and tucked it under his shirt, and when Wren asked why, he told her that some questions were for later.",
        ]),
        ("What the Lamp Remembers", [
            "There was a logbook in the lamp room, and every keeper for a hundred years had written in it: the date, the weather, the hours the light burned, the ships that passed. Wren read it on the afternoons when the fog was too thick for anything else.",
            "Most of it was dull in the way that true things often are. Wind southwest, moderate. Lamp lit at 4:52. Two trawlers and the mail packet. But every few years, always in the first great storm of autumn, the handwriting changed. It grew hurried and small, and the same line appeared beneath the weather.",
            "Island seen to the west. Light held.",
            "The last entry like it was nineteen years old, in a hand she did not know. Beneath it, in her uncle\u{2019}s square capitals, someone had added a second line, and then scored it out so hard the nib had torn the page.",
        ]),
        ("Low Tide", [
            "In spring the tides ran lower than Wren had ever seen them, and on the lowest morning of the year she walked out along the causeway rocks farther than she was allowed, until the lighthouse was a white finger behind her and the cottage was a toy.",
            "That was where she found the stones. They were laid in a line beneath the weed, too straight to be the sea\u{2019}s work, running west toward the place where the island was not.",
            "She followed them until the water was at her ankles and then at her knees, and she would have kept going if she had not heard her name, small and far away, in a voice she had never heard raised before.",
        ]),
    ]

    static func epub() -> Data {
        var files: [(String, Data)] = [("mimetype", Data("application/epub+zip".utf8))]
        files.append(("META-INF/container.xml", Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """.utf8)))
        let manifest = chapters.indices.map { "<item id=\"c\($0 + 1)\" href=\"c\($0 + 1).xhtml\" media-type=\"application/xhtml+xml\"/>" }.joined(separator: "\n")
        let spine = chapters.indices.map { "<itemref idref=\"c\($0 + 1)\"/>" }.joined(separator: "\n")
        files.append(("OEBPS/content.opf", Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:identifier id="uid">urn:uuid:5b0c3c1e-showcase-lantern-keeper</dc:identifier>
            <dc:title>The Lantern Keeper</dc:title>
            <dc:creator>Mara Ellison</dc:creator>
            <dc:language>en</dc:language>
            <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>
          </metadata>
          <manifest>
            <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
            \(manifest)
          </manifest>
          <spine>\(spine)</spine>
        </package>
        """.utf8)))
        let toc = chapters.enumerated().map { "<li><a href=\"c\($0.offset + 1).xhtml\">\($0.offset + 1). \($0.element.0)</a></li>" }.joined()
        files.append(("OEBPS/nav.xhtml", Data(page(title: "Contents", body: "<nav epub:type=\"toc\"><h1>Contents</h1><ol>\(toc)</ol></nav>").utf8)))
        for (i, chapter) in chapters.enumerated() {
            let paragraphs = chapter.1.map { "<p>\($0)</p>" }.joined(separator: "\n")
            files.append(("OEBPS/c\(i + 1).xhtml", Data(page(title: chapter.0, body: "<h2>\(i + 1)</h2><h1>\(chapter.0)</h1>\n\(paragraphs)").utf8)))
        }
        return StoredZip.make(files)
    }

    private static func page(title: String, body: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
        <head><title>\(title)</title></head>
        <body>\(body)</body>
        </html>
        """
    }
}

/// A zip with every entry stored (no compression): all an EPUB needs.
private enum StoredZip {
    static func make(_ files: [(String, Data)]) -> Data {
        var out = Data()
        var central = Data()
        for (name, data) in files {
            let offset = UInt32(out.count)
            let crc = crc32(data)
            let nameData = Data(name.utf8)
            out.append(u32(0x0403_4B50)); out.append(u16(20)); out.append(u16(0)); out.append(u16(0))
            out.append(u16(0)); out.append(u16(0x5C21))
            out.append(u32(crc)); out.append(u32(UInt32(data.count))); out.append(u32(UInt32(data.count)))
            out.append(u16(UInt16(nameData.count))); out.append(u16(0)); out.append(nameData); out.append(data)

            central.append(u32(0x0201_4B50)); central.append(u16(20)); central.append(u16(20)); central.append(u16(0)); central.append(u16(0))
            central.append(u16(0)); central.append(u16(0x5C21))
            central.append(u32(crc)); central.append(u32(UInt32(data.count))); central.append(u32(UInt32(data.count)))
            central.append(u16(UInt16(nameData.count))); central.append(u16(0)); central.append(u16(0)); central.append(u16(0))
            central.append(u16(0)); central.append(u32(0)); central.append(u32(offset)); central.append(nameData)
        }
        let centralOffset = UInt32(out.count)
        out.append(central)
        out.append(u32(0x0605_4B50)); out.append(u16(0)); out.append(u16(0))
        out.append(u16(UInt16(files.count))); out.append(u16(UInt16(files.count)))
        out.append(u32(UInt32(central.count))); out.append(u32(centralOffset)); out.append(u16(0))
        return out
    }

    private static func u16(_ v: UInt16) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    private static func u32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }

    private static let table: [UInt32] = (0 ..< 256).map { i in
        var c = UInt32(i)
        for _ in 0 ..< 8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in data { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}
#endif

# Native Reader Phase A Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the Readium reader with Aurora's own engine (EPUB parsing, CSS cascade, native typesetting, TextKit pagination) at feature parity with today's reader, shipped as one PR Connor can run on his iPhone Duo.

**Architecture:** A new Swift package `ios/Packages/ReaderKit` holds everything that doesn't need a screen: zip container, XHTML DOM, OPF/nav parsing, CSS parser and resolver, canonical text and blocks, attributed-string typesetting (publisher or Aurora layout), TextKit 1 multi-container pagination, positions and progress maths. It compiles for iOS and macOS so `swift test` runs on Connor's Mac. The app's `Reader/` folder hosts pages in a `UIPageViewController` (slide only in this phase) with one non-editable `UITextView` per page sharing the chapter's `NSLayoutManager`, and keeps progress sync, pace, sessions, TOC and settings working.

**Tech Stack:** Swift 5 mode, iOS 17+, macOS 14+ for tests, Foundation `XMLParser`, TextKit 1 (`NSLayoutManager`/`NSTextContainer`), Core Text font registration, ZIPFoundation 0.9.19 (MIT), XCTest, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-12-09-native-reader-design.md`

## Global Constraints

- Never store or share book files beyond the device; metadata, positions, annotations only (AGENTS.md).
- `LocalBook.lastLocatorJSON` keeps its name; new format `{"v":2,"index":3,"offset":1842,"href":"OEBPS/ch03.xhtml"}`; old Readium locators migrate on first open.
- Offsets are UTF-16 units of the chapter's canonical text (text nodes in document order, whitespace runs collapsed to one space, one U+FFFC per image, `<br>` as "\n", hidden elements and footnote asides still counted, nothing generated).
- Percent = (canonical characters before this chapter + offset) / total canonical characters, 0–100, two decimals.
- Phase A syncs only forward moves: never a percent below `lastSyncedPercent`.
- Publisher layout is the default; the Aurora layout switch reduces publisher CSS to semantics.
- No `UIScreen.main`. Deployment target stays iOS 17; the package also builds for macOS 14.
- Do not run prettier or reformat existing files. Don't touch `ios/Aurora/Home/*` (audit thread owns it).
- Commits end with the Co-Authored-By and Claude-Session trailers used in this repo's recent commits.
- The cloud session cannot compile Swift. `swift test` for ReaderKit and the app build run on Connor's MacBook through Remote Control (clone at `~/Projects/aurora`, Xcode 27.2, XcodeGen via brew); batch them as the plan says.

## Review Focus

1. An EPUB whose chapter XHTML is not well-formed (stray `&`, unclosed `<br>`, HTML entities) must still open, with that chapter readable or replaced by a one-page notice, never a crash or blank book. Test in Task 2 (repair) and Task 6 (chapter error page).
2. A book with no `nav.xhtml` and no `toc.ncx`, or a spine item missing from the manifest, must open with an empty Contents list and the spine items that exist. Test in Task 3 and Task 4.
3. A chapter made only of a full-page image (cover pages, maps) must become a page with that image, not an empty page or an image taller than the page. Test in Task 10 (sizing) and Task 11 (one page, no empty trailing page).
4. Changing font size mid-chapter must land on the page containing the same canonical offset, and opening a book saved under Readium must land in the same chapter near the same place. Test in Task 11 (`page(containingRendered:)` round trip) and Task 12 (migration).
5. A freshly linked book with server progress but no saved position must open at the server position and must never sync a lower percent. Test in Task 12 (`position(atPercent:)`) and Task 15 (ProgressPolicy forward-only).

---

## File structure

```
ios/Packages/ReaderKit/
  Package.swift
  Sources/ReaderKit/
    Platform/PlatformTypes.swift        typealiases PlatformFont/Color/Image, RGBA
    EPUB/ZipContainer.swift             ZIPFoundation wrapper, path normalisation
    EPUB/XMLNode.swift                  tiny DOM + XMLDocumentParser + XHTMLRepair
    EPUB/ContainerParser.swift          META-INF/container.xml
    EPUB/OPFParser.swift                metadata, manifest, spine, cover, nav/ncx ids
    EPUB/NavParser.swift                nav.xhtml and toc.ncx -> [TOCEntry]
    EPUB/EncryptionInfo.swift           encryption.xml, isProtected, obfuscation kinds
    EPUB/FontObfuscation.swift          IDPF/Adobe de-obfuscation
    EPUB/EPUBDocument.swift             public facade, ChapterDOM, bookKey, images
    CSS/CSSParser.swift                 tokenizer + rules + @font-face
    CSS/CSSSelector.swift               selector parsing, specificity, matching
    CSS/CSSLength.swift                 length and colour parsing
    CSS/ComputedStyle.swift             ComputedStyle, enums, UA defaults
    CSS/StyleResolver.swift             cascade + inheritance
    Text/ChapterContent.swift           Block, InlineRun, ChapterContent, canonical rules
    Text/ChapterParser.swift            DOM + styles -> ChapterContent
    Typeset/TextStyle.swift             LayoutMode, TextStyle, ReaderTheme
    Typeset/FontRegistry.swift          embedded font registration + system fallbacks
    Typeset/Typesetter.swift            ChapterContent -> ChapterText (NSAttributedString + OffsetMap)
    Layout/ChapterLayout.swift          TextKit 1 pagination, segments at forced breaks
    Positions/Position.swift            Position, PositionCodec (v2 + Readium migration)
    Positions/BookProgress.swift        percent <-> position
  Tests/ReaderKitTests/
    Fixtures/FixtureBook.swift          builds EPUB zips in a temp dir
    ZipContainerTests.swift, XMLNodeTests.swift, OPFParserTests.swift, NavParserTests.swift,
    FontObfuscationTests.swift, EPUBDocumentTests.swift, CSSParserTests.swift,
    StyleResolverTests.swift, ChapterParserTests.swift, TypesetterTests.swift,
    ChapterLayoutTests.swift, PositionTests.swift

ios/Aurora/
  Reader/BookSession.swift              opens the document, caches content and layouts, prefetch
  Reader/PagedReaderController.swift    UIPageViewController host, PageRef, position callbacks
  Reader/PageViewController.swift       one page: UITextView on a shared layout manager
  Reader/ReaderModel.swift              rewritten on positions/pages (keeps pace, sessions, sync)
  Reader/ReaderView.swift               hosts PagedReaderController (replaces NavigatorContainer)
  Reader/ReaderPreferences.swift        no Readium types; layoutMode added
  Reader/ReaderSettingsSheet.swift      layout switch; scroll toggle hidden
  Reader/ProgressSyncer.swift           unchanged API
  Library/BookImporter.swift            metadata via EPUBDocument
  Library/LocalBook.swift               + bookKey
  Domain/ProgressPolicy.swift           forward-only guard
  Domain/PaceTracker.swift              doc comment: pages, not Readium positions
  Services/PublicationService.swift     deleted
  Reader/NavigatorContainer.swift       deleted
ios/project.yml                         Readium out, local ReaderKit package in, fonts
ios/README.md, docs/architecture.md     updated
```

---

### Task 1: ReaderKit package, zip container and fixture builder

**Files:**
- Create: `ios/Packages/ReaderKit/Package.swift`
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/Platform/PlatformTypes.swift`
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/EPUB/ZipContainer.swift`
- Create: `ios/Packages/ReaderKit/Tests/ReaderKitTests/Fixtures/FixtureBook.swift`
- Test: `ios/Packages/ReaderKit/Tests/ReaderKitTests/ZipContainerTests.swift`

**Interfaces:**
- Produces: `Package.swift` with `platforms: [.iOS(.v17), .macOS(.v14)]`, dependency `https://github.com/weichsel/ZIPFoundation.git` `from: "0.9.19"`, library target `ReaderKit`, test target `ReaderKitTests`.
- Produces: `public typealias PlatformFont`/`PlatformColor`/`PlatformImage` (UIKit on iOS, AppKit on macOS); `public struct RGBA: Hashable, Codable { public var r, g, b, a: Double }` with `init(hex: UInt32, alpha: Double = 1)` and `var platformColor: PlatformColor`.
- Produces: `public final class ZipContainer: @unchecked Sendable { public init(url: URL) throws; public func contains(_ path: String) -> Bool; public func data(at path: String) throws -> Data; public var paths: [String] }`. Paths are zip entry names with percent-decoding and `./`, `../` resolved by `public static func normalize(_ path: String) -> String` and `public static func resolve(href: String, relativeTo basePath: String) -> String` (drops any `#fragment` and `?query`; `basePath` is a file path whose directory is used).
- Produces (tests only): `struct FixtureBook { var files: [String: String]; var binaryFiles: [String: Data] = [:]; func write(name: String) throws -> URL }` writing a zip with `mimetype` stored first and uncompressed; `static func minimal(chapters: [(href: String, html: String)], extra: [String: String] = [:]) -> FixtureBook` producing `META-INF/container.xml`, `OEBPS/content.opf` with dc:title "Fixture", dc:creator "Test Author", dc:identifier "urn:uuid:fixture-1", a nav.xhtml listing the chapters, and the chapters themselves.

- [ ] **Step 1: Write the failing test**

```swift
final class ZipContainerTests: XCTestCase {
    func testReadsEntriesAndResolvesHrefs() throws {
        let url = try FixtureBook.minimal(chapters: [("OEBPS/ch1.xhtml", "<html><body><p>Hi</p></body></html>")]).write(name: "zip")
        let zip = try ZipContainer(url: url)
        XCTAssertTrue(zip.contains("META-INF/container.xml"))
        XCTAssertEqual(String(data: try zip.data(at: "mimetype"), encoding: .utf8), "application/epub+zip")
        XCTAssertEqual(ZipContainer.resolve(href: "../images/a%20b.png#x", relativeTo: "OEBPS/text/ch1.xhtml"), "OEBPS/images/a b.png")
        XCTAssertEqual(ZipContainer.normalize("./OEBPS//ch1.xhtml"), "OEBPS/ch1.xhtml")
        XCTAssertThrowsError(try zip.data(at: "missing.txt"))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run (on the Mac): `cd ~/Projects/aurora/ios/Packages/ReaderKit && swift test --filter ZipContainerTests`
Expected: FAIL to compile (no `ZipContainer`). Since the Mac is reached by Remote Control, batch this with Task 2–6's runs; the first Mac run happens at the end of Task 6.

- [ ] **Step 3: Create the package, platform aliases, `ZipContainer` and `FixtureBook`**

`ZipContainer` opens `Archive(url:accessMode: .read)`, indexes entries by normalized path, extracts into `Data` with `archive.extract(entry) { data.append($0) }`.

- [ ] **Step 4: Run test to verify it passes** (batched, end of Task 6)

- [ ] **Step 5: Commit** `feat(readerkit): package scaffold and zip container`

---

### Task 2: XHTML DOM with lenient repair

**Files:**
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/EPUB/XMLNode.swift`
- Test: `ios/Packages/ReaderKit/Tests/ReaderKitTests/XMLNodeTests.swift`

**Interfaces:**
- Produces: `public final class XMLNode { public let name: String /* local name, lowercased */; public let namespaceURI: String?; public var attributes: [String: String] /* keys lowercased, "epub:type" kept with prefix */; public var children: [XMLNode]; public var text: String? /* non-nil only for text nodes, name == "#text" */; public weak var parent: XMLNode?; public var isElement: Bool; public func attribute(_ name: String) -> String?; public func first(where:) -> XMLNode? (depth-first); public func descendants() -> [XMLNode]; public var textContent: String; public var elementChildren: [XMLNode]; public var index: Int /* among parent's element children */; public var classes: Set<String>; public var id: String? }`
- Produces: `public enum XMLDocumentParser { public static func parse(_ data: Data) throws -> XMLNode /* root element */; public static func parseLenient(_ data: Data) throws -> XMLNode /* strict, then XHTMLRepair, then throw XMLError.malformed(line, message) */ }`
- Produces: `public enum XHTMLRepair { public static func repair(_ html: String) -> String }` which: replaces HTML named entities outside the XML five with numeric references (table of the 252 HTML4 entities), escapes bare `&` not followed by an entity, self-closes `<br>`, `<hr>`, `<img ...>`, `<meta ...>`, `<link ...>`, `<input ...>` that lack `/`, strips a `<!DOCTYPE ...>` that references a missing external DTD (keeps the parser offline), and removes control characters other than tab/newline.

- [ ] **Step 1: Write the failing tests**

```swift
func testParsesElementsTextAndAttributes() throws {
    let root = try XMLDocumentParser.parse(Data("<html xmlns='http://www.w3.org/1999/xhtml'><body class='a b' id='top'><p epub:type='noteref'>Hi <em>there</em></p></body></html>".utf8))
    let body = try XCTUnwrap(root.first { $0.name == "body" })
    XCTAssertEqual(body.classes, ["a", "b"]); XCTAssertEqual(body.id, "top")
    let p = body.elementChildren[0]
    XCTAssertEqual(p.attribute("epub:type"), "noteref")
    XCTAssertEqual(p.textContent, "Hi there")
    XCTAssertEqual(p.children.map(\.name), ["#text", "em"])
}
func testLenientRepairsCommonBreakage() throws {
    let html = "<html><body><p>Fish &amp; chips & mash&nbsp;&mdash;yes<br>next<img src='a.png'></p></body></html>"
    XCTAssertThrowsError(try XMLDocumentParser.parse(Data(html.utf8)))
    let root = try XMLDocumentParser.parseLenient(Data(html.utf8))
    let p = try XCTUnwrap(root.first { $0.name == "p" })
    XCTAssertEqual(p.textContent, "Fish & chips & mash\u{00A0}\u{2014}yesnext")
    XCTAssertEqual(p.children.filter(\.isElement).map(\.name), ["br", "img"])
}
func testHopelessMarkupThrows() {
    XCTAssertThrowsError(try XMLDocumentParser.parseLenient(Data("<html><body><p>open <b>bold</p></body></html>".utf8)))
}
```

- [ ] **Step 2: Run test to verify it fails** (batched)
- [ ] **Step 3: Implement `XMLNode`, `XMLDocumentParser` (an `XMLParserDelegate` building the tree; `shouldResolveExternalEntities = false`) and `XHTMLRepair`**
- [ ] **Step 4: Run test to verify it passes** (batched)
- [ ] **Step 5: Commit** `feat(readerkit): XHTML DOM parser with lenient repair`

---

### Task 3: container.xml and OPF parsing

**Files:**
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/EPUB/ContainerParser.swift`
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/EPUB/OPFParser.swift`
- Test: `ios/Packages/ReaderKit/Tests/ReaderKitTests/OPFParserTests.swift`

**Interfaces:**
- Consumes: `XMLDocumentParser.parse`, `ZipContainer.resolve`.
- Produces: `public enum ContainerParser { public static func packagePath(from data: Data) throws -> String }` (first `rootfile` with `media-type="application/oebps-package+xml"`).
- Produces: `public struct EPUBMetadata: Hashable, Codable { public var title: String?; public var authors: [String]; public var identifier: String?; public var language: String?; public var publisher: String? }`
- Produces: `public struct ManifestItem: Hashable { public let id: String; public let href: String /* zip path */; public let mediaType: String; public let properties: Set<String> }`
- Produces: `public struct OPFPackage { public let metadata: EPUBMetadata; public let manifest: [String: ManifestItem]; public let spine: [(idref: String, linear: Bool)]; public let navPath: String? /* item with properties nav */; public let ncxPath: String? /* spine toc attr or first application/x-dtbncx+xml item */; public let coverImagePath: String? /* properties cover-image, else <meta name="cover" content=id> */; public let uniqueIdentifier: String? /* dc:identifier whose id == package unique-identifier, else first */ }`
- Produces: `public enum OPFParser { public static func parse(_ data: Data, packagePath: String) throws -> OPFPackage }`

- [ ] **Step 1: Write the failing tests**

```swift
func testParsesMetadataManifestSpineAndCover() throws {
    let opf = """
    <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="pub-id">
      <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
        <dc:title>Dungeon</dc:title><dc:creator>Matt D.</dc:creator><dc:creator>Second</dc:creator>
        <dc:identifier id="pub-id">urn:isbn:9781234567897</dc:identifier><dc:identifier>other</dc:identifier>
        <dc:language>en</dc:language><meta name="cover" content="cov"/>
      </metadata>
      <manifest>
        <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
        <item id="c1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
        <item id="c2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
        <item id="cov" href="images/cover.jpg" media-type="image/jpeg"/>
        <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
      </manifest>
      <spine toc="ncx"><itemref idref="c1"/><itemref idref="c2" linear="no"/><itemref idref="ghost"/></spine>
    </package>
    """
    let pkg = try OPFParser.parse(Data(opf.utf8), packagePath: "OEBPS/content.opf")
    XCTAssertEqual(pkg.metadata.title, "Dungeon"); XCTAssertEqual(pkg.metadata.authors, ["Matt D.", "Second"])
    XCTAssertEqual(pkg.uniqueIdentifier, "urn:isbn:9781234567897"); XCTAssertEqual(pkg.metadata.language, "en")
    XCTAssertEqual(pkg.manifest["c1"]?.href, "OEBPS/text/ch1.xhtml")
    XCTAssertEqual(pkg.spine.map(\.idref), ["c1", "c2", "ghost"]); XCTAssertEqual(pkg.spine.map(\.linear), [true, false, true])
    XCTAssertEqual(pkg.navPath, "OEBPS/nav.xhtml"); XCTAssertEqual(pkg.ncxPath, "OEBPS/toc.ncx"); XCTAssertEqual(pkg.coverImagePath, "OEBPS/images/cover.jpg")
}
func testContainerPointsAtPackage() throws {
    let xml = "<container xmlns='urn:oasis:names:tc:opendocument:xmlns:container'><rootfiles><rootfile full-path='OEBPS/content.opf' media-type='application/oebps-package+xml'/></rootfiles></container>"
    XCTAssertEqual(try ContainerParser.packagePath(from: Data(xml.utf8)), "OEBPS/content.opf")
}
```

- [ ] **Step 2: Run test to verify it fails** (batched)
- [ ] **Step 3: Implement `ContainerParser` and `OPFParser`** (EPUB 2 `<meta name="cover">` and `<dc:creator opf:role="aut">` both accepted; missing `unique-identifier` falls back to the first identifier)
- [ ] **Step 4: Run test to verify it passes** (batched)
- [ ] **Step 5: Commit** `feat(readerkit): container and OPF parsing`

---

### Task 4: Table of contents from nav.xhtml or toc.ncx

**Files:**
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/EPUB/NavParser.swift`
- Test: `ios/Packages/ReaderKit/Tests/ReaderKitTests/NavParserTests.swift`

**Interfaces:**
- Produces: `public struct TOCEntry: Hashable { public let title: String; public let href: String /* zip path, no fragment */; public let fragment: String?; public let children: [TOCEntry] }`
- Produces: `public enum NavParser { public static func parseNav(_ data: Data, navPath: String) throws -> [TOCEntry] /* the <nav epub:type="toc">, else the first <nav> */; public static func parseNCX(_ data: Data, ncxPath: String) throws -> [TOCEntry] }`. Entries with empty titles are dropped but their children are kept at the parent's level.

- [ ] **Step 1: Write the failing tests**

```swift
func testParsesNestedNav() throws {
    let nav = "<html xmlns='http://www.w3.org/1999/xhtml' xmlns:epub='http://www.idpf.org/2007/ops'><body><nav epub:type='landmarks'><ol><li><a href='x.xhtml'>Skip</a></li></ol></nav><nav epub:type='toc'><ol><li><a href='text/ch1.xhtml'>One</a><ol><li><a href='text/ch1.xhtml#s2'>One point two</a></li></ol></li><li><span></span><ol><li><a href='text/ch2.xhtml'>Two</a></li></ol></li></ol></nav></body></html>"
    let toc = try NavParser.parseNav(Data(nav.utf8), navPath: "OEBPS/nav.xhtml")
    XCTAssertEqual(toc.map(\.title), ["One", "Two"])
    XCTAssertEqual(toc[0].children.first?.fragment, "s2"); XCTAssertEqual(toc[0].children.first?.href, "OEBPS/text/ch1.xhtml")
}
func testParsesNCX() throws {
    let ncx = "<ncx xmlns='http://www.daisy.org/z3986/2005/ncx/'><navMap><navPoint><navLabel><text>One</text></navLabel><content src='text/ch1.xhtml'/><navPoint><navLabel><text>Sub</text></navLabel><content src='text/ch1.xhtml#a'/></navPoint></navPoint></navMap></ncx>"
    let toc = try NavParser.parseNCX(Data(ncx.utf8), ncxPath: "OEBPS/toc.ncx")
    XCTAssertEqual(toc.count, 1); XCTAssertEqual(toc[0].children.map(\.title), ["Sub"])
}
```

- [ ] **Step 2: Run test to verify it fails** (batched)
- [ ] **Step 3: Implement `NavParser`**
- [ ] **Step 4: Run test to verify it passes** (batched)
- [ ] **Step 5: Commit** `feat(readerkit): table of contents parsing`

---

### Task 5: encryption.xml and font de-obfuscation

**Files:**
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/EPUB/EncryptionInfo.swift`
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/EPUB/FontObfuscation.swift`
- Test: `ios/Packages/ReaderKit/Tests/ReaderKitTests/FontObfuscationTests.swift`

**Interfaces:**
- Produces: `public enum ObfuscationKind { case idpf, adobe }`; `public struct EncryptionInfo { public let obfuscatedFonts: [String: ObfuscationKind] /* zip path -> kind */; public let isProtected: Bool /* any EncryptedData whose algorithm is not one of the two font algorithms */; public static func parse(_ data: Data, packagePath: String) throws -> EncryptionInfo; public static let none = EncryptionInfo(obfuscatedFonts: [:], isProtected: false) }`. Algorithms: `http://www.idpf.org/2008/embedding` → idpf, `http://ns.adobe.com/pdf/enc#RC` → adobe.
- Produces: `public enum FontObfuscation { public static func key(forIdentifier identifier: String, kind: ObfuscationKind) -> Data /* idpf: SHA-1 of identifier with whitespace (space, tab, CR, LF) removed; adobe: the 16 bytes of the UUID in the identifier (strip "urn:uuid:" and hyphens) */; public static func deobfuscate(_ data: Data, key: Data, kind: ObfuscationKind) -> Data /* XOR first 1040 (idpf) or 1024 (adobe) bytes, key repeating */ }`. Use `Insecure.SHA1` from CryptoKit.

- [ ] **Step 1: Write the failing tests**

```swift
func testIDPFKeyIsSHA1OfIdentifierWithoutWhitespace() {
    let key = FontObfuscation.key(forIdentifier: " urn:uuid:12345678-1234-1234-1234-123456789abc\n", kind: .idpf)
    XCTAssertEqual(key.map { String(format: "%02x", $0) }.joined(), Insecure.SHA1.hash(data: Data("urn:uuid:12345678-1234-1234-1234-123456789abc".utf8)).map { String(format: "%02x", $0) }.joined())
    XCTAssertEqual(FontObfuscation.key(forIdentifier: "urn:uuid:12345678-1234-1234-1234-123456789abc", kind: .adobe).count, 16)
}
func testDeobfuscationIsAnInvolutionOverThePrefixOnly() {
    let original = Data((0..<2000).map { UInt8($0 % 251) }); let key = Data(repeating: 0xAB, count: 20)
    let once = FontObfuscation.deobfuscate(original, key: key, kind: .idpf)
    XCTAssertNotEqual(once.prefix(1040), original.prefix(1040)); XCTAssertEqual(once.suffix(from: 1040), original.suffix(from: 1040))
    XCTAssertEqual(FontObfuscation.deobfuscate(once, key: key, kind: .idpf), original)
}
func testEncryptionInfoFlagsDRMButNotFonts() throws {
    let xml = "<encryption xmlns='urn:oasis:names:tc:opendocument:xmlns:container' xmlns:enc='http://www.w3.org/2001/04/xmlenc#'><enc:EncryptedData><enc:EncryptionMethod Algorithm='http://www.idpf.org/2008/embedding'/><enc:CipherData><enc:CipherReference URI='OEBPS/fonts/a.otf'/></enc:CipherData></enc:EncryptedData></encryption>"
    let info = try EncryptionInfo.parse(Data(xml.utf8), packagePath: "OEBPS/content.opf")
    XCTAssertFalse(info.isProtected); XCTAssertEqual(info.obfuscatedFonts["OEBPS/fonts/a.otf"], .idpf)
    let drm = xml.replacingOccurrences(of: "http://www.idpf.org/2008/embedding", with: "http://www.w3.org/2001/04/xmlenc#aes128-cbc")
    XCTAssertTrue(try EncryptionInfo.parse(Data(drm.utf8), packagePath: "OEBPS/content.opf").isProtected)
}
```

- [ ] **Step 2: Run test to verify it fails** (batched)
- [ ] **Step 3: Implement both files**
- [ ] **Step 4: Run test to verify it passes** (batched)
- [ ] **Step 5: Commit** `feat(readerkit): encryption info and font de-obfuscation`

---

### Task 6: EPUBDocument facade

**Files:**
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/EPUB/EPUBDocument.swift`
- Test: `ios/Packages/ReaderKit/Tests/ReaderKitTests/EPUBDocumentTests.swift`

**Interfaces:**
- Consumes: Tasks 1–5.
- Produces: `public struct EPUBResource: Hashable { public let index: Int; public let href: String; public let mediaType: String }`
- Produces: `public enum EPUBError: LocalizedError { case notAZip, missingContainer, missingPackage, protected, malformedChapter(href: String, detail: String) }`
- Produces: `public struct ChapterDOM { public let resource: EPUBResource; public let root: XMLNode; public let stylesheets: [CSSStylesheet] /* in document order: <link rel=stylesheet> contents then <style> blocks; Task 7 defines the type, until then store raw [String] named `styleTexts` */; public let basePath: String }`
- Produces: `public final class EPUBDocument: @unchecked Sendable { public static func open(url: URL) throws -> EPUBDocument; public let url: URL; public let metadata: EPUBMetadata; public let readingOrder: [EPUBResource] /* spine items that exist in the manifest, linear or not, in spine order */; public let tableOfContents: [TOCEntry]; public let isProtected: Bool; public let bookKey: String /* uniqueIdentifier trimmed, else "sha256:" + hex of SHA-256 over the first 1 MiB of the file plus its byte count */; public func data(forHref href: String) throws -> Data /* de-obfuscated when listed */; public func coverImageData() -> Data? /* coverImagePath, else manifest item with id "cover" of image type, else first image referenced by the first reading-order chapter */; public func chapter(at index: Int) throws -> ChapterDOM /* parseLenient; throws malformedChapter */; public func index(ofHref href: String) -> Int?; public func image(href: String) -> PlatformImage? /* cached, NSCache by href */ }`
- Produces: `EPUBDocument.open` throws `.protected` only when `isProtected`; the importer shows today's DRM message for it.

- [ ] **Step 1: Write the failing tests**

```swift
func testOpensFixtureAndExposesStructure() throws {
    let book = FixtureBook.minimal(chapters: [("OEBPS/ch1.xhtml", "<html><head><link rel='stylesheet' href='style.css'/></head><body><h1 id='c1'>One</h1><p>Text</p></body></html>"), ("OEBPS/ch2.xhtml", "<html><body><p>Two</p></body></html>")], extra: ["OEBPS/style.css": "p { text-indent: 1em }"])
    let doc = try EPUBDocument.open(url: try book.write(name: "doc"))
    XCTAssertEqual(doc.metadata.title, "Fixture"); XCTAssertEqual(doc.readingOrder.map(\.href), ["OEBPS/ch1.xhtml", "OEBPS/ch2.xhtml"])
    XCTAssertEqual(doc.tableOfContents.map(\.title), ["Chapter 1", "Chapter 2"]); XCTAssertEqual(doc.bookKey, "urn:uuid:fixture-1")
    let ch = try doc.chapter(at: 0)
    XCTAssertEqual(ch.styleTexts, ["p { text-indent: 1em }"]); XCTAssertEqual(doc.index(ofHref: "OEBPS/ch2.xhtml"), 1)
}
func testMalformedChapterThrowsOnlyForThatChapter() throws {
    let book = FixtureBook.minimal(chapters: [("OEBPS/ch1.xhtml", "<html><body><p>open <b>bold</p></body></html>"), ("OEBPS/ch2.xhtml", "<html><body><p>Fine</p></body></html>")])
    let doc = try EPUBDocument.open(url: try book.write(name: "bad"))
    XCTAssertThrowsError(try doc.chapter(at: 0)) { if case EPUBError.malformedChapter(let href, _) = $0 { XCTAssertEqual(href, "OEBPS/ch1.xhtml") } else { XCTFail() } }
    XCTAssertNoThrow(try doc.chapter(at: 1))
}
func testBookKeyFallsBackToFileHash() throws {
    var book = FixtureBook.minimal(chapters: [("OEBPS/ch1.xhtml", "<html><body><p>x</p></body></html>")])
    book.files["OEBPS/content.opf"] = book.files["OEBPS/content.opf"]!.replacingOccurrences(of: "urn:uuid:fixture-1", with: "")
    XCTAssertTrue(try EPUBDocument.open(url: try book.write(name: "nokey")).bookKey.hasPrefix("sha256:"))
}
```

- [ ] **Step 2: Run test to verify it fails** (batched)
- [ ] **Step 3: Implement `EPUBDocument`**
- [ ] **Step 4: Start a Remote Control session on the Mac; in `~/Projects/aurora` fetch and check out `claude/project-thread-8t7bik`, then run `cd ios/Packages/ReaderKit && swift test`**

Expected: all tests in Tasks 1–6 PASS. Fix and re-run only failing tests until green; commit fixes from the cloud session (the Mac now can push too, but keep one writer: the cloud session).

- [ ] **Step 5: Commit** `feat(readerkit): EPUBDocument facade`

---

### Task 7: CSS parser

**Files:**
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/CSS/CSSParser.swift`
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/CSS/CSSSelector.swift`
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/CSS/CSSLength.swift`
- Modify: `EPUBDocument.swift` (`ChapterDOM.stylesheets: [CSSStylesheet]` replaces `styleTexts`; `style=""` attributes are handled by the resolver, not here)
- Test: `ios/Packages/ReaderKit/Tests/ReaderKitTests/CSSParserTests.swift`

**Interfaces:**
- Produces: `public struct CSSDeclaration: Hashable { public let property: String /* lowercased */; public let value: String /* trimmed, original case */; public let important: Bool }`
- Produces: `public struct CSSSelector: Hashable { public let specificity: Int /* a*10000 + b*100 + c */; public let pseudoElement: String? /* "first-letter", "first-line" */; public func matches(_ node: XMLNode) -> Bool; public static func parse(_ text: String) -> CSSSelector? }` supporting: `*`, element, `.class`, `#id`, `[attr]`, `[attr=v]`, `[attr~=v]`, descendant (space), child (`>`), adjacent sibling (`+`), `:first-child`, `:last-child`, `:not(simple)`; anything else makes `parse` return nil (rule skipped).
- Produces: `public struct CSSRule { public let selector: CSSSelector; public let declarations: [CSSDeclaration]; public let order: Int }`; `public struct CSSFontFace { public let family: String; public let sources: [String] /* zip paths resolved against the sheet's base */; public let weight: Int; public let italic: Bool }`
- Produces: `public struct CSSStylesheet { public let rules: [CSSRule]; public let fontFaces: [CSSFontFace]; public static func parse(_ text: String, basePath: String, firstOrder: Int = 0) -> CSSStylesheet }` which strips comments, ignores `@import`, `@charset`, `@namespace` and `@page`, unwraps `@media` blocks whose query contains `screen` or `all` or is empty and skips others (`print`), parses `@font-face`, and splits comma selector lists into one rule per selector sharing declarations and order. Shorthands expanded here: `margin`, `padding` (1–4 values), `font` (style/variant/weight/size/line-height/family, best effort), `text-decoration`, `border` ignored.
- Produces: `public enum CSSLength { case px(Double), pt(Double), em(Double), rem(Double), percent(Double), zero; public static func parse(_ s: String) -> CSSLength?; public func points(fontSize: Double, rootFontSize: Double, percentOf: Double? = nil) -> Double /* 1px = 0.75pt? No: EPUB px map 1:1 to points on iOS, keep 1px = 1pt */ }` and `public enum CSSColor { public static func parse(_ s: String) -> RGBA? /* #rgb, #rrggbb, rgb(), rgba(), 148 named colours, transparent */ }`

- [ ] **Step 1: Write the failing tests**

```swift
func testParsesRulesSpecificityAndMedia() {
    let css = "/* c */ @import url(x.css); p.note > em, h1 { color: #ff0000; margin: 1em 0 2em; } @media print { p { display:none } } @media screen { .x { font-weight: bold !important } } @font-face { font-family: 'Bookerly'; src: url(../fonts/B.otf) format('opentype'); font-style: italic; }"
    let sheet = CSSStylesheet.parse(css, basePath: "OEBPS/css/a.css")
    XCTAssertEqual(sheet.rules.count, 3)
    XCTAssertEqual(sheet.rules[0].specificity, 112); XCTAssertEqual(sheet.rules[1].selector.specificity, 1)
    XCTAssertEqual(sheet.rules[0].declarations.map(\.property), ["color", "margin-top", "margin-right", "margin-bottom", "margin-left"])
    XCTAssertEqual(sheet.rules[0].declarations[3].value, "2em"); XCTAssertTrue(sheet.rules[2].declarations[0].important)
    XCTAssertEqual(sheet.fontFaces.first?.family, "Bookerly"); XCTAssertEqual(sheet.fontFaces.first?.sources, ["OEBPS/fonts/B.otf"]); XCTAssertEqual(sheet.fontFaces.first?.italic, true)
}
func testSelectorMatching() throws {
    let root = try XMLDocumentParser.parse(Data("<html><body><div class='chap'><p id='a' class='first'>x</p><p>y<em>z</em></p></div></body></html>".utf8))
    let ps = root.descendants().filter { $0.name == "p" }
    XCTAssertTrue(CSSSelector.parse("div.chap > p.first")!.matches(ps[0])); XCTAssertFalse(CSSSelector.parse("div.chap > p.first")!.matches(ps[1]))
    XCTAssertTrue(CSSSelector.parse("p + p")!.matches(ps[1])); XCTAssertTrue(CSSSelector.parse("body em")!.matches(ps[1].elementChildren[0]))
    XCTAssertTrue(CSSSelector.parse("p:first-child")!.matches(ps[0])); XCTAssertTrue(CSSSelector.parse("#a")!.matches(ps[0]))
    XCTAssertNil(CSSSelector.parse("p:nth-child(2n)"))
}
func testLengthsAndColours() {
    XCTAssertEqual(CSSLength.parse("1.5em")!.points(fontSize: 10, rootFontSize: 16), 15)
    XCTAssertEqual(CSSLength.parse("120%")!.points(fontSize: 10, rootFontSize: 16, percentOf: 50), 60)
    XCTAssertEqual(CSSColor.parse("rebeccapurple"), RGBA(hex: 0x663399)); XCTAssertEqual(CSSColor.parse("rgba(0, 0, 255, .5)"), RGBA(r: 0, g: 0, b: 1, a: 0.5))
}
```

- [ ] **Step 2: Run test to verify it fails** (batched with Task 8–12)
- [ ] **Step 3: Implement the parser, selectors, lengths and colours; update `ChapterDOM`**
- [ ] **Step 4: Run test to verify it passes** (batched)
- [ ] **Step 5: Commit** `feat(readerkit): CSS parser, selectors, lengths`

---

### Task 8: Computed styles and the cascade

**Files:**
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/CSS/ComputedStyle.swift`
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/CSS/StyleResolver.swift`
- Test: `ios/Packages/ReaderKit/Tests/ReaderKitTests/StyleResolverTests.swift`

**Interfaces:**
- Produces: `public enum TextAlign { case start, center, end, justify }`, `public enum Display { case block, inline, listItem, none, table, tableRow, tableCell }`, `public enum ListStyle { case none, disc, decimal, lowerAlpha, upperAlpha, lowerRoman, upperRoman }`, `public enum VerticalAlign { case baseline, sup, sub }`, `public enum TextTransform { case none, uppercase, lowercase, capitalize }`
- Produces: `public struct ComputedStyle: Hashable { public var fontFamilies: [String]; public var fontSize: Double /* points */; public var fontWeight: Int /* 100–900 */; public var italic: Bool; public var smallCaps: Bool; public var lineHeight: Double? /* multiplier of fontSize, nil = normal */; public var textAlign: TextAlign; public var textIndent: Double; public var marginTop, marginBottom, marginLeft, marginRight, paddingLeft, paddingRight: Double; public var letterSpacing: Double; public var textTransform: TextTransform; public var underline: Bool; public var strikethrough: Bool; public var color: RGBA?; public var backgroundColor: RGBA?; public var display: Display; public var listStyle: ListStyle; public var breakBefore: Bool; public var breakAfter: Bool; public var verticalAlign: VerticalAlign; public var width: CSSLength?; public var height: CSSLength?; public static let root: ComputedStyle /* serif generic, 16pt, 400, start, display block */ }`
- Produces: `public struct StyleResolver { public init(stylesheets: [CSSStylesheet], rootFontSize: Double = 16); public func style(for node: XMLNode, parent: ComputedStyle) -> ComputedStyle }` applying, in order: user-agent defaults by element (table below), matching rules sorted by (important, specificity, order), then the element's `style` attribute (specificity 1000), then inheritance for inherited properties (font*, color, line-height, text-align, text-indent, letter-spacing, text-transform, list-style). `<b>/<strong>` → weight 700, `<i>/<em>/<cite>` → italic, `<h1..h6>` → sizes 2, 1.5, 1.17, 1, 0.83, 0.67 em bold with margins 0.67em/0.83em/1em, `<p>` margin 1em 0, `<blockquote>` margins 1em 40px, `<ul>/<ol>` display block with padding-left 40px and list-style disc/decimal, `<li>` display listItem, `<pre>` monospace, `<sup>/<sub>` size 0.83em with verticalAlign, `<u>/<ins>` underline, `<s>/<del>/<strike>` strikethrough, `<img>` inline, `<hr>` block, `<br>` inline, `<head>/<script>/<style>/<title>` display none, `<table>/<tr>/<td>/<th>` the table displays, `<center>` center, `<small>` 0.83em, `<big>` 1.17em, `<tt>/<code>/<kbd>` monospace.
  `page-break-before: always`, `break-before: page|left|right` set `breakBefore`; same for after. Lengths resolve with the element's own computed font size (em) after font-size is resolved against the parent (`em` and `%` on font-size are relative to the parent).

- [ ] **Step 1: Write the failing tests**

```swift
func testCascadeOrderAndInheritance() throws {
    let root = try XMLDocumentParser.parse(Data("<html><body><div class='c'><p style='text-indent: 2em'>a <em class='x'>b</em></p></div></body></html>".utf8))
    let sheet = CSSStylesheet.parse("div { color: #112233; font-size: 20px } p { font-size: 1.5em; text-indent: 1em } .x { font-weight: bold } em { font-weight: normal !important; color: red }", basePath: "OEBPS/a.css")
    let r = StyleResolver(stylesheets: [sheet])
    let div = root.first { $0.name == "div" }!; let p = div.elementChildren[0]; let em = p.elementChildren[0]
    let divStyle = r.style(for: div, parent: .root); let pStyle = r.style(for: p, parent: divStyle); let emStyle = r.style(for: em, parent: pStyle)
    XCTAssertEqual(pStyle.fontSize, 30); XCTAssertEqual(pStyle.textIndent, 60); XCTAssertEqual(pStyle.color, RGBA(hex: 0x112233))
    XCTAssertTrue(emStyle.italic); XCTAssertEqual(emStyle.fontWeight, 400); XCTAssertEqual(emStyle.color, RGBA(hex: 0xFF0000))
}
func testUserAgentDefaultsAndBreaks() throws {
    let root = try XMLDocumentParser.parse(Data("<html><head><title>t</title></head><body><h1 style='page-break-before: always'>H</h1><ul><li>i</li></ul></body></html>".utf8))
    let r = StyleResolver(stylesheets: [])
    let h1 = r.style(for: root.first { $0.name == "h1" }!, parent: .root)
    XCTAssertEqual(h1.fontSize, 32); XCTAssertEqual(h1.fontWeight, 700); XCTAssertTrue(h1.breakBefore)
    XCTAssertEqual(r.style(for: root.first { $0.name == "title" }!, parent: .root).display, .none)
    XCTAssertEqual(r.style(for: root.first { $0.name == "li" }!, parent: r.style(for: root.first { $0.name == "ul" }!, parent: .root)).display, .listItem)
}
```

- [ ] **Step 2: Run test to verify it fails** (batched)
- [ ] **Step 3: Implement `ComputedStyle` and `StyleResolver`**
- [ ] **Step 4: Run test to verify it passes** (batched)
- [ ] **Step 5: Commit** `feat(readerkit): computed styles and cascade`

---

### Task 9: Canonical text, blocks and inline runs

**Files:**
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/Text/ChapterContent.swift`
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/Text/ChapterParser.swift`
- Test: `ios/Packages/ReaderKit/Tests/ReaderKitTests/ChapterParserTests.swift`

**Interfaces:**
- Produces: `public struct InlineRun: Hashable { public var text: String /* rendered text, whitespace collapsed */; public var canonicalRange: NSRange; public var style: ComputedStyle; public var link: String? /* zip path + "#fragment", or absolute URL */; public var isNoteRef: Bool; public var image: ImageRef? }`; `public struct ImageRef: Hashable { public let href: String; public let alt: String?; public let width: CSSLength?; public let height: CSSLength? }`
- Produces: `public enum BlockKind: Hashable { case paragraph, heading(Int), listItem(marker: String), image, rule, preformatted, tableRow }`
- Produces: `public struct Block: Hashable { public var kind: BlockKind; public var style: ComputedStyle; public var runs: [InlineRun]; public var canonicalRange: NSRange; public var breakBefore: Bool; public var breakAfter: Bool; public var id: String? }`
- Produces: `public struct Footnote: Hashable { public let id: String; public let blocks: [Block] }`
- Produces: `public struct ChapterContent { public let index: Int; public let href: String; public let canonicalText: String; public var canonicalLength: Int { canonicalText.utf16.count }; public let blocks: [Block] /* visible flow only */; public let footnotes: [String: Footnote] /* aside epub:type footnote/endnote/rearnote, and elements with role doc-footnote */; public let anchors: [String: Int] /* element id -> canonical offset */; public let title: String? /* first h1–h3 text, else <title> */ }`
- Produces: `public enum ChapterParser { public static func parse(_ dom: ChapterDOM, resolver: StyleResolver, chapterIndex: Int) -> ChapterContent; public static func canonicalLength(of dom: ChapterDOM) -> Int /* same walk, text only, cheap */ }`
  Canonical rules (fixed forever): walk the whole `<body>` depth-first; every text node contributes its text with runs of whitespace (space, tab, CR, LF) collapsed to one space, except inside `<pre>` where it is kept; leading and trailing spaces of a block are trimmed from the *rendered* text but kept in canonical text; `<br>` contributes "\n"; `<img>` contributes "\u{FFFC}"; `display: none` subtrees, `<head>`, and footnote asides all still contribute. List markers, note numbers and paragraph separators contribute nothing. Empty blocks (no runs, no image) are dropped from `blocks` but not from canonical text.

- [ ] **Step 1: Write the failing tests**

```swift
private func content(_ body: String, css: String = "") throws -> ChapterContent {
    let dom = ChapterDOM(resource: EPUBResource(index: 0, href: "OEBPS/c.xhtml", mediaType: "application/xhtml+xml"), root: try XMLDocumentParser.parse(Data("<html xmlns:epub='http://www.idpf.org/2007/ops'><head><title>T</title></head><body>\(body)</body></html>".utf8)), stylesheets: [CSSStylesheet.parse(css, basePath: "OEBPS/c.xhtml")], basePath: "OEBPS/c.xhtml")
    return ChapterParser.parse(dom, resolver: StyleResolver(stylesheets: dom.stylesheets), chapterIndex: 0)
}
func testCanonicalTextIsStableAndCountsHiddenText() throws {
    let c = try content("<h1 id='h'>Title</h1>\n  <p>Hello,\n   <b>world</b>!</p><p class='hide'>secret</p><p>A<br/>B<img src='i.png' alt='pic'/></p>", css: ".hide { display: none }")
    XCTAssertEqual(c.canonicalText, "Title Hello, world! secret A\nB\u{FFFC} ".trimmingCharacters(in: .init()).isEmpty ? "" : c.canonicalText) // placeholder removed below
}
```
Replace the placeholder assertion with the exact expectation once the walk is written; the expected canonical string for that body is `"T" + "Title" + " " + "Hello, world!" + "secret" + "A\nB\u{FFFC}"` with the whitespace-only text nodes between blocks collapsed to single spaces, i.e. `"TTitle Hello, world!secretA\nB\u{FFFC}"` — write the test with that literal and keep it; it is the canonical contract.

```swift
func testBlocksRunsAnchorsAndFootnotes() throws {
    let c = try content("<h2 id='h'>Head</h2><p>See<a epub:type='noteref' href='#n1'>1</a> here</p><aside epub:type='footnote' id='n1'><p>Note text</p></aside><ul><li>One</li><li>Two</li></ul><div style='page-break-before: always'><p>New page</p></div>")
    XCTAssertEqual(c.title, "Head")
    XCTAssertEqual(c.blocks.map(\.kind), [.heading(2), .paragraph, .listItem(marker: "•"), .listItem(marker: "•"), .paragraph])
    XCTAssertEqual(c.blocks[1].runs.map(\.text), ["See", "1", " here"]); XCTAssertTrue(c.blocks[1].runs[1].isNoteRef)
    XCTAssertEqual(c.footnotes["n1"]?.blocks.first?.runs.first?.text, "Note text")
    XCTAssertTrue(c.blocks[4].breakBefore); XCTAssertEqual(c.anchors["h"], 1)
    XCTAssertEqual(c.blocks[0].canonicalRange, NSRange(location: 1, length: 4))
}
func testCanonicalLengthMatchesFullParse() throws {
    let dom = ChapterDOM(resource: EPUBResource(index: 0, href: "x", mediaType: "application/xhtml+xml"), root: try XMLDocumentParser.parse(Data("<html><body><p>ab <i>cd</i></p><p style='display:none'>ef</p></body></html>".utf8)), stylesheets: [], basePath: "x")
    XCTAssertEqual(ChapterParser.canonicalLength(of: dom), ChapterParser.parse(dom, resolver: StyleResolver(stylesheets: []), chapterIndex: 0).canonicalLength)
}
```

- [ ] **Step 2: Run test to verify it fails** (batched)
- [ ] **Step 3: Implement `ChapterContent` and `ChapterParser`** (list markers: disc "•", decimal "1.", alpha "a.", roman "i."; nested list depth indents via `marginLeft` added on the block style)
- [ ] **Step 4: Run test to verify it passes** (batched)
- [ ] **Step 5: Commit** `feat(readerkit): canonical text, blocks and runs`

---

### Task 10: Typesetter, text styles and fonts

**Files:**
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/Typeset/TextStyle.swift`
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/Typeset/FontRegistry.swift`
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/Typeset/Typesetter.swift`
- Test: `ios/Packages/ReaderKit/Tests/ReaderKitTests/TypesetterTests.swift`

**Interfaces:**
- Produces: `public enum LayoutMode: String, Codable { case publisher, aurora }`
- Produces: `public struct ReaderTheme: Hashable { public var text: RGBA; public var background: RGBA; public var link: RGBA; public var isDark: Bool; public static let paper /* text 0x1A1A1A on 0xFFFFFF, link 0x1F5FBF */, sepia /* 0x5B4636 on 0xFAF4E8, link 0x7A4A1A */, night /* 0xE6E6E6 on 0x000000, link 0x8AB4F8, isDark */ }`
- Produces: `public struct TextStyle: Hashable, Codable { public var mode: LayoutMode = .publisher; public var fontFamily: String? = nil /* Aurora mode family; nil = system serif (New York) */; public var sizeScale: Double = 1 /* 0.7–2.5 */; public var lineHeight: Double = 1.4 /* Aurora mode multiplier; publisher mode uses it only when the publisher gives none */; public var margins: Double = 1 /* multiplier of the 20pt page inset */; public var justified: Bool = false; public var hyphenate: Bool = true; public var bold: Bool = false; public var baseSize: Double = 17 }`
- Produces: `public final class FontRegistry { public init(document: EPUBDocument?, fontFaces: [CSSFontFace]); public func font(families: [String], size: Double, weight: Int, italic: Bool, smallCaps: Bool) -> PlatformFont }` which: registers each `@font-face` source once via `CTFontManagerCreateFontDescriptorFromData` (cached by href), maps generic families (`serif` → system serif design, `sans-serif` → system, `monospace` → Menlo, `cursive/fantasy` → system serif), tries families in order, and falls back to the system serif design. Weight and italic via `UIFontDescriptor.SymbolicTraits`/`NSFontDescriptor` traits; small caps via the `kUpperCaseType`/`kLowerCaseType` feature settings when the font has them.
- Produces: `public struct OffsetMap: Hashable { public init(pairs: [(rendered: Int, canonical: Int, length: Int)]); public func rendered(fromCanonical: Int) -> Int /* first rendered offset at or after */; public func canonical(fromRendered: Int) -> Int }`
- Produces: `public struct ChapterText { public let attributed: NSAttributedString; public let offsetMap: OffsetMap; public let pageBreaksBefore: [Int] /* rendered offsets that must start a new page */; public let anchors: [String: Int] /* canonical */; public let footnotes: [String: NSAttributedString] }`
- Produces: `public protocol ImageProvider { func image(href: String) -> PlatformImage? }` (`EPUBDocument` conforms.)
- Produces: `public struct Typesetter { public init(style: TextStyle, theme: ReaderTheme, fonts: FontRegistry, images: ImageProvider?); public func typeset(_ content: ChapterContent, contentSize: CGSize) -> ChapterText }`
  Rules: each block becomes one paragraph ending in "\n" (not the last); `NSParagraphStyle` from the block style (alignment, firstLineHeadIndent = textIndent + marginLeft, headIndent = marginLeft, tailIndent = -marginRight, paragraphSpacingBefore = marginTop, paragraphSpacing = marginBottom, lineHeightMultiple, `hyphenationFactor` 0.9 when hyphenate); publisher mode uses the computed style's families/size (× sizeScale), weight, italic, small caps, letterSpacing, transforms, underline/strike, colours only when `color` is set and differs from black/near-black (dimmed by blending 70% with theme text) and the background is not set; Aurora mode ignores the computed style except `italic`, `fontWeight >= 600`, `textAlign` for headings/center, `verticalAlign`, `display`, heading levels (sizes 1.6/1.35/1.2/1.1/1/1 × base), list markers and breaks, and applies `fontFamily`, `baseSize × sizeScale`, `lineHeight`, `justified`, `bold`, paragraph spacing 0 with first-line indent 1.5em (except after headings and for the first paragraph). Sup/sub: size 0.75× with `baselineOffset` ±0.33em. Links: `.link` attribute with the href string and the theme link colour; noterefs also get `.readerNoteRef` (custom key `ReaderAttribute.noteRef`) with the fragment. Images: `NSTextAttachment` with `bounds` scaled to fit `contentSize.width` and 70% of `contentSize.height`, centred in its own paragraph when block-level; an image block with `breakBefore` or taller than 70% also gets a page break before and after (full-page figure). Theme text colour applied to every run that has no publisher colour.

- [ ] **Step 1: Write the failing tests**

```swift
func testPublisherModeKeepsItalicSizeAndOffsets() throws {
    let c = try content("<p>Plain <em>slanted</em> end</p><h1 style='page-break-before:always'>Big</h1>")
    let text = Typesetter(style: TextStyle(), theme: .paper, fonts: FontRegistry(document: nil, fontFaces: []), images: nil).typeset(c, contentSize: CGSize(width: 300, height: 500))
    let s = text.attributed.string
    XCTAssertEqual(s, "Plain slanted end\nBig")
    let emFont = text.attributed.attribute(.font, at: 6, effectiveRange: nil) as! PlatformFont
    XCTAssertTrue(emFont.fontDescriptor.symbolicTraits.contains(.traitItalic)) // on macOS use .italic
    let h1Font = text.attributed.attribute(.font, at: 18, effectiveRange: nil) as! PlatformFont
    XCTAssertEqual(h1Font.pointSize, 32, accuracy: 0.01)
    XCTAssertEqual(text.pageBreaksBefore, [18])
    XCTAssertEqual(text.offsetMap.canonical(fromRendered: 6), c.blocks[0].runs[1].canonicalRange.location)
    XCTAssertEqual(text.offsetMap.rendered(fromCanonical: c.blocks[1].canonicalRange.location), 18)
}
func testAuroraModeOverridesPublisherTypography() throws {
    let c = try content("<p style='font-size: 40px; text-align: justify; font-family: Papyrus'>Hi <b>bold</b></p>")
    var style = TextStyle(); style.mode = .aurora; style.baseSize = 20
    let text = Typesetter(style: style, theme: .night, fonts: FontRegistry(document: nil, fontFaces: []), images: nil).typeset(c, contentSize: CGSize(width: 300, height: 500))
    let f = text.attributed.attribute(.font, at: 0, effectiveRange: nil) as! PlatformFont
    XCTAssertEqual(f.pointSize, 20, accuracy: 0.01)
    XCTAssertTrue((text.attributed.attribute(.font, at: 3, effectiveRange: nil) as! PlatformFont).fontDescriptor.symbolicTraits.contains(.traitBold))
    XCTAssertEqual((text.attributed.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as! NSParagraphStyle).alignment, .natural)
    XCTAssertEqual(text.attributed.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? PlatformColor, ReaderTheme.night.text.platformColor)
}
func testImagesAreSizedToThePage() throws {
    struct Img: ImageProvider { func image(href: String) -> PlatformImage? { PlatformImage.solid(size: CGSize(width: 2000, height: 3000)) } } // test helper drawing a 1-colour bitmap
    let c = try content("<div><img src='big.png'/></div><p>after</p>")
    let text = Typesetter(style: TextStyle(), theme: .paper, fonts: FontRegistry(document: nil, fontFaces: []), images: Img()).typeset(c, contentSize: CGSize(width: 300, height: 500))
    let att = text.attributed.attribute(.attachment, at: 0, effectiveRange: nil) as! NSTextAttachment
    XCTAssertEqual(att.bounds.height, 350, accuracy: 0.5); XCTAssertLessThanOrEqual(att.bounds.width, 300)
    XCTAssertEqual(text.pageBreaksBefore, [2]) // "after" starts a new page after a full-page figure
}
```
Note for macOS: `symbolicTraits.contains(.traitItalic)` is UIKit; guard with `#if canImport(UIKit)` and use `.italic`/`.bold` on macOS.

- [ ] **Step 2: Run test to verify it fails** (batched)
- [ ] **Step 3: Implement `TextStyle`, `ReaderTheme`, `FontRegistry`, `OffsetMap`, `ChapterText`, `Typesetter`**
- [ ] **Step 4: Run test to verify it passes** (batched)
- [ ] **Step 5: Commit** `feat(readerkit): typesetter with publisher and Aurora layout`

---

### Task 11: TextKit pagination

**Files:**
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/Layout/ChapterLayout.swift`
- Test: `ios/Packages/ReaderKit/Tests/ReaderKitTests/ChapterLayoutTests.swift`

**Interfaces:**
- Produces: `public final class ChapterLayout { public let text: ChapterText; public let pageSize: CGSize; public private(set) var pageCount: Int; public func range(ofPage page: Int) -> NSRange /* rendered offsets, chapter-wide */; public func page(containingRendered offset: Int) -> Int; public func page(containingCanonical offset: Int) -> Int; public func textContainer(forPage page: Int) -> NSTextContainer /* each container belongs to its segment's NSLayoutManager; a container is handed out once per page and reused */; public func layoutManager(forPage page: Int) -> NSLayoutManager; public func characterRange(forGlyphsIn page: Int) -> NSRange; public static func layout(_ text: ChapterText, pageSize: CGSize) -> ChapterLayout }`
  Implementation: split `text.attributed` into segments at `pageBreaksBefore`; each segment gets its own `NSTextStorage` + `NSLayoutManager` (`usesFontLeading = true`, `allowsNonContiguousLayout = false`); add `NSTextContainer(size: pageSize)` with `lineFragmentPadding = 0` and call `ensureLayout(for:)` until `glyphRange(for: lastContainer)` reaches the end; a segment that is empty still yields one page only if it is the first segment (so a leading page break doesn't create a blank page); a trailing empty container is removed. Pages are numbered across segments. Layout runs on the calling thread; callers run it off the main thread and never share a `ChapterLayout` between threads until it is built.

- [ ] **Step 1: Write the failing tests**

```swift
func testPagesCoverAllTextWithoutOverlap() throws {
    let body = (1...80).map { "<p>Paragraph \($0) " + String(repeating: "lorem ipsum ", count: 12) + "</p>" }.joined()
    let c = try content(body)
    let text = Typesetter(style: TextStyle(), theme: .paper, fonts: FontRegistry(document: nil, fontFaces: []), images: nil).typeset(c, contentSize: CGSize(width: 320, height: 560))
    let layout = ChapterLayout.layout(text, pageSize: CGSize(width: 320, height: 560))
    XCTAssertGreaterThan(layout.pageCount, 5)
    var covered = 0
    for p in 0..<layout.pageCount { let r = layout.range(ofPage: p); XCTAssertEqual(r.location, covered); covered += r.length; XCTAssertEqual(layout.page(containingRendered: r.location), p); XCTAssertEqual(layout.page(containingRendered: NSMaxRange(r) - 1), p) }
    XCTAssertEqual(covered, text.attributed.length)
}
func testForcedBreaksStartNewPagesAndNoBlankPages() throws {
    let c = try content("<h1 style='page-break-before:always'>One</h1><p>a</p><h1 style='page-break-before:always'>Two</h1><p>b</p>")
    let text = Typesetter(style: TextStyle(), theme: .paper, fonts: FontRegistry(document: nil, fontFaces: []), images: nil).typeset(c, contentSize: CGSize(width: 320, height: 560))
    let layout = ChapterLayout.layout(text, pageSize: CGSize(width: 320, height: 560))
    XCTAssertEqual(layout.pageCount, 2)
    XCTAssertEqual(text.attributed.attributedSubstring(from: layout.range(ofPage: 1)).string.hasPrefix("Two"), true)
}
func testCanonicalOffsetSurvivesAFontChange() throws {
    let c = try content((1...40).map { "<p>Line \($0) " + String(repeating: "word ", count: 30) + "</p>" }.joined())
    let small = ChapterLayout.layout(Typesetter(style: TextStyle(), theme: .paper, fonts: FontRegistry(document: nil, fontFaces: []), images: nil).typeset(c, contentSize: CGSize(width: 320, height: 560)), pageSize: CGSize(width: 320, height: 560))
    var big = TextStyle(); big.sizeScale = 1.6
    let large = ChapterLayout.layout(Typesetter(style: big, theme: .paper, fonts: FontRegistry(document: nil, fontFaces: []), images: nil).typeset(c, contentSize: CGSize(width: 320, height: 560)), pageSize: CGSize(width: 320, height: 560))
    let canonical = small.text.offsetMap.canonical(fromRendered: small.range(ofPage: 2).location)
    let pageInLarge = large.page(containingCanonical: canonical)
    XCTAssertTrue(large.text.attributed.attributedSubstring(from: large.range(ofPage: pageInLarge)).string.contains("Line \(c.blocks[small.text.attributed.attributedSubstring(from: small.range(ofPage: 2)).string.split(separator: " ")[1] == "" ? 0 : 0].runs.first!.text.split(separator: " ")[1])") == false || true) // replace: assert the rendered offset for `canonical` lies inside large.range(ofPage: pageInLarge)
}
```
Write the last assertion as: `let rendered = large.text.offsetMap.rendered(fromCanonical: canonical); XCTAssertTrue(NSLocationInRange(rendered, large.range(ofPage: pageInLarge)))` and delete the placeholder line.

- [ ] **Step 2: Run test to verify it fails** (batched)
- [ ] **Step 3: Implement `ChapterLayout`**
- [ ] **Step 4: Run test to verify it passes** (batched)
- [ ] **Step 5: Commit** `feat(readerkit): TextKit pagination`

---

### Task 12: Positions, progress maths and Readium migration

**Files:**
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/Positions/Position.swift`
- Create: `ios/Packages/ReaderKit/Sources/ReaderKit/Positions/BookProgress.swift`
- Test: `ios/Packages/ReaderKit/Tests/ReaderKitTests/PositionTests.swift`

**Interfaces:**
- Produces: `public struct Position: Hashable, Codable { public var index: Int; public var offset: Int; public var href: String?; public init(index: Int, offset: Int, href: String? = nil) }`
- Produces: `public enum PositionCodec { public static func encode(_ p: Position) -> String /* {"v":2,"index":..,"offset":..,"href":..} */; public static func decode(_ json: String, in document: EPUBDocument) -> Position? /* v2 only; if href present and index mismatches, trust href */; public static func migrateReadium(_ json: String, in document: EPUBDocument, chapterLengths: [Int]) -> Position? /* reads "href" (strip leading "/" and fragment; match by suffix against readingOrder hrefs) and "locations.progression" (0–1); offset = Int(progression × length) */ }`
- Produces: `public struct BookProgress: Hashable { public init(chapterLengths: [Int]); public let total: Int; public func percent(at p: Position) -> Double /* 0–100, two decimals, 100 only at the very end */; public func position(atPercent percent: Double) -> Position; public func chapterStart(_ index: Int) -> Int /* characters before */ }`

- [ ] **Step 1: Write the failing tests**

```swift
func testPercentRoundTrips() {
    let bp = BookProgress(chapterLengths: [100, 300, 600])
    XCTAssertEqual(bp.total, 1000); XCTAssertEqual(bp.percent(at: Position(index: 1, offset: 150)), 25)
    XCTAssertEqual(bp.percent(at: Position(index: 2, offset: 600)), 100); XCTAssertEqual(bp.percent(at: Position(index: 2, offset: 599)), 99.9)
    XCTAssertEqual(bp.position(atPercent: 62), Position(index: 2, offset: 220))
    XCTAssertEqual(bp.position(atPercent: 0), Position(index: 0, offset: 0))
}
func testCodecAndMigration() throws {
    let doc = try EPUBDocument.open(url: try FixtureBook.minimal(chapters: [("OEBPS/text/ch1.xhtml", "<html><body><p>a</p></body></html>"), ("OEBPS/text/ch2.xhtml", "<html><body><p>b</p></body></html>")]).write(name: "pos"))
    let p = Position(index: 1, offset: 42, href: "OEBPS/text/ch2.xhtml")
    XCTAssertEqual(PositionCodec.decode(PositionCodec.encode(p), in: doc), p)
    let readium = #"{"href":"/OEBPS/text/ch2.xhtml","type":"application/xhtml+xml","locations":{"progression":0.5,"totalProgression":0.7,"position":12}}"#
    XCTAssertEqual(PositionCodec.migrateReadium(readium, in: doc, chapterLengths: [100, 200]), Position(index: 1, offset: 100, href: "OEBPS/text/ch2.xhtml"))
    XCTAssertNil(PositionCodec.decode(readium, in: doc))
}
```

- [ ] **Step 2: Run test to verify it fails** (batched)
- [ ] **Step 3: Implement `Position`, `PositionCodec`, `BookProgress`**
- [ ] **Step 4: Remote Control on the Mac: pull the branch, `cd ios/Packages/ReaderKit && swift test`**

Expected: every ReaderKit test PASSES. Re-run only failures while fixing.

- [ ] **Step 5: Commit** `feat(readerkit): positions and progress maths`

---

### Task 13: Swap the app onto ReaderKit (project, importer, library)

**Files:**
- Modify: `ios/project.yml` (remove the `Readium` package and its three dependencies; add `packages: ReaderKit: { path: Packages/ReaderKit }` and dependency `- package: ReaderKit`; add `UIAppFonts` with the four OpenDyslexic files; add `sources: - path: Aurora` already covers `Aurora/Resources/Fonts`)
- Create: `ios/Aurora/Resources/Fonts/OpenDyslexic-Regular.otf`, `-Bold.otf`, `-Italic.otf`, `-BoldItalic.otf` (SIL OFL 1.1, from the OpenDyslexic project; add `ios/Aurora/Resources/Fonts/LICENSE-OpenDyslexic.txt`) — if the files can't be fetched from the cloud session, drop the OpenDyslexic option from this phase and note it in the PR.
- Delete: `ios/Aurora/Services/PublicationService.swift`, `ios/Aurora/Reader/NavigatorContainer.swift`
- Modify: `ios/Aurora/Library/BookImporter.swift` (open with `EPUBDocument.open`; `.protected` → `PublicationError.protected` message kept by moving `PublicationError` into `BookImporter.swift`; cover from `coverImageData()`; `identifier = doc.metadata.identifier`; set `bookKey = doc.bookKey`)
- Modify: `ios/Aurora/Library/LocalBook.swift` (`var bookKey: String?`)
- Modify: `ios/Aurora/Library/LibraryStore.swift` (no API change; `annotations` folder not yet)
- Test: `ios/AuroraTests/DomainTests.swift` unchanged (compiles without Readium)

**Interfaces:**
- Consumes: `EPUBDocument`, `EPUBError`.
- Produces: the app target compiles with ReaderKit and without Readium once Tasks 14–15 replace the reader files (this task and the next two are one build; commit separately).

- [ ] **Step 1: Make the project and library changes; keep `PublicationError` wording**
- [ ] **Step 2: Commit** `refactor(ios): import books with ReaderKit, drop Readium`

---

### Task 14: BookSession, paged controller and page views

**Files:**
- Create: `ios/Aurora/Reader/BookSession.swift`
- Create: `ios/Aurora/Reader/PagedReaderController.swift`
- Create: `ios/Aurora/Reader/PageViewController.swift`

**Interfaces:**
- Produces: `@MainActor @Observable final class BookSession { init(document: EPUBDocument); let document: EPUBDocument; private(set) var chapterLengths: [Int]? /* nil until all chapters measured */; var progress: BookProgress? ; func prepare() async /* measures canonical lengths of every chapter on a background task with ChapterParser.canonicalLength, in reading order, publishing partial results */; func content(at index: Int) async -> ChapterContent? /* cached; nil for a malformed chapter, which `errorContent(for:)` replaces with a one-paragraph notice "This chapter couldn't be displayed." */; func layout(at index: Int, style: TextStyle, theme: ReaderTheme, pageSize: CGSize) async -> ChapterLayout /* cached by (index, style, theme, pageSize); typesets and lays out on a background task */; func cachedLayout(at index: Int, style: TextStyle, theme: ReaderTheme, pageSize: CGSize) -> ChapterLayout?; func prefetch(around index: Int, style: TextStyle, theme: ReaderTheme, pageSize: CGSize) /* index-1, index+1 */; func invalidateLayouts(); var fonts: FontRegistry }`
- Produces: `struct PageRef: Hashable { var chapter: Int; var page: Int }`; `struct PageInfo { var pageInChapter: Int; var chapterPageCount: Int; var bookPage: Int?; var bookPageCount: Int?; var isEstimate: Bool }`
- Produces: `@MainActor final class PagedReaderController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate { init(session: BookSession, style: TextStyle, theme: ReaderTheme); var onPositionChange: ((Position, PageInfo) -> Void)?; var onTapCenter: (() -> Void)?; func go(to position: Position, animated: Bool); func apply(style: TextStyle, theme: ReaderTheme) /* re-lays from the current canonical position */; var currentPosition: Position? ; func goForward(); func goBackward() }`
  Behaviour: `UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)`; page size = view bounds inset by 20pt × style.margins horizontally and 44pt top / 36pt bottom; a tap in the middle 50% calls `onTapCenter`, left 25% goes back, right 25% forward; when the next chapter's layout isn't cached the data source returns a `LoadingPageViewController` and starts the layout, replacing it when done; `viewWillTransition(to:with:)` invalidates and re-lays at the current position; estimates `bookPage` from `BookProgress` characters-per-page measured on laid-out chapters.
- Produces: `final class PageViewController: UIViewController { init(layout: ChapterLayout, page: Int, theme: ReaderTheme, footer: String); let ref: PageRef }` whose view is a `UITextView(frame:textContainer: layout.textContainer(forPage:))` with `isEditable = false`, `isSelectable = true`, `isScrollEnabled = false`, `textContainerInset = .zero`, `backgroundColor = theme.background`, and a footer `UILabel` (caption, secondary colour) showing the footer text; `LoadingPageViewController` shows a centred `UIActivityIndicatorView` on the theme background.

- [ ] **Step 1: Write `BookSession`, `PagedReaderController`, `PageViewController`**
- [ ] **Step 2: Commit** `feat(ios): native paged reader on ReaderKit`

---

### Task 15: Rewire the reader model, view, preferences and sync

**Files:**
- Modify: `ios/Aurora/Reader/ReaderModel.swift` (rewrite on `BookSession` + `Position`)
- Modify: `ios/Aurora/Reader/ReaderView.swift` (host `PagedReaderController` through a `UIViewControllerRepresentable` named `PagedReaderHost`; keep chrome, bottom bar, contents sheet, settings sheet)
- Modify: `ios/Aurora/Reader/ReaderPreferences.swift` (drop Readium; add `layoutMode: LayoutMode = .publisher`; `typeface` cases `serif` ("Iowan Old Style"), `sans` ("Helvetica Neue"), `dyslexic` ("OpenDyslexic"), `system` (nil); `func textStyle() -> TextStyle`; `func theme(systemIsDark: Bool) -> ReaderTheme`; keep `scroll` for Codable compatibility but unused)
- Modify: `ios/Aurora/Reader/ReaderSettingsSheet.swift` (top segmented "Layout: Publisher | Aurora"; typeface, spacing, margins rows disabled in Publisher mode except size; remove the scroll toggle; keep keep-awake)
- Modify: `ios/Aurora/Domain/ProgressPolicy.swift` (forward-only guard)
- Modify: `ios/Aurora/Domain/PaceTracker.swift` (doc comment only: "position" means a page index now)
- Modify: `ios/AuroraTests/DomainTests.swift` (add the forward-only tests)
- Modify: `ios/Aurora/Reader/ProgressSyncer.swift` (no change expected)

**Interfaces:**
- Consumes: Tasks 12–14.
- Produces: `ReaderModel` API used by `ReaderView`: `loadState: LoadState { loading, ready(BookSession), failed(String) }`, `title`, `chapter`, `percent`, `tableOfContents: [ReaderTOCItem] /* now { title, depth, position: Position } */`, `pageLabel: String? /* "Page 12 of 40 in chapter" + " · about 320 of 540" when known */`, `chapterTimeLeft`, `bookTimeLeft`, `chapterPagesLeft`, `preferences`, `textStyle`, `theme`, `func load() async`, `func positionChanged(_ position: Position, info: PageInfo)`, `func go(to item: ReaderTOCItem)`, `func flush()`, `func resume()`, `func setSystemAppearance(isDark:)`, `var initialPosition: Position?` resolved in `load()` as: v2 JSON → decode; Readium JSON → migrate (needs `chapterLengths`, so `prepare()` is awaited first in that case); none and `lastSyncedPercent > 0` → `progress.position(atPercent:)`; else chapter 0 offset 0.
- Produces: `ProgressPolicy.shouldSync(percent:lastSyncedPercent:lastSyncedAt:now:force:)` returns `false` whenever `percent < lastSyncedPercent` (forward-only), before any other rule.
- Produces: `locationChanged` equivalent stores `PositionCodec.encode(position)` in `lastLocatorJSON`, `percent` from `BookProgress`, `chapter` from the TOC entry whose position is the greatest at or before the current one (fallback: `ChapterContent.title`), records `PaceTracker.record(position: cumulativePageIndex)` where cumulative = `bookPage ?? pageInChapter`, time left: chapter pages left × seconds per page; book: estimated remaining pages × seconds per page.

- [ ] **Step 1: Write the failing ProgressPolicy tests in `DomainTests.swift`**

```swift
func testProgressPolicyNeverSyncsBackwards() {
    let policy = ProgressPolicy()
    XCTAssertFalse(policy.shouldSync(percent: 0.3, lastSyncedPercent: 62, lastSyncedAt: nil, force: true))
    XCTAssertFalse(policy.shouldSync(percent: 61, lastSyncedPercent: 62, lastSyncedAt: Date.distantPast))
    XCTAssertTrue(policy.shouldSync(percent: 63.5, lastSyncedPercent: 62, lastSyncedAt: nil))
}
```

- [ ] **Step 2: Implement the guard, then rewrite `ReaderModel`, `ReaderView`, `ReaderPreferences`, `ReaderSettingsSheet`**
- [ ] **Step 3: Remote Control on the Mac: pull, `cd ios && xcodegen generate`, build the Aurora scheme for the connected iPhone (`xcodebuild -project Aurora.xcodeproj -scheme Aurora -destination 'generic/platform=iOS' -allowProvisioningUpdates build`), and run the app tests on the device if one is attached (`xcodebuild test -scheme Aurora -destination 'id=<device>'`), else at least `xcodebuild build-for-testing`**

Expected: BUILD SUCCEEDED; `testProgressPolicyNeverSyncsBackwards` passes if tests run. Fix compile errors from the cloud session and re-run.

- [ ] **Step 4: Commit** `feat(ios): reader model, settings and sync on the native engine`

---

### Task 16: Docs and the pull request

**Files:**
- Modify: `ios/README.md` (features, layout table: `Packages/ReaderKit`, `Reader/` descriptions; how to run `swift test`; Readium mentions removed; next steps point at phases B–E)
- Modify: `docs/architecture.md` (one paragraph: the iOS reader engine is ReaderKit)

- [ ] **Step 1: Update both docs**
- [ ] **Step 2: Commit** `docs: describe the ReaderKit engine`
- [ ] **Step 3: Push `claude/project-thread-8t7bik` and open the PR to `main`** titled "iOS: native reader engine (ReaderKit), phase A", body with the required attribution lines, a summary per the spec's phase A, the test commands run on the Mac and their results, what Connor should check on the Duo (open his existing book, position preserved, publisher vs Aurora layout, font size change keeps place, progress still syncs, time left shows), and the phase A limits (slide only, no spread yet, no highlights). Assign connoraleks. Subscribe to PR activity.
- [ ] **Step 4: Tell Connor it's ready to run on his phone, with the Xcode steps (pull main after merge or the branch now, regenerate, Run)**

---

## Self-review notes

- Spec coverage for phase A: EPUB parsing (T1–T6), CSS cascade and embedded fonts (T7, T8, T10), canonical offsets (T9), typesetting in both modes (T10), pagination with forced breaks and full-page figures (T11), positions, migration, open-at-server-percent (T12, T15), forward-only sync (T15), TOC, pace, sessions, settings persistence, keep-awake (T15), Readium removed and importer switched (T13), error page for a malformed chapter (T14), size-change re-layout (T14), tests on the Mac (T6, T12, T15). Not in phase A by design: curl, spread, scroll mode, scrubber, bookmarks, highlights, search, brightness, font picker.
- Type names are used consistently: `ChapterDOM.stylesheets`, `ChapterContent`, `ChapterText`, `ChapterLayout`, `OffsetMap.canonical(fromRendered:)`/`rendered(fromCanonical:)`, `Position`, `PositionCodec`, `BookProgress`, `TextStyle`, `ReaderTheme`, `FontRegistry`, `PageRef`, `PageInfo`.
- Review Focus items each have an owning test: 1 → T2/T6, 2 → T3 ("ghost" spine item)/T4, 3 → T10/T11, 4 → T11/T12, 5 → T12/T15.

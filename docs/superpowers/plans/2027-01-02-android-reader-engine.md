# Android reading engine Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Gradle module, `reader`, that opens an EPUB, finds the same text and places in it as the iPhone's ReaderKit, and lays any chapter out into pages a phone can draw.

**Architecture:** A port of ReaderKit in Kotlin, file by file, with no Android import in its parsing half and no knowledge of the app. What the iPhone's engine answers for a set of small chapters and two free books is stored beside ReaderKit's tests as plain text; ReaderKit's own test keeps that file true and the Kotlin tests compare themselves with it. Pages are made with one `StaticLayout` per paragraph, as the trial proved.

**Tech Stack:** Kotlin, Android's `StaticLayout`, `android.graphics`, JUnit 4, Robolectric with native graphics. Swift and `swift test` for the answers. No new library.

**Spec:** `docs/superpowers/specs/2027-01-02-android-reader-design.md` (part 1, "the engine" and "First task"). The page on screen, the curl and the controls are the next plan; files, places and the account the one after. Nothing in this plan is visible in the app.

## Global Constraints

- Canonical text is what places are stored against: nothing may change it. Offsets are UTF-16.
- `minSdk` 29. Package `live.bookworms.reader`. The engine never imports the app or `rules`.
- Same results on every phone: no use of the phone's own XML parser or zip reader, which differ between Android versions and the computer.
- No book is committed. The two books come from npm packages (`epub` 0.1.0: Alice; `epubjs` 0.2.3: Moby-Dick), checked by their sums.
- iPhone source isn't touched; only its package's tests.
- Nothing about a book goes to a log.

## Files

`ios/Packages/ReaderKit/Tests/ReaderKitTests/AnswersTest.swift` (writes and checks), `.../Answers/chapters.json` (the small chapters), `.../Answers/{chapters,alice,moby-dick}.txt` (the answers), `Package.swift` (excludes `Answers`).

`android/reader/src/main/kotlin/live/bookworms/reader/`:
`book/` Bytes.kt (`ByteSource`), Zip.kt, Paths.kt, Xml.kt, Entities.kt, Opf.kt, Nav.kt, Encryption.kt, Book.kt ·
`css/` Length.kt, Color.kt, Css.kt, Selector.kt, Style.kt, StyleResolver.kt ·
`text/` ChapterContent.kt, ChapterParser.kt ·
`place/` Position.kt, BookProgress.kt ·
`page/` TextStyle.kt, OffsetMap.kt, Fonts.kt, Pictures.kt, Svg.kt, Typesetter.kt, ChapterPages.kt.

Tests carry the names of ReaderKit's: `XmlTest`, `ZipTest`, `OpfTest`, `NavTest`, `BookTest`, `FontObfuscationTest`, `CssTest`, `StyleResolverTest`, `ChapterParserTest`, `PositionTest`, `SvgTest`, `TypesetterTest`, `ChapterPagesTest`, plus `AnswersTest` and `EveryPageTest`.

## Review Focus

- A book whose zip has a stray entry (`../x`, an absolute path, two of the same name): it opens, as on the iPhone. (`ZipTest`)
- A chapter that is broken beyond repair in an otherwise good book: that chapter throws `BookError.Chapter`, the others open. (`BookTest`)
- A picture of 8,000 x 12,000 pixels: laid out from its header, decoded no larger than the page. (`PicturesTest`)
- One paragraph longer than a page, a picture and a glyph taller than the page, an empty chapter, a chapter of only a picture: every character is on exactly one page and a page always moves on. (`ChapterPagesTest`)
- A damaged or missing embedded font: the phone's serif stands in, and no exception. (`FontsTest`)

---

### Task 1: The iPhone engine's answers

**Produces:** the text format below, read by Task 5 and 7.

```
book <bookKey>|<title>|<authors joined ;>|<language>|<cover bytes or ->
mark <type> <href>#<fragment>
toc <depth> <href>#<fragment> <title>
chapter <index> <href> linear=<0|1> length=<utf16> sha=<first 16 hex of SHA-256 of the text> title=<title or ->
 at <anchor> <offset>                       (sorted by name)
 style <n> <every field of ComputedStyle>   (the first time it is met in the file)
 <kind> <start>+<length> s<n> [id=] [break] [end]
  run <start>+<length> s<n> [text="" when generated] [link=] [note] [image=href,w,h,alt]   (left out when one plain run covers the block in the block's own style)
 foot <id>                                  (its blocks follow, indented the same way)
 para <align> first= head= tail= before= after= line= top= size=     (spacing, per block, for the small chapters and Alice)
```
Numbers have at most three decimals. Text is escaped (`\n`, `\u{…}` for what isn't printable).

- [ ] Write `chapters.json`: about forty `{name, css, body}` covering ReaderKit's own test bodies and each rule of the parser, resolver and typesetter once: collapsing and `pre`, `br`, hidden, footnotes and endnotes, nested and lettered and Roman lists, tables, `::before`, percent widths, margins collapsing, padding and `min-height`, page breaks, small capitals, text-transform, entities, HTML-style tags, bare ampersands, surrogate pairs, CDATA, comments, undeclared `epub:`.
- [ ] Write `AnswersTest.swift`: builds the lines, compares them with the stored file, names the first line that differs; `READER_ANSWERS=write` writes instead. The `para` lines are checked only where AppKit is. Books come from `READER_BOOKS`, else are fetched once to the temporary folder with `curl` and `tar` and checked by sum; a fetch that fails skips the books, never the small chapters.
- [ ] Run it in `swift:6.1` against a copy of the parsing half (`import FoundationXML` added to the copy). Expected: files written, a second run passes, an edited line fails and is named.
- [ ] Commit.

### Task 2: The module, and XML

**Produces:** `class XmlNode(name, attributes, text)` with `children`, `parent`, `attribute()`, `first {}`, `descendants()`, `textContent`, `elementChildren`, `index`, `previousElementSibling`, `isLastElementChild`, `classes`, `id`, `semanticTypes`; `object Xml { parse(String), parseLenient(ByteArray): XmlNode }` throwing `XmlError(line)`; `object XhtmlRepair { repair, numericEntities }`.

- [ ] `android/reader/build.gradle.kts` (Android library, the app's test options), `include(":reader")`, the two books as `ivy` test dependencies like `readerPackages`, `.github/workflows/android.yml` runs the module's tests and watches `ios/Packages/ReaderKit/Tests/ReaderKitTests/Answers`.
- [ ] `XmlTest`: ReaderKit's four XML tests, then: mismatched tag, unquoted attribute, bare `&` and text after the root fail strictly and pass or fail after repair as on the iPhone; `\r\n` becomes `\n`; line breaks in attributes become spaces; CDATA and comments; a DOCTYPE with an internal subset; entities never recurse. Fails, then a hand-written strict parser over the string passes.
- [ ] Commit.

### Task 3: Opening a book

**Consumes:** Task 2. **Produces:** `interface ByteSource { val size: Long; fun read(from: Long, count: Int): ByteArray }`, `FileBytes(File)`, `MemoryBytes(ByteArray)`; `object Paths { normalize, resolve(href, base), fragment }`; `class Book { metadata, readingOrder: List<Resource>, contents: List<ContentsEntry>, landmarks, key; data(href), indexOf(href), chapter(index): ChapterDom, cover(): ByteArray? ; companion open(ByteSource) }`; `sealed class BookError(message)`: `NotABook` "This file isn't an EPUB.", `MissingParts` "This EPUB is missing parts it needs to open.", `Protected` "This book is DRM-protected.", `Chapter(href)`.

- [ ] Carry over `ZipContainerTests`, `ByteSourceTests`, `OPFParserTests`, `NavParserTests`, `FontObfuscationTests`, `EPUBDocumentTests` with `FixtureBook` in Kotlin, and the Review Focus lines for zips and broken chapters. Fail, implement, pass, commit.

### Task 4: CSS

**Produces:** `Length`, `Rgba`, `Stylesheet.parse(text, base, firstOrder)`, `FontFace`, `Selector`, `ComputedStyle`, `StyleResolver(sheets).style(node, parent)`, `.generated(pseudo, node, style)`.

- [ ] Carry over `CSSParserTests`, `StyleResolverTests`. Fail, implement, pass, commit.

### Task 5: Chapters, places, and the same answers

**Produces:** `ChapterParser.parse(dom): ChapterContent`, `.canonicalLength(dom)`, `Position(index, offset, href)` with `encode()` and `Position.decode(json, book)`, `BookProgress(lengths)`.

- [ ] Carry over `ChapterParserTests`, `PositionTests` (without the old Readium places, which no Android reader has). Fail, implement, pass.
- [ ] `AnswersTest`: every line but `para` for the small chapters and both books equals the stored ones. Fails where the port is wrong; fix the port, never the answers.
- [ ] Commit.

### Task 6: Pictures and typefaces

**Produces:** `Pictures(book).size(href): SizeF?` (points, from the header, turned as the photo says), `.bitmap(href, width, height): Bitmap?`, `Svg.size`, `Svg.draw`; `Fonts(book).typeface(families, weight, italic): Face` with `Face.typeface`, `Face.hasSmallCaps`, `Face.line` (natural line height in em: 1.2 for the phone's own typefaces, whose own numbers are far apart, a book's typeface its own).

- [ ] Carry over `SVGRendererTests`; write `PicturesTest`, `FontsTest` (a book's font is found by weight and slant, an obfuscated one opens, a damaged one falls back). Fail, implement, pass, commit.

### Task 7: Typesetting

**Produces:** `TextStyle`, `PageTheme`, `OffsetMap`, `Typesetter(style, density, fonts, pictures, locale).set(content, width, height): List<SetBlock>` in both modes; `SetBlock.paragraph: Paragraph(align, first, head, tail, before, after, line, top)` in points.

- [ ] Carry over `TypesetterTests` and `OffsetMap`'s. Fail, implement, pass.
- [ ] Write the `para` lines into the stored answers from `Paragraph`; ReaderKit checks them on the Mac when the pull request opens. A line it names is a mistake in the port.
- [ ] Commit.

### Task 8: Pages

**Produces:** `ChapterPages.lay(content, set, width, height)`: `count`, `range(page)`, `pageAt(canonical)`, `canonicalStart(page)`, `text(page)`, `draw(canvas, page, theme)`, `linkAt(page, x, y)`, `footnote(id)`. Colors are looked up while drawing: another theme needs no new layout.

- [ ] Carry over `ChapterLayoutTests`, with the Review Focus lines. Fail, implement, pass.
- [ ] `EveryPageTest`: both books, text at 0.7, 1 and 2.5, on a phone (411 x 891), a tall phone (360 x 800) and half an open fold (420 x 840): pages follow on without a gap, nothing below the page's foot, each page's place opens that page.
- [ ] Look at pages of both books beside the iPhone's. Commit.

### Task 9: Finish

- [ ] `android/README.md`: the module, how to write the answers again. `docs/` names the format once.
- [ ] Full Android check, website checks, one fresh reviewer, pull request with auto-merge.

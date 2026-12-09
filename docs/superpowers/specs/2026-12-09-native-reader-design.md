# Native ereader design

Date: 2026-12-09. Status: proposed, waiting for Connor's approval.

## Intent

Connor wants the iPhone reader to feel like Apple Books: real pages that curl
under your finger, typography that is ours rather than the publisher's, and
the small things (page numbers, scrubber, highlights, notes, search, lookup)
that make a reader feel finished. The current reader is Readium's web view:
competent, but a rendered web page with a slide, and it makes him "miss Apple
Books". He chose the biggest option deliberately ("go big or go home"): render
the book natively instead of layering tricks on a web view.

A native text pipeline also gives Aurora the plain text of every chapter, which
is the foundation for the spoiler-safe AI companion ("story so far") Connor is
most excited about, and for in-app search and club-shared highlights later.

## Goals

- Real page turns: an interactive, finger-following page curl like Apple Books,
  plus slide and continuous scroll as alternatives.
- Publisher layout, like Apple Books' "Original" / publisher's default: the
  book's own fonts (embedded `@font-face` files included), sizes, weights,
  spacing, indents, alignment and chapter-opening styling are honoured
  through a real CSS cascade, with only the theme colours imposed. One
  switch turns it off in favour of our typography.
- Our typography: a font picker with previews, size, line spacing, margins,
  justification, hyphenation, bold text; themes Paper, Sepia, Gray, Quiet,
  Night, Auto; brightness in the reader.
- Page numbers ("page 212 of 540"), a chapter scrubber, "back to where I was",
  a Contents sheet with progress per chapter, bookmarks.
- Selection with highlights (4 colours), notes, copy, Look Up, search in the
  book, footnote popovers, tap-to-zoom images.
- Keep everything that works today: resume position, progress sync to Aurora
  (spoiler gate), pace and time left, reading sessions, keep awake, settings
  persistence, linking a file to a shelf entry.
- Fix the sync bug the audit found: a freshly linked book opens at the cover
  and the first page turn overwrites the server's 62% with 0.3%.
- Open a normal novel to its first page in under a second; a font change
  re-lays the current chapter instantly and the rest in the background.
- The engine is testable on Connor's Mac without an iOS Simulator (none is
  installed), so parsing, layout and position maths get real unit tests.

## Non-goals (for this project)

- Fixed-layout EPUBs, comics (CBZ/CBR), PDF, audiobooks. Later phases.
- Pixel-exact CSS. Properties that TextKit can't express (floats, absolute
  positioning, multi-column, transforms, borders, CSS-drawn drop caps) are
  approximated or ignored; the goal is that a well-made novel looks the way
  its designer intended, not that a web page renders identically.
- Vertical text, right-to-left books, MathML, interactive scripts, media
  overlays.
- Syncing highlights, notes and bookmarks to the server or clubs. They are
  stored locally in a shape that can sync later (ids, timestamps, book
  identifier, stable text positions).
- A full VoiceOver reading experience beyond what UITextView gives for free.

## Anti-goals

- Anything that stores or shares book files beyond the device. Metadata,
  positions, highlights only (AGENTS.md rule).
- A reader that is pretty but loses your place: positions must survive font
  changes, app updates and the migration from the Readium locators saved today.
- A rewrite that stalls the social side for a month without anything on
  Connor's phone. Each phase below ships to his phone as its own PR.

## Constraints

- iOS 17+, SwiftUI app in `ios/`, XcodeGen project, Swift 5 mode, builds on
  Connor's MacBook through Remote Control (no simulator; tests must run on
  macOS or on his iPhone).
- Dependencies stay small and permissively licensed. Readium goes away.
- Keep the Aurora API contract: progress is `percent` plus a chapter label and
  a source `in_app`; `LocalBook.lastLocatorJSON` keeps its name but changes
  format (see Positions).
- The audit thread is not touching `ios/Aurora/Reader` or `ios/Aurora/Library`;
  this project owns them, plus `ios/Aurora/Services/PublicationService.swift`
  (removed with Readium), `ios/project.yml`, `ios/README.md` and
  `ios/Aurora/Domain/PaceTracker.swift`/`ProgressPolicy.swift`. It is moving
  the Home brand row; avoid HomeView.

## Approaches considered

1. **Keep Readium, add a curl over snapshots.** Snapshot the current and next
   page, animate a curl between the images, swap the live web view back in.
   Cheapest (days), keeps Readium's EPUB handling. But the curl is a frozen
   image, typography stays CSS in a web view, and the text is not ours (no
   clean chapter text for AI, search or highlights without more web bridging).
2. **Swap to a web paginator (foliate-js in WKWebView).** Same limits as 1 for
   the curl and for native text; mostly swaps one web engine for another.
3. **Native rendering with TextKit (chosen).** Parse the EPUB ourselves,
   convert each chapter's XHTML into an attributed string, paginate with
   TextKit, show pages in native views with UIPageViewController's curl. Real
   pages, native selection and typography, plain text in hand. Highest
   effort (weeks, phased) and we own HTML quirks from now on.

Connor picked 3 after seeing the trade-offs.

## Design

### Package layout

- `ios/Packages/ReaderKit`: a Swift package with no UIKit dependency in its
  core, compiled for iOS and macOS so `swift test` runs on the Mac.
  Targets: `ReaderKit` (EPUB, HTML to text, layout, positions, search) and
  `ReaderKitTests` with fixture EPUBs built in tests (tiny, hand-made, no real
  books committed).
  Platform-specific types are aliased (`PlatformFont`, `PlatformColor`,
  `PlatformImage`) so Foundation/TextKit code is shared.
- `ios/Aurora/Reader`: the UIKit/SwiftUI reader (pages, chrome, sheets).
- `ios/Aurora/Library`: importer and store switch from Readium to ReaderKit.
- Dependencies: ZIPFoundation (MIT) for the container. Readium removed from
  `project.yml`. OpenDyslexic (SIL OFL) bundled as a font asset.

### EPUB parsing (ReaderKit.EPUB)

- `EPUBDocument.open(url)`: reads `META-INF/container.xml`, the OPF
  (metadata: title, authors, identifier, language, cover; manifest; spine
  order), the navigation document (`nav.xhtml`, falling back to `toc.ncx`),
  and exposes `readingOrder: [Resource]` (href, media type) and
  `tableOfContents: [TOCEntry]` (title, href+fragment, children).
- Resources are read lazily from the zip; images decoded on demand with a
  small cache. Cover extraction for the library stays.
- `isProtected` when `META-INF/encryption.xml` names anything but font
  obfuscation; such books show today's DRM message. Obfuscated fonts are
  ignored (we don't use embedded fonts).
- EPUB 2 and 3; XHTML parsed with Foundation's `XMLParser` (EPUB XHTML is
  well-formed XML); a lenient fallback repairs common breakage (unclosed
  `<br>`, `&nbsp;` entities) before giving up on a chapter with a readable
  error page rather than failing the book.

### HTML to attributed text (ReaderKit.Typeset)

- `ChapterText`: for one resource, an `NSAttributedString` plus a side table
  of `Block`s (paragraph, heading level, list item, image, table-as-text,
  horizontal rule, page break) and `Anchors` (element ids to character
  offsets, for TOC fragments and footnote targets).
- Semantics honoured: headings, paragraphs, emphasis/strong/italic/bold,
  underline, strike, small caps (`font-variant`), superscript/subscript,
  blockquote, lists (bullets and numbers), `pre`/`code`, `hr`, `br`, images
  (block and inline), tables (rendered as stacked rows; good enough for
  novels, flagged as a later improvement), `display: none`, text-align, and
  `page-break-before/after` and `break-before` on block elements (start a new
  page). Links keep their href; `epub:type="noteref"` and `role="doc-noteref"`
  become footnote links; `aside epub:type="footnote"` blocks are hidden from
  the flow and shown in a popover.
- Styling is a real cascade. `CSSParser` reads every stylesheet the chapter
  links or embeds (plus `style` attributes) into rules with selectors
  (element, class, id, descendant, child, attribute, `:first-child`,
  `::first-letter`/`::first-line` recorded for later use) and specificity.
  `StyleResolver` computes a style per element: font family (resolved
  through `@font-face` to an embedded font or a system fallback), size
  (px, pt, em, rem, %, keywords), weight, style, variant (small caps),
  line-height, text-align, text-indent, margins and padding (vertical ones
  become paragraph spacing, horizontal ones indents), letter-spacing,
  text-transform, text-decoration, color and background-color, display
  (none/block/inline/list-item), list-style-type, page-break/break
  properties, image width/height. Inheritance follows CSS. Everything else
  is ignored.
- Two modes, switchable in the reader: **Publisher layout** (default, like
  Apple Books' "Original"): computed styles drive the attributed string;
  the reader's size setting scales the publisher's sizes, and theme colours
  replace the publisher's text and background colours unless the publisher
  colour carries meaning (e.g. a coloured span on a neutral background is
  kept, dimmed to fit the theme). **Aurora layout**: publisher styles are
  reduced to semantics (headings, emphasis, alignment, indents, hidden
  elements, page breaks) and our `TextStyle` (font, size, line height,
  paragraph style, justification, hyphenation, bold) takes over.
- Embedded fonts: `@font-face` sources are read from the zip, de-obfuscated
  when `encryption.xml` says they use IDPF or Adobe font obfuscation (XOR of
  the first 1040 or 1024 bytes with a digest of the unique identifier), and
  registered with Core Text per book (`CTFontManagerCreateFontDescriptorFromData`,
  cached by file hash). A font that fails to load falls back to the family's
  generic (serif/sans/monospace) system font.
- Images become `NSTextAttachment`s sized to the column width, capped at
  70% of the page height; a figure taller than that gets its own page.
- Result is cached per (resource, TextStyle hash) in memory; the structural
  parse (DOM to blocks) is cached independently of style so a font change
  only re-styles.

### Pagination (ReaderKit.Layout)

- TextKit 1: one `NSTextStorage` and `NSLayoutManager` per chapter, with one
  `NSTextContainer` per page, added until all glyphs are laid out. This is
  the classic multi-page pattern, deterministic, and it lets each page be a
  non-editable `UITextView` sharing the layout manager, which gives native
  selection, handles, edit menu, Look Up, link taps and accessibility for
  free. TextKit 2 was considered: better paragraph rendering, but no
  multi-container pagination; revisit if TextKit 1 hits a wall.
- `PageLayout` for a chapter: `pageCount`, `range(ofPage:)`,
  `page(containing: offset)`. Laid out on a background queue (the chapter's
  layout objects are owned by that task until done; never shared across
  threads). Current chapter first, then neighbours, then the rest idle-time.
  Cache keyed by (resource, style hash, page size).
- Book page numbers: sum of laid-out chapters' pages; chapters not yet laid
  out are estimated from characters per page measured so far, shown as
  "about 540 pages" until exact, like Apple Books.
- Orientation or size change invalidates the cache and re-lays from the
  current position.

### Positions

- `Position { readingOrderIndex: Int, offset: Int }`, offset in UTF-16 units
  of the chapter's *canonical text*: the chapter's text nodes concatenated in
  document order, with one U+FFFC per image, and nothing generated (no list
  bullets, no footnote numbering) and nothing dropped (hidden elements and
  footnote asides are still counted). That text depends only on the EPUB,
  never on the CSS subset, repair rules or styling of a given app version,
  so positions, bookmarks and highlights survive updates. `ChapterText`
  carries a rendered-to-canonical offset map (a sorted list of ranges) and
  helpers both ways. Highlights also store a 40-character excerpt so they can
  re-anchor if a future parser change ever moves text.
  Stored on `LocalBook.lastLocatorJSON` as
  `{"v":2,"index":3,"offset":1842,"href":"OEBPS/ch03.xhtml"}`.
- Progress for Aurora: percent = (characters before this chapter + offset) /
  total characters, computed from text lengths (every chapter's text length
  is known after parsing, which is fast; layout isn't needed).
- Migration from Readium locators (`v` absent): take `href` and
  `locations.progression` and map to offset = progression × chapter length.
- Opening a book: saved position wins; with none and a linked shelf entry at
  a server percent above 0, open there (map percent to chapter + offset).
- Migration note: today's percent is Readium's resource-size-weighted
  progression; ours is character-based, so the same place can compute to a
  different number. Phase A therefore syncs only forward moves (never a
  percent below `lastSyncedPercent`); the full browsing policy below lands in
  phase B. A one-time shift of a few points is accepted.
- Sync policy (ProgressPolicy): forward moves sync as today. A backwards
  move larger than 5 points or a jump of more than one chapter is treated as
  browsing: it is not synced, and a "Jump back to where you were?" pill
  returns the reader; the synced position only moves once the reader turns a
  page past the old high-water mark or taps "Set as my position" (Apple
  Books-style). Position changes while a sheet is open (TOC, search) do not
  sync until the reader turns a page.

### Reader UI (Aurora/Reader)

- `ReaderView` (SwiftUI) hosts `PagedReaderController` (UIKit).
- Target device first: Connor's iPhone Duo (Apple's foldable). Folded it is a
  compact-width phone of about 466×678 pt (1398×2034 px at 3x); unfolded it
  is a regular-width screen of about 626×890 pt (1878×2670 px at 3x, from
  Apple's specs) with a 1.42 aspect ratio and a fold down the middle
  (the OS reports a reserved region of about 40 pt while partly open). The
  window resizes live when it folds or unfolds. Layout rules:
  - Compact width (folded Duo, other iPhones): one page.
  - Regular width (unfolded Duo, iPad): a two-page spread with the spine in
    the middle, gutter centred on the fold, like a real book; the curl turns
    the right-hand page over the spine (`UIPageViewController` with
    `spineLocation: .mid`, `isDoubleSided: true`). In Scroll mode a spread
    becomes one wide column with a capped measure.
  - The layout API is page-based; a spread is two consecutive pages shown
    side by side, so the engine, positions and page numbers do not know
    about spreads. Footer reads "212–213 of 540" on a spread.
  - A size change (fold, unfold, rotate) invalidates the layout cache and
    re-lays from the current position without losing it, with a brief
    crossfade rather than a curl.
  - No `UIScreen.main` (deprecated since iOS 26): brightness and scale come
    from the window's screen. Fold-aware APIs are used behind availability
    checks since the deployment target stays iOS 17.
  Phase A ships one page everywhere; the spread arrives with the curl in
  phase B.
- Page turn styles: Curl (`UIPageViewController(transitionStyle: .pageCurl)`,
  interactive drag, tap-edge), Slide (`.scroll`), Scroll (continuous
  vertical `UIScrollView` of chapter text views). Default Curl.
- `PageViewController` shows one `(chapter, page)` as a `UITextView` in the
  theme's colours with a footer "Chapter title · page 212 of 540" and nothing
  else; the reader chrome overlays it.
- Chrome, Apple Books-style: top bar (close, title, chapter; actions:
  contents, bookmark, search, appearance), bottom scrubber: a slider over the
  whole book with chapter tick marks, the current page label, and a "Back to
  page 212" pill after a jump. Chrome fades with tap in the middle; edges
  turn pages.
- Contents sheet: chapters with a thin progress line each and a "You're here"
  marker; Bookmarks and Highlights & Notes tabs in the same sheet.
- Appearance sheet: themes row (Paper, Sepia, Gray, Quiet, Night, Auto),
  brightness slider (`UIScreen.main.brightness`), font picker with the font's
  name rendered in itself (New York, Charter, Georgia, Palatino, Iowan Old
  Style, Baskerville, Times, San Francisco, Avenir, OpenDyslexic), size
  stepper, line spacing, margins, justify toggle, hyphenate toggle, bold
  toggle, page turn style, keep awake.
- Selection: UITextView's own selection; the edit menu offers Highlight
  (colour row: yellow, green, blue, pink), Note, Copy, Look Up
  (`UIReferenceLibraryViewController`), Search Book, Share (text only).
  Highlights are drawn by a `NSLayoutManager` subclass as rounded
  background rects behind the text, so they never alter layout.
- Highlights, notes, bookmarks: `Annotation { id, kind
  (highlight|note|bookmark), position, length, colour, text excerpt, note,
  createdAt, updatedAt }` in `annotations/<bookKey>.json` under the library
  folder, where `bookKey` is the EPUB's unique identifier (falling back to a
  hash of the file). Deleting a book keeps its annotations and last position;
  reimporting the same EPUB picks them up again. The same key is what a
  later server sync would use. Tapping a highlight opens a small card to change colour, edit
  note, delete.
- Search: case-insensitive over chapter plain text with word snippets,
  results grouped by chapter, tapping jumps and flashes the match.
- Footnotes: tapping a noteref shows the note in a popover; other internal
  links navigate with a back pill; external links open in Safari after a
  confirmation.
- Time left: PaceTracker switches from Readium positions to our pages
  (seconds per page, same EMA); chapter and book time left as today.

### Library changes

- Importer and link sheet use `EPUBDocument` for title, authors, identifier,
  ISBN, cover.
- Library shows a cover grid with progress rings and a finished badge (phase
  E); sort by recent, title, author.

### Phases (each a PR to main, each run on Connor's phone)

- **A. Engine at parity.** ReaderKit (EPUB, CSS cascade and typeset with
  publisher layout including embedded fonts, layout, positions, tests). App
  switches to it with Slide turns, today's settings sheet plus the
  Publisher/Aurora layout switch, TOC, progress sync, time left, sessions.
  Readium removed. Migration of saved positions. This is the risky one; it
  ships first.
- **B. Pages and chrome.** Curl and Scroll styles, Apple-style chrome,
  scrubber with page numbers, back pill, Contents with progress, bookmarks,
  the open-at-server-position fix and the browsing-vs-reading sync policy.
- **C. Marking up.** Selection menu, highlights, notes, Look Up, search,
  footnote popovers, image zoom, Highlights & Notes tab.
- **D. Typography and themes.** Font picker with previews, bold, justify,
  hyphenation, Gray and Quiet, brightness, auto Night by appearance; publisher
  layout polish (small caps, `::first-letter` chapter openers approximated as
  a raised initial, per-book memory of the layout switch).
- **E. Library.** Cover grid, rings, sort, delete and reimport.

### Testing

- ReaderKit unit tests on macOS (`swift test` in the package on the Mac):
  container and OPF parsing on hand-built fixtures, nav and NCX, CSS parsing,
  specificity and cascade, font de-obfuscation against a known vector, XHTML
  to blocks (headings, lists, footnotes, hidden elements, page breaks),
  position maths (percent round trips, migration), pagination invariants
  (pages cover all text with no overlap, page(containing:) is the inverse of
  range(ofPage:)), search snippets.
- Device check per phase on Connor's iPhone Duo, folded and unfolded, with
  the EPUB he already has; the cloud session can't run iOS code. If the
  iOS 27 simulator runtime is ever installed on the Mac, the Duo simulator
  adds an automated size-change check.

### Left to the builder

- How far beyond the listed CSS properties to go, and the lenient-XHTML
  repair list; grow both by testing against real books Connor owns.
- Page footer and scrubber visuals, animation timings, haptics.
- Exact JSON for annotations and caching strategy details.
- Whether chapter layout uses an actor or a serial queue.

## Risks

- Real-world EPUB HTML is messy; an unreadable chapter must degrade to a
  clear error page, never a crash or a blank book.
- TextKit 1 pagination of a very long chapter (hundreds of KB) could take a
  second or two on older phones; mitigated by laying out from the current
  position outward and showing a page skeleton.
- UIPageViewController's curl needs the next page ready synchronously; the
  data source returns a placeholder page while a chapter is still laying
  out, replaced when done.

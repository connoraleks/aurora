import ReaderKit
import UIKit

/// What VoiceOver can ask of the reader from a page.
@MainActor
protocol PageAccessibilityHost: AnyObject {
    /// Turns the page. False when there is no page that way.
    func accessibilityTurnPage(forward: Bool) -> Bool
    /// Shows or hides the reader's controls, like a tap in the middle of the page.
    func accessibilityShowControls()
    /// Opens what clubmates said at a spot on the page.
    func accessibilityOpenClubMark(_ id: UUID)
}

/// One page of a laid-out chapter: the page's text drawn straight from its text container,
/// plus a small footer, and a running title where the screen has room above the text. A page
/// index equal to the chapter's page count is the blank page that pads an odd chapter out to
/// a full spread.
final class PageViewController: UIViewController {
    let ref: PageRef
    let layout: ChapterLayout
    private let theme: ReaderTheme
    private let footer: String
    /// The chapter or the book's title, for the line over the text (see `RunningTitle`).
    private let header: String
    var insets: UIEdgeInsets {
        didSet { if insets != oldValue, isViewLoaded { view.setNeedsLayout() } }
    }
    /// How far in from each side of the text the running title stays; nil hides it (most
    /// screens: only a page whose text starts below the folded Duo's camera has room).
    var titleInset: CGFloat? {
        didSet { if titleInset != oldValue, isViewLoaded { view.setNeedsLayout() } }
    }
    var hidesFooter = false {
        didSet { footerLabel.isHidden = hidesFooter }
    }
    private(set) var pageView: PageTextView?
    private let footerLabel = UILabel()
    private let headerLabel = UILabel()
    /// The reader, for VoiceOver's page turns (see `PageTextView.accessibilityScroll`).
    weak var accessibilityHost: PageAccessibilityHost? {
        didSet { pageView?.accessibilityHost = accessibilityHost }
    }

    var isBlank: Bool { ref.page >= layout.pageCount }

    init(
        layout: ChapterLayout,
        ref: PageRef,
        theme: ReaderTheme,
        footer: String,
        header: String = "",
        insets: UIEdgeInsets,
        titleInset: CGFloat? = nil
    ) {
        self.layout = layout
        self.ref = ref
        self.theme = theme
        self.footer = footer
        self.header = header
        self.insets = insets
        self.titleInset = titleInset
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        let root = UIView()
        root.backgroundColor = theme.background.platformColor
        view = root
        guard !isBlank else { return }

        // Not a UITextView: attaching one to the shared container and setting it up resizes
        // the container, which makes the chapter's layout manager redo its layout from this
        // page on, right as a page turn starts (the curl stutter). This view only draws.
        let pageView = PageTextView(
            manager: layout.layoutManager(forPage: ref.page),
            container: layout.textContainer(forPage: ref.page),
            size: layout.pageSize,
            storageStart: layout.storageStart(ofPage: ref.page)
        )
        pageView.paper = theme
        pageView.highlights = highlights
        pageView.clubMarks = clubMarks.map(\.range)
        pageView.clubMarkColour = ReaderAccent.mark(on: theme)
        pageView.accessibilityHost = accessibilityHost
        root.addSubview(pageView)
        self.pageView = pageView

        footerLabel.text = footer
        // "3 of 12" alone doesn't say of what.
        footerLabel.accessibilityLabel = footer.isEmpty ? nil : "Page \(footer) in this chapter"
        footerLabel.font = .preferredFont(forTextStyle: .caption2)
        footerLabel.textColor = theme.marginInk.platformColor
        footerLabel.textAlignment = .center
        root.addSubview(footerLabel)

        headerLabel.text = header
        // The reader's controls already name the book and chapter for VoiceOver.
        headerLabel.isAccessibilityElement = false
        headerLabel.font = footerLabel.font
        headerLabel.textColor = footerLabel.textColor
        headerLabel.textAlignment = .center
        headerLabel.lineBreakMode = .byTruncatingTail
        headerLabel.isHidden = true
        root.addSubview(headerLabel)
        makeClubChips()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let pageView else { return }
        let size = layout.pageSize
        // Centre the page between its insets (they differ on the two sides of a spread).
        let room = view.bounds.width - insets.left - insets.right
        let x = (insets.left + max(0, room - size.width) / 2).rounded()
        pageView.frame = CGRect(x: x, y: insets.top, width: size.width, height: size.height)
        let footerHeight: CGFloat = 16
        let footerTop = insets.top + size.height + max(4, (insets.bottom - footerHeight) / 2 - 6)
        footerLabel.frame = CGRect(x: x, y: footerTop, width: size.width, height: footerHeight)
        if let titleInset, !header.isEmpty {
            headerLabel.frame = RunningTitle.frame(text: pageView.frame, inset: titleInset)
            headerLabel.isHidden = false
        } else {
            headerLabel.isHidden = true
        }
        placeClubChips()
    }

    /// Loads the view, lays it out at `size` and draws the page now, so a page turn that
    /// reaches it only has to animate.
    func prepare(size: CGSize) {
        loadViewIfNeeded()
        if view.bounds.size != size { view.frame = CGRect(origin: .zero, size: size) }
        view.layoutIfNeeded()
        pageView?.layer.displayIfNeeded()
    }

    /// The link under a point in this page's view, if any.
    func link(at pointInView: CGPoint) -> String? {
        guard let pageView else { return nil }
        return pageView.link(at: view.convert(pointInView, to: pageView))
    }

    /// The word under a point in this page's view, for Look Up and saved words.
    func word(at pointInView: CGPoint) -> PickedWord? {
        wordHit(at: pointInView)?.picked
    }

    /// The word under a point in this page's view, with where it is in the chapter's
    /// rendered text (to start a selection from it).
    func wordHit(at pointInView: CGPoint) -> (picked: PickedWord, rendered: NSRange)? {
        guard let pageView, let hit = pageView.word(at: view.convert(pointInView, to: pageView)) else { return nil }
        let map = layout.text.offsetMap
        let start = map.canonical(fromRendered: hit.range.location)
        let end = map.canonical(fromRendered: NSMaxRange(hit.range))
        let picked = PickedWord(
            word: hit.word,
            sentence: hit.sentence,
            chapter: ref.chapter,
            offset: start,
            length: max(hit.word.utf16.count, end - start),
            rectInView: pageView.convert(hit.rect, to: view)
        )
        return (picked, hit.range)
    }

    // MARK: - Selection and highlights

    /// Your theme changed: what is drawn in its accent is drawn again.
    func accentChanged() {
        pageView?.clubMarkColour = ReaderAccent.mark(on: theme)
        pageView?.setNeedsDisplay()
    }

    /// The rendered offsets of the chapter's text this page shows.
    var renderedRange: NSRange { layout.range(ofPage: ref.page) }

    /// The saved highlights that touch this page.
    private(set) var highlights: [PageHighlight] = [] {
        didSet { pageView?.highlights = highlights }
    }

    /// Takes the chapter's highlights and keeps the ones on this page.
    func setHighlights(_ spans: [HighlightSpan]) {
        guard !isBlank else { return }
        let shown = renderedRange
        let map = layout.text.offsetMap
        highlights = spans.compactMap { span in
            guard span.range.length > 0 else { return nil }
            // The end is found from the last character, so generated text after the
            // passage (the next list item's marker, say) isn't swept in.
            let start = map.rendered(fromCanonical: span.range.location)
            let end = map.rendered(fromCanonical: NSMaxRange(span.range) - 1) + 1
            let range = NSRange(location: start, length: max(0, end - start))
            guard NSIntersectionRange(range, shown).length > 0 else { return nil }
            return PageHighlight(id: span.id, range: range, colour: span.colour)
        }
    }

    // MARK: - Club marks

    /// What clubmates said about words or places on this page.
    private(set) var clubMarks: [PageClubMark] = []
    private var clubChips: [ClubMarkChipView] = []
    private var hidesClubChips = false

    /// Takes the chapter's club marks and keeps the ones on this page. Answers whether this
    /// page now looks different.
    @discardableResult
    func setClubMarks(_ spans: [ClubMarkSpan]) -> Bool {
        guard !isBlank else { return false }
        let shown = renderedRange
        let map = layout.text.offsetMap
        let marks = spans.compactMap { span -> PageClubMark? in
            let start = map.rendered(fromCanonical: span.range.location)
            guard span.range.length > 0 else {
                return NSLocationInRange(start, shown) ? PageClubMark(id: span.id, range: NSRange(location: start, length: 0), chip: span.chip) : nil
            }
            let end = map.rendered(fromCanonical: NSMaxRange(span.range) - 1) + 1
            let range = NSRange(location: start, length: max(0, end - start))
            guard NSIntersectionRange(range, shown).length > 0 else { return nil }
            return PageClubMark(id: span.id, range: range, chip: span.chip)
        }
        guard marks != clubMarks else { return false }
        clubMarks = marks
        pageView?.clubMarks = marks.map(\.range)
        if isViewLoaded { makeClubChips() }
        return true
    }

    private func makeClubChips() {
        clubChips.forEach { $0.removeFromSuperview() }
        // Words that run over a page break have their chip where they end: that's when it opened.
        let shown = renderedRange
        clubChips = clubMarks.filter { $0.range.length == 0 || NSMaxRange($0.range) <= NSMaxRange(shown) }.map { mark in
            ClubMarkChipView(mark: mark, theme: theme) { [weak self] in self?.accessibilityHost?.accessibilityOpenClubMark(mark.id) }
        }
        for chip in clubChips {
            chip.alpha = hidesClubChips ? 0 : 1
            view.addSubview(chip)
        }
        placeClubChips()
    }

    func setClubChips(hidden: Bool, animated: Bool) {
        guard hidden != hidesClubChips else { return }
        hidesClubChips = hidden
        let show = { [clubChips] in for chip in clubChips { chip.alpha = hidden ? 0 : 1 } }
        if animated { UIView.animate(withDuration: 0.2, animations: show) } else { show() }
    }

    /// Chips sit in the right margin, level with their words.
    private func placeClubChips() {
        guard let pageView, !clubChips.isEmpty, view.bounds.width > 0 else { return }
        let centers = clubChips.map { chip -> CGFloat in
            guard let mark = clubMarks.first(where: { $0.id == chip.id }) else { return pageView.frame.midY }
            let rects = mark.range.length > 0
                ? textRects(forRendered: mark.range)
                : [pageView.lineRect(forCharacter: mark.range.location).map { pageView.convert($0, to: view) }].compactMap { $0 }
            guard let first = rects.first, let last = rects.last else { return pageView.frame.midY }
            return (first.minY + last.maxY) / 2
        }
        let middles = ClubMarkLayout.spread(centers, height: ClubMarkChipView.height, within: pageView.frame.minY ... max(pageView.frame.minY, pageView.frame.maxY))
        for (chip, middle) in zip(clubChips, middles) {
            chip.frame.origin = CGPoint(x: view.bounds.width - ClubMarkLayout.edge - chip.bounds.width, y: (middle - chip.bounds.height / 2).rounded())
        }
    }

    /// The mark whose chip is under a point in this page's view.
    func clubChip(at point: CGPoint) -> UUID? {
        guard !hidesClubChips else { return nil }
        return clubChips
            .filter { $0.frame.insetBy(dx: -6, dy: -7).contains(point) }
            .min { abs($0.frame.midY - point.y) < abs($1.frame.midY - point.y) }?.id
    }

    /// The mark whose words are under a point in this page's view: the shortest, where some
    /// lie inside others.
    func clubMark(at point: CGPoint) -> UUID? {
        clubMarks
            .filter { mark in mark.range.length > 0 && textRects(forRendered: mark.range).contains { $0.insetBy(dx: -3, dy: -4).contains(point) } }
            .min { $0.range.length < $1.range.length }?.id
    }

    /// Boxes around the lines of a stretch of the chapter (rendered offsets) on this page,
    /// in this page's view.
    func textRects(forRendered range: NSRange) -> [CGRect] {
        guard let pageView else { return [] }
        return pageView.textRects(forRendered: range).map { pageView.convert($0, to: view) }
    }

    /// The rendered offset of the gap between characters nearest a point in this page's view.
    func insertionIndex(at pointInView: CGPoint) -> Int? {
        guard let pageView else { return nil }
        return pageView.insertionIndex(at: view.convert(pointInView, to: pageView))
    }

    /// The word nearest a point in this page's view, as rendered offsets: an empty range at
    /// the nearest gap when the point isn't on a word.
    func wordRange(near pointInView: CGPoint) -> NSRange? {
        guard let pageView else { return nil }
        return pageView.wordRange(near: view.convert(pointInView, to: pageView))
    }

    /// The saved highlight under a point in this page's view, if any.
    func highlight(at pointInView: CGPoint) -> PageHighlight? {
        guard let pageView else { return nil }
        return pageView.highlight(at: view.convert(pointInView, to: pageView))
    }

    /// Where this page's lines are, top to bottom, in this page's view: a finger dragged
    /// beyond them is asking for the page before or after.
    var textFrame: CGRect? {
        guard let pageView else { return nil }
        return pageView.convert(pageView.usedTextRect, to: view)
    }

    /// The word at a rendered offset, for the word sheet.
    func pickedWord(atRendered index: Int) -> PickedWord? {
        guard let pageView, let hit = pageView.word(atRendered: index) else { return nil }
        let map = layout.text.offsetMap
        let start = map.canonical(fromRendered: hit.range.location)
        let end = map.canonical(fromRendered: NSMaxRange(hit.range))
        return PickedWord(
            word: hit.word,
            sentence: hit.sentence,
            chapter: ref.chapter,
            offset: start,
            length: max(hit.word.utf16.count, end - start),
            rectInView: pageView.convert(hit.rect, to: view)
        )
    }

    /// The place in the book of the text under a point in this page's view, when the point is
    /// on a line of text (between words, or past the end of a short line, still counts).
    func textPosition(at pointInView: CGPoint) -> Position? {
        guard !isBlank, let pageView,
              let rendered = pageView.characterOnLine(at: view.convert(pointInView, to: pageView)) else { return nil }
        return Position(index: ref.chapter, offset: layout.text.offsetMap.canonical(fromRendered: rendered))
    }

    /// The box of the line holding a canonical offset, in this page's view, when that line
    /// is on this page.
    func lineRect(atCanonical offset: Int) -> CGRect? {
        guard let pageView else { return nil }
        let rendered = layout.text.offsetMap.rendered(fromCanonical: offset)
        guard let line = pageView.lineRect(forCharacter: rendered) else { return nil }
        return pageView.convert(line, to: view)
    }

    /// The box around the words of that line, hugging the letters.
    func lineTextRect(atCanonical offset: Int) -> CGRect? {
        guard let line = pageView?.line(forCharacter: layout.text.offsetMap.rendered(fromCanonical: offset)) else { return nil }
        return textRects(forRendered: line.characters).first
    }

    /// Boxes around the word at (or the next one after) a canonical offset, in this page's
    /// view: two when it's hyphenated across lines, none when it isn't on this page.
    func wordRects(atCanonical offset: Int) -> [CGRect] {
        guard let word = pageView?.spokenWord(at: layout.text.offsetMap.rendered(fromCanonical: offset)) else { return [] }
        return textRects(forRendered: word)
    }

}

/// Draws one page's text container with its layout manager. It never changes the container,
/// so showing a page doesn't disturb the layout of the rest of the chapter.
final class PageTextView: UIView {
    private let manager: NSLayoutManager
    private let container: NSTextContainer
    /// The rendered offset of the first character of the layout manager's storage. A chapter
    /// with forced page breaks is laid out as several storages, so a storage index plus this
    /// is the offset in the chapter's rendered text.
    private let storageStart: Int
    /// Saved highlights, drawn behind the text.
    var highlights: [PageHighlight] = [] {
        didSet { if highlights != oldValue { setNeedsDisplay() } }
    }
    /// The page's colours, which decide how strong a highlight is.
    var paper = ReaderTheme.paper
    /// Words clubmates commented on or reacted to (rendered offsets), underlined with dots.
    var clubMarks: [NSRange] = [] {
        didSet { if clubMarks != oldValue { setNeedsDisplay() } }
    }
    var clubMarkColour = UIColor.clear

    init(manager: NSLayoutManager, container: NSTextContainer, size: CGSize, storageStart: Int = 0) {
        self.manager = manager
        self.container = container
        self.storageStart = storageStart
        super.init(frame: CGRect(origin: .zero, size: size))
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = true
        // causesPageTurn: when VoiceOver reads to the end of the page it asks for the next one
        // (accessibilityScroll below) and carries on reading, as it does in Apple Books.
        accessibilityTraits = [.staticText, .causesPageTurn]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var glyphRange: NSRange { manager.glyphRange(for: container) }

    override func draw(_ rect: CGRect) {
        let range = glyphRange
        guard range.length > 0 else { return }
        // Colours, images (attachments with an image) and link styling all come from the
        // attributes the typesetter set, so the layout manager draws the page as laid out.
        manager.drawBackground(forGlyphRange: range, at: .zero)
        drawHighlights()
        for mark in clubMarks { ClubMarkUnderline.draw(under: textRects(forRendered: mark), colour: clubMarkColour) }
        manager.drawGlyphs(forGlyphRange: range, at: .zero)
    }

    /// Highlights are part of the page (under the text), so page-curl pictures show them.
    private func drawHighlights() {
        for highlight in highlights {
            highlight.colour.fill(on: paper).setFill()
            for box in textRects(forRendered: highlight.range) {
                UIBezierPath(roundedRect: box.insetBy(dx: -2, dy: -1), cornerRadius: 3).fill()
            }
        }
    }

    /// The reader, for VoiceOver's page turns.
    weak var accessibilityHost: PageAccessibilityHost?

    /// VoiceOver's three-finger swipe on the page turns it. False at either end of the book,
    /// so VoiceOver plays its "nothing further" sound.
    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        guard let accessibilityHost else { return false }
        switch direction {
        case .left, .next: return accessibilityHost.accessibilityTurnPage(forward: true)
        case .right, .previous: return accessibilityHost.accessibilityTurnPage(forward: false)
        default: return false
        }
    }

    /// The same turns in VoiceOver's Actions rotor, for anyone who finds the three-finger swipe hard.
    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            guard accessibilityHost != nil else { return nil }
            return [
                UIAccessibilityCustomAction(name: "Next page") { [weak self] _ in
                    self?.accessibilityHost?.accessibilityTurnPage(forward: true) ?? false
                },
                UIAccessibilityCustomAction(name: "Previous page") { [weak self] _ in
                    self?.accessibilityHost?.accessibilityTurnPage(forward: false) ?? false
                },
                UIAccessibilityCustomAction(name: "Show reader controls") { [weak self] _ in
                    guard let host = self?.accessibilityHost else { return false }
                    host.accessibilityShowControls()
                    return true
                },
            ]
        }
        set {}
    }

    override var accessibilityLabel: String? {
        get {
            guard let storage = manager.textStorage else { return nil }
            let characters = manager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            guard characters.length > 0, NSMaxRange(characters) <= storage.length else { return nil }
            return storage.attributedSubstring(from: characters).string
        }
        set {}
    }

    /// The word under a point (its range in rendered offsets), with its sentence and box, if any.
    func word(at point: CGPoint) -> (word: String, range: NSRange, sentence: String, rect: CGRect)? {
        guard bounds.contains(point), let storage = manager.textStorage, storage.length > 0 else { return nil }
        let range = glyphRange
        guard range.length > 0 else { return nil }
        let glyph = manager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: nil)
        guard NSLocationInRange(glyph, range) else { return nil }
        let box = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard box.insetBy(dx: -6, dy: -6).contains(point) else { return nil }
        return word(atStorage: manager.characterIndexForGlyph(at: glyph))
    }

    /// The word holding a rendered offset, with its sentence and box, if it's on this page.
    func word(atRendered index: Int) -> (word: String, range: NSRange, sentence: String, rect: CGRect)? {
        word(atStorage: index - storageStart)
    }

    private func word(atStorage index: Int) -> (word: String, range: NSRange, sentence: String, rect: CGRect)? {
        guard let storage = manager.textStorage else { return nil }
        let text = storage.string as NSString
        guard index >= 0, index < text.length, let found = PickedWord.find(in: text, at: index) else { return nil }
        let range = glyphRange
        let wordGlyphs = NSIntersectionRange(manager.glyphRange(forCharacterRange: found.range, actualCharacterRange: nil), range)
        guard wordGlyphs.length > 0 else { return nil }
        let rect = manager.boundingRect(forGlyphRange: wordGlyphs, in: container)
        let rendered = NSRange(location: found.range.location + storageStart, length: found.range.length)
        return (found.word, rendered, found.sentence, rect)
    }

    // MARK: - Selection geometry

    /// The characters of the storage this page shows.
    private var characterRange: NSRange {
        manager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
    }

    /// The box around this page's lines.
    var usedTextRect: CGRect { manager.usedRect(for: container) }

    /// Boxes around the text of a stretch of the chapter (rendered offsets) on this page,
    /// one per line, hugging the letters: from the top of the tall letters to the bottom of
    /// the tails, whatever the line spacing. Spaces at the ends of a line aren't covered.
    func textRects(forRendered range: NSRange) -> [CGRect] {
        guard let storage = manager.textStorage, storage.length > 0, range.length > 0 else { return [] }
        let lower = max(range.location - storageStart, 0)
        let upper = min(NSMaxRange(range) - storageStart, storage.length)
        guard upper > lower else { return [] }
        let wanted = manager.glyphRange(forCharacterRange: NSRange(location: lower, length: upper - lower), actualCharacterRange: nil)
        let glyphs = NSIntersectionRange(wanted, glyphRange)
        guard glyphs.length > 0 else { return [] }
        let text = storage.string as NSString
        var rects: [CGRect] = []
        manager.enumerateLineFragments(forGlyphRange: glyphs) { [manager, container] lineRect, usedRect, lineContainer, lineGlyphs, _ in
            guard lineContainer === container else { return }
            let part = NSIntersectionRange(lineGlyphs, glyphs)
            guard part.length > 0 else { return }
            let characters = SelectionMath.trimmed(manager.characterRange(forGlyphRange: part, actualGlyphRange: nil), in: text)
            guard characters.length > 0 else { return }
            let marked = manager.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
            let across = manager.boundingRect(forGlyphRange: marked, in: container)
            var top = usedRect.minY
            var bottom = usedRect.maxY
            // A picture keeps the line's own box; text is boxed from its baseline.
            if storage.attribute(.attachment, at: characters.location, effectiveRange: nil) == nil,
               let font = storage.attribute(.font, at: characters.location, effectiveRange: nil) as? UIFont
            {
                let baseline = lineRect.minY + manager.location(forGlyphAt: marked.location).y
                top = max(lineRect.minY, baseline - font.ascender)
                bottom = min(lineRect.maxY, baseline - font.descender)
            }
            guard across.width > 0, bottom > top else { return }
            rects.append(CGRect(x: across.minX, y: top, width: across.width, height: bottom - top))
        }
        return rects
    }

    /// The rendered offset of the gap between two characters nearest a point, on this page.
    /// Above the first line is the start of the page; below the last line, its end.
    func insertionIndex(at point: CGPoint) -> Int? {
        guard let storage = manager.textStorage, storage.length > 0 else { return nil }
        let range = glyphRange
        guard range.length > 0 else { return nil }
        let characters = characterRange
        let used = usedTextRect
        if point.y < used.minY { return storageStart + characters.location }
        if point.y > used.maxY { return storageStart + NSMaxRange(characters) }
        var fraction: CGFloat = 0
        let hit = manager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: &fraction)
        let glyph = min(max(hit, range.location), NSMaxRange(range) - 1)
        var index = manager.characterIndexForGlyph(at: glyph)
        if fraction > 0.5, index < storage.length {
            index = NSMaxRange((storage.string as NSString).rangeOfComposedCharacterSequence(at: index))
        }
        return storageStart + min(max(index, characters.location), NSMaxRange(characters))
    }

    /// The word nearest a point, as rendered offsets: an empty range at the nearest gap
    /// when the point isn't on a word (a space, a margin, beyond the text).
    func wordRange(near point: CGPoint) -> NSRange? {
        guard let gap = insertionIndex(at: point), let storage = manager.textStorage else { return nil }
        let nothing = NSRange(location: gap, length: 0)
        let used = usedTextRect
        guard point.y >= used.minY, point.y <= used.maxY else { return nothing }
        let range = glyphRange
        let glyph = manager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: nil)
        guard NSLocationInRange(glyph, range) else { return nothing }
        // Beside a line (in a margin), the nearest glyph is the line's first or last; that
        // only counts as its word when the point is by the word itself.
        let box = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard box.insetBy(dx: -12, dy: -40).contains(point) else { return nothing }
        let index = manager.characterIndexForGlyph(at: glyph)
        guard let found = PickedWord.find(in: storage.string as NSString, at: index) else { return nothing }
        return NSRange(location: found.range.location + storageStart, length: found.range.length)
    }

    /// The saved highlight under a point, if any (the newest, where two overlap).
    func highlight(at point: CGPoint) -> PageHighlight? {
        highlights.last { highlight in
            textRects(forRendered: highlight.range).contains { $0.insetBy(dx: -3, dy: -4).contains(point) }
        }
    }

    /// The rendered offset of the character nearest a point, when the point is level with a
    /// line of text on this page.
    func characterOnLine(at point: CGPoint) -> Int? {
        guard bounds.contains(point), let storage = manager.textStorage, storage.length > 0 else { return nil }
        let range = glyphRange
        guard range.length > 0 else { return nil }
        let glyph = manager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: nil)
        guard NSLocationInRange(glyph, range) else { return nil }
        // The whole line fragment, so taps between two lines land on one of them; the space
        // after a paragraph and beside a picture doesn't count.
        let used = manager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        guard used.width > 4, point.y >= used.minY - 3, point.y <= used.maxY + 3 else { return nil }
        let index = manager.characterIndexForGlyph(at: glyph)
        guard index < storage.length, storage.attribute(.attachment, at: index, effectiveRange: nil) == nil else { return nil }
        return storageStart + index
    }

    /// The used box of the line holding a character (a rendered offset), if it's on this page.
    /// Skips ahead past blank lines (a paragraph break at the top of a page) to the first
    /// line with text.
    func lineRect(forCharacter index: Int) -> CGRect? { line(forCharacter: index)?.rect }

    /// That line's box, and its characters (rendered offsets).
    func line(forCharacter index: Int) -> (rect: CGRect, characters: NSRange)? {
        guard let storage = manager.textStorage, storage.length > 0 else { return nil }
        let range = glyphRange
        guard range.length > 0 else { return nil }
        let character = min(max(0, index - storageStart), storage.length - 1)
        var glyph = manager.glyphIndexForCharacter(at: character)
        guard NSLocationInRange(glyph, range) else { return nil }
        while NSLocationInRange(glyph, range) {
            var lineRange = NSRange()
            let used = manager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: &lineRange)
            if used.width > 4 {
                guard !used.intersection(bounds).isNull else { return nil }
                let characters = manager.characterRange(forGlyphRange: lineRange, actualGlyphRange: nil)
                return (used, NSRange(location: characters.location + storageStart, length: characters.length))
            }
            glyph = NSMaxRange(lineRange)
        }
        return nil
    }

    /// The word at (or the next one after) a character, as narration has them: both rendered
    /// offsets. It can be on another page of the same chapter.
    func spokenWord(at index: Int) -> NSRange? {
        guard let storage = manager.textStorage,
              let word = SpokenText.wordRange(in: storage.string as NSString, at: index - storageStart) else { return nil }
        return NSRange(location: word.location + storageStart, length: word.length)
    }

    /// The link under a point in this view, if any.
    func link(at point: CGPoint) -> String? {
        guard bounds.contains(point), let storage = manager.textStorage, storage.length > 0 else { return nil }
        let range = glyphRange
        guard range.length > 0 else { return nil }
        let glyph = manager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: nil)
        guard NSLocationInRange(glyph, range) else { return nil }
        let box = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard box.insetBy(dx: -4, dy: -4).contains(point) else { return nil }
        let index = manager.characterIndexForGlyph(at: glyph)
        guard index < storage.length else { return nil }
        let value = storage.attribute(.link, at: index, effectiveRange: nil)
        if let url = value as? URL { return url.absoluteString }
        return value as? String
    }
}

/// The back of a page in a single-page curl: plain paper in the theme's colour, with the
/// front's text showing through faintly, mirrored, as on a real page.
final class BackPageViewController: UIViewController {
    let front: PageViewController
    private let theme: ReaderTheme
    private var showThrough: PageTextView?

    init(front: PageViewController, theme: ReaderTheme) {
        self.front = front
        self.theme = theme
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        let root = UIView()
        root.backgroundColor = theme.background.platformColor
        view = root
        let layout = front.layout
        guard !front.isBlank else { return }
        // A second view drawing the same container (drawing never changes it), flipped.
        let text = PageTextView(
            manager: layout.layoutManager(forPage: front.ref.page),
            container: layout.textContainer(forPage: front.ref.page),
            size: layout.pageSize
        )
        text.alpha = 0.12
        text.isAccessibilityElement = false
        root.addSubview(text)
        showThrough = text
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let showThrough else { return }
        // Where the front's text sits, seen from behind: mirrored across the page.
        let size = front.layout.pageSize
        let insets = front.insets
        let room = view.bounds.width - insets.left - insets.right
        let x = (insets.left + max(0, room - size.width) / 2).rounded()
        showThrough.transform = .identity
        showThrough.frame = CGRect(x: view.bounds.width - x - size.width, y: insets.top, width: size.width, height: size.height)
        showThrough.transform = CGAffineTransform(scaleX: -1, y: 1)
    }

    /// Loads and draws the back now, so a turn that reaches it only has to animate.
    func prepare(size: CGSize) {
        loadViewIfNeeded()
        if view.bounds.size != size { view.frame = CGRect(origin: .zero, size: size) }
        view.layoutIfNeeded()
        showThrough?.layer.displayIfNeeded()
    }
}

/// Two facing pages as one item, for sliding between spreads.
final class SpreadViewController: UIViewController {
    let left: PageViewController
    let right: PageViewController
    private let theme: ReaderTheme

    init(left: PageViewController, right: PageViewController, theme: ReaderTheme) {
        self.left = left
        self.right = right
        self.theme = theme
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = theme.background.platformColor
        for page in [left, right] {
            // A page may still sit in a spread the pager let go of.
            if page.parent != nil {
                page.willMove(toParent: nil)
                page.view.removeFromSuperview()
                page.removeFromParent()
            }
            addChild(page)
            view.addSubview(page.view)
            page.didMove(toParent: self)
        }
    }

    /// Loads both pages at their place in the spread and draws them now (see
    /// `PageViewController.prepare`).
    func prepare(size: CGSize) {
        loadViewIfNeeded()
        if view.bounds.size != size { view.frame = CGRect(origin: .zero, size: size) }
        view.layoutIfNeeded()
        for page in [left, right] { page.prepare(size: page.view.bounds.size) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let half = (view.bounds.width / 2).rounded(.down)
        left.view.frame = CGRect(x: 0, y: 0, width: half, height: view.bounds.height)
        right.view.frame = CGRect(x: half, y: 0, width: view.bounds.width - half, height: view.bounds.height)
    }
}

/// A word on the page: what it says, the sentence around it, and where it is.
struct PickedWord: Equatable {
    var word: String
    var sentence: String
    var chapter: Int
    /// Canonical offset and length, like bookmark positions.
    var offset: Int
    var length: Int
    var rectInView: CGRect

    /// The word containing `index` in `text`, with its sentence. Nil on spaces and punctuation.
    static func find(in text: NSString, at index: Int) -> (word: String, range: NSRange, sentence: String)? {
        guard index >= 0, index < text.length else { return nil }
        let paragraph = text.paragraphRange(for: NSRange(location: index, length: 0))
        var hit: (String, NSRange)?
        text.enumerateSubstrings(in: paragraph, options: .byWords) { word, range, _, stop in
            if NSLocationInRange(index, range), let word {
                hit = (word, range)
                stop.pointee = true
            } else if range.location > index {
                stop.pointee = true
            }
        }
        guard let (word, range) = hit, word.contains(where: \.isLetter) else { return nil }
        var sentence = ""
        text.enumerateSubstrings(in: paragraph, options: .bySentences) { piece, sentenceRange, _, stop in
            if NSLocationInRange(index, sentenceRange), let piece {
                sentence = piece
                stop.pointee = true
            }
        }
        sentence = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        if sentence.count > 400 { sentence = String(sentence.prefix(400)) + "…" }
        return (word, range, sentence)
    }
}

extension ReaderTheme {
    /// The quiet ink of the page number and the running title: the text colour faded towards
    /// the page, half way at most, and less wherever half way would read below 4.5:1 (it did
    /// on every theme: 4.4 on Night, 3.3 on Paper, 2.4 on Sepia).
    var marginInk: RGBA {
        for step in stride(from: 10, through: 1, by: -1) {
            let ink = text.mixed(with: background, amount: Double(step) / 20)
            if Self.contrast(ink, background) >= 4.5 { return ink }
        }
        return text
    }

    /// WCAG contrast ratio of two opaque colours, 1 (the same) to 21 (black on white).
    static func contrast(_ a: RGBA, _ b: RGBA) -> Double {
        func channel(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        func luminance(_ colour: RGBA) -> Double {
            0.2126 * channel(colour.r) + 0.7152 * channel(colour.g) + 0.0722 * channel(colour.b)
        }
        let (first, second) = (luminance(a), luminance(b))
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }
}

import ReaderKit
import UIKit

/// One page of a laid-out chapter: the page's text drawn straight from its text container,
/// plus a small footer. A page index equal to the chapter's page count is the blank page that
/// pads an odd chapter out to a full spread.
final class PageViewController: UIViewController {
    let ref: PageRef
    let layout: ChapterLayout
    private let theme: ReaderTheme
    private let footer: String
    var insets: UIEdgeInsets {
        didSet { if insets != oldValue, isViewLoaded { view.setNeedsLayout() } }
    }
    private(set) var pageView: PageTextView?
    private let footerLabel = UILabel()

    var isBlank: Bool { ref.page >= layout.pageCount }

    init(layout: ChapterLayout, ref: PageRef, theme: ReaderTheme, footer: String, insets: UIEdgeInsets) {
        self.layout = layout
        self.ref = ref
        self.theme = theme
        self.footer = footer
        self.insets = insets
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
            size: layout.pageSize
        )
        root.addSubview(pageView)
        self.pageView = pageView

        footerLabel.text = footer
        footerLabel.font = .preferredFont(forTextStyle: .caption2)
        footerLabel.textColor = theme.text.mixed(with: theme.background, amount: 0.5).platformColor
        footerLabel.textAlignment = .center
        root.addSubview(footerLabel)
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
        guard let pageView, let hit = pageView.word(at: view.convert(pointInView, to: pageView)) else { return nil }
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

    /// The box of the line holding a canonical offset, in this page's view, when that line
    /// is on this page.
    func lineRect(atCanonical offset: Int) -> CGRect? {
        guard let pageView else { return nil }
        let rendered = layout.text.offsetMap.rendered(fromCanonical: offset)
        guard let line = pageView.lineRect(forCharacter: rendered) else { return nil }
        return pageView.convert(line, to: view)
    }

    // Selection comes in phase C (for example a UITextView swapped in on long press); until
    // then pages have none, and taps always turn pages or follow links.
    var hasSelection: Bool { false }
}

/// Draws one page's text container with its layout manager. It never changes the container,
/// so showing a page doesn't disturb the layout of the rest of the chapter.
final class PageTextView: UIView {
    private let manager: NSLayoutManager
    private let container: NSTextContainer

    init(manager: NSLayoutManager, container: NSTextContainer, size: CGSize) {
        self.manager = manager
        self.container = container
        super.init(frame: CGRect(origin: .zero, size: size))
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .staticText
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
        manager.drawGlyphs(forGlyphRange: range, at: .zero)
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

    /// The word under a point (in storage offsets), with its sentence and box, if any.
    func word(at point: CGPoint) -> (word: String, range: NSRange, sentence: String, rect: CGRect)? {
        guard bounds.contains(point), let storage = manager.textStorage, storage.length > 0 else { return nil }
        let range = glyphRange
        guard range.length > 0 else { return nil }
        let glyph = manager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: nil)
        guard NSLocationInRange(glyph, range) else { return nil }
        let box = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard box.insetBy(dx: -6, dy: -6).contains(point) else { return nil }
        let index = manager.characterIndexForGlyph(at: glyph)
        let text = storage.string as NSString
        guard index < text.length else { return nil }
        guard let found = PickedWord.find(in: text, at: index) else { return nil }
        let wordGlyphs = manager.glyphRange(forCharacterRange: found.range, actualCharacterRange: nil)
        let rect = manager.boundingRect(forGlyphRange: NSIntersectionRange(wordGlyphs, range), in: container)
        return (found.word, found.range, found.sentence, rect)
    }

    /// The used box of the line holding a character (a storage offset), if it's on this page.
    /// Skips ahead past blank lines (a paragraph break at the top of a page) to the first
    /// line with text.
    func lineRect(forCharacter index: Int) -> CGRect? {
        guard let storage = manager.textStorage, storage.length > 0 else { return nil }
        let range = glyphRange
        guard range.length > 0 else { return nil }
        let character = min(max(0, index), storage.length - 1)
        var glyph = manager.glyphIndexForCharacter(at: character)
        guard NSLocationInRange(glyph, range) else { return nil }
        while NSLocationInRange(glyph, range) {
            var lineRange = NSRange()
            let used = manager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: &lineRange)
            if used.width > 4 { return used.intersection(bounds).isNull ? nil : used }
            glyph = NSMaxRange(lineRange)
        }
        return nil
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

/// A word the reader long-pressed: what it says, the sentence around it, and where it is.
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

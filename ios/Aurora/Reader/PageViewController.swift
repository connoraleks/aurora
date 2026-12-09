import ReaderKit
import UIKit

/// One page of a laid-out chapter: a non-scrolling text view over the page's text
/// container, plus a small footer. A page index equal to the chapter's page count is the
/// blank page that pads an odd chapter out to a full spread.
final class PageViewController: UIViewController, UITextViewDelegate {
    let ref: PageRef
    let layout: ChapterLayout
    private let theme: ReaderTheme
    private let footer: String
    var insets: UIEdgeInsets {
        didSet { if insets != oldValue, isViewLoaded { view.setNeedsLayout() } }
    }
    private(set) var textView: UITextView?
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

        let container = layout.textContainer(forPage: ref.page)
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        let textView = UITextView(frame: CGRect(origin: .zero, size: layout.pageSize), textContainer: container)
        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = false
        textView.textContainerInset = .zero
        textView.backgroundColor = .clear
        textView.dataDetectorTypes = []
        // Links keep the colours the typesetter gave them.
        textView.linkTextAttributes = [:]
        textView.delegate = self
        root.addSubview(textView)
        self.textView = textView

        footerLabel.text = footer
        footerLabel.font = .preferredFont(forTextStyle: .caption2)
        footerLabel.textColor = theme.text.mixed(with: theme.background, amount: 0.5).platformColor
        footerLabel.textAlignment = .center
        root.addSubview(footerLabel)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let textView else { return }
        let size = layout.pageSize
        // Centre the page between its insets (they differ on the two sides of a spread).
        let room = view.bounds.width - insets.left - insets.right
        let x = (insets.left + max(0, room - size.width) / 2).rounded()
        textView.frame = CGRect(x: x, y: insets.top, width: size.width, height: size.height)
        let footerHeight: CGFloat = 16
        let footerTop = insets.top + size.height + max(4, (insets.bottom - footerHeight) / 2 - 6)
        footerLabel.frame = CGRect(x: x, y: footerTop, width: size.width, height: footerHeight)
    }

    /// The link under a point in this page's view, if any.
    func link(at pointInView: CGPoint) -> String? {
        guard let textView, let storage = textView.layoutManager.textStorage, storage.length > 0 else { return nil }
        let point = view.convert(pointInView, to: textView)
        guard textView.bounds.contains(point) else { return nil }
        let manager = textView.layoutManager
        let container = textView.textContainer
        let glyph = manager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: nil)
        let bounds = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard bounds.insetBy(dx: -4, dy: -4).contains(point) else { return nil }
        let index = manager.characterIndexForGlyph(at: glyph)
        guard index < storage.length else { return nil }
        let value = storage.attribute(.link, at: index, effectiveRange: nil)
        if let url = value as? URL { return url.absoluteString }
        return value as? String
    }

    var hasSelection: Bool { (textView?.selectedRange.length ?? 0) > 0 }

    // Page turns handle link taps, so the text view's own link action is off.
    func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
        nil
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

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let half = (view.bounds.width / 2).rounded(.down)
        left.view.frame = CGRect(x: 0, y: 0, width: half, height: view.bounds.height)
        right.view.frame = CGRect(x: half, y: 0, width: view.bounds.width - half, height: view.bounds.height)
    }
}

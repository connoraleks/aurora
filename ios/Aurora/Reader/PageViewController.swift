import ReaderKit
import UIKit

/// One page of a laid-out chapter: a non-scrolling text view over the page's text
/// container, plus a small footer.
final class PageViewController: UIViewController, UITextViewDelegate {
    let ref: PageRef
    let layout: ChapterLayout
    private let theme: ReaderTheme
    private let footer: String
    var insets: UIEdgeInsets {
        didSet { if insets != oldValue, isViewLoaded { view.setNeedsLayout() } }
    }
    private(set) var textView: UITextView!
    private let footerLabel = UILabel()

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
        footerLabel.isAccessibilityElement = true
        root.addSubview(footerLabel)
        view = root
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = layout.pageSize
        let x = ((view.bounds.width - size.width) / 2).rounded()
        textView.frame = CGRect(x: x, y: insets.top, width: size.width, height: size.height)
        let footerHeight: CGFloat = 16
        let footerTop = insets.top + size.height + max(4, (insets.bottom - footerHeight) / 2 - 6)
        footerLabel.frame = CGRect(x: x, y: footerTop, width: size.width, height: footerHeight)
    }

    /// The link under a point in the text view's coordinates, if any.
    func link(at point: CGPoint) -> String? {
        guard let textView, let storage = textView.layoutManager.textStorage, storage.length > 0 else { return nil }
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

    // Page turns handle link taps, so the text view's own link action is off.
    func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
        nil
    }
}

/// Shown while a neighbouring chapter is being laid out.
final class LoadingPageViewController: UIViewController {
    let chapter: Int
    /// True when the reader is paging backwards into the chapter (show its last page).
    let atEnd: Bool
    private let theme: ReaderTheme

    init(chapter: Int, atEnd: Bool, theme: ReaderTheme) {
        self.chapter = chapter
        self.atEnd = atEnd
        self.theme = theme
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        let root = UIView()
        root.backgroundColor = theme.background.platformColor
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.color = theme.text.mixed(with: theme.background, amount: 0.5).platformColor
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()
        root.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: root.centerYAnchor),
        ])
        view = root
    }
}

import ReaderKit
import UIKit

/// Shows a book page by page on top of `BookSession` layouts. Phase A slides between
/// pages; the page curl and two-page spread come next.
@MainActor
final class PagedReaderController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
    let session: BookSession
    private(set) var style: TextStyle
    private(set) var theme: ReaderTheme
    var onPositionChange: ((Position, PageInfo) -> Void)?
    var onTapCenter: (() -> Void)?
    /// Where the reader is: the start of the page shown, or the exact place they jumped to.
    private(set) var currentPosition: Position?

    private let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 0])
    /// The exact place to keep in view across re-layouts, until the reader turns a page.
    private var target: Position?
    private var currentRef: PageRef?
    private var pageSize: CGSize = .zero
    private var insets: UIEdgeInsets = .zero
    /// Page controllers by layout and page, so a text container only ever has one text view.
    private var pages: [PageKey: PageViewController] = [:]
    private var generation = 0
    private var isTransitioning = false
    /// A jump or re-layout that finished while a page turn was animating.
    private var deferredShow: (position: Position, animated: Bool, isJump: Bool)?

    private struct PageKey: Hashable {
        let layout: ObjectIdentifier
        let page: Int
    }

    init(session: BookSession, style: TextStyle, theme: ReaderTheme) {
        self.session = session
        self.style = style
        self.theme = theme
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = theme.background.platformColor
        addChild(pager)
        pager.view.frame = view.bounds
        pager.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(pager.view)
        pager.didMove(toParent: self)
        pager.dataSource = self
        pager.delegate = self

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.delegate = self
        view.addGestureRecognizer(tap)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let (size, newInsets) = metrics()
        guard size.width >= 80, size.height >= 80 else { return }
        guard size != pageSize || newInsets != insets else { return }
        // Rotation, folding or unfolding: lay out again for the new page size, same place.
        pageSize = size
        insets = newInsets
        if let position = target ?? currentPosition { show(position, animated: false, isJump: false) }
    }

    // MARK: - Navigation

    /// Opens the book at a position (not a jump: it doesn't count as browsing).
    func open(at position: Position) {
        target = position
        show(position, animated: false, isJump: false)
    }

    /// Jumps to a position from the contents or a link.
    func go(to position: Position, animated: Bool) {
        target = position
        show(position, animated: animated, isJump: true)
    }

    func apply(style: TextStyle, theme: ReaderTheme) {
        guard style != self.style || theme != self.theme else { return }
        self.style = style
        self.theme = theme
        guard isViewLoaded else { return }
        view.backgroundColor = theme.background.platformColor
        session.invalidateLayouts()
        let (size, newInsets) = metrics()
        pageSize = size
        insets = newInsets
        if let position = target ?? currentPosition { show(position, animated: false, isJump: false) }
    }

    func goForward() { turn(forward: true) }
    func goBackward() { turn(forward: false) }

    private func turn(forward: Bool) {
        guard !isTransitioning, let current = pager.viewControllers?.first else { return }
        let next = forward
            ? pageViewController(pager, viewControllerAfter: current)
            : pageViewController(pager, viewControllerBefore: current)
        guard let next else { return }
        isTransitioning = true
        pager.setViewControllers([next], direction: forward ? .forward : .reverse, animated: true) { [weak self] _ in
            // Re-set without animation so the pager forgets stale neighbours.
            DispatchQueue.main.async {
                guard let self else { return }
                self.pager.setViewControllers([next], direction: .forward, animated: false)
                self.isTransitioning = false
                self.didLand(on: next)
                self.runDeferredShow()
            }
        }
    }

    private func runDeferredShow() {
        guard let pending = deferredShow else { return }
        deferredShow = nil
        show(pending.position, animated: pending.animated, isJump: pending.isJump)
    }

    private func show(_ position: Position, animated: Bool, isJump: Bool) {
        guard pageSize != .zero, session.document.readingOrder.indices.contains(position.index) else { return }
        generation += 1
        let token = generation
        let style = style
        let theme = theme
        let size = pageSize
        Task {
            let layout = await session.layout(at: position.index, style: style, theme: theme, pageSize: size)
            guard token == generation else { return }
            // Never swap pages under a turn in progress; finish it first.
            guard !isTransitioning else {
                deferredShow = (position, animated, isJump)
                return
            }
            let ref = PageRef(chapter: position.index, page: layout.page(containingCanonical: position.offset))
            let page = pageController(ref, layout: layout)
            let backwards = currentRef.map { (ref.chapter, ref.page) < ($0.chapter, $0.page) } ?? false
            pager.setViewControllers([page], direction: backwards ? .reverse : .forward, animated: animated)
            settle(on: page, exact: position, isJump: isJump)
        }
    }

    private func didLand(on controller: UIViewController) {
        if let page = controller as? PageViewController {
            target = nil
            settle(on: page, exact: nil)
        } else if let loading = controller as? LoadingPageViewController,
                  let layout = session.cachedLayout(at: loading.chapter, style: style, theme: theme, pageSize: pageSize)
        {
            replace(loading, with: layout)
        }
    }

    private func replace(_ loading: LoadingPageViewController, with layout: ChapterLayout) {
        let ref = PageRef(chapter: loading.chapter, page: loading.atEnd ? layout.pageCount - 1 : 0)
        let page = pageController(ref, layout: layout)
        pager.setViewControllers([page], direction: .forward, animated: false)
        target = nil
        settle(on: page, exact: nil)
    }

    /// Records where the reader is and reports it.
    private func settle(on page: PageViewController, exact: Position?, isJump: Bool = false) {
        let ref = page.ref
        let href = session.document.readingOrder[ref.chapter].href
        var position = Position(index: ref.chapter, offset: page.layout.canonicalStart(ofPage: ref.page), href: href)
        let isLastPage = ref.chapter == session.document.readingOrder.count - 1 && ref.page == page.layout.pageCount - 1
        if isLastPage, let length = session.cachedContent(at: ref.chapter)?.canonicalLength {
            // The last page of the book is the end of it: 100%, so the book counts as finished.
            position = Position(index: ref.chapter, offset: length, href: href)
        } else if let exact, exact.index == ref.chapter, page.layout.page(containingCanonical: exact.offset) == ref.page {
            position = Position(index: exact.index, offset: exact.offset, href: href)
        }
        currentRef = ref
        currentPosition = position
        var pageInfo = info(for: ref, layout: page.layout, position: position)
        pageInfo.isJump = isJump
        onPositionChange?(position, pageInfo)

        session.evictLayouts(keeping: ref.chapter, style: style, theme: theme, pageSize: pageSize)
        evictPages(around: page)
        session.prefetch(around: ref.chapter, style: style, theme: theme, pageSize: pageSize)
    }

    /// Keeps the pages the pager can reach next: two either side in this chapter, and the
    /// edge pages of the neighbouring chapters in the current style.
    private func evictPages(around current: PageViewController) {
        pages = pages.filter { _, page in
            if page.layout === current.layout { return abs(page.ref.page - current.ref.page) <= 2 }
            guard abs(page.ref.chapter - current.ref.chapter) == 1,
                  session.cachedLayout(at: page.ref.chapter, style: style, theme: theme, pageSize: pageSize) === page.layout
            else { return false }
            return page.ref.page <= 1 || page.ref.page >= page.layout.pageCount - 2
        }
    }

    private func info(for ref: PageRef, layout: ChapterLayout, position: Position) -> PageInfo {
        var info = PageInfo(pageInChapter: ref.page, chapterPageCount: layout.pageCount, bookPage: nil, bookPageCount: nil, isEstimate: true)
        if let progress = session.progress,
           let perPage = session.charactersPerPage(style: style, theme: theme, pageSize: pageSize), perPage > 0
        {
            let count = max(1, Int((Double(progress.total) / perPage).rounded(.up)))
            info.bookPageCount = count
            info.bookPage = min(count - 1, Int(Double(progress.characters(at: position)) / perPage))
        }
        return info
    }

    // MARK: - Pages

    private func metrics() -> (CGSize, UIEdgeInsets) {
        let bounds = view.bounds.size
        let safe = view.safeAreaInsets
        let side = max(20 * CGFloat(style.margins), safe.left + 8, safe.right + 8).rounded()
        let top = max(44, safe.top + 6).rounded()
        let bottom = max(36, safe.bottom + 14).rounded()
        let size = CGSize(width: max(0, bounds.width - 2 * side).rounded(.down), height: max(0, bounds.height - top - bottom).rounded(.down))
        return (size, UIEdgeInsets(top: top, left: side, bottom: bottom, right: side))
    }

    private func pageController(_ ref: PageRef, layout: ChapterLayout) -> PageViewController {
        let key = PageKey(layout: ObjectIdentifier(layout), page: ref.page)
        if let cached = pages[key], cached.layout === layout {
            cached.insets = insets
            return cached
        }
        let footer = layout.pageCount > 1 ? "\(ref.page + 1) of \(layout.pageCount)" : ""
        let page = PageViewController(layout: layout, ref: ref, theme: theme, footer: footer, insets: insets)
        pages[key] = page
        return page
    }

    private func neighbour(chapter: Int, atEnd: Bool) -> UIViewController? {
        guard session.document.readingOrder.indices.contains(chapter) else { return nil }
        if let layout = session.cachedLayout(at: chapter, style: style, theme: theme, pageSize: pageSize) {
            return pageController(PageRef(chapter: chapter, page: atEnd ? layout.pageCount - 1 : 0), layout: layout)
        }
        let loading = LoadingPageViewController(chapter: chapter, atEnd: atEnd, theme: theme)
        let token = generation
        let style = style
        let theme = theme
        let size = pageSize
        Task {
            let layout = await session.layout(at: chapter, style: style, theme: theme, pageSize: size)
            guard token == generation, !isTransitioning, let shown = pager.viewControllers?.first else { return }
            if shown === loading {
                replace(loading, with: layout)
            } else {
                // Refresh the pager's neighbours so it stops offering the placeholder.
                pager.setViewControllers([shown], direction: .forward, animated: false)
            }
        }
        return loading
    }

    // MARK: - UIPageViewControllerDataSource

    func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
        guard let page = viewController as? PageViewController else { return nil }
        if page.ref.page > 0 {
            return pageController(PageRef(chapter: page.ref.chapter, page: page.ref.page - 1), layout: page.layout)
        }
        return neighbour(chapter: page.ref.chapter - 1, atEnd: true)
    }

    func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
        guard let page = viewController as? PageViewController else { return nil }
        if page.ref.page < page.layout.pageCount - 1 {
            return pageController(PageRef(chapter: page.ref.chapter, page: page.ref.page + 1), layout: page.layout)
        }
        return neighbour(chapter: page.ref.chapter + 1, atEnd: false)
    }

    // MARK: - UIPageViewControllerDelegate

    func pageViewController(_ pageViewController: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
        isTransitioning = true
    }

    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        isTransitioning = false
        if completed, let shown = pageViewController.viewControllers?.first { didLand(on: shown) }
        runDeferredShow()
    }

    // MARK: - Taps

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        if let page = pager.viewControllers?.first as? PageViewController,
           let link = page.link(at: gesture.location(in: page.textView))
        {
            follow(link)
            return
        }
        let x = gesture.location(in: view).x / max(view.bounds.width, 1)
        if x < 0.25 {
            goBackward()
        } else if x > 0.75 {
            goForward()
        } else {
            onTapCenter?()
        }
    }

    private func follow(_ link: String) {
        let lower = link.lowercased()
        if lower.hasPrefix("http:") || lower.hasPrefix("https:") || lower.hasPrefix("mailto:") {
            if let url = URL(string: link) { UIApplication.shared.open(url) }
            return
        }
        Task {
            if let position = await session.position(forLink: link) { go(to: position, animated: false) }
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // A tap while text is selected just clears the selection.
        if let page = pager.viewControllers?.first as? PageViewController, page.textView.selectedRange.length > 0 {
            return false
        }
        return true
    }
}

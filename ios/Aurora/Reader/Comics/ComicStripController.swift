import ReaderKit
import SwiftUI
import UIKit

/// Vertical scroll ("webtoon") reading: every page at the screen's width in one long
/// strip, scrolled like a web page, with pinch and double-tap zoom. Only the pages near
/// the screen are decoded and on screen at a time.
final class ComicStripController: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate, ComicPageJumping, ReaderPageTurning {
    var onShowPage: ((Int) -> Void)?
    var onTapCenter: (() -> Void)?

    private let cache: ComicPageCache
    private let pageCount: Int
    /// Each page's height over its width; a typical page until its real size is known.
    private var aspects: [CGFloat]
    private var layout = ComicStripLayout(aspects: [], width: 0)
    private let scrollView = UIScrollView()
    private let content = UIView()
    private var tiles: [Int: ComicStripTile] = [:]
    private var current: Int
    private var hasLaidOut = false
    private var relayoutPending = false
    private let sizing = Cancellation()
    /// The Next Up card below the last page, when there's a next issue.
    private let footer: UIHostingController<ComicNextUpCard>?
    private var footerSpace: CGFloat = 0

    init(cache: ComicPageCache, startPage: Int, nextUp: ComicNextUp? = nil) {
        self.cache = cache
        footer = nextUp.map { ComicNextUpHost.make($0) }
        pageCount = cache.pageCount
        aspects = Array(repeating: ComicStripLayout.typicalAspect, count: cache.pageCount)
        current = max(0, min(startPage, cache.pageCount - 1))
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit { sizing.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.delegate = self
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 3
        scrollView.bouncesZoom = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.indicatorStyle = .white
        scrollView.scrollsToTop = false
        view.addSubview(scrollView)
        scrollView.addSubview(content)
        if let footer {
            addChild(footer)
            content.addSubview(footer.view)
            footer.didMove(toParent: self)
        }

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = self
        view.addGestureRecognizer(doubleTap)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.require(toFail: doubleTap)
        tap.delegate = self
        view.addGestureRecognizer(tap)

        learnSizes()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = scrollView.bounds.width
        guard width > 0, scrollView.bounds.height > 0, width != layout.width else { return }
        // A new width (rotating, folding) starts from unzoomed.
        if scrollView.zoomScale != 1 { scrollView.zoomScale = 1 }
        relayout()
    }

    // MARK: - Layout

    /// Where the screen's top is in the strip, in unzoomed points.
    private var top: CGFloat { scrollView.contentOffset.y / scrollView.zoomScale }
    private var viewportHeight: CGFloat { scrollView.bounds.height / scrollView.zoomScale }

    /// Rebuilds the strip for the current width and page sizes, keeping the same spot of
    /// the same page at the top of the screen.
    private func relayout() {
        let width = scrollView.bounds.width
        guard width > 0 else { return }
        let place: (page: Int, fraction: CGFloat) = hasLaidOut ? layout.position(at: top) : (current, 0)
        hasLaidOut = true
        layout = ComicStripLayout(aspects: aspects, width: width)

        // Room under the last page for the Next Up card, clear of the home indicator.
        if let footer {
            let cardWidth = min(layout.width, 420)
            let cardHeight = ComicNextUpHost.height(of: footer, width: cardWidth)
            footer.view.frame = CGRect(x: (layout.width - cardWidth) / 2, y: layout.height + 36, width: cardWidth, height: cardHeight).integral
            footerSpace = 36 + cardHeight + 36 + view.safeAreaInsets.bottom
        }
        let height = layout.height + footerSpace

        let zoom = scrollView.zoomScale
        content.bounds = CGRect(x: 0, y: 0, width: layout.width, height: height)
        content.center = CGPoint(x: layout.width * zoom / 2, y: height * zoom / 2)
        scrollView.contentSize = CGSize(width: layout.width * zoom, height: height * zoom)
        let maxOffset = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let wanted = layout.offset(page: place.page, fraction: place.fraction) * zoom
        scrollView.contentOffset.y = min(maxOffset, max(0, wanted))

        for (page, tile) in tiles { tile.frame = layout.frame(of: page) }
        tile()
    }

    /// Reads the real page sizes in the background, nearest pages first, and reflows the
    /// strip as they arrive.
    private func learnSizes() {
        let order = (0 ..< pageCount).sorted { abs($0 - current) < abs($1 - current) }
        let sizing = sizing
        cache.sizes(order: order, isCancelled: { sizing.isCancelled }) { [weak self] found in
            guard let self else { return }
            var changed = false
            for (page, size) in found where size.width > 0 && size.height > 0 {
                changed = setAspect(size.height / size.width, for: page) || changed
            }
            if changed { scheduleRelayout() }
        }
    }

    /// Reflows once for everything learned in this pass of the run loop.
    private func scheduleRelayout() {
        guard hasLaidOut, !relayoutPending else { return }
        relayoutPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            relayoutPending = false
            relayout()
        }
    }

    private func setAspect(_ aspect: CGFloat, for page: Int) -> Bool {
        guard aspects.indices.contains(page), abs(aspects[page] - aspect) > 0.004 else { return false }
        aspects[page] = aspect
        return true
    }

    // MARK: - Pages on screen

    /// Puts image views on the pages within a screen of what's showing and drops the rest.
    private func tile() {
        guard hasLaidOut, pageCount > 0 else { return }
        let reach = viewportHeight
        let wanted = layout.pages(from: top - reach, to: top + viewportHeight + reach)
        for (page, tile) in tiles where !wanted.contains(page) {
            tile.removeFromSuperview()
            tiles[page] = nil
        }
        for page in wanted where tiles[page] == nil {
            let tile = ComicStripTile(frame: layout.frame(of: page))
            tile.accessibilityLabel = "Page \(page + 1)"
            tile.accessibilityCustomActions = ReaderPageInput.accessibilityActions(self)
            content.addSubview(tile)
            tiles[page] = tile
            cache.image(page: page, maxPixels: maxPixels(for: page), crop: false) { [weak self, weak tile] image in
                guard let self, let tile, let image else { return }
                tile.image = image
                tile.backgroundColor = .clear
                if image.size.width > 0, setAspect(image.size.height / image.size.width, for: page) { scheduleRelayout() }
            }
        }
        for page in [wanted.upperBound, wanted.upperBound + 1] {
            cache.prefetch(pages: [page], maxPixels: maxPixels(for: page), crop: false)
        }

        let shown = layout.currentPage(top: top, viewportHeight: viewportHeight)
        if shown != current {
            current = shown
            onShowPage?(shown)
        }
    }

    /// The longer side to decode a page at, so it's sharp at the screen's width.
    private func maxPixels(for page: Int) -> Int {
        let scale = view.window?.screen.scale ?? 3
        let widthPixels = max(600, scrollView.bounds.width * scale)
        let aspect = aspects.indices.contains(page) ? aspects[page] : ComicStripLayout.typicalAspect
        return min(10000, Int((widthPixels * max(1, aspect)).rounded(.up)))
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { tile() }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

    // MARK: - Moving

    func jump(toPage page: Int) {
        guard hasLaidOut else {
            current = max(0, min(page, pageCount - 1))
            return
        }
        let zoom = scrollView.zoomScale
        let maxOffset = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        scrollView.setContentOffset(
            CGPoint(x: scrollView.contentOffset.x, y: min(maxOffset, layout.offset(page: page) * zoom)),
            animated: false
        )
        // Landing on a short last page still counts as that page.
        let target = max(0, min(page, pageCount - 1))
        if current != target {
            current = target
            onShowPage?(target)
        }
    }

    private func scroll(byScreens screens: CGFloat) {
        let maxOffset = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let target = min(maxOffset, max(0, scrollView.contentOffset.y + scrollView.bounds.height * screens))
        scrollView.setContentOffset(
            CGPoint(x: scrollView.contentOffset.x, y: target),
            animated: !UIAccessibility.isReduceMotionEnabled
        )
    }

    // MARK: - Taps

    /// Taps on the Next Up card are the card's own.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let card = footer?.view else { return true }
        return !card.bounds.contains(touch.location(in: card))
    }

    /// The top and bottom quarters scroll most of a screen up or down; the middle shows
    /// the controls. While zoomed in, taps only toggle the controls.
    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let y = gesture.location(in: view).y
        let height = view.bounds.height
        let zoomed = scrollView.zoomScale > 1.01
        if zoomed || (y > height * 0.25 && y < height * 0.75) {
            onTapCenter?()
        } else {
            scroll(byScreens: y >= height * 0.75 ? 0.8 : -0.8)
        }
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if scrollView.zoomScale > 1.01 {
            scrollView.setZoomScale(1, animated: true)
            return
        }
        let point = content.convert(gesture.location(in: view), from: view)
        let scale: CGFloat = 2
        let size = CGSize(width: scrollView.bounds.width / scale, height: scrollView.bounds.height / scale)
        scrollView.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }

    // MARK: - Keyboard and accessibility

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Take the keyboard so its keys scroll without tapping the page first.
        becomeFirstResponder()
    }

    override var keyCommands: [UIKeyCommand]? {
        ReaderPageInput.keyCommands(forward: #selector(keyDown), backward: #selector(keyUp))
    }

    /// A whole page at a time, whatever is on screen.
    func accessibilityTurnPage(forward: Bool) -> Bool {
        let target = current + (forward ? 1 : -1)
        guard target >= 0, target < pageCount else { return false }
        jump(toPage: target)
        return true
    }

    func accessibilityShowControls() { onTapCenter?() }

    @objc private func keyDown() { scroll(byScreens: 0.8) }
    @objc private func keyUp() { scroll(byScreens: -0.8) }
}

/// One page of the strip.
private final class ComicStripTile: UIImageView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .scaleToFill
        backgroundColor = UIColor(white: 0.08, alpha: 1)
        isAccessibilityElement = true
        accessibilityTraits = .image
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

/// Lets a background pass stop when its screen goes away.
private final class Cancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

import ReaderKit
import UIKit

/// What the thumbnails and the slider ask of whichever view is showing the pages.
@MainActor
protocol ComicPageJumping: AnyObject {
    func jump(toPage page: Int)
}

/// Decodes and caches page images off the main thread, at the size they're drawn.
final class ComicPageCache: @unchecked Sendable {
    private let document: ComicDocument
    private let cache = NSCache<NSString, UIImage>()
    private let queue = DispatchQueue(label: "comic.pages", qos: .userInitiated, attributes: .concurrent)
    private let crops = NSCache<NSNumber, NSValue>()
    private let sizeQueue = DispatchQueue(label: "comic.sizes", qos: .utility)
    private let panelCache = NSCache<NSString, NSArray>()

    init(document: ComicDocument, countLimit: Int = 12) {
        self.document = document
        cache.countLimit = countLimit
        // Long webtoon strips decode large; keep the decoded pages within a budget.
        cache.totalCostLimit = 256 * 1024 * 1024
    }

    var pageCount: Int { document.pageCount }

    /// Reads page sizes in the background, in `order`, handing them back in batches on
    /// the main thread. Stops once `isCancelled` says so.
    func sizes(order: [Int], isCancelled: @escaping @Sendable () -> Bool, batch: @escaping @MainActor ([(Int, CGSize)]) -> Void) {
        sizeQueue.async { [document] in
            var found: [(Int, CGSize)] = []
            func send() {
                guard !found.isEmpty else { return }
                let chunk = found
                found = []
                Task { @MainActor in batch(chunk) }
            }
            for page in order {
                if isCancelled() { return }
                if let size = document.pageSize(at: page) { found.append((page, size)) }
                if found.count >= 16 { send() }
            }
            send()
        }
    }

    /// Calls back on the main thread. `crop` trims plain margins.
    func image(page: Int, maxPixels: Int, crop: Bool, completion: @escaping @MainActor (UIImage?) -> Void) {
        let key = "\(page)-\(maxPixels)-\(crop)" as NSString
        if let hit = cache.object(forKey: key) {
            MainActor.assumeIsolated { completion(hit) }
            return
        }
        queue.async { [self] in
            var image = decode(page: page, maxPixels: maxPixels, crop: crop)
            // One read from somebody's computer may be a moment away: the page fills in when it comes.
            for _ in 0 ..< 4 where image == nil && document.isRemote {
                Thread.sleep(forTimeInterval: 2)
                image = decode(page: page, maxPixels: maxPixels, crop: crop)
            }
            if let image { cache.setObject(image, forKey: key, cost: Self.cost(of: image)) }
            Task { @MainActor [image] in completion(image) }
        }
    }

    /// Decodes neighbours ahead of time so turning the page shows them at once. In Panel
    /// View (`panelsRightToLeft` set) it finds their panels too, so a page can arrive
    /// already on its first panel.
    func prefetch(pages: [Int], maxPixels: Int, crop: Bool, panelsRightToLeft: Bool? = nil) {
        for page in pages where page >= 0 && page < document.pageCount {
            let key = "\(page)-\(maxPixels)-\(crop)" as NSString
            let needsImage = cache.object(forKey: key) == nil
            let panelKey = panelsRightToLeft.map { "\(page)-\(crop)-\($0)" as NSString }
            let needsPanels = panelKey.map { panelCache.object(forKey: $0) == nil } ?? false
            guard needsImage || needsPanels else { continue }
            queue.async { [self] in
                var image = cache.object(forKey: key)
                if image == nil, let decoded = decode(page: page, maxPixels: maxPixels, crop: crop) {
                    cache.setObject(decoded, forKey: key, cost: Self.cost(of: decoded))
                    image = decoded
                }
                if needsPanels, let panelKey, let panelsRightToLeft, let cg = image?.cgImage {
                    let found = ComicPanels.detect(in: cg, rightToLeft: panelsRightToLeft)
                    panelCache.setObject(found.map { NSValue(cgRect: $0) } as NSArray, forKey: panelKey)
                }
            }
        }
    }

    func pageSize(_ page: Int) -> CGSize? { document.pageSize(at: page) }

    /// The panels on a page as it's drawn (so after any margin crop), in reading order
    /// and unit coordinates. Empty when the page has no clear panels. Calls back on the
    /// main thread.
    func panels(in image: UIImage, page: Int, crop: Bool, rightToLeft: Bool, completion: @escaping @MainActor ([CGRect]) -> Void) {
        let key = "\(page)-\(crop)-\(rightToLeft)" as NSString
        if let hit = panelCache.object(forKey: key) as? [NSValue] {
            MainActor.assumeIsolated { completion(hit.map(\.cgRectValue)) }
            return
        }
        guard let cg = image.cgImage else {
            MainActor.assumeIsolated { completion([]) }
            return
        }
        queue.async { [panelCache] in
            let found = ComicPanels.detect(in: cg, rightToLeft: rightToLeft)
            panelCache.setObject(found.map { NSValue(cgRect: $0) } as NSArray, forKey: key)
            Task { @MainActor in completion(found) }
        }
    }

    private static func cost(of image: UIImage) -> Int {
        guard let cg = image.cgImage else { return 0 }
        return cg.bytesPerRow * cg.height
    }

    private func decode(page: Int, maxPixels: Int, crop: Bool) -> UIImage? {
        guard var cg = document.image(at: page, maxPixels: maxPixels) else { return nil }
        if crop {
            let unit: CGRect
            if let known = crops.object(forKey: page as NSNumber) {
                unit = known.cgRectValue
            } else {
                unit = ComicBorders.contentRect(of: cg)
                crops.setObject(NSValue(cgRect: unit), forKey: page as NSNumber)
            }
            let rect = CGRect(
                x: unit.minX * CGFloat(cg.width), y: unit.minY * CGFloat(cg.height),
                width: unit.width * CGFloat(cg.width), height: unit.height * CGFloat(cg.height)
            ).integral
            if let cropped = cg.cropping(to: rect) { cg = cropped }
        }
        return UIImage(cgImage: cg)
    }
}

/// Pages through a comic one spread at a time, by swipe or by tapping the sides, with
/// pinch and double-tap zoom. Right-to-left comics turn the other way.
final class ComicPagesController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate, ComicPageJumping, ReaderPageTurning {
    var onShowSpread: ((Int) -> Void)?
    var onTapCenter: (() -> Void)?

    private let cache: ComicPageCache
    private var spreads: [[Int]]
    private var rightToLeft: Bool
    private var crop: Bool
    /// Panel View: taps step through each page's panels.
    private var guided: Bool
    /// The spread showing; `spreads.count` on the Next Up page after the last one.
    private var current = 0
    private let nextUp: ComicNextUp?
    private let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 16])

    init(cache: ComicPageCache, spreads: [[Int]], startSpread: Int, rightToLeft: Bool, crop: Bool, guided: Bool = false, nextUp: ComicNextUp? = nil) {
        self.cache = cache
        self.guided = guided
        self.nextUp = nextUp
        self.spreads = spreads
        self.rightToLeft = rightToLeft
        self.crop = crop
        current = max(0, min(startSpread, spreads.count - 1))
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        addChild(pager)
        pager.view.frame = view.bounds
        pager.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(pager.view)
        pager.didMove(toParent: self)
        pager.dataSource = self
        pager.delegate = self
        show(spread: current, animated: false, forward: true)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = self
        view.addGestureRecognizer(doubleTap)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.require(toFail: doubleTap)
        tap.delegate = self
        view.addGestureRecognizer(tap)
        #if DEBUG
        observeHarness()
        #endif
    }

    /// Taps on the Next Up card are the card's own.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let end = pager.viewControllers?.first as? ComicEndController else { return true }
        return !end.isOnCard(touch)
    }

    /// Spreads, plus the Next Up page when there's a next issue.
    private var slotCount: Int { spreads.count + (nextUp == nil ? 0 : 1) }

    /// The size to decode pages at: the screen's pixels, with room to zoom in a little.
    private var maxPixels: Int {
        let scale = view.window?.screen.scale ?? 3
        let longest = max(view.bounds.width, view.bounds.height) * scale
        return min(4096, max(1200, Int(longest * 1.5)))
    }

    // MARK: - Updates from SwiftUI

    /// New spreads (the layout changed), direction or crop. Keeps the page showing.
    func update(spreads newSpreads: [[Int]], page: Int, rightToLeft rtl: Bool, crop newCrop: Bool, guided newGuided: Bool = false) {
        let layoutChanged = newSpreads != spreads || rtl != rightToLeft || newCrop != crop || newGuided != guided
        guard layoutChanged, !newSpreads.isEmpty else { return }
        spreads = newSpreads
        rightToLeft = rtl
        crop = newCrop
        guided = newGuided
        current = ComicLayout.spreadIndex(of: page, in: spreads)
        show(spread: current, animated: false, forward: true)
    }

    func jump(toPage page: Int) {
        let target = ComicLayout.spreadIndex(of: page, in: spreads)
        guard target != current else { return }
        let forward = target > current
        current = target
        show(spread: target, animated: false, forward: forward)
        onShowSpread?(target)
    }

    // MARK: - Turning

    private func show(spread index: Int, animated: Bool, forward: Bool) {
        guard index >= 0, index < slotCount, isViewLoaded else { return }
        let page = makePage(index, arriving: forward ? .first : .last)
        // In a right-to-left comic the next page comes in from the left.
        let direction: UIPageViewController.NavigationDirection = (forward != rightToLeft) ? .forward : .reverse
        pager.setViewControllers([page], direction: direction, animated: animated)
        prefetch(around: index)
    }

    /// Forward or back one step: the next panel in Panel View, else the next page.
    /// False when there is nothing that way.
    @discardableResult
    private func step(forward: Bool) -> Bool {
        if guided, let page = pager.viewControllers?.first as? ComicSpreadController, page.stepPanel(forward: forward) { return true }
        return turn(by: forward ? 1 : -1)
    }

    private func turn(by delta: Int) -> Bool {
        let target = current + delta
        guard target >= 0, target < slotCount else { return false }
        current = target
        show(spread: target, animated: !UIAccessibility.isReduceMotionEnabled, forward: delta > 0)
        if spreads.indices.contains(target) { onShowSpread?(target) }
        return true
    }

    /// `arriving` is the panel Panel View opens the page on: the first when reading
    /// forward, the last when coming back.
    private func makePage(_ index: Int, arriving: ComicPanelArrival) -> UIViewController {
        if index == spreads.count, let nextUp { return ComicEndController(next: nextUp) }
        let page = ComicSpreadController(
            index: index, pages: spreads[index], cache: cache, maxPixels: maxPixels, crop: crop, rightToLeft: rightToLeft,
            panels: guided && spreads[index].count == 1 ? arriving : nil
        )
        page.turning = self
        return page
    }

    private func prefetch(around index: Int) {
        let nearby = [index + 1, index + 2, index - 1].filter(spreads.indices.contains).flatMap { spreads[$0] }
        cache.prefetch(pages: nearby, maxPixels: maxPixels, crop: crop, panelsRightToLeft: guided ? rightToLeft : nil)
    }

    // The pager's "after" is to the right; in a right-to-left comic that's the page before.
    func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
        neighbour(of: viewController, step: rightToLeft ? -1 : 1)
    }

    func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
        neighbour(of: viewController, step: rightToLeft ? 1 : -1)
    }

    private func neighbour(of viewController: UIViewController, step: Int) -> UIViewController? {
        guard let shown = slot(of: viewController) else { return nil }
        let index = shown + step
        return index >= 0 && index < slotCount ? makePage(index, arriving: index > shown ? .first : .last) : nil
    }

    private func slot(of viewController: UIViewController?) -> Int? {
        if let page = viewController as? ComicSpreadController { return page.index }
        return viewController is ComicEndController ? spreads.count : nil
    }

    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        guard completed, let shown = slot(of: pageViewController.viewControllers?.first) else { return }
        current = shown
        guard spreads.indices.contains(shown) else { return }
        prefetch(around: current)
        onShowSpread?(current)
    }

    // MARK: - Taps

    /// The outer quarters turn the page, as in the book reader (fifths with two pages
    /// showing; the left side goes forward in a right-to-left comic); the middle shows the
    /// controls. While zoomed in, taps only toggle controls.
    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let x = gesture.location(in: view).x
        let width = view.bounds.width
        let page = pager.viewControllers?.first as? ComicSpreadController
        // Zoomed onto a panel by Panel View isn't "zoomed in": the sides still step.
        let zoomed = (page?.isZoomed ?? false) && !(guided && page?.isOnPanel == true)
        let twoUp = spreads.indices.contains(current) && spreads[current].count > 1
        let edge: CGFloat = twoUp ? 0.2 : 0.25
        if zoomed || (x > width * edge && x < width * (1 - edge)) {
            onTapCenter?()
            return
        }
        let tappedRight = x >= width * (1 - edge)
        step(forward: tappedRight != rightToLeft)
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        (pager.viewControllers?.first as? ComicSpreadController)?.toggleZoom(at: gesture.location(in: view))
    }

    // MARK: - Keyboard and accessibility

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Take the keyboard so its keys turn pages without tapping the page first.
        becomeFirstResponder()
    }

    override var keyCommands: [UIKeyCommand]? {
        ReaderPageInput.keyCommands(forward: #selector(keyForward), backward: #selector(keyBackward), rightToLeft: rightToLeft)
    }

    @objc private func keyForward() { step(forward: true) }
    @objc private func keyBackward() { step(forward: false) }

    func accessibilityTurnPage(forward: Bool) -> Bool { step(forward: forward) }
    func accessibilityShowControls() { onTapCenter?() }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        switch direction {
        case .left, .next: step(forward: true)
        case .right, .previous: step(forward: false)
        default: false
        }
    }
}

/// Which panel Panel View opens a page on.
enum ComicPanelArrival {
    case first
    case last
}

/// One spread: one page, or two side by side, in a zoomable scroll view.
final class ComicSpreadController: UIViewController, UIScrollViewDelegate {
    let index: Int
    /// The reader, for VoiceOver's page turns.
    weak var turning: ReaderPageTurning?
    private let pages: [Int]
    private let cache: ComicPageCache
    private let maxPixels: Int
    private let crop: Bool
    private let rightToLeft: Bool
    private let scrollView = UIScrollView()
    private let content = UIView()
    private var imageViews: [UIImageView] = []
    private var images: [UIImage?]
    /// Panel View: set when this page should be read panel by panel.
    private let arrival: ComicPanelArrival?
    private var panels: [CGRect] = []
    private var panelIndex: Int?
    /// Zoomed onto `panelIndex` (not stepped back out to the whole page).
    private var onPanel = false
    /// The panel to open on once the page is on screen at its real size.
    private var pendingPanel: Int?
    /// The size the page was last laid out for, to redo a panel's zoom after a rotation.
    private var laidOutSize: CGSize = .zero
    /// Darkens everything but the panel being read.
    private let dim = CAShapeLayer()

    init(index: Int, pages: [Int], cache: ComicPageCache, maxPixels: Int, crop: Bool, rightToLeft: Bool, panels arrival: ComicPanelArrival? = nil) {
        self.arrival = arrival
        self.index = index
        self.pages = pages
        self.cache = cache
        self.maxPixels = maxPixels
        self.crop = crop
        self.rightToLeft = rightToLeft
        images = Array(repeating: nil, count: pages.count)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var isZoomed: Bool { scrollView.zoomScale > scrollView.minimumZoomScale + 0.01 }
    /// Showing one of the page's panels (Panel View found some).
    var isOnPanel: Bool { panelIndex != nil }

    /// How long moving between panels takes.
    private static let panelDuration: TimeInterval = 0.32

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.delegate = self
        scrollView.minimumZoomScale = 1
        // A small panel needs more zoom than pinching usually does.
        scrollView.maximumZoomScale = arrival == nil ? 4 : 8
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .fast
        view.addSubview(scrollView)
        scrollView.addSubview(content)
        dim.fillRule = .evenOdd
        dim.fillColor = UIColor.black.withAlphaComponent(0.88).cgColor
        dim.zPosition = 1
        content.layer.addSublayer(dim)

        // Left to right on screen: a right-to-left comic shows its later page on the left.
        let onScreen = rightToLeft ? Array(pages.enumerated().reversed()) : Array(pages.enumerated())
        for (slot, page) in onScreen {
            let imageView = UIImageView()
            imageView.contentMode = .scaleAspectFit
            imageView.backgroundColor = UIColor(white: 0.08, alpha: 1)
            imageView.tag = slot
            imageView.isAccessibilityElement = true
            imageView.accessibilityLabel = "Page \(page + 1)"
            imageView.accessibilityCustomActions = turning.map { ReaderPageInput.accessibilityActions($0) }
            content.addSubview(imageView)
            imageViews.append(imageView)
            cache.image(page: page, maxPixels: maxPixels, crop: crop) { [weak self] image in
                guard let self else { return }
                images[slot] = image
                imageView.image = image
                imageView.backgroundColor = .clear
                view.setNeedsLayout()
                if let image { findPanels(in: image, page: page) }
            }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if pendingPanel != nil { view.setNeedsLayout() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = scrollView.bounds.size
        let resized = size != laidOutSize
        if scrollView.zoomScale == 1 || (resized && onPanel) {
            // A rotation or fold while on a panel: lay the page out again, then zoom back in.
            if scrollView.zoomScale != 1 { scrollView.zoomScale = 1 }
            layoutPages()
            laidOutSize = size
            if resized, onPanel, let panelIndex { showPanel(panelIndex, animated: false) }
        }
        // Arrive already on the first (or last) panel rather than zooming in after the turn.
        if let pending = pendingPanel, view.window != nil, size.width > 0, size.height > 0 {
            pendingPanel = nil
            showPanel(pending, animated: false)
        }
    }

    /// Fits the pages to the screen at the same height, side by side, centred.
    private func layoutPages() {
        let bounds = scrollView.bounds.size
        guard bounds.width > 0, bounds.height > 0 else { return }
        // Each page's shape: its image once decoded, else its size, else a typical page.
        let aspects: [CGFloat] = imageViews.map { view in
            let slot = view.tag
            if let image = images[slot], image.size.height > 0 { return image.size.width / image.size.height }
            if let size = cache.pageSize(pages[slot]), size.height > 0 { return size.width / size.height }
            return 0.65
        }
        let totalAspect = aspects.reduce(0, +)
        var height = bounds.height
        var width = height * totalAspect
        if width > bounds.width {
            width = bounds.width
            height = width / totalAspect
        }
        content.frame = CGRect(x: 0, y: 0, width: width, height: height)
        var x: CGFloat = 0
        for (view, aspect) in zip(imageViews, aspects) {
            let pageWidth = height * aspect
            view.frame = CGRect(x: x, y: 0, width: pageWidth, height: height)
            x += pageWidth
        }
        scrollView.contentSize = content.frame.size
        centre()
    }

    private func centre() {
        if onPanel, let panelIndex, let placement = placement(ofPanel: panelIndex, scale: scrollView.zoomScale) {
            scrollView.contentInset = placement.inset
            return
        }
        let bounds = scrollView.bounds.size
        let size = scrollView.contentSize
        scrollView.contentInset = UIEdgeInsets(
            top: max(0, (bounds.height - size.height) / 2),
            left: max(0, (bounds.width - size.width) / 2),
            bottom: 0,
            right: 0
        )
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { centre() }

    /// Pinched all the way out: back to the whole page, as a double tap does.
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        guard onPanel, scale <= scrollView.minimumZoomScale + 0.01 else { return }
        onPanel = false
        setDim(nil, animated: true)
        centre()
    }

    // MARK: - Panel View

    private func findPanels(in image: UIImage, page: Int) {
        guard let arrival, pages.count == 1 else { return }
        #if DEBUG
        let began = Date()
        #endif
        cache.panels(in: image, page: page, crop: crop, rightToLeft: rightToLeft) { [weak self] found in
            #if DEBUG
            if let self {
                let ms = Int(Date().timeIntervalSince(began) * 1000)
                ComicHarness.log("page \(page + 1): \(found.count) panels in \(ms) ms, inWindow=\(view.window != nil) bounds=\(Int(scrollView.bounds.width))x\(Int(scrollView.bounds.height))")
            }
            #endif
            guard let self, !found.isEmpty, panels.isEmpty else { return }
            panels = found
            let first = arrival == .first ? 0 : found.count - 1
            if view.window != nil, scrollView.bounds.width > 0 {
                // Found after the page came on screen: zoom in from the whole page.
                view.layoutIfNeeded()
                showPanel(first, animated: !UIAccessibility.isReduceMotionEnabled)
            } else {
                // Found ahead of time: open on the panel once the page has its real size.
                pendingPanel = first
                view.setNeedsLayout()
            }
        }
    }

    /// Moves to the next or previous panel. False at the page's last (or first) panel,
    /// or when the page has none: time to turn the page.
    func stepPanel(forward: Bool) -> Bool {
        guard let index = panelIndex else { return false }
        let next = index + (forward ? 1 : -1)
        guard panels.indices.contains(next) else { return false }
        showPanel(next, animated: !UIAccessibility.isReduceMotionEnabled)
        return true
    }

    private func showPanel(_ index: Int, animated: Bool) {
        let size = content.bounds.size
        let bounds = scrollView.bounds.size
        guard panels.indices.contains(index), size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else {
            #if DEBUG
            ComicHarness.log("WARN page \(pages.map { $0 + 1 }): panel \(index + 1) not shown, content=\(Int(size.width))x\(Int(size.height)) bounds=\(Int(bounds.width))x\(Int(bounds.height))")
            #endif
            return
        }
        let panel = rect(ofPanel: index)
        // Fill the screen with the panel, a little air around it.
        let margin: CGFloat = 10
        let fit = min((bounds.width - 2 * margin) / panel.width, (bounds.height - 2 * margin) / panel.height)
        let scale = min(scrollView.maximumZoomScale, max(scrollView.minimumZoomScale, fit))
        guard let placement = placement(ofPanel: index, scale: scale) else { return }

        panelIndex = index
        onPanel = true
        let hole = UIBezierPath(rect: CGRect(origin: .zero, size: size).insetBy(dx: -2000, dy: -2000))
        hole.append(UIBezierPath(rect: panel))
        setDim(hole.cgPath, animated: animated)

        // Centred on screen, even a panel at the page's edge: the scroll view's insets
        // make room past the edge, and the dim covers that side anyway.
        let move = { [self] in
            scrollView.zoomScale = scale
            centre()
            scrollView.contentOffset = placement.offset
        }
        if animated {
            UIView.animate(withDuration: Self.panelDuration, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction], animations: move)
        } else {
            move()
        }
    }

    /// A panel in the page's own (unzoomed) coordinates.
    private func rect(ofPanel index: Int) -> CGRect {
        let size = content.bounds.size
        let unit = panels[index]
        return CGRect(x: unit.minX * size.width, y: unit.minY * size.height, width: unit.width * size.width, height: unit.height * size.height)
    }

    /// The insets and scroll position that put a panel in the middle of the screen at `scale`.
    private func placement(ofPanel index: Int, scale: CGFloat) -> (inset: UIEdgeInsets, offset: CGPoint)? {
        guard panels.indices.contains(index), scale > 0 else { return nil }
        let bounds = scrollView.bounds.size
        let page = CGSize(width: content.bounds.width * scale, height: content.bounds.height * scale)
        let panel = rect(ofPanel: index)
        let centre = CGPoint(x: panel.midX * scale, y: panel.midY * scale)
        let inset = UIEdgeInsets(
            top: max(0, bounds.height / 2 - centre.y),
            left: max(0, bounds.width / 2 - centre.x),
            bottom: max(0, centre.y + bounds.height / 2 - page.height),
            right: max(0, centre.x + bounds.width / 2 - page.width)
        )
        return (inset, CGPoint(x: centre.x - bounds.width / 2, y: centre.y - bounds.height / 2))
    }

    /// The dark surround moves with the zoom instead of jumping ahead of it.
    private func setDim(_ path: CGPath?, animated: Bool) {
        let size = content.bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dim.frame = CGRect(origin: .zero, size: size)
        if animated {
            if let path, let old = dim.path {
                let move = CABasicAnimation(keyPath: "path")
                move.fromValue = old
                move.toValue = path
                move.duration = Self.panelDuration
                move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                dim.add(move, forKey: "path")
            } else {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = path == nil ? 1 : 0
                fade.toValue = path == nil ? 0 : 1
                fade.duration = Self.panelDuration
                dim.add(fade, forKey: "opacity")
            }
        }
        dim.path = path
        CATransaction.commit()
    }

    /// Back to the whole page (a double tap in Panel View); the next step carries on
    /// from the panel that was showing.
    private func showWholePage() {
        onPanel = false
        setDim(nil, animated: true)
        scrollView.setZoomScale(1, animated: true)
        centre()
    }

    func toggleZoom(at point: CGPoint) {
        if isZoomed {
            showWholePage()
            return
        }
        let inContent = content.convert(point, from: view)
        let scale: CGFloat = 2.5
        let size = CGSize(width: scrollView.bounds.width / scale, height: scrollView.bounds.height / scale)
        scrollView.zoom(to: CGRect(x: inContent.x - size.width / 2, y: inContent.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }
}

#if DEBUG
// MARK: - Harness (ComicHarness.swift)

extension ComicPagesController {
    fileprivate func observeHarness() {
        guard ComicHarness.isActive else { return }
        let center = NotificationCenter.default
        _ = center.addObserver(forName: ComicHarness.step, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.step(forward: true) }
        }
        _ = center.addObserver(forName: ComicHarness.report, object: nil, queue: .main) { [weak self] note in
            let step = note.object as? Int ?? -1
            MainActor.assumeIsolated { self?.harnessReport(step: step) }
        }
    }

    private func harnessReport(step: Int) {
        guard let page = pager.viewControllers?.first as? ComicSpreadController else {
            ComicHarness.log("step \(step) slot=\(current) (not a page)")
            return
        }
        let state = page.harnessState()
        ComicHarness.log("step \(step) spread=\(current + 1) \(state.line)")
        for warning in state.warnings {
            ComicHarness.log("WARN step \(step) pages=\(page.harnessPages): \(warning)")
        }
    }
}

extension ComicSpreadController {
    var harnessPages: [Int] { pages.map { $0 + 1 } }

    /// What's on screen, and anything about it that looks wrong.
    fileprivate func harnessState() -> (line: String, warnings: [String]) {
        func f(_ rect: CGRect) -> String { String(format: "(%.0f,%.0f %.0fx%.0f)", rect.minX, rect.minY, rect.width, rect.height) }
        var parts = [
            "pages=\(harnessPages)",
            "loaded=\(images.allSatisfy { $0 != nil })",
            "panels=\(panels.count)",
            "panel=\(panelIndex.map { String($0 + 1) } ?? "-")\(onPanel ? "" : " (whole page)")",
            String(format: "zoom=%.2f offset=(%.0f,%.0f) inset=(%.0f,%.0f)", scrollView.zoomScale,
                   scrollView.contentOffset.x, scrollView.contentOffset.y, scrollView.contentInset.top, scrollView.contentInset.left),
            "content=\(f(content.frame))",
        ]
        var warnings: [String] = []
        if arrival != nil, pages.count == 1, !panels.isEmpty, panelIndex == nil {
            warnings.append("page has \(panels.count) panels but none is showing")
        }
        if onPanel, let index = panelIndex, panels.indices.contains(index) {
            let size = content.bounds.size
            let onScreen = content.convert(rect(ofPanel: index), to: view)
            let visible = onScreen.intersection(view.bounds)
            let shown = visible.isNull ? 0 : (visible.width * visible.height) / max(1, onScreen.width * onScreen.height)
            let fill = max(onScreen.width / view.bounds.width, onScreen.height / view.bounds.height)
            let offCentre = CGPoint(x: onScreen.midX - view.bounds.midX, y: onScreen.midY - view.bounds.midY)
            parts.append("panelOnScreen=\(f(onScreen))")
            parts.append(String(format: "shown=%.2f fill=%.2f offCentre=(%.0f,%.0f)", shown, fill, offCentre.x, offCentre.y))
            if shown < 0.97 { warnings.append(String(format: "panel %d cut off: %.0f%% on screen", index + 1, shown * 100)) }
            if abs(offCentre.x) > 4 || abs(offCentre.y) > 4 {
                warnings.append(String(format: "panel %d not centered: off by (%.0f, %.0f)", index + 1, offCentre.x, offCentre.y))
            }
            if fill < 0.6 { warnings.append(String(format: "panel %d only fills %.0f%% of the screen", index + 1, fill * 100)) }
            if dim.path == nil { warnings.append("panel \(index + 1) showing without the dim") }
            if let hole = dim.path?.boundingBoxOfPath, abs(hole.width - (size.width + 4000)) > 1 {
                warnings.append("dim path looks wrong: \(f(hole))")
            }
        } else {
            if isZoomed, arrival != nil { warnings.append("zoomed in with no panel chosen") }
            if dim.path != nil { warnings.append("dim left on with no panel") }
        }
        return (parts.joined(separator: " "), warnings)
    }
}
#endif

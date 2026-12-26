import Metal
import ReaderKit
import UIKit

/// How pages turn.
enum PageTurn: String, Codable, CaseIterable, Identifiable {
    case curl, slide
    var id: String { rawValue }
    var label: String { self == .curl ? "Curl" : "Slide" }
}

/// Shows a book on top of `BookSession` layouts: one page, or a two-page spread when the
/// screen is wide (the unfolded iPhone Duo, landscape), turning with a page curl or a slide.
///
/// The engine only knows pages. A spread is two consecutive pages of one chapter; a chapter
/// with an odd page count gets a blank page at its end, so every chapter opens on a left page.
@MainActor
final class PagedReaderController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate, PageAccessibilityHost, NarrationPages {
    let session: BookSession
    private(set) var style: TextStyle
    private(set) var theme: ReaderTheme
    /// Your theme across the app, whose accent the pages were drawn in (`ReaderAccent`).
    private var appTheme = AppThemeStore.shared.theme
    private(set) var pageTurn: PageTurn
    private(set) var allowsSpreads: Bool
    var onPositionChange: ((Position, PageInfo) -> Void)?
    var onTapCenter: (() -> Void)?
    /// Look Up on one selected word: the word sheet, where it can be saved.
    var onPickWord: ((PickedWord) -> Void)?
    /// Called just before a jump, while the reader is still at the place they're leaving.
    var onWillJump: (() -> Void)?
    /// What the reader picked from the selection menu that changes their highlights.
    var onSelectionAction: ((SelectionAction) -> Void)?
    /// A chapter's saved highlights, for its pages to draw.
    var highlightsProvider: ((Int) -> [HighlightSpan])?
    /// Whether every word selected is highlighted already: Highlight then takes it off.
    var isHighlighted: ((SelectedText) -> Bool)?
    /// Whether carrying this out deletes a note on a highlight, so the reader is asked first.
    var losesNote: ((SelectionAction) -> Bool)?
    /// What clubmates said in a chapter, for its pages to mark.
    var clubMarksProvider: ((Int) -> [ClubMarkSpan])?
    /// A tap on a club mark: its chip, or the words themselves.
    var onOpenClubMark: ((UUID) -> Void)?
    /// Whether one of the reader's clubs is reading this book, so a selection offers the panel
    /// with the emoji and Comment.
    var offersClubPanel: (() -> Bool)?
    /// That panel came up: the controls get out of its way.
    var onClubPanel: (() -> Void)?
    /// The line over a page that starts at the first place; the second is where the page
    /// before it starts (nil for a chapter's first page). See `RunningTitle`.
    var runningTitleProvider: ((Position, Position?) -> String)?
    /// The book's title and author, for sharing a passage as a quote.
    var quoteSource: (() -> (title: String, author: String?))?
    /// Whether a selection can be shared as a picture (needs the website, so a signed-in reader).
    var canShareCard: (() -> Bool)?
    /// Reading along with an audiobook: a tap on a line of text goes here first. Answers
    /// whether it was taken (see `ReadAlong`).
    var onTapLine: ((Position) -> Bool)?
    /// Reading along is waiting for a line to be tapped, wherever on the page it is. The
    /// margins still turn the page.
    var wantsLine = false
    /// The reader turned or jumped somewhere themselves (not the narration, not a re-layout).
    var onReaderMoved: (() -> Void)?
    var hidesPageNumbers = false {
        didSet {
            guard hidesPageNumbers != oldValue else { return }
            for page in pages.values { page.hidesFooter = hidesPageNumbers }
        }
    }
    /// The controls are over the page: the Duo's stand right where the chips are, so the chips
    /// step aside, and a tap there is for the controls. The dotted lines stay.
    var hidesClubChips = false {
        didSet {
            guard hidesClubChips != oldValue else { return }
            for page in pages.values { page.setClubChips(hidden: hidesClubChips, animated: page.isViewLoaded && page.view.window != nil) }
            // The turn's pictures of those pages have the chips in them.
            guard pages.values.contains(where: { !$0.clubMarks.isEmpty }) else { return }
            curlTextures.removeAll()
            prepareNeighboursSoon()
        }
    }
    /// Where the reader is: the start of the first page shown, or the exact place they jumped to.
    private(set) var currentPosition: Position?

    private struct Mode: Equatable {
        var turn: PageTurn
        var spread: Bool
        /// A single-page curl with UIKit's animation: each page has a back (`BackPageViewController`), so the curling
        /// page shows paper instead of UIKit's see-through, whitish copy of its front.
        var backed: Bool { turn == .curl && !spread }
    }

    private struct PageKey: Hashable {
        let layout: ObjectIdentifier
        let page: Int
    }

    private var pager: UIPageViewController?
    private var mode: Mode?
    /// Press and hold: selects a word, the start of a text selection.
    private let press = UILongPressGestureRecognizer()
    /// Text selection: the overlay, the handles and the menu (see `TextSelectionController`).
    private(set) lazy var textSelection = TextSelectionController(host: self)
    /// The page turn under way is the selection's own, carrying it onto the next page.
    private var isSelectionTurn = false
    /// The exact place to keep in view across re-layouts, until the reader turns a page.
    private var target: Position?
    private var current: (chapter: Int, page: Int)?
    private var pageSize: CGSize = .zero
    private var insets: UIEdgeInsets = .zero
    /// Where a running title fits above the text (see `DuoFrontCamera.titleInset`); nil on
    /// most screens, where there isn't one.
    private var titleInset: CGFloat?
    /// The smallest safe area seen at the current screen size. Showing the reader's menu also
    /// shows the status bar, which grows the safe area on some devices (beside the pages in
    /// landscape); laying out against the live value would reflow the text, with wider margins,
    /// every time the menu opens. The menu floats over the pages instead.
    private var stableSafeArea: (size: CGSize, insets: UIEdgeInsets)?
    /// A `show` is waiting for its layout; the pages on screen are about to be replaced.
    private var isShowing = false
    /// Page controllers by layout and page, so a text container only ever has one text view.
    private var pages: [PageKey: PageViewController] = [:]
    private var spreads: [PageKey: SpreadViewController] = [:]
    /// The backs of single pages in a curl, by their front's key.
    private var backs: [PageKey: BackPageViewController] = [:]
    private var generation = 0
    private var isTransitioning = false
    /// A jump or re-layout that finished while a page turn was animating.
    private var deferredShow: (position: Position, animated: Bool, isJump: Bool)?
    /// Chapters being laid out because the reader reached their edge.
    private var awaitedChapters: Set<Int> = []
    /// The page size changed (a fold, unfold or rotation): once the new pages are in, mark
    /// the line the reader was at, since the text has moved.
    private var marksPlaceAfterRelayout = false
    /// The "you were here" marker on screen, if any.
    private var placeMarker: UIView?
    /// The page turn or jump under way is the narration's (see `NarrationPages`).
    private var isNarrationMove = false
    /// The mark beside the line being narrated.
    private var narrationMarker: UIView?
    /// The glow on the word being spoken: one box, or two for a word split across lines.
    private var narrationGlows: [NarrationGlowView] = []
    /// The wash over the whole line being read.
    private var narrationLine: NarrationGlowView?

    /// Draws curl turns (nil where Metal isn't available: UIKit's curl is used instead).
    private var curlView: PageCurlView?
    private let curlPan = UIPanGestureRecognizer()
    /// The page turn being dragged or animated.
    private var activeTurn: CurlTurn?
    private var displayLink: CADisplayLink?
    /// Pictures of the pages on screen and either side, ready to turn.
    private var curlTextures: [ObjectIdentifier: CurlTexture] = [:]
    /// What each turn cost, for the log (see `CurlTiming`).
    private let timing = CurlTiming()
    /// Pictures that had to be made since a turn began setting up.
    private var picturesMade = 0
    #if DEBUG
    /// Stretches the turns that animate on their own, so a screen recording catches every
    /// step (`-curlSlow 8`).
    static var turnTimeScale: Double = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-curlSlow"), i + 1 < args.count, let scale = Double(args[i + 1]) else { return 1 }
        return max(scale, 0.1)
    }()
    #endif

    private struct CurlTexture {
        let page: PageViewController
        let size: CGSize
        let insets: UIEdgeInsets
        let texture: MTLTexture
    }

    /// One turn of a page, in the turning sheet's space (see `CurlState`).
    private struct CurlTurn {
        let forward: Bool
        /// What the pager shows once the turn completes.
        let next: [UIViewController]
        let sheetSize: CGSize
        let spineX: CGFloat
        let direction: CGFloat
        /// A single page going back: the previous page starts turned over and comes down flat.
        let startsTurned: Bool
        var grabY: CGFloat
        /// Where the grabbed point of the free edge is.
        var finger: CGPoint
        var animation: CurlAnimation?
        /// A drag: where the finger went down (in the sheet's space), and where it is with the
        /// page right over.
        var down: CGPoint = .zero
        var dragEndX: CGFloat = 0

        /// Screen points to the sheet's space.
        func sheetVector(_ vector: CGPoint) -> CGPoint { CGPoint(x: vector.x * direction, y: vector.y) }
        func sheetPoint(_ point: CGPoint) -> CGPoint { CGPoint(x: (point.x - spineX) * direction, y: point.y) }
    }

    private struct CurlAnimation {
        let from: CGPoint
        let to: CGPoint
        /// When the turn's first moving frame was drawn (nil until then). The turn is timed
        /// off the screen's clock from there, so every frame is an even step on.
        var start: CFTimeInterval?
        let duration: CFTimeInterval
        /// How far the grabbed point rises mid-way (a tap's turn leans a little, like a hand's).
        let arc: CGFloat
        /// A page let go of: the speed the finger left it with, in whole journeys per whole
        /// time (see `CurlGeometry.releaseProgress`). Nil for a tap's turn.
        let startSpeed: CGFloat?
        /// Whether the sheet ends turned over.
        let turnsOver: Bool
    }

    init(session: BookSession, style: TextStyle, theme: ReaderTheme, pageTurn: PageTurn = .curl, allowsSpreads: Bool = true) {
        self.session = session
        self.style = style
        self.theme = theme
        self.pageTurn = pageTurn
        self.allowsSpreads = allowsSpreads
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = theme.background.platformColor
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.delegate = self
        view.addGestureRecognizer(tap)
        press.addTarget(self, action: #selector(handleLongPress(_:)))
        press.minimumPressDuration = 0.45
        press.delegate = self
        view.addGestureRecognizer(press)
        tap.require(toFail: press)
        if let curl = PageCurlView(frame: view.bounds, theme: theme) {
            curl.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            curl.isHidden = true
            view.addSubview(curl)
            curlView = curl
            curlPan.addTarget(self, action: #selector(handlePan(_:)))
            curlPan.delegate = self
            curlPan.maximumNumberOfTouches = 1
            view.addGestureRecognizer(curlPan)
        }
        textSelection.attach(to: view, below: curlView)
        textSelection.handlePress.delegate = self
        textSelection.themeChanged()
        NotificationCenter.default.addObserver(self, selector: #selector(willResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(didBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(didBecomeActive), name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reduceMotionChanged), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        cancelCurl()
        // Rotating, folding and unfolding: check again once the new size has settled, in case a
        // layout pass during the animation saw the old bounds.
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.relayoutIfNeeded(force: false)
        }
    }

    /// Leaving the app mid-turn puts the page back.
    @objc private func willResignActive() {
        cancelCurl()
    }

    /// Catches up on a size change that happened while the app was in the background.
    @objc private func didBecomeActive() {
        relayoutIfNeeded(force: false)
    }

    /// Reduce Motion was switched on or off: swap the curl in or out.
    @objc private func reduceMotionChanged() {
        relayoutIfNeeded(force: false)
    }

    /// How pages turn right now. With Reduce Motion on (Settings > Accessibility > Motion) the
    /// page curl is off: a tap changes the page in place, and a swipe slides it under the finger.
    private var effectiveTurn: PageTurn {
        UIAccessibility.isReduceMotionEnabled ? .slide : pageTurn
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        relayoutIfNeeded(force: false)
        #if DEBUG
        showFrontCameraCorner()
        #endif
    }

    /// Picks one page or a spread for the current size, and lays out again when the page size
    /// changes (rotating, folding, unfolding), keeping the same place.
    private func relayoutIfNeeded(force: Bool) {
        // Going to the background, iOS turns the window to the other orientation for the app
        // switcher's snapshots. Don't rebuild pages for that; catch up when the app is back.
        guard isViewLoaded, UIApplication.shared.applicationState != .background else { return }
        let spread = wantsSpread()
        let (size, newInsets) = metrics(spread: spread)
        guard size.width >= 80, size.height >= 80 else { return }
        let newMode = Mode(turn: effectiveTurn, spread: spread)
        // Pages on screen laid out for another size (a rotation or fold the pager swallowed)
        // are stale even when the stored size is current.
        let stale = !isShowing && visiblePages().map { $0.first.layout.pageSize != size } == true
        // A running title only over a single page with a band beside the camera above it.
        let newTitleInset = spread ? nil : DuoFrontCamera.titleInset(
            top: newInsets.top,
            margin: newInsets.right,
            bounds: view.bounds.size,
            camera: frontCameraCorner()
        )
        guard force || stale || newMode != mode || size != pageSize || newInsets != insets
            || newTitleInset != titleInset else { return }
        // Only a change of page size moves the text: not the first layout, and not new insets.
        if pageSize != .zero, size != pageSize { marksPlaceAfterRelayout = true }
        pageSize = size
        insets = newInsets
        // The pictures kept for the curl were taken with or without the title.
        if newTitleInset != titleInset { curlTextures.removeAll() }
        titleInset = newTitleInset
        if newMode != mode { buildPager(newMode) }
        if let position = target ?? currentPosition { show(position, animated: false, isJump: false) }
    }

    private func wantsSpread() -> Bool {
        let bounds = view.bounds.size
        guard allowsSpreads, bounds.width >= 600 else { return false }
        // Facing pages only when the screen is wider than it is tall, like Apple Books. A
        // regular-width screen held upright (an unfolded phone, an iPad in portrait) would
        // otherwise get two tall, narrow halves.
        return bounds.width > bounds.height
    }

    private func buildPager(_ mode: Mode) {
        if let old = pager {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        pages.removeAll()
        spreads.removeAll()
        curlTextures.removeAll()
        cancelCurl()
        backs.removeAll()
        isTransitioning = false

        let pager: UIPageViewController
        switch mode.turn {
        case .curl:
            let spine: UIPageViewController.SpineLocation = mode.spread ? .mid : .min
            pager = UIPageViewController(
                transitionStyle: .pageCurl,
                navigationOrientation: .horizontal,
                options: [.spineLocation: NSNumber(value: spine.rawValue)]
            )
            // Double-sided both ways: a spread's pages back onto each other, and a single
            // page gets a back of its own. One-sided, UIKit draws the back of a curling page
            // as a translucent copy of its front, which glows on a dark page.
            // With our own curl the pager never animates, so single pages need no back.
            pager.isDoubleSided = curlView == nil || mode.spread
            // Edge taps are ours (they also follow links and toggle the controls); the
            // pager's own tap recognizers would turn the page a second time. With our own
            // curl, drags are ours too: the pager only holds the pages.
            for recognizer in pager.gestureRecognizers {
                recognizer.isEnabled = curlView == nil && !(recognizer is UITapGestureRecognizer)
            }
        case .slide:
            pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 0])
        }
        pager.dataSource = self
        // The delegate is set once the first pages are in (see `show`): a curl pager asks it
        // for a spine as soon as it joins the window, and with no pages yet any answer fails
        // UIKit's check that the page count matches the spine.
        addChild(pager)
        pager.view.frame = view.bounds
        pager.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pager.view.backgroundColor = theme.background.platformColor
        view.insertSubview(pager.view, at: 0)
        pager.didMove(toParent: self)
        self.pager = pager
        self.mode = mode
    }

    // MARK: - Navigation

    /// Opens the book at a position (not a jump: it doesn't count as browsing).
    func open(at position: Position) {
        target = position
        show(position, animated: false, isJump: false)
    }

    /// Jumps to a position from the contents, the scrubber, a bookmark or a link.
    func go(to position: Position, animated: Bool) {
        isNarrationMove = false
        jump(to: position, animated: animated)
    }

    private func jump(to position: Position, animated: Bool) {
        onWillJump?()
        target = position
        show(position, animated: animated, isJump: true)
    }

    func apply(style: TextStyle, theme: ReaderTheme) {
        guard style != self.style || theme != self.theme else { return }
        self.style = style
        self.theme = theme
        guard isViewLoaded else { return }
        view.backgroundColor = theme.background.platformColor
        pager?.view.backgroundColor = theme.background.platformColor
        cancelCurl()
        curlView?.theme = theme
        textSelection.clear()
        textSelection.themeChanged()
        session.invalidateLayouts()
        pages.removeAll()
        spreads.removeAll()
        curlTextures.removeAll()
        backs.removeAll()
        relayoutIfNeeded(force: true)
    }

    /// Your theme's accent changed while the book is open: highlights and marks take the new one.
    func apply(appTheme: PageTheme?) {
        guard appTheme != self.appTheme else { return }
        self.appTheme = appTheme
        guard isViewLoaded else { return }
        textSelection.themeChanged()
        for page in pages.values where !page.isBlank { page.accentChanged() }
        // The pictures of pages kept for the curl were taken in the old one.
        curlTextures.removeAll()
        prepareNeighboursSoon()
    }

    func apply(pageTurn: PageTurn, allowsSpreads: Bool) {
        guard pageTurn != self.pageTurn || allowsSpreads != self.allowsSpreads else { return }
        self.pageTurn = pageTurn
        self.allowsSpreads = allowsSpreads
        relayoutIfNeeded(force: true)
    }

    func goForward() { readerTurns(forward: true) }
    func goBackward() { readerTurns(forward: false) }

    private func readerTurns(forward: Bool) {
        // A turn the narration started lands first, as its own.
        finishAnimatedCurl()
        isNarrationMove = false
        turn(forward: forward)
    }

    // MARK: - Hardware keyboard (iPad, or a keyboard paired with a phone)

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Take the keyboard so arrow keys turn pages without tapping the page first.
        becomeFirstResponder()
    }

    override var keyCommands: [UIKeyCommand]? {
        let commands = [
            UIKeyCommand(title: "Next Page", action: #selector(keyForward), input: UIKeyCommand.inputRightArrow),
            UIKeyCommand(title: "Previous Page", action: #selector(keyBackward), input: UIKeyCommand.inputLeftArrow),
            UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [], action: #selector(keyForward)),
            UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [], action: #selector(keyBackward)),
            UIKeyCommand(input: UIKeyCommand.inputPageDown, modifierFlags: [], action: #selector(keyForward)),
            UIKeyCommand(input: UIKeyCommand.inputPageUp, modifierFlags: [], action: #selector(keyBackward)),
            UIKeyCommand(input: " ", modifierFlags: [], action: #selector(keyForward)),
            UIKeyCommand(input: " ", modifierFlags: .shift, action: #selector(keyBackward)),
        ]
        // The arrow keys would otherwise be taken by the system for focus movement first.
        commands.forEach { $0.wantsPriorityOverSystemBehavior = true }
        return commands
    }

    @objc private func keyForward() { goForward() }
    @objc private func keyBackward() { goBackward() }

    private func turn(forward: Bool, retried: Bool = false) {
        let began = CACurrentMediaTime()
        // Tapping again mid-turn lands that turn at once and starts the next, so pages can
        // be flipped through as fast as the reader taps.
        finishAnimatedCurl()
        clearPlaceMarker()
        // Turning the page lets go of selected text, unless the selection asked for the turn.
        if !isSelectionTurn { textSelection.clear() }
        guard !isTransitioning, let pager, let mode, let shown = pager.viewControllers, !shown.isEmpty else { return }
        guard let next = neighbours(of: shown, forward: forward) else {
            // The next chapter isn't laid out yet: wait for it once, then turn.
            guard !retried, let edge = edgeChapter(of: shown, forward: forward) else { return }
            Task {
                _ = await session.layout(at: edge, style: style, theme: theme, pageSize: pageSize)
                turn(forward: forward, retried: true)
            }
            return
        }
        if mode.turn == .curl, curlView != nil {
            picturesMade = 0
            guard var turn = beginCurl(forward: forward, next: next) else { return }
            timing.begin(kind: "tap", forward: forward, spread: mode.spread, since: began, picturesMade: picturesMade)
            let width = turn.sheetSize.width
            let height = turn.sheetSize.height
            // As if turned by a hand near the bottom of the page.
            turn.grabY = height * 0.82
            if turn.startsTurned {
                turn.finger = CGPoint(x: -width, y: turn.grabY)
                animate(&turn, to: CGPoint(x: width, y: turn.grabY), duration: 0.34, arc: height * 0.05, startSpeed: nil, turnsOver: false)
            } else {
                turn.finger = CGPoint(x: width, y: turn.grabY)
                animate(&turn, to: CGPoint(x: -width, y: turn.grabY), duration: 0.34, arc: height * 0.05, startSpeed: nil, turnsOver: true)
            }
            activeTurn = turn
            startCurl()
            return
        }
        if UIAccessibility.isReduceMotionEnabled {
            // No slide: the next page simply takes this one's place.
            pager.setViewControllers(next, direction: forward ? .forward : .reverse, animated: false)
            didLand()
            runDeferredShow()
            return
        }
        isTransitioning = true
        pager.setViewControllers(next, direction: forward ? .forward : .reverse, animated: true) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.pager === pager else { return }
                // A slide pager remembers stale neighbours after a programmatic turn.
                if mode.turn == .slide { pager.setViewControllers(next, direction: .forward, animated: false) }
                self.isTransitioning = false
                self.didLand()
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
        isShowing = true
        let style = style
        let theme = theme
        let size = pageSize
        Task {
            let layout = await session.layout(at: position.index, style: style, theme: theme, pageSize: size)
            guard token == generation else { return }
            isShowing = false
            guard let pager, let mode else { return }
            // Never swap pages under a turn in progress; finish it first.
            guard !isTransitioning else {
                deferredShow = (position, animated, isJump)
                return
            }
            let page = layout.page(containingCanonical: position.offset)
            let first = mode.spread ? page - page % 2 : page
            let controllers = sheet(chapter: position.index, firstPage: first, layout: layout)
            let backwards = current.map { (position.index, first) < ($0.chapter, $0.page) } ?? false
            clearPlaceMarker()
            textSelection.clear()
            pager.setViewControllers(controllers, direction: backwards ? .reverse : .forward, animated: animated)
            if pager.delegate == nil { pager.delegate = self }
            let isNarration = isNarrationMove
            isNarrationMove = false
            settle(chapter: position.index, firstPage: first, layout: layout, exact: position, isJump: isJump)
            if isJump, !isNarration { onReaderMoved?() }
            if marksPlaceAfterRelayout, !animated, !isJump {
                marksPlaceAfterRelayout = false
                markPlace(position)
            }
        }
    }

    // MARK: - You were here

    /// Puts a soft accent marker on the line holding `position` for a couple of seconds, so
    /// the reader finds their place after the text reflows (folding, unfolding, rotating).
    /// It sits over the pager, not in a page, so pictures taken of pages for the curl never
    /// include it.
    private func markPlace(_ position: Position) {
        guard let pager, let shown = visiblePages() else { return }
        pager.view.layoutIfNeeded()
        for page in [shown.first, shown.last] where page.ref.chapter == position.index {
            guard let line = page.lineRect(atCanonical: position.offset) else { continue }
            // A short bar in the margin beside the line, not a wash over the text, which
            // looked like a text selection.
            let lineFrame = page.view.convert(line, to: view)
            let frame = CGRect(x: lineFrame.minX - 12, y: lineFrame.minY + 1, width: 4, height: max(8, lineFrame.height - 2))
            guard view.bounds.intersects(frame) else { continue }
            let marker = UIView(frame: frame)
            marker.isUserInteractionEnabled = false
            marker.backgroundColor = ReaderAccent.mark(on: theme)
            marker.layer.cornerRadius = 2
            marker.alpha = 0
            view.insertSubview(marker, aboveSubview: pager.view)
            placeMarker = marker
            UIView.animate(withDuration: 0.25) { marker.alpha = 1 }
            UIView.animate(withDuration: 0.6, delay: 2.6, options: [.allowUserInteraction, .beginFromCurrentState]) {
                marker.alpha = 0
            } completion: { _ in
                marker.removeFromSuperview()
            }
            accessibilityAnnouncePlace(page: page)
            return
        }
    }

    private func accessibilityAnnouncePlace(page: PageViewController) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .layoutChanged, argument: page.pageView)
    }

    // MARK: - Reading along (NarrationPages)

    var canMoveForNarration: Bool {
        isViewLoaded && view.window != nil && UIApplication.shared.applicationState == .active
            && !isTransitioning && !isShowing && deferredShow == nil
            && !textSelection.isActive && presentedViewController == nil
    }

    var pageStart: Position? {
        guard let page = visiblePages()?.first else { return nil }
        return Position(index: page.ref.chapter, offset: page.layout.canonicalStart(ofPage: page.ref.page))
    }

    /// Looks a few turns either way of what's showing for the page with a place on it.
    func narrationDistance(to position: Position) -> NarrationDistance {
        guard let shown = visiblePages() else { return .unknown }
        let isSpread = mode?.spread ?? false
        func holds(_ chapter: Int, _ first: Int, _ layout: ChapterLayout) -> Bool {
            guard chapter == position.index else { return false }
            return (first ... first + (isSpread ? 1 : 0)).contains(layout.page(containingCanonical: position.offset))
        }
        let start = shown.first
        if holds(start.ref.chapter, start.ref.page, start.layout) { return .onScreen }
        let forward = (position.index, position.offset) > (start.ref.chapter, start.layout.canonicalStart(ofPage: start.ref.page))
        let edge = forward ? shown.last : shown.first
        var at = (chapter: edge.ref.chapter, page: edge.ref.page, layout: edge.layout)
        for turns in 1 ... 3 {
            guard let next = page(from: at.chapter, page: at.page, layout: at.layout, step: forward ? 1 : -1) else {
                // The edge of the book, or a chapter still being laid out (asking starts it).
                let other = at.chapter + (forward ? 1 : -1)
                let isComing = session.document.readingOrder.indices.contains(other)
                return isComing && abs(position.index - other) <= 1 ? .unknown : .far
            }
            let first = isSpread ? next.page - next.page % 2 : next.page
            if holds(next.chapter, first, next.layout) { return .turns(forward ? turns : -turns) }
            at = (next.chapter, forward && isSpread ? first + 1 : first, next.layout)
        }
        return .far
    }

    func turnForNarration(forward: Bool) {
        isNarrationMove = true
        turn(forward: forward)
        // Nothing to turn to after all, or it has landed already (Reduce Motion).
        if !isTransitioning { isNarrationMove = false }
    }

    func goForNarration(to position: Position) {
        isNarrationMove = true
        jump(to: position, animated: false)
        if !isShowing { isNarrationMove = false }
    }

    /// A thin bar in the margin beside the line being read, sliding from line to line. Over
    /// the pager like the "you were here" marker, so the curl's pictures never include it.
    func markNarration(at position: Position?, showsWord: Bool, showsLine: Bool) {
        guard let position, let pager, !isTransitioning, !isShowing,
              let page = shownPages.first(where: { page in
                  !page.isBlank && page.ref.chapter == position.index
                      && page.layout.page(containingCanonical: position.offset) == page.ref.page
              }),
              let line = page.lineRect(atCanonical: position.offset), let text = page.textFrame
        else {
            hideNarrationMarks()
            return
        }
        // Always the same distance from the text, whatever this line's own indent.
        let box = page.view.convert(CGRect(x: text.minX, y: line.minY, width: text.width, height: line.height), to: view)
        let frame = CGRect(x: max(4, box.minX - 13), y: box.minY + 1, width: 4, height: max(8, box.height - 2))
        let marker = narrationMarker ?? {
            let marker = UIView()
            marker.isUserInteractionEnabled = false
            marker.layer.cornerRadius = 2
            marker.isHidden = true
            narrationMarker = marker
            return marker
        }()
        marker.backgroundColor = ReaderAccent.mark(on: theme)
        if marker.superview !== view { view.insertSubview(marker, aboveSubview: pager.view) }
        wash(over: showsLine ? page.lineTextRect(atCanonical: position.offset) : nil, in: page, isUnderWord: showsWord)
        glow(on: showsWord ? page.wordRects(atCanonical: position.offset) : [], in: page)
        guard marker.frame != frame || marker.isHidden else { return }
        // It slides down to the next line; anywhere else, it's just there.
        let isNextLine = !marker.isHidden && marker.frame.minX == frame.minX && abs(marker.frame.minY - frame.minY) < frame.height * 3
        marker.isHidden = false
        guard isNextLine, !UIAccessibility.isReduceMotionEnabled else {
            marker.frame = frame
            return
        }
        UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { marker.frame = frame }
    }

    /// Lights up the whole line, under its text. It moves down with the mark beside it.
    private func wash(over line: CGRect?, in page: PageViewController, isUnderWord: Bool) {
        guard let line else {
            narrationLine?.isHidden = true
            return
        }
        let wash = narrationLine ?? NarrationGlowView()
        narrationLine = wash
        if wash.superview !== page.view {
            wash.isHidden = true
            page.view.insertSubview(wash, at: 0)
        }
        // Fainter with the word lit as well, so the word still stands out.
        wash.show(colour: ReaderAccent.mark(on: theme), onDark: theme.isDark, as: isUnderWord ? .lineUnderWord : .line)
        let frame = line.insetBy(dx: -5, dy: -1)
        guard wash.isHidden || wash.frame != frame else { return }
        let isNextLine = !wash.isHidden && frame.minY > wash.frame.minY && frame.minY - wash.frame.minY < frame.height * 3
        wash.isHidden = false
        wash.move(to: frame, over: isNextLine && !UIAccessibility.isReduceMotionEnabled ? 0.25 : 0)
    }

    /// Glows on the word being spoken, under the page's text so the letters stay as dark as
    /// ever. It slips along the line from word to word, and is just there on a new line.
    private func glow(on words: [CGRect], in page: PageViewController) {
        while narrationGlows.count < words.count { narrationGlows.append(NarrationGlowView()) }
        for glow in narrationGlows where glow.superview !== page.view {
            glow.isHidden = true
            if let line = narrationLine, line.superview === page.view {
                page.view.insertSubview(glow, aboveSubview: line)
            } else {
                page.view.insertSubview(glow, at: 0)
            }
        }
        for (i, glow) in narrationGlows.enumerated() {
            guard i < words.count else {
                glow.isHidden = true
                continue
            }
            let frame = words[i].insetBy(dx: -3, dy: -1)
            glow.show(colour: ReaderAccent.mark(on: theme), onDark: theme.isDark, as: .word)
            guard glow.isHidden || glow.frame != frame else { continue }
            let isAlongTheLine = !glow.isHidden && abs(glow.frame.midY - frame.midY) < frame.height / 2 && frame.minX > glow.frame.minX
            glow.isHidden = false
            glow.move(to: frame, over: isAlongTheLine && !UIAccessibility.isReduceMotionEnabled ? 0.12 : 0)
        }
    }

    private func hideNarrationMarks() {
        narrationMarker?.isHidden = true
        narrationLine?.isHidden = true
        narrationGlows.forEach { $0.isHidden = true }
    }

    // MARK: - VoiceOver page turns (PageAccessibilityHost)

    /// A turn VoiceOver asked for is under way: when it lands, VoiceOver moves to the new page.
    private var movesVoiceOverOnLanding = false

    /// A three-finger swipe on the page, the page's Next/Previous actions, or VoiceOver
    /// reaching the end of the page while reading.
    func accessibilityTurnPage(forward: Bool) -> Bool {
        guard !isTransitioning, let shown = pager?.viewControllers, !shown.isEmpty,
              neighbours(of: shown, forward: forward) != nil || edgeChapter(of: shown, forward: forward) != nil
        else { return false }
        movesVoiceOverOnLanding = true
        readerTurns(forward: forward)
        return true
    }

    func accessibilityShowControls() {
        onTapCenter?()
    }

    func accessibilityOpenClubMark(_ id: UUID) {
        onOpenClubMark?(id)
    }

    private func clearPlaceMarker() {
        placeMarker?.removeFromSuperview()
        placeMarker = nil
        hideNarrationMarks()
    }

    /// After a completed turn, records the pages now showing.
    private func didLand() {
        clearPlaceMarker()
        target = nil
        let isNarration = isNarrationMove
        isNarrationMove = false
        guard let shown = visiblePages() else { return }
        settle(chapter: shown.first.ref.chapter, firstPage: shown.first.ref.page, layout: shown.first.layout, exact: nil, isJump: false)
        if !isNarration { onReaderMoved?() }
        if movesVoiceOverOnLanding {
            // The page VoiceOver was on has left the screen: put it on the new one, which it reads.
            movesVoiceOverOnLanding = false
            accessibilityAnnouncePlace(page: shown.first)
        }
        if isSelectionTurn {
            isSelectionTurn = false
            textSelection.turnEnded()
        } else {
            textSelection.clear()
        }
    }

    /// Records where the reader is and reports it.
    private func settle(chapter: Int, firstPage: Int, layout: ChapterLayout, exact: Position?, isJump: Bool) {
        let href = session.document.readingOrder[chapter].href
        let shownCount = (mode?.spread ?? false) ? 2 : 1
        let lastPage = min(firstPage + shownCount - 1, layout.pageCount - 1)
        var position = Position(index: chapter, offset: layout.canonicalStart(ofPage: firstPage), href: href)
        let showsLastPage = chapter == session.document.readingOrder.count - 1 && lastPage == layout.pageCount - 1
        if showsLastPage, let length = session.cachedContent(at: chapter)?.canonicalLength {
            // The last page of the book is the end of it: 100%, so the book counts as finished.
            position = Position(index: chapter, offset: length, href: href)
        } else if let exact, exact.index == chapter,
                  (firstPage ... max(firstPage, lastPage)).contains(layout.page(containingCanonical: exact.offset))
        {
            position = Position(index: exact.index, offset: exact.offset, href: href)
        }
        current = (chapter, firstPage)
        currentPosition = position
        var pageInfo = info(chapter: chapter, firstPage: firstPage, lastPage: lastPage, layout: layout, position: position)
        pageInfo.isJump = isJump
        pageInfo.chapter = chapter
        let textStart = layout.canonicalStart(ofPage: firstPage)
        let chapterLength = session.cachedContent(at: chapter)?.canonicalLength ?? Int.max
        let textEnd = lastPage + 1 < layout.pageCount ? layout.canonicalStart(ofPage: lastPage + 1) : chapterLength
        pageInfo.visibleText = textStart ..< max(textStart, textEnd)
        onPositionChange?(position, pageInfo)

        session.evictLayouts(keeping: chapter, style: style, theme: theme, pageSize: pageSize)
        evictPages(chapter: chapter, page: firstPage, layout: layout)
        session.prefetch(around: chapter, style: style, theme: theme, pageSize: pageSize)
        prepareNeighboursSoon()
    }

    /// After a page settles, builds and draws the pages a turn either way would show, on the
    /// next run loop pass so the landing frame isn't held up. Then a turn only animates.
    private func prepareNeighboursSoon() {
        let token = generation
        DispatchQueue.main.async { [weak self] in
            guard let self, token == generation, !isTransitioning, let pager, let mode,
                  let shown = pager.viewControllers, !shown.isEmpty else { return }
            let bounds = pager.view.bounds.size
            let pageSize = mode.spread && mode.turn == .curl
                ? CGSize(width: (bounds.width / 2).rounded(.down), height: bounds.height)
                : bounds
            var upcoming: [PageViewController] = []
            for forward in [true, false] {
                for controller in neighbours(of: shown, forward: forward) ?? [] {
                    if let page = controller as? PageViewController {
                        page.prepare(size: pageSize)
                        upcoming.append(page)
                    } else if let back = controller as? BackPageViewController {
                        back.prepare(size: pageSize)
                    } else if let spread = controller as? SpreadViewController {
                        spread.prepare(size: bounds)
                    }
                }
            }
            guard mode.turn == .curl, curlView != nil else { return }
            // Pictures of these pages and the ones showing, ready for a turn either way.
            let wanted = shownPages + upcoming
            let keep = Set(wanted.map(ObjectIdentifier.init))
            curlTextures = curlTextures.filter { keep.contains($0.key) }
            warmCurlTextures(wanted, size: pageSize, token: token)
        }
    }

    /// Makes the pictures one page per run loop pass, so no single frame pays for them all.
    private func warmCurlTextures(_ queue: [PageViewController], size: CGSize, token: Int) {
        guard let page = queue.first else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, token == generation, !isTransitioning, mode?.turn == .curl else { return }
            _ = curlTexture(page, size: size)
            warmCurlTextures(Array(queue.dropFirst()), size: size, token: token)
        }
    }

    private func info(chapter: Int, firstPage: Int, lastPage: Int, layout: ChapterLayout, position: Position) -> PageInfo {
        var info = PageInfo(pageInChapter: firstPage, chapterPageCount: layout.pageCount, bookPage: nil, bookPageCount: nil, isEstimate: true)
        info.visiblePages = max(1, lastPage - firstPage + 1)
        if let progress = session.progress,
           let perPage = session.charactersPerPage(style: style, theme: theme, pageSize: pageSize), perPage > 0
        {
            let count = max(1, Int((Double(progress.total) / perPage).rounded(.up)))
            info.bookPageCount = count
            info.bookPage = min(count - 1, Int(Double(progress.characters(at: position)) / perPage))
        }
        return info
    }

    // MARK: - Pages and spreads

    /// The live safe area, except that at an unchanged screen size it only ever shrinks, so
    /// the status bar coming and going with the menu doesn't change the page margins.
    /// A new size (rotating, folding, unfolding) starts afresh.
    ///
    /// While the status bar is hidden (reading), the live value is the one pages are meant
    /// for, and it's remembered for this screen size. While the menu shows the status bar, a
    /// size seen before uses what was remembered: unfolding the Duo with the menu open used to
    /// lay the pages out around its 84pt status column (side margins of 92pt instead of about
    /// 40) until the menu was tapped away (Connor, 2026-12-17).
    private func stableSafeAreaInsets(for bounds: CGSize) -> UIEdgeInsets {
        let live = view.safeAreaInsets
        if let statusBarHidden = view.window?.windowScene?.statusBarManager?.isStatusBarHidden {
            if statusBarHidden {
                ReadingSafeArea.remember(live, for: bounds)
            } else if let reading = ReadingSafeArea.remembered(for: bounds) {
                stableSafeArea = (bounds, reading)
                return reading
            }
        }
        guard let stored = stableSafeArea, stored.size == bounds else {
            stableSafeArea = (bounds, live)
            return live
        }
        let kept = UIEdgeInsets(
            top: min(stored.insets.top, live.top),
            left: min(stored.insets.left, live.left),
            bottom: min(stored.insets.bottom, live.bottom),
            right: min(stored.insets.right, live.right)
        )
        stableSafeArea = (bounds, kept)
        return kept
    }

    private func metrics(spread: Bool) -> (CGSize, UIEdgeInsets) {
        let bounds = view.bounds.size
        let safe = stableSafeAreaInsets(for: bounds)
        // Side margins like Apple Books: about 8.5% of the page's width (≈40 pt on the folded
        // Duo, ≈53 pt unfolded upright), scaled by the Margins setting. Side safe-area insets
        // only matter in landscape (the camera housing, or the Duo's side status bar); upright
        // they don't widen the margins.
        let landscape = bounds.width > bounds.height
        let pageWidth = spread ? bounds.width / 2 : bounds.width
        let base = min(56, max(16, pageWidth * 0.085)) * CGFloat(style.margins)
        let hardware = landscape ? max(safe.left, safe.right) + 8 : 0
        let side = max(base, hardware).rounded()
        // The folded Duo's camera is in a corner the safe area doesn't cover once the status
        // bar is hidden: text that would run level with it starts below it instead (or stops
        // above it, with the phone turned so the camera is at the foot of the screen).
        let (top, bottom) = DuoFrontCamera.margins(
            top: max(44, safe.top + 6).rounded(),
            bottom: max(36, safe.bottom + 14).rounded(),
            side: side,
            bounds: bounds,
            camera: frontCameraCorner()
        )
        let height = max(0, bounds.height - top - bottom).rounded(.down)
        let measure = Self.maxLineWidth(for: style)
        if spread {
            // Each page gets half the screen: the outer margin, and a gutter at the spine.
            let inner = max(18, (side * 0.9).rounded())
            let full = max(0, (bounds.width / 2).rounded(.down) - side - inner)
            // A wide spread (a big iPad sideways) caps each page's lines too; the spare width
            // goes to both margins, so the two columns stay balanced around the spine.
            let extra = max(0, full - measure)
            let width = full - extra
            let outer = side + (extra / 2).rounded(.down)
            let gutter = inner + (extra / 2).rounded(.up)
            return (CGSize(width: width, height: height), UIEdgeInsets(top: top, left: outer, bottom: bottom, right: gutter))
        }
        let full = max(0, bounds.width - 2 * side).rounded(.down)
        // On a wide page (an iPad held upright) lines would run twice a comfortable length;
        // cap them and center the column, like Apple Books. Phones never reach the cap.
        let width = min(full, measure)
        let margin = side + ((full - width) / 2).rounded(.down)
        return (CGSize(width: width, height: height), UIEdgeInsets(top: top, left: margin, bottom: bottom, right: margin))
    }

    /// The corner the folded Duo's front camera takes, in this view's coordinates (nil on
    /// every other device, and unfolded).
    private func frontCameraCorner() -> CGRect? {
        if let window = view.window {
            return DuoFrontCamera.current(in: window).map { view.convert($0.corner, from: window) }
        }
        // Not on screen yet: the reader fills the window it's about to join.
        return DuoFrontCamera.current()?.corner
    }

    #if DEBUG
    /// `-showFrontCamera`: tints the corner kept clear for the camera, to hold against the
    /// real one on the phone (or to see it at all in a simulator's screenshots).
    private func showFrontCameraCorner() {
        guard DuoFrontCamera.showsCorner else { return }
        let tag = 0xCA3E7A
        let marker = view.viewWithTag(tag)
        guard let corner = frontCameraCorner() else {
            marker?.removeFromSuperview()
            return
        }
        // Only touched when something changed: this runs in every layout pass.
        if let marker {
            if marker.frame != corner { marker.frame = corner }
            return
        }
        let added = UIView(frame: corner)
        added.tag = tag
        added.isUserInteractionEnabled = false
        added.backgroundColor = UIColor.systemRed.withAlphaComponent(0.35)
        added.layer.borderColor = UIColor.systemRed.cgColor
        added.layer.borderWidth = 1
        // Above the pages and the curl, whatever is added after it.
        added.layer.zPosition = 1000
        view.addSubview(added)
    }
    #endif

    /// The longest comfortable line: about 70 characters of body text (≈36 ems), so it grows
    /// with the type size. Wider margins in Settings narrow it, narrower ones widen it.
    static func maxLineWidth(for style: TextStyle) -> CGFloat {
        let bodySize = style.baseSize * style.sizeScale
        let marginScale = max(0.5, style.margins).squareRoot()
        return (CGFloat(bodySize) * 36 / CGFloat(marginScale)).rounded(.down)
    }

    /// Pages a chapter occupies in this mode: its page count, plus a blank page to finish an
    /// odd chapter's last spread.
    private func slots(_ layout: ChapterLayout) -> Int {
        let count = layout.pageCount
        return (mode?.spread ?? false) ? count + count % 2 : count
    }

    private func pageController(chapter: Int, page: Int, layout: ChapterLayout) -> PageViewController {
        // Right-hand pages of a spread mirror the margins: gutter on the left.
        let pageInsets = (mode?.spread ?? false) && page % 2 == 1
            ? UIEdgeInsets(top: insets.top, left: insets.right, bottom: insets.bottom, right: insets.left)
            : insets
        let key = PageKey(layout: ObjectIdentifier(layout), page: page)
        if let cached = pages[key], cached.layout === layout {
            cached.insets = pageInsets
            cached.titleInset = titleInset
            cached.accessibilityHost = self
            cached.hidesFooter = hidesPageNumbers
            cached.setClubChips(hidden: hidesClubChips, animated: false)
            return cached
        }
        let footer = page < layout.pageCount && layout.pageCount > 1 ? "\(page + 1) of \(layout.pageCount)" : ""
        let controller = PageViewController(
            layout: layout,
            ref: PageRef(chapter: chapter, page: page),
            theme: theme,
            footer: footer,
            header: runningTitle(chapter: chapter, page: page, layout: layout),
            insets: pageInsets,
            titleInset: titleInset
        )
        controller.setHighlights(highlightsProvider?(chapter) ?? [])
        controller.setClubMarks(clubMarksProvider?(chapter) ?? [])
        controller.accessibilityHost = self
        controller.hidesFooter = hidesPageNumbers
        controller.setClubChips(hidden: hidesClubChips, animated: false)
        pages[key] = controller
        return controller
    }

    /// The line over this page, where the screen has room for one: the chapter, or the book's
    /// title on the page a chapter opens on.
    private func runningTitle(chapter: Int, page: Int, layout: ChapterLayout) -> String {
        guard let runningTitleProvider, page < layout.pageCount else { return "" }
        let href = session.document.readingOrder[chapter].href
        let start = Position(index: chapter, offset: layout.canonicalStart(ofPage: page), href: href)
        let before = page > 0
            ? Position(index: chapter, offset: layout.canonicalStart(ofPage: page - 1), href: href)
            : nil
        return runningTitleProvider(start, before)
    }

    // MARK: - Highlights and selection

    /// The saved highlights changed: redraw the pages that show them.
    func reloadHighlights() {
        for page in pages.values where !page.isBlank {
            page.setHighlights(highlightsProvider?(page.ref.chapter) ?? [])
        }
        // The pictures of pages kept for the curl were taken with the old highlights.
        curlTextures.removeAll()
        prepareNeighboursSoon()
    }

    /// What clubmates said changed: redraw the pages it shows on.
    func reloadClubMarks() {
        var spans: [Int: [ClubMarkSpan]] = [:]
        var changed = false
        for page in pages.values where !page.isBlank {
            let chapter = page.ref.chapter
            let marks = spans[chapter] ?? clubMarksProvider?(chapter) ?? []
            spans[chapter] = marks
            guard page.setClubMarks(marks) else { continue }
            changed = true
            curlTextures[ObjectIdentifier(page)] = nil
        }
        if changed { prepareNeighboursSoon() }
    }

    /// Where the text before this place starts, one page of this size back in the chapter; nil
    /// on its first page.
    func pageStart(before position: Position) -> Position? {
        guard let page = shownPages.first(where: { !$0.isBlank && $0.ref.chapter == position.index }) else { return nil }
        let at = page.layout.page(containingCanonical: position.offset)
        guard at > 0 else { return nil }
        return Position(index: position.index, offset: page.layout.canonicalStart(ofPage: at - 1), href: position.href)
    }

    /// The colour of a highlight on screen.
    func highlightColour(_ id: UUID) -> HighlightColour? {
        shownPages.lazy.flatMap(\.highlights).first { $0.id == id }?.colour
    }

    /// Selects a word the word sheet was showing, with handles to stretch it.
    func select(_ word: PickedWord) {
        textSelection.select(word)
    }

    /// Whether the page before or after what's showing belongs to the same chapter: a
    /// selection runs over a page break, but not out of its chapter.
    func canTurnForSelection(forward: Bool) -> Bool {
        guard !isTransitioning, let shown = visiblePages() else { return false }
        return forward ? shown.last.ref.page + 1 < shown.last.layout.pageCount : shown.first.ref.page > 0
    }

    /// Turns the page for a selection being dragged past the text, keeping the selection.
    /// Answers whether the turn started; `textSelection.turnEnded()` follows when it's over.
    func turnForSelection(forward: Bool) -> Bool {
        guard canTurnForSelection(forward: forward) else { return false }
        isSelectionTurn = true
        turn(forward: forward)
        if !isTransitioning { isSelectionTurn = false }
        return isSelectionTurn
    }

    /// What the pager shows for the pages starting at `firstPage`.
    private func sheet(chapter: Int, firstPage: Int, layout: ChapterLayout) -> [UIViewController] {
        guard let mode else { return [] }
        let first = pageController(chapter: chapter, page: firstPage, layout: layout)
        guard mode.spread else { return [first] }
        let second = pageController(chapter: chapter, page: firstPage + 1, layout: layout)
        switch mode.turn {
        case .curl:
            return [first, second]
        case .slide:
            let key = PageKey(layout: ObjectIdentifier(layout), page: firstPage)
            if let cached = spreads[key], cached.left === first, cached.right === second { return [cached] }
            let spread = SpreadViewController(left: first, right: second, theme: theme)
            spreads[key] = spread
            return [spread]
        }
    }

    /// The back of a single page in a curl.
    private func back(of front: PageViewController) -> BackPageViewController {
        let key = PageKey(layout: ObjectIdentifier(front.layout), page: front.ref.page)
        if let cached = backs[key], cached.front === front { return cached }
        let back = BackPageViewController(front: front, theme: theme)
        backs[key] = back
        return back
    }

    /// The first and last page controllers on screen (never a page's back).
    private func visiblePages() -> (first: PageViewController, last: PageViewController)? {
        guard let shown = pager?.viewControllers, let head = shown.first else { return nil }
        if let spread = head as? SpreadViewController { return (spread.left, spread.right) }
        guard let first = head as? PageViewController else { return nil }
        return (first, (shown.last as? PageViewController) ?? first)
    }

    /// Keeps the pages the pager can reach next and drops the rest.
    private func evictPages(chapter: Int, page: Int, layout: ChapterLayout) {
        func keep(_ controller: PageViewController) -> Bool {
            if controller.layout === layout { return abs(controller.ref.page - page) <= 3 }
            guard abs(controller.ref.chapter - chapter) == 1,
                  session.cachedLayout(at: controller.ref.chapter, style: style, theme: theme, pageSize: pageSize) === controller.layout
            else { return false }
            return controller.ref.page <= 1 || controller.ref.page >= slots(controller.layout) - 2
        }
        pages = pages.filter { keep($0.value) }
        spreads = spreads.filter { keep($0.value.left) }
        curlTextures = curlTextures.filter { keep($0.value.page) }
        backs = backs.filter { keep($0.value.front) }
    }

    /// The pages after (or before) what's showing, in the shape the pager expects.
    private func neighbours(of shown: [UIViewController], forward: Bool) -> [UIViewController]? {
        guard let pager, let mode else { return nil }
        // A double-sided single page: the pager shows the front alone, but an animated turn
        // takes the page that lands and the back of the sheet that curls. Forward, the current
        // page curls away; backward, the previous page curls back down over it.
        if mode.backed, curlView == nil {
            guard let current = shown.first as? PageViewController,
                  let next = step(fromFront: current, by: forward ? 1 : -1) else { return nil }
            return [next, back(of: forward ? current : next)]
        }
        if mode.turn == .curl, mode.spread {
            if forward {
                guard let last = shown.last, let a = pageViewController(pager, viewControllerAfter: last),
                      let b = pageViewController(pager, viewControllerAfter: a) else { return nil }
                return [a, b]
            }
            guard let first = shown.first, let b = pageViewController(pager, viewControllerBefore: first),
                  let a = pageViewController(pager, viewControllerBefore: b) else { return nil }
            return [a, b]
        }
        guard let head = shown.first else { return nil }
        let next = forward ? pageViewController(pager, viewControllerAfter: head) : pageViewController(pager, viewControllerBefore: head)
        return next.map { [$0] }
    }

    /// The chapter a turn would cross into, when the turn is at a chapter's edge.
    private func edgeChapter(of shown: [UIViewController], forward: Bool) -> Int? {
        guard let pages = visiblePages() else { return nil }
        let chapter = forward ? pages.last.ref.chapter + 1 : pages.first.ref.chapter - 1
        return session.document.readingOrder.indices.contains(chapter) ? chapter : nil
    }

    /// The page `step` slots from (chapter, page), crossing into neighbouring chapters when
    /// they're laid out. Starts laying out a neighbour that isn't, and answers nil meanwhile.
    private func page(from chapter: Int, page: Int, layout: ChapterLayout, step: Int) -> (chapter: Int, page: Int, layout: ChapterLayout)? {
        let target = page + step
        if target >= 0, target < slots(layout) { return (chapter, target, layout) }
        let other = chapter + (step > 0 ? 1 : -1)
        guard session.document.readingOrder.indices.contains(other) else { return nil }
        guard let otherLayout = session.cachedLayout(at: other, style: style, theme: theme, pageSize: pageSize) else {
            awaitLayout(of: other)
            return nil
        }
        let count = slots(otherLayout)
        let landing = step > 0 ? step - 1 : count + step
        guard landing >= 0, landing < count else { return nil }
        return (other, landing, otherLayout)
    }

    /// Lays out a chapter the reader is about to reach, then lets the pager offer it.
    private func awaitLayout(of chapter: Int) {
        guard !awaitedChapters.contains(chapter) else { return }
        awaitedChapters.insert(chapter)
        let token = generation
        #if DEBUG
        CurlTiming.sink?("waiting for chapter \(chapter) to be laid out")
        #endif
        Task {
            _ = await session.layout(at: chapter, style: style, theme: theme, pageSize: pageSize)
            awaitedChapters.remove(chapter)
            let isCurrent = token == generation
            let isReady = session.cachedLayout(at: chapter, style: style, theme: theme, pageSize: pageSize) != nil
            #if DEBUG
            CurlTiming.sink?("chapter \(chapter) laid out (same pages as when asked: \(isCurrent), ready: \(isReady), turning: \(isTransitioning))")
            #endif
            guard !isTransitioning, let pager, let shown = pager.viewControllers, !shown.isEmpty else { return }
            if isReady {
                // Re-setting what's showing makes the pager ask for its neighbours again.
                pager.setViewControllers(shown, direction: .forward, animated: false)
            }
            // Get the new chapter's first (or last) page drawn and pictured, so the turn into
            // it starts at once like any other. If the pages were laid out afresh while this
            // waited (the screen's margins settling as the book opens), whoever asked since
            // was told the chapter was on its way, so ask again for them.
            if isReady || !isCurrent { prepareNeighboursSoon() }
        }
    }

    // MARK: - UIPageViewControllerDataSource

    func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
        step(from: viewController, by: -1)
    }

    func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
        step(from: viewController, by: 1)
    }

    private func step(from controller: UIViewController, by direction: Int) -> UIViewController? {
        // Single-page curl: front, back, next front. Backwards: front, the previous page's back.
        if let back = controller as? BackPageViewController {
            return direction > 0 ? step(fromFront: back.front, by: 1) : back.front
        }
        if mode?.backed == true, curlView == nil, let front = controller as? PageViewController {
            if direction > 0 { return back(of: front) }
            return step(fromFront: front, by: -1).map { back(of: $0) }
        }
        if let spread = controller as? SpreadViewController {
            // Slide between spreads: two pages at a time, always a left page first.
            let start = direction > 0 ? spread.right : spread.left
            guard let next = page(from: start.ref.chapter, page: start.ref.page, layout: start.layout, step: direction) else { return nil }
            let first = next.page - next.page % 2
            return sheet(chapter: next.chapter, firstPage: first, layout: next.layout).first
        }
        guard let current = controller as? PageViewController else { return nil }
        return step(fromFront: current, by: direction)
    }

    /// The page `direction` pages from a page, across chapter edges once they're laid out.
    private func step(fromFront current: PageViewController, by direction: Int) -> PageViewController? {
        guard let next = page(from: current.ref.chapter, page: current.ref.page, layout: current.layout, step: direction) else { return nil }
        return pageController(chapter: next.chapter, page: next.page, layout: next.layout)
    }

    // MARK: - UIPageViewControllerDelegate

    /// Asked on every rotation, including the pretend ones iOS makes for app switcher snapshots.
    /// Without an answer the curl pager falls back to a one-sided single-page spine, finds two
    /// controllers showing and throws, crashing the app. Keep the spine of the current mode; the
    /// choice between one page and a spread follows the size, in `relayoutIfNeeded`.
    func pageViewController(_ pageViewController: UIPageViewController, spineLocationFor orientation: UIInterfaceOrientation) -> UIPageViewController.SpineLocation {
        // Nothing showing yet: keep the spine unchanged.
        guard let mode, pageViewController === pager, pageViewController.viewControllers?.isEmpty == false else {
            return pageViewController.spineLocation
        }
        pageViewController.isDoubleSided = mode.turn == .curl && (curlView == nil || mode.spread)
        return mode.spread ? .mid : .min
    }

    func pageViewController(_ pageViewController: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
        isTransitioning = true
        isNarrationMove = false
        hideNarrationMarks()
        textSelection.clear()
    }

    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        isTransitioning = false
        if completed { didLand() }
        runDeferredShow()
    }

    // MARK: - Curl

    /// A picture of a page to turn, made once and kept while the page stays near.
    private func curlTexture(_ page: PageViewController, size: CGSize) -> MTLTexture? {
        guard let curlView else { return nil }
        // A page on screen is pictured at the size it's shown at.
        let size = page.isViewLoaded && page.view.window != nil ? page.view.bounds.size : size
        guard size.width >= 1, size.height >= 1 else { return nil }
        let key = ObjectIdentifier(page)
        if let cached = curlTextures[key], cached.page === page, cached.size == size, cached.insets == page.insets {
            return cached.texture
        }
        #if DEBUG
        if let sink = CurlTiming.sink {
            let why = curlTextures[key].map { old in
                old.page !== page ? "another page had its place" : old.size != size ? "size \(old.size) to \(size)" : "margins \(old.insets) to \(page.insets)"
            } ?? "none yet"
            sink("picture of page \(page.ref.chapter).\(page.ref.page) made (\(why)), in window: \(page.viewIfLoaded?.window != nil)")
        }
        #endif
        // The picture is kept, and the glow won't be on that word by the time it's used.
        let glows = (narrationGlows + [narrationLine].compactMap { $0 }).filter { !$0.isHidden && $0.superview === page.view }
        glows.forEach { $0.isHidden = true }
        defer { glows.forEach { $0.isHidden = false } }
        guard let texture = curlView.texture(of: page, size: size) else { return nil }
        picturesMade += 1
        curlTextures[key] = CurlTexture(page: page, size: size, insets: page.insets, texture: texture)
        return texture
    }

    /// Sets up the curl view for a turn to `next` and covers the pages with it.
    private func beginCurl(forward: Bool, next: [UIViewController]) -> CurlTurn? {
        guard let curlView, let pager, let mode, mode.turn == .curl, !isTransitioning,
              let shown = pager.viewControllers else { return nil }
        let current = shown.compactMap { $0 as? PageViewController }
        let incoming = next.compactMap { $0 as? PageViewController }
        let bounds = view.bounds
        let scene: CurlScene
        let turn: CurlTurn
        if mode.spread {
            guard current.count == 2, incoming.count == 2 else { return nil }
            let half = (bounds.width / 2).rounded(.down)
            let left = CGRect(x: 0, y: 0, width: half, height: bounds.height)
            let right = CGRect(x: half, y: 0, width: bounds.width - half, height: bounds.height)
            let pageSize = left.size
            // Forward, the right page turns over onto the left, showing the next spread's left
            // page on its back; backward, the left page turns onto the right, mirrored.
            let sheet = forward ? current[1] : current[0]
            let back = forward ? incoming[0] : incoming[1]
            let under = forward ? incoming[1] : incoming[0]
            let still = forward ? current[0] : current[1]
            guard let sheetTexture = curlTexture(sheet, size: pageSize),
                  let backTexture = curlTexture(back, size: pageSize),
                  let underTexture = curlTexture(under, size: pageSize),
                  let stillTexture = curlTexture(still, size: pageSize) else { return nil }
            let sheetRect = forward ? right : left
            scene = CurlScene(
                spineX: half,
                direction: forward ? 1 : -1,
                sheetSize: sheetRect.size,
                front: sheetTexture,
                back: backTexture,
                under: (underTexture, sheetRect),
                still: (stillTexture, forward ? left : right)
            )
            turn = CurlTurn(forward: forward, next: next, sheetSize: sheetRect.size, spineX: half, direction: forward ? 1 : -1,
                            startsTurned: false, grabY: 0, finger: CGPoint(x: sheetRect.width, y: 0), animation: nil)
        } else {
            guard let page = current.first, let other = incoming.first,
                  let pageTexture = curlTexture(page, size: bounds.size),
                  let otherTexture = curlTexture(other, size: bounds.size) else { return nil }
            // Forward, this page turns over, uncovering the next. Backward, the previous page
            // comes back down over this one.
            scene = CurlScene(
                spineX: 0,
                direction: 1,
                sheetSize: bounds.size,
                front: forward ? pageTexture : otherTexture,
                back: nil,
                under: (forward ? otherTexture : pageTexture, bounds),
                still: nil
            )
            turn = CurlTurn(forward: forward, next: next, sheetSize: bounds.size, spineX: 0, direction: 1,
                            startsTurned: !forward, grabY: 0, finger: CGPoint(x: forward ? bounds.width : -bounds.width, y: 0), animation: nil)
        }
        curlView.frame = bounds
        curlView.scene = scene
        isTransitioning = true
        return turn
    }

    /// Shows the first frame of the turn and starts drawing every frame.
    private func startCurl() {
        guard let curlView, let turn = activeTurn else { return }
        curlView.state = CurlGeometry.state(finger: turn.finger, grabY: turn.grabY, size: turn.sheetSize)
        // The first frame lands together with the curl view appearing: no blank frame.
        curlView.presentsWithTransaction = true
        curlView.render()
        curlView.presentsWithTransaction = false
        curlView.isHidden = false
        timing.firstFrameDrawn()
        displayLink?.invalidate()
        let link = CADisplayLink(target: self, selector: #selector(curlFrame(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func animate(_ turn: inout CurlTurn, to target: CGPoint, duration: CFTimeInterval, arc: CGFloat, startSpeed: CGFloat?, turnsOver: Bool) {
        #if DEBUG
        let duration = duration * Self.turnTimeScale
        #endif
        turn.animation = CurlAnimation(from: turn.finger, to: target, start: nil, duration: duration, arc: arc, startSpeed: startSpeed, turnsOver: turnsOver)
    }

    @objc private func curlFrame(_ link: CADisplayLink) {
        guard var turn = activeTurn, let curlView else {
            link.invalidate()
            return
        }
        var finished: Bool?
        if var animation = turn.animation {
            // Timed by when this frame reaches the screen, not by when this happens to run:
            // each frame is then an even step on from the last, however busy the app is.
            let start = animation.start ?? link.timestamp
            animation.start = start
            turn.animation = animation
            let t = CGFloat(min(1, max(0, (link.targetTimestamp - start) / max(animation.duration, 0.001))))
            let e = animation.startSpeed.map { CurlGeometry.releaseProgress(t, startSpeed: $0) } ?? CurlGeometry.tapProgress(t)
            turn.finger = CGPoint(
                x: animation.from.x + (animation.to.x - animation.from.x) * e,
                y: animation.from.y + (animation.to.y - animation.from.y) * e - animation.arc * sin(.pi * e)
            )
            if t >= 1 { finished = animation.turnsOver }
        }
        activeTurn = turn
        let drawStart = CACurrentMediaTime()
        curlView.state = CurlGeometry.state(finger: turn.finger, grabY: turn.grabY, size: turn.sheetSize)
        curlView.render()
        timing.frame(link, drawMs: (CACurrentMediaTime() - drawStart) * 1000)
        if let finished { endCurl(turnedOver: finished) }
    }

    /// Ends the turn: lands on the new pages if it completed, and hands back to the real pages.
    private func endCurl(turnedOver: Bool) {
        guard let turn = activeTurn else { return }
        displayLink?.invalidate()
        displayLink = nil
        activeTurn = nil
        // A page going forward completes by turning over; a single page coming back, by lying flat.
        let completed = turn.startsTurned ? !turnedOver : turnedOver
        let landingStart = CACurrentMediaTime()
        if completed, let pager {
            pager.setViewControllers(turn.next, direction: turn.forward ? .forward : .reverse, animated: false)
        }
        curlView?.isHidden = true
        curlView?.scene = nil
        isTransitioning = false
        if completed { didLand() }
        isNarrationMove = false
        timing.end(completed: completed, landingMs: (CACurrentMediaTime() - landingStart) * 1000)
        // The selection's own turn was put back: it stays where it was.
        if isSelectionTurn {
            isSelectionTurn = false
            textSelection.turnEnded()
        }
        runDeferredShow()
    }

    /// Lands a turn that's animating on its own (after a tap or a release) where it was heading.
    private func finishAnimatedCurl() {
        guard let animation = activeTurn?.animation else { return }
        endCurl(turnedOver: animation.turnsOver)
    }

    /// Puts a turn in progress back where it started (rotating, leaving the app, new layout).
    private func cancelCurl() {
        guard let turn = activeTurn else { return }
        endCurl(turnedOver: turn.startsTurned)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            dragBegan(at: gesture.location(in: view), translation: gesture.translation(in: view), velocity: gesture.velocity(in: view))
        case .changed:
            dragMoved(to: gesture.location(in: view))
        case .ended:
            dragEnded(velocity: gesture.velocity(in: view), cancelled: false)
        case .cancelled, .failed:
            dragEnded(velocity: gesture.velocity(in: view), cancelled: true)
        default:
            break
        }
    }

    /// A sideways drag began: `location` is where the finger is now, `translation` how far
    /// it has come since it touched down.
    private func dragBegan(at location: CGPoint, translation: CGPoint, velocity: CGPoint) {
        let began = CACurrentMediaTime()
        finishAnimatedCurl()
        isNarrationMove = false
        clearPlaceMarker()
        textSelection.clear()
        guard activeTurn == nil, let pager, let shown = pager.viewControllers, !shown.isEmpty else { return }
        let forward = (abs(velocity.x) > 1 ? velocity.x : translation.x) < 0
        guard let next = neighbours(of: shown, forward: forward) else {
            // The next chapter is still being laid out; it's offered once it's ready.
            if let edge = edgeChapter(of: shown, forward: forward) { awaitLayout(of: edge) }
            return
        }
        picturesMade = 0
        guard var turn = beginCurl(forward: forward, next: next) else { return }
        timing.begin(kind: "drag", forward: forward, spread: mode?.spread ?? false, since: began, picturesMade: picturesMade)
        let down = CGPoint(x: location.x - translation.x, y: location.y - translation.y)
        turn.grabY = min(max(down.y, 0), turn.sheetSize.height)
        // The turn starts from here, where the drag was recognised, with the page still flat:
        // counting from where the finger first touched would jump it on by those few points.
        turn.down = turn.sheetPoint(location)
        turn.dragEndX = CurlGeometry.dragEndX(width: turn.sheetSize.width, spread: mode?.spread ?? false)
        activeTurn = turn
        followFinger(location)
        startCurl()
    }

    private func dragMoved(to location: CGPoint) {
        guard activeTurn?.animation == nil else { return }
        followFinger(location)
    }

    /// The finger lifted (or the drag was called off): the page goes over or falls back,
    /// carrying on at the speed the finger left it with.
    private func dragEnded(velocity: CGPoint, cancelled: Bool) {
        guard var turn = activeTurn, turn.animation == nil else { return }
        let width = turn.sheetSize.width
        let fingerSpeed = turn.sheetVector(velocity).x
        let over = cancelled
            ? turn.startsTurned
            : CurlGeometry.shouldTurnOver(fingerX: turn.finger.x, velocityX: fingerSpeed, width: width)
        let target = CGPoint(x: over ? -width : width, y: turn.grabY)
        let distance = target.x - turn.finger.x
        let gain = CurlGeometry.dragGain(startX: turn.down.x, width: width, endX: turn.dragEndX, turned: turn.startsTurned)
        // The edge's own speed towards where it's going (none if it was heading the other way).
        let speed = max(0, fingerSpeed * gain * (distance < 0 ? -1 : 1))
        let duration = CurlGeometry.releaseDuration(distance: distance, speed: speed)
        let startSpeed = abs(distance) > 1 ? speed * CGFloat(duration) / abs(distance) : 0
        animate(&turn, to: target, duration: duration, arc: 0, startSpeed: startSpeed, turnsOver: over)
        activeTurn = turn
    }

    #if DEBUG
    /// Drags a page as a finger would, for recordings and timing runs (ShowcaseDriver).
    /// `from` and `to` are in the view's unit square; `release` is the finger's sideways
    /// speed in points a second as it lifts, or nil to call the drag off.
    func debugDrag(from: CGPoint, to: CGPoint, duration: Double, release: CGFloat?) async {
        let size = view.bounds.size
        let start = CGPoint(x: from.x * size.width, y: from.y * size.height)
        let end = CGPoint(x: to.x * size.width, y: to.y * size.height)
        let total = CGPoint(x: end.x - start.x, y: end.y - start.y)
        let length = max((total.x * total.x + total.y * total.y).squareRoot(), 1)
        // A pan is recognised once the finger has moved about ten points.
        let slop = min(1, 10 / length)
        func translation(_ t: CGFloat) -> CGPoint { CGPoint(x: total.x * t, y: total.y * t) }
        let first = translation(slop)
        let speed = CGPoint(x: total.x / max(duration, 0.01), y: total.y / max(duration, 0.01))
        dragBegan(at: CGPoint(x: start.x + first.x, y: start.y + first.y), translation: first, velocity: speed)
        let began = CACurrentMediaTime()
        while true {
            try? await Task.sleep(for: .milliseconds(4))
            let t = CGFloat(min(1, (CACurrentMediaTime() - began) / max(duration, 0.01)))
            // Eased like a hand: quick away, slowing to the end.
            let eased = 1 - pow(1 - t, 2)
            let moved = translation(slop + (1 - slop) * eased)
            dragMoved(to: CGPoint(x: start.x + moved.x, y: start.y + moved.y))
            if t >= 1 { break }
        }
        dragEnded(velocity: CGPoint(x: release ?? 0, y: 0), cancelled: release == nil)
    }

    /// A tap at a point in the view's unit square.
    func debugTap(at point: CGPoint) {
        tapped(at: CGPoint(x: point.x * view.bounds.width, y: point.y * view.bounds.height))
    }

    /// Whether a page turn is under way.
    var debugIsTurning: Bool { activeTurn != nil }
    #endif

    /// While dragging, the turn follows the finger from where it went down to where the page
    /// is right over (see `CurlGeometry.draggedEdgeX`), leaning with the finger's height.
    private func followFinger(_ location: CGPoint) {
        guard var turn = activeTurn else { return }
        let finger = turn.sheetPoint(location)
        let x = CurlGeometry.draggedEdgeX(
            startX: turn.down.x, fingerX: finger.x, width: turn.sheetSize.width, endX: turn.dragEndX, turned: turn.startsTurned
        )
        turn.finger = CGPoint(x: x, y: turn.grabY + finger.y - turn.down.y)
        activeTurn = turn
    }

    // MARK: - Taps

    /// Page controllers on screen, left to right.
    var shownPages: [PageViewController] {
        guard let shown = pager?.viewControllers else { return [] }
        return shown.flatMap { controller -> [PageViewController] in
            if let spread = controller as? SpreadViewController { return [spread.left, spread.right] }
            return (controller as? PageViewController).map { [$0] } ?? []
        }
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        tapped(at: gesture.location(in: view))
    }

    private func tapped(at point: CGPoint) {
        // With text selected, a tap is about the selection: it never turns the page.
        if textSelection.isActive {
            textSelection.tapped(at: point)
            return
        }
        // A chip sits where a tap would turn the page.
        for page in shownPages where page.isViewLoaded && page.view.window != nil {
            if let mark = page.clubChip(at: view.convert(point, to: page.view)) {
                onOpenClubMark?(mark)
                return
            }
        }
        for page in shownPages where page.isViewLoaded && page.view.window != nil {
            if let link = page.link(at: view.convert(point, to: page.view)) {
                follow(link)
                return
            }
        }
        let x = point.x / max(view.bounds.width, 1)
        // On a spread the outer fifths turn pages, leaving the text of both pages tappable.
        let edge: CGFloat = (mode?.spread ?? false) ? 0.2 : 0.25
        // Reading along: a tap on a line says that's the line being heard.
        if let onTapLine, wantsLine || (x >= edge && x <= 1 - edge) {
            for page in shownPages where page.isViewLoaded && page.view.window != nil {
                if let line = page.textPosition(at: view.convert(point, to: page.view)), onTapLine(line) { return }
            }
        }
        // A tap on a highlight selects it, to recolour, share or remove it.
        for page in shownPages where page.isViewLoaded && page.view.window != nil {
            if let highlight = page.highlight(at: view.convert(point, to: page.view)) {
                textSelection.select(highlight, on: page)
                return
            }
        }
        // A tap on words clubmates marked opens what they said. At the sides it still turns the
        // page: a long passage would leave nowhere to do that.
        if x >= edge, x <= 1 - edge {
            for page in shownPages where page.isViewLoaded && page.view.window != nil {
                if let mark = page.clubMark(at: view.convert(point, to: page.view)) {
                    onOpenClubMark?(mark)
                    return
                }
            }
        }
        if x < edge {
            goBackward()
        } else if x > 1 - edge {
            goForward()
        } else {
            onTapCenter?()
        }
    }

    /// Press and hold a word to select it; dragging on selects a passage from it.
    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        textSelection.longPress(gesture)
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

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // The selection's panel floats over the page: what's tapped there isn't the page.
        !textSelection.isInPanel(touch.view)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        // Selecting text keeps its touch to itself, so nothing turns the page under it.
        let handle = textSelection.handlePress
        return ![gestureRecognizer, other].contains { $0 === press || $0 === handle }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === textSelection.handlePress {
            // Only a finger landing on a selection handle.
            return textSelection.canGrabHandle(at: gestureRecognizer.location(in: view))
        }
        if gestureRecognizer === press { return !textSelection.isDragging }
        if gestureRecognizer === curlPan {
            guard !textSelection.isDragging else { return false }
            // Sideways drags turn pages, in curl mode.
            // A turn that's only animating now (not being dragged) can be cut short by a new drag.
            let animating = activeTurn?.animation != nil
            guard mode?.turn == .curl, !isTransitioning || animating else { return false }
            let velocity = curlPan.velocity(in: view)
            return abs(velocity.x) > abs(velocity.y)
        }
        return true
    }
}

/// The safe area the reader's pages get with the status bar hidden, by screen size, kept
/// across launches. The menu shows the status bar, which on some screens (the Duo's side
/// column) takes room the pages shouldn't give up; this is the value to lay out against then.
enum ReadingSafeArea {
    private static let key = "reader.readingSafeAreas"
    /// Far more than any one device's sizes (a phone's three postures, an iPad's split views).
    private static let maxSizes = 32

    static func sizeKey(_ size: CGSize) -> String {
        "\(Int(size.width.rounded()))x\(Int(size.height.rounded()))"
    }

    static func remembered(for size: CGSize, defaults: UserDefaults = .standard) -> UIEdgeInsets? {
        guard let stored = defaults.dictionary(forKey: key)?[sizeKey(size)] as? [Double], stored.count == 4 else { return nil }
        return UIEdgeInsets(top: stored[0], left: stored[1], bottom: stored[2], right: stored[3])
    }

    static func remember(_ insets: UIEdgeInsets, for size: CGSize, defaults: UserDefaults = .standard) {
        guard size.width > 0, size.height > 0 else { return }
        let value = [insets.top, insets.left, insets.bottom, insets.right].map(Double.init)
        var all = defaults.dictionary(forKey: key) ?? [:]
        let sizeKey = sizeKey(size)
        // Called on every layout pass: only write when something changed.
        if (all[sizeKey] as? [Double]) == value { return }
        if all[sizeKey] == nil, all.count >= maxSizes { all = [:] }
        all[sizeKey] = value
        defaults.set(all, forKey: key)
    }
}

/// A soft light behind the word being spoken, or its line: a faint wash of the accent with a glow around
/// it, light enough that the word, and the ones beside it, stay easy to read.
private final class NarrationGlowView: UIView {
    init() {
        super.init(frame: .zero)
        isHidden = true
        isUserInteractionEnabled = false
        layer.cornerRadius = 5
        layer.cornerCurve = .continuous
        layer.shadowOffset = .zero
        layer.shadowRadius = 6
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    enum Kind { case word, line, lineUnderWord }

    func show(colour: UIColor, onDark: Bool, as kind: Kind) {
        let strength: CGFloat = switch kind {
        case .word: onDark ? 0.16 : 0.11
        case .line: onDark ? 0.17 : 0.12
        case .lineUnderWord: onDark ? 0.1 : 0.07
        }
        backgroundColor = colour.withAlphaComponent(strength)
        layer.shadowColor = colour.cgColor
        // Around a whole line it would spill onto the lines above and below.
        layer.shadowOpacity = kind == .word ? onDark ? 0.24 : 0.18 : 0
    }

    /// The glow around it changes size along with it: views don't animate their shadow's path.
    func move(to frame: CGRect, over duration: TimeInterval) {
        guard duration > 0 else {
            layer.removeAllAnimations()
            self.frame = frame
            return
        }
        let glow = CABasicAnimation(keyPath: "shadowPath")
        glow.fromValue = layer.presentation()?.shadowPath ?? layer.shadowPath
        glow.duration = duration
        glow.timingFunction = CAMediaTimingFunction(name: .easeOut)
        UIView.animate(withDuration: duration, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) { self.frame = frame }
        layoutIfNeeded()
        layer.add(glow, forKey: "shadowPath")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
    }
}

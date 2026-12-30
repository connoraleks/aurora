import SwiftUI

/// What the book reader and the comic reader share: where the controls go on each screen (top and
/// bottom bars on a phone, the right-hand column on the iPhone Duo, the bottom half when the Duo
/// is propped open like a laptop), and the closed book it folds onto. A reader is a `ReaderScreen`:
/// it says what's in the controls and what its page is, and gets the rest from here, so a fix for
/// the Duo is made once.

/// A book or comic that is open, as the readers' controls and closed cover see it.
@MainActor
protocol OpenPages: AnyObject, Observable {
    var title: String { get }
    var author: String? { get }
    /// Under the title. A comic has none.
    var chapter: String? { get }
    var percent: Double { get }
    var isReady: Bool { get }
    var file: LocalBook? { get }
    var coverImage: UIImage? { get }
    func fullCoverImage() async -> UIImage?

    /// Its page and how many there are, once known, for the closed cover's "page 212 of 480".
    var coverPage: Int? { get }
    var coverPageCount: Int? { get }
    /// "Book mode" is on in its settings.
    var closesOnFold: Bool { get }
    var isBookClosed: Bool { get set }

    var isBookmarked: Bool { get }
    func toggleBookmark()

    /// "Back to page 212", after a jump.
    var jumpBackTitle: String? { get }
    func goBack()
    func dismissJumpBack()
    /// "Undo, back to page 12", after "Set my place here" moved the place.
    var placeUndoTitle: String? { get }
    func undoSetPlace()
    func dismissPlaceUndo()
    /// "Go to page 212", for a page read later on another device.
    var placeOfferTitle: String? { get }
    func goToPlaceOffer()
    func dismissPlaceOffer()
    var placeNotice: String? { get }

    /// Saves the place and ends the sitting, which it returns.
    @discardableResult func flush() -> ReadingSession?
    func resume()
    /// ✕ over the page: saves before the reader closes.
    func leavePage()
    /// ✕ on the closed cover, where the place is saved already.
    func leaveCover()
}

/// The state of a reader's screen that isn't about its pages.
@MainActor @Observable
final class ReaderStage {
    /// The book opens straight to the page, like Apple Books; a tap shows the menu. The page
    /// is laid out once with the status bar hidden, so showing the menu never moves the text.
    var showsChrome = false
    /// The screen's safe-area insets. Read from the reader itself: a view that ignores the
    /// safe area (like the controls' overlay) is told the insets are zero.
    var safeInsets = EdgeInsets()
    /// Where the status items end in the Duo's side column; close sits under them.
    var statusItems: StatusItemsEnd?
    /// What the front camera takes of that column's foot, folded and turned to the right.
    var cameraFoot: CGFloat = 0
    /// Book mode on a foldable: the closed book shown over the pages, if any.
    var cover: BookCoverState?
    var fold: FoldState = .unknown
    var coverArt = ClosedCoverArt()
    /// The closed book's controls are up (the status bar shows with them).
    var coverControlsShown = false

    nonisolated init() {}

    func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { showsChrome.toggle() }
    }

    /// The reader came on screen. Folded, it shows the cover first, like picking up a closed book.
    func opened(_ model: some OpenPages) {
        if ReaderChromeHarness.startsShown { showsChrome = true }
        fold = FoldDetector.current()
        if fold == .folded, model.closesOnFold {
            cover = .opened
            model.isBookClosed = true
        }
    }

    /// Unfolding opens the closed book onto the page; folding while reading closes it.
    func foldChanged(_ model: some OpenPages, reduceMotion: Bool) {
        let (now, isAway) = FoldDetector.reading()
        switch BookModeFold.change(
            &fold, to: now, isAway: isAway, cover: cover, bookMode: model.closesOnFold, isReady: model.isReady
        ) {
        case .opens:
            if case .closed = cover { model.resume() }
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.25)) { cover = nil }
            } else {
                cover = .opening
            }
        case .closes: closeToCover(model)
        case nil: break
        }
    }

    /// Closes the book onto its cover, saving the place and the sitting, as folding does.
    func closeToCover(_ model: some OpenPages) {
        withAnimation(.easeInOut(duration: 0.2)) { showsChrome = false }
        model.isBookClosed = true
        let sitting = model.flush()
        withAnimation(.easeInOut(duration: 0.25)) { cover = .closed(sitting) }
    }

    /// "Read here": keep reading on the folded screen.
    /// The controls stay as they were on the cover: up there, up on the page (Connor found
    /// them vanishing when he flicked the cover off unintuitive, 2026-12-16), so the X and
    /// the switch back to the cover stay where his thumb is.
    func readFolded(_ model: some OpenPages) {
        if case .closed = cover { model.resume() }
        withAnimation(.easeOut(duration: 0.25)) {
            showsChrome = coverControlsShown
            cover = nil
        }
    }
}

/// A reader: `modifier(ReaderStageLayers(screen: self))` over its page puts the controls and the
/// closed book there, and what's below says what goes in them.
@MainActor
protocol ReaderScreen {
    associatedtype Pages: OpenPages
    associatedtype CornerButtons: View
    associatedtype SwitchButton: View
    associatedtype FootButton: View
    associatedtype BarePage: View
    associatedtype OverControls: View
    associatedtype AboveNotices: View
    associatedtype FirstNotice: View
    associatedtype BarCard: View
    associatedtype RailCard: View

    var model: Pages { get }
    var stage: ReaderStage { get }
    var shelf: ShelfModel? { get }
    var reduceMotion: Bool { get }
    var dismiss: DismissAction { get }
    var foldPosture: FoldPosture { get }

    /// "book" or "comic", in what VoiceOver calls the way out.
    var kind: String { get }
    /// Behind the controls and beside the page: the page's own color.
    var pageColor: Color { get }
    /// Any sheet over the page: each has a ✕ of its own.
    var sheetIsOpen: Bool { get }
    /// The pages are pictures. The page color doesn't fade in over them at the Duo's foot (the art
    /// shows around a glass card there), and the ribbon has a shadow to stand out from them.
    var isArt: Bool { get }
    /// The same tools in every layout, and with one more across the bottom of a phone.
    var tools: [ReaderTool] { get }
    var barTools: [ReaderTool] { get }

    /// After the bookmark, and how many there are.
    var cornerButtonCount: Int { get }
    @ViewBuilder func cornerButtons(size: CGFloat) -> CornerButtons
    /// A button on its own beside the tools, if any.
    var hasSwitch: Bool { get }
    @ViewBuilder func switchButton(size: CGFloat) -> SwitchButton
    /// In the corner of the Duo's foot, across from the tools.
    @ViewBuilder func footButton(size: CGFloat) -> FootButton
    /// Over the page with the controls away.
    @ViewBuilder func barePage(_ insets: EdgeInsets) -> BarePage
    /// Over the page and the controls, at the foot.
    @ViewBuilder var overControls: OverControls { get }
    /// Above the notices, given the screen's height: the page being dragged to.
    @ViewBuilder func aboveNotices(height: CGFloat) -> AboveNotices
    /// Before the notices both readers have, and whether it's there.
    @ViewBuilder var firstNotice: FirstNotice { get }
    var hasFirstNotice: Bool { get }
    /// Where you are in the book, in a phone's bottom bar and at the Duo's foot.
    @ViewBuilder var barCard: BarCard { get }
    @ViewBuilder var railCard: RailCard { get }
}

extension ReaderScreen {
    var barTools: [ReaderTool] { tools }
    var cornerButtonCount: Int { 0 }
    func cornerButtons(size: CGFloat) -> EmptyView { EmptyView() }
    var hasSwitch: Bool { false }
    func switchButton(size: CGFloat) -> EmptyView { EmptyView() }
    func footButton(size: CGFloat) -> EmptyView { EmptyView() }
    func barePage(_ insets: EdgeInsets) -> EmptyView { EmptyView() }
    func aboveNotices(height: CGFloat) -> EmptyView { EmptyView() }
    var overControls: EmptyView { EmptyView() }
    var firstNotice: EmptyView { EmptyView() }
    var hasFirstNotice: Bool { false }

    /// The crease when the Duo is propped open upright like a laptop, else nil.
    var laptopCrease: CGRect? { foldPosture.isLaptop ? foldPosture.crease : nil }
}

/// Below this width (a regular iPhone) the tools sit in a row above the progress card;
/// at or above it (the Duo unfolded, either way up) beside it.
private let sideBySideWidth: CGFloat = 560

/// The controls over a reader's page, its bookmark ribbon, and the closed book over it all.
struct ReaderStageLayers<Screen: ReaderScreen>: ViewModifier {
    let screen: Screen

    private var model: Screen.Pages { screen.model }
    private var stage: ReaderStage { screen.stage }

    func body(content: Content) -> some View {
        content
            // A ribbon in the corner of a bookmarked page, like a real one.
            .overlay(alignment: .topTrailing) {
                if model.isReady, !stage.showsChrome || screen.laptopCrease != nil, model.isBookmarked {
                    ReaderBookmarkRibbon(fold: stage.fold, isOverArt: screen.isArt)
                }
            }
            .onGeometryChange(for: EdgeInsets.self, of: { $0.safeAreaInsets }) { stage.safeInsets = $0 }
            .tracksStatusItems(Bindable(stage).statusItems)
            .tracksCameraFoot(Bindable(stage).cameraFoot)
            .overlay {
                // Full screen; the safe area's real insets choose the layout.
                GeometryReader { geo in controls(stage.safeInsets, size: geo.size) }
                    .ignoresSafeArea()
            }
            .overlay(alignment: .bottom) { screen.overControls }
            // The controls are away when a book opens, so the offer has its own spot over the page.
            .overlay(alignment: .bottom) {
                ZStack { if !stage.showsChrome, screen.laptopCrease == nil { placeOfferPill } }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 44)
                    .settles(on: model.placeOfferTitle)
            }
            // Book mode: the closed book, over everything else.
            .overlay { closedBook }
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { _ in stage.foldChanged(model, reduceMotion: screen.reduceMotion) }
            .onChange(of: stage.cover) { _, cover in model.isBookClosed = cover != nil && cover != .opening }
            // The closed book shows the status bar with its controls (Connor, 2026-12-16): on the
            // folded Duo hiding it collapses the side column the close and page buttons sit in.
            .statusBarHidden(stage.cover == nil ? !stage.showsChrome : !stage.coverControlsShown)
    }

    /// Until the book is open (or if it can't be), the close button stays reachable.
    @ViewBuilder private func controls(_ insets: EdgeInsets, size: CGSize) -> some View {
        let shown = stage.showsChrome || !model.isReady
        if let crease = screen.laptopCrease {
            laptopDeck(insets, size: size, crease: crease)
        } else if !shown {
            screen.barePage(insets)
        } else if ReaderRailMetrics.applies(insets: insets, size: size) {
            sideRail(insets, size: size)
        } else {
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                if stage.showsChrome, model.isReady {
                    screen.aboveNotices(height: size.height)
                    bottomBar(width: size.width - insets.leading - insets.trailing)
                }
            }
            .safeAreaPadding(insets)
        }
    }

    // MARK: - Closed

    @ViewBuilder private var closedBook: some View {
        switch stage.cover {
        case nil:
            EmptyView()
        case .opening:
            BookCoverSwing(cover: coverArt, title: model.title, author: model.author) { stage.cover = nil }
        case .opened, .closed:
            BookCoverScreen(
                title: model.title,
                author: model.author,
                cover: coverArt,
                place: BookModeText.place(
                    chapter: model.chapter, bookPage: model.coverPage, bookPageCount: model.coverPageCount, percent: model.percent
                ),
                percent: model.percent,
                sittingText: sittingText,
                closeLabel: "Close \(screen.kind)",
                waitsForArt: stage.coverArt.isWaiting(for: pickedCoverURL),
                onControlsChange: { stage.coverControlsShown = $0 },
                onReadHere: { stage.readFolded(model) },
                onClose: {
                    model.leaveCover()
                    screen.dismiss()
                }
            )
            .transition(.opacity)
            .task { await ClosedCoverArt.load(into: Bindable(stage).coverArt, pick: pickedCoverURL) { await model.fullCoverImage() } }
        }
    }

    private var pickedCoverURL: URL? { screen.shelf?.coverURL(over: model.file) }
    private var coverArt: UIImage? { stage.coverArt.image(pick: pickedCoverURL, own: model.coverImage) }

    private var sittingText: String? {
        guard case .closed(let sitting) = stage.cover else { return nil }
        return BookModeText.sitting(sitting, bookPageCount: model.coverPageCount)
    }

    // MARK: - The parts of every layout

    private func closeButton(size: CGFloat) -> some View {
        ReaderBarButton(systemImage: "xmark", label: "Close \(screen.kind)", size: size) {
            model.leavePage()
            screen.dismiss()
        }
        .makesWay(for: screen.sheetIsOpen)
    }

    private func bookmarkButton(size: CGFloat) -> some View {
        ReaderBarButton(
            systemImage: model.isBookmarked ? "bookmark.fill" : "bookmark",
            label: model.isBookmarked ? "Remove bookmark" : "Bookmark this page",
            isOn: model.isBookmarked,
            size: size
        ) {
            Haptics.tap()
            model.toggleBookmark()
        }
    }

    /// The title, and the chapter under it.
    private func heading(size: CGFloat) -> some View {
        VStack(spacing: 1) {
            Text(model.title)
                .font(Theme.readerTitle(size))
                .lineLimit(1)
            if let chapter = model.chapter {
                Text(chapter)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Theme.quietInk)
                    .lineLimit(1)
            }
        }
        .readerControlsText()
        .accessibilityElement(children: .combine)
    }

    private var placeOfferPill: some View {
        ReaderPlaceOffer(title: model.placeOfferTitle, onGo: { model.goToPlaceOffer() }, onDismiss: { model.dismissPlaceOffer() })
    }

    /// What has just happened to the place, above where the reader is.
    @ViewBuilder private var notices: some View {
        screen.firstNotice
        ReaderPlaceNotice(text: model.placeNotice)
        if let undo = model.placeUndoTitle {
            ReaderJumpBackPill(title: undo, onBack: { model.undoSetPlace() }, onDismiss: { model.dismissPlaceUndo() })
        }
        placeOfferPill
        if let back = model.jumpBackTitle {
            ReaderJumpBackPill(title: back, onBack: { model.goBack() }, onDismiss: { model.dismissJumpBack() })
        }
    }

    private var noticesShown: [String?] {
        [screen.hasFirstNotice ? "" : nil, model.jumpBackTitle, model.placeNotice, model.placeUndoTitle, model.placeOfferTitle]
    }

    // MARK: - Bars

    /// Floating glass controls, laid out like Apple Books': close top left, the book and
    /// chapter in the middle, the bookmark top right.
    private var topBar: some View {
        HStack(alignment: .center, spacing: 10) {
            closeButton(size: 44)
            Spacer(minLength: 0)
            if model.isReady {
                heading(size: 14)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .readerGlass(in: Capsule())
                    .frame(maxWidth: 320)
                Spacer(minLength: 0)
                screen.cornerButtons(size: 44)
                bookmarkButton(size: 44)
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    /// The bottom: after a jump, a "Back to page 212" pill on the left; then a glass card with
    /// where the reader is, and the reading tools. The tools are always on show, the same ones as
    /// the folded Duo's side column: on a wide screen (the Duo unfolded) beside the card, on a
    /// narrow one in a row above it.
    private func bottomBar(width: CGFloat) -> some View {
        let sideBySide = width >= sideBySideWidth
        let tools = screen.barTools
        return VStack(alignment: .leading, spacing: 10) {
            notices
            if sideBySide {
                HStack(alignment: .center, spacing: 10) {
                    screen.barCard
                    ReaderToolCapsule(tools: tools, vertical: false)
                    screen.switchButton(size: 44)
                }
            } else {
                HStack(spacing: 10) {
                    let room = width - 28 - (screen.hasSwitch ? 10 + 44 : 0)
                    ReaderToolCapsule(tools: tools, vertical: false, rows: ReaderToolCapsule.rows(tools: tools.count, across: room))
                    Spacer(minLength: 0)
                    screen.switchButton(size: 44)
                }
                screen.barCard
            }
        }
        // On a wide screen (unfolded, landscape) the controls stay a comfortable width,
        // centred, rather than stretching edge to edge.
        .frame(maxWidth: sideBySide ? 680 : 640)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .animation(.easeInOut(duration: 0.2), value: noticesShown)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: - Laptop posture (iPhone Duo half open, upright)

    /// Half open like a laptop: the page fills the top half and the bottom half is a deck of
    /// controls, always on show, in the page's colour so the crease is a clean edge. The book's
    /// title, close and bookmark head the deck; the scrubber, tools and light/dark switch sit at
    /// its foot, nearest the hand, as they do at the bottom of the screen otherwise.
    private func laptopDeck(_ insets: EdgeInsets, size: CGSize, crease: CGRect) -> some View {
        VStack(spacing: 14) {
            topBar
            Spacer(minLength: 0)
            if model.isReady { bottomBar(width: size.width - insets.leading - insets.trailing) }
        }
        .padding(.top, crease.maxY + 12)
        .padding(.bottom, max(insets.bottom, 14))
        .padding(.leading, insets.leading)
        .padding(.trailing, insets.trailing)
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(alignment: .bottom) {
            screen.pageColor.frame(height: max(0, size.height - crease.minY))
        }
    }

    // MARK: - Side rail (iPhone Duo)

    /// Where Apple Books puts its controls on the Duo (measured on Connor's; see
    /// ReaderRailMetrics): bookmark top left; the title and chapter top centre; close under the
    /// status items with the closed-book button below it (folded); the tools in one pill and the
    /// light/dark switch at the foot of the right column; the scrubber and page bottom centre (on
    /// the gutter of a two-page spread). The page runs under them with a soft fade.
    private func sideRail(_ insets: EdgeInsets, size: CGSize) -> some View {
        let rail = ReaderRailMetrics(insets: insets, size: size, statusItemsEnd: stage.statusItems?.bottom(in: size),
                                     cameraFoot: stage.cameraFoot)
        let button = rail.button
        let ready = model.isReady
        let foot = max(insets.bottom, 14) + 2
        // The bookmark's corner, with whatever is beside it.
        let corner = button + CGFloat(screen.cornerButtonCount) * (button + 8)
        let coverButton = ready && stage.fold == .folded && model.closesOnFold
        let fit = ReaderRailFit.fit(height: size.height, closeTop: rail.closeTop, cameraFoot: stage.cameraFoot, button: button,
                                    coverButton: coverButton, switchButton: ready && screen.hasSwitch, tools: ready ? screen.tools.count : 0)
        return ZStack {
            ReaderRailFades(page: screen.pageColor, column: rail.column, top: rail.top, bottom: foot + 96, spread: rail.spread,
                            bottomBand: !screen.isArt)

            // Top: bookmark on the left; the book and chapter centred over the page.
            ZStack(alignment: .topLeading) {
                if ready {
                    heading(size: 15)
                        .frame(height: button)
                        .padding(.leading, 20 + corner + 12)
                        .padding(.trailing, rail.spread ? 20 + corner + 12 : rail.column + 12)
                        .frame(maxWidth: .infinity)
                    HStack(spacing: 8) {
                        bookmarkButton(size: button)
                        screen.cornerButtons(size: button)
                    }
                    .padding(.leading, 20)
                }
            }
            .padding(.top, rail.top)
            .frame(maxHeight: .infinity, alignment: .top)
            .transition(.move(edge: .top).combined(with: .opacity))

            // The right column: close under the status items (and the closed-book button
            // when folded in book mode); the tools and the light/dark switch at the foot.
            VStack(spacing: fit.gap) {
                VStack(spacing: ReaderRailFit.pairGap) {
                    closeButton(size: button)
                    if coverButton {
                        ReaderBarButton(systemImage: "book.closed", label: "Close to the cover", size: button) { stage.closeToCover(model) }
                    }
                }
                Spacer(minLength: 0)
                if ready {
                    ReaderToolCapsule(tools: screen.tools, vertical: true, compact: fit.compact, rows: fit.toolRows)
                        .padding(.bottom, screen.hasSwitch ? fit.underTools : 0)
                    screen.switchButton(size: button)
                }
            }
            .padding(.top, fit.closeTop)
            .padding(.bottom, fit.foot)
            // A Live Activity starting or ending while the controls show moves them.
            .animation(screen.reduceMotion ? nil : .snappy, value: fit)
            .padding(.trailing, rail.columnTrailing)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .transition(.move(edge: .trailing).combined(with: .opacity))

            // Bottom: where the reader is, centred under the page (on the gutter of a spread).
            if ready {
                screen.footButton(size: button)
                    .padding(.leading, 20)
                    .padding(.bottom, fit.foot)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                // Clear of the button in the corner, which a comic doesn't have.
                let side: CGFloat = screen.isArt ? 20 : 70
                VStack(alignment: .leading, spacing: 10) {
                    Spacer(minLength: 0)
                    screen.aboveNotices(height: size.height)
                    notices
                    screen.railCard.frame(maxWidth: .infinity)
                }
                .padding(.leading, side)
                .padding(.trailing, rail.spread ? side : rail.column + 12)
                .padding(.bottom, foot)
                .animation(.easeInOut(duration: 0.2), value: noticesShown)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .themedInk()
        .foregroundStyle(.primary)
        .ignoresSafeArea()
    }
}

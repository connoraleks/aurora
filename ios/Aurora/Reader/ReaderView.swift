import ReaderKit
import SwiftUI

struct ReaderView: View {
    @State private var model: ReaderModel
    /// The book opens straight to the page, like Apple Books; a tap shows the menu. The page
    /// is laid out once with the status bar hidden, so showing the menu never moves the text.
    @State private var showsChrome = false
    @State private var showsContents = false
    @State private var showsSettings = false
    @State private var showsStory = false
    @State private var showsSearch = false
    @State private var showsReadAlong = false
    /// The last search, kept while the book is open.
    @State private var search = ReaderSearch()
    /// Where the scrubber is being dragged, 0...100, for the preview label.
    @State private var scrubPercent: Double?
    /// The screen's safe-area insets. Read from the reader itself: a view that ignores the
    /// safe area (like the controls' overlay) is told the insets are zero.
    @State private var safeInsets = EdgeInsets()
    /// Where the status items end in the Duo's side column; close sits under them.
    @State private var statusItems: StatusItemsEnd?
    /// What the front camera takes of that column's foot, folded and turned to the right.
    @State private var cameraFoot: CGFloat = 0
    /// Book mode on a foldable: the closed book shown over the pages, if any.
    @State private var bookCover: BookCoverState?
    @State private var fold: FoldState = .unknown
    /// The cover art the reader chose for this copy, when it isn't the file's own.
    @State private var chosenCover: UIImage?
    /// Their chosen cover art couldn't be loaded (offline, say): the file's own cover instead.
    @State private var chosenCoverFailed = false
    /// The closed book's controls are up (the status bar shows with them).
    @State private var coverControlsShown = false
    @Environment(ShelfModel.self) private var shelf: ShelfModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    /// The app's theme. "Auto" pages follow it (see `followApp`).
    @AppStorage(AppearancePrefs.themeKey) private var appTheme = "system"
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.foldPosture) private var foldPosture

    init(book: LocalBook, library: LibraryStore, sessions: SessionLog, api: AuroraAPI?) {
        let model = ReaderModel(book: book, library: library, sessions: sessions, api: api)
        // Known before the first page is drawn, so an Auto page doesn't open light and flip.
        model.setSystemAppearance(isDark: AppearancePrefs.appIsDark())
        _model = State(initialValue: model)
    }

    /// "Auto" pages are dark when the app is: its Night or Paper theme, or the phone's own
    /// setting on "Match device". This used to read this view's colour scheme, which the
    /// reader itself sets from the page (`preferredColorScheme` below), so Auto kept whatever
    /// it happened to start with: white on one phone, black on another.
    private func followApp() {
        model.setSystemAppearance(isDark: AppearancePrefs.appIsDark(theme: appTheme))
    }

    /// The page colour behind the pages, so the chrome and safe areas match the text.
    private var pageBackground: Color {
        Color(uiColor: model.theme.background.platformColor)
    }

    private var isDarkPage: Bool { model.theme.isDark }

    private var isReady: Bool {
        if case .ready = model.loadState { return true }
        return false
    }

    var body: some View {
        screenBody
            .usageScreen("Reader")
            .onAppear {
                UsageStats.readerOpened(.book)
                if ReaderChromeHarness.startsShown { showsChrome = true }
            }
    }

    @ViewBuilder private var screenBody: some View {
        ZStack {
            // The Save Quote sheet hangs here, off the long chain of modifiers below.
            pageBackground.ignoresSafeArea().modifier(ReaderQuoteSheets(model: model))
                .modifier(ClubMarkSheets(marks: model.clubMarks))

            switch model.loadState {
            case .loading:
                ProgressView()
            case .failed(let message):
                ContentUnavailableView("Can't open this book", systemImage: "book.closed", description: Text(message))
            case .ready(let session):
                PagedReaderHost(
                    session: session,
                    model: model,
                    style: model.textStyle,
                    theme: model.theme,
                    appTheme: AppThemeStore.shared.theme,
                    pageTurn: model.preferences.pageTurn,
                    // Half open like a book, the crease is the gutter: always two pages.
                    allowsSpreads: model.preferences.spreads || foldPosture.isBook,
                    // With the controls over the page, a tap puts them away first.
                    picksLines: !showsChrome || laptopCrease != nil,
                    wantsLine: model.readAlong.phase == .needsLine,
                    hidesPageNumbers: pillFillsFoot,
                    hidesClubChips: showsChrome && laptopCrease == nil,
                    onClubPanel: hideControls
                ) {
                    withAnimation(.easeInOut(duration: 0.2)) { showsChrome.toggle() }
                }
                // Half open like a laptop, the page stays on the top half (see laptopDeck).
                .frame(height: laptopCrease?.minY)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()
            }
        }
        // A ribbon in the corner of a bookmarked page, like a real one.
        .overlay(alignment: .topTrailing) {
            if isReady, !showsChrome || laptopCrease != nil, model.isBookmarked {
                // Pinned to the screen's top corner, above the text's top margin.
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(Theme.accent)
                            .padding(.top, 10)
                            .padding(.trailing, bookmarkRibbonTrailing)
                            .accessibilityLabel("Bookmarked page")
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .onGeometryChange(for: EdgeInsets.self, of: { $0.safeAreaInsets }) { safeInsets = $0 }
        .tracksStatusItems($statusItems)
        .tracksCameraFoot($cameraFoot)
        // Until the book is open (or if it can't be), keep the close button reachable.
        .overlay {
            // Full screen; the safe area's real insets choose the layout.
            GeometryReader { geo in
                let insets = safeInsets
                if let crease = laptopCrease {
                    laptopDeck(insets, size: geo.size, crease: crease)
                } else if usesSideRail(insets, size: geo.size) {
                    if showsChrome || !isReady { sideRail(insets, size: geo.size) } else { pagePill(insets) }
                } else if !showsChrome, isReady {
                    pagePill(insets)
                } else {
                    VStack(spacing: 0) {
                        if showsChrome || !isReady { topBar }
                        Spacer(minLength: 0)
                        if showsChrome { bottomBar(width: geo.size.width - insets.leading - insets.trailing) }
                    }
                    .safeAreaPadding(insets)
                }
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .bottom) {
            ClubMarkNotice(marks: model.clubMarks).padding(.horizontal, 24).padding(.bottom, showsChrome ? 150 : 44)
        }
        // The controls are away when a book opens, so the offer has its own spot over the page.
        .overlay(alignment: .bottom) {
            ZStack { if !showsChrome, laptopCrease == nil { placeOfferPill } }
                .padding(.horizontal, 24)
                .padding(.bottom, 44)
                .settles(on: model.placeOffer)
        }
        // Book mode: the closed book, over everything else.
        .overlay { bookCoverOverlay }
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { _ in foldChanged() }
        .onChange(of: bookCover) { _, cover in bookCoverChanged(cover) }
        // The closed book shows the status bar with its controls (Connor, 2026-12-16): on the
        // folded Duo hiding it collapses the side column the close and page buttons sit in.
        .statusBarHidden(bookCover == nil ? !showsChrome : !coverControlsShown)
        .persistentSystemOverlays(pillFillsFoot ? .hidden : .automatic)
        .onReaderPage(isDark: isDarkPage)
        .preferredColorScheme(isDarkPage ? .dark : .light)
        .task { await model.load() }
        .task { await model.keepPresence() }
        .onAppear(perform: appeared)
        .onChange(of: appTheme) { followApp() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // The phone's light or dark setting may have changed while the app was away.
                followApp()
                model.resume()
            } else {
                model.flush()
            }
        }
        .onDisappear {
            model.readAlong.stop()
            model.flush()
        }
        .sheet(isPresented: $showsContents) { ReaderContentsSheet(model: model, isPresented: $showsContents) }
        .sheet(isPresented: $showsSettings) { ReaderSettingsSheet(model: model) }
        .sheet(isPresented: $showsSearch) { ReaderSearchSheet(model: model, search: search, isPresented: $showsSearch) }
        .sheet(isPresented: $showsReadAlong) { ReadAlongSheet(model: model, onStart: hideControls) }
        .sheet(isPresented: $showsStory) { StorySoFarSheet(source: { await model.storySource() }, worker: model.recaps) }
        .sheet(item: Binding(get: { model.pickedWord }, set: { model.pickedWord = $0 })) { picked in
            WordSheet(model: model, picked: picked)
        }
    }

    private func appeared() {
        followApp()
        if let words = ReaderSearchHarness.query {
            search.query = words
            showsSearch = true
        }
        // Opened folded: show the cover first, like picking up a closed book.
        fold = FoldDetector.current()
        if fold == .folded, model.preferences.bookMode {
            bookCover = .opened
            model.isBookClosed = true
        }
    }

    /// How far the bookmark ribbon sits from the trailing edge: 28pt, or beside the camera on
    /// the folded Duo, whose camera is in that corner (see DuoFrontCamera). Read again
    /// whenever `fold` changes.
    private var bookmarkRibbonTrailing: CGFloat {
        guard fold == .folded, let camera = DuoFrontCamera.current() else { return 28 }
        return DuoFrontCamera.topTrailingInset(28, bounds: camera.window, camera: camera.corner)
    }

    // MARK: - Book mode (foldables)

    private func bookCoverChanged(_ cover: BookCoverState?) {
        model.isBookClosed = cover != nil && cover != .opening
    }

    @ViewBuilder
    private var bookCoverOverlay: some View {
        switch bookCover {
        case nil:
            EmptyView()
        case .opening:
            BookCoverSwing(cover: bookModeCover, title: model.title, author: model.author) {
                bookCover = nil
            }
        case .opened, .closed:
            BookCoverScreen(
                title: model.title,
                author: model.author,
                cover: bookModeCover,
                place: BookModeText.place(
                    chapter: model.chapter,
                    bookPage: model.bookPage,
                    bookPageCount: model.bookPageCount,
                    percent: model.percent
                ),
                percent: model.percent,
                sittingText: closedSittingText,
                waitsForArt: waitsForChosenCover,
                onControlsChange: { coverControlsShown = $0 },
                onReadHere: readFolded,
                onClose: { dismiss() }
            )
            .transition(.opacity)
            .task { await loadChosenCover() }
        }
    }

    /// The cover the reader sees everywhere else: their pick for this copy, else the file's.
    /// With a pick, never the file's own while the pick loads (it showed first and then
    /// swapped, Connor 2026-12-16): the copy Home or the Library already drew stands in.
    private var bookModeCover: UIImage? {
        if let chosenCover { return chosenCover }
        if let url = chosenCoverURL, !chosenCoverFailed { return CoverImages.cachedAnySize(url) }
        return model.coverImage
    }

    /// The reader's own pick of cover art for this copy, if any.
    private var chosenCoverURL: URL? {
        guard let entryId = model.shelfEntryId else { return nil }
        return shelf?.entries.first(where: { $0.id == entryId })?.ownCoverUrl.flatMap(URL.init(string:))
    }

    /// Their pick is still loading with nothing to stand in: a plain dark cover until it
    /// comes, rather than the file's own cover for a moment.
    private var waitsForChosenCover: Bool {
        chosenCover == nil && chosenCoverURL != nil && !chosenCoverFailed && bookModeCover == nil
    }

    /// The full-screen cover: the reader's pick for this copy, else the file's own, decoded
    /// at screen size (list covers are decoded at 900 px, which looks soft full screen).
    private func loadChosenCover() async {
        guard chosenCover == nil else { return }
        if let url = chosenCoverURL {
            let image = await CoverImages.image(for: url, maxPixels: 2400)
            withAnimation(.easeInOut(duration: 0.2)) {
                chosenCover = image
                chosenCoverFailed = image == nil
            }
        } else {
            chosenCover = await model.fullCoverImage()
        }
    }

    private var closedSittingText: String? {
        guard case .closed(let sitting) = bookCover else { return nil }
        return BookModeText.sitting(sitting, bookPageCount: model.bookPageCount)
    }

    /// Unfolding opens the closed book onto the page; folding while reading closes it.
    private func foldChanged() {
        let now = FoldDetector.current()
        guard now != fold else { return }
        let was = fold
        fold = now
        guard model.preferences.bookMode else { return }
        if now == .unfolded, let cover = bookCover, cover != .opening {
            if case .closed = cover { model.resume() }
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.25)) { bookCover = nil }
            } else {
                bookCover = .opening
            }
        } else if now == .folded, was == .unfolded, bookCover == nil, isReady {
            closeToCover()
        }
    }

    /// Closes the book onto its cover, saving the place and the sitting, as folding does.
    private func closeToCover() {
        withAnimation(.easeInOut(duration: 0.2)) { showsChrome = false }
        model.isBookClosed = true
        let sitting = model.flush()
        withAnimation(.easeInOut(duration: 0.25)) { bookCover = .closed(sitting) }
    }

    /// "Read here": keep reading on the folded screen.
    /// The controls stay as they were on the cover: up there, up on the page (Connor found
    /// them vanishing when he flicked the cover off unintuitive, 2026-12-16), so the X and
    /// the switch back to the cover stay where his thumb is.
    private func readFolded() {
        if case .closed = bookCover { model.resume() }
        withAnimation(.easeOut(duration: 0.25)) {
            showsChrome = coverControlsShown
            bookCover = nil
        }
    }

    /// Floating glass controls, laid out like Apple Books': close top left, the book and
    /// chapter in the middle, the bookmark top right.
    private var topBar: some View {
        HStack(alignment: .center, spacing: 10) {
            closeButton
            Spacer(minLength: 0)
            if isReady {
                VStack(spacing: 1) {
                    Text(model.title)
                        .font(Theme.display(14))
                        .lineLimit(1)
                    if let chapter = model.chapter {
                        Text(chapter)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Theme.quietInk)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .readerGlass(in: Capsule())
                .frame(maxWidth: 320)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                clubButton(size: 44)
                bookmarkButton
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    /// The bottom: after a jump, a "Back to page 212" pill on the left; then a glass card
    /// with the scrubber, where the reader is and time left, and the reading tools (the
    /// story so far, contents, themes and settings, set my place) with the light/dark
    /// switch. The tools are always on show, the same ones as the folded Duo's side column:
    /// on a wide screen (the Duo unfolded) beside the card, on a narrow one in a row above it.
    private func bottomBar(width: CGFloat) -> some View {
        let sideBySide = width >= Self.sideBySideWidth
        return VStack(alignment: .leading, spacing: 10) {
            readAlongPill(onShowControls: nil)
            placeNoticeView
            placeUndoPill
            placeOfferPill
            if model.jumpBack.title != nil { jumpBackPill }
            if sideBySide {
                HStack(alignment: .center, spacing: 10) {
                    progressCard
                    ReaderToolCapsule(tools: barTools, vertical: false)
                    darkPagesButton
                }
            } else {
                HStack(spacing: 10) {
                    let room = width - 28 - 10 - 44
                    ReaderToolCapsule(tools: barTools, vertical: false,
                                      rows: ReaderToolCapsule.rows(tools: barTools.count, across: room))
                    Spacer(minLength: 0)
                    darkPagesButton
                }
                progressCard
            }
        }
        // On a wide screen (unfolded, landscape) the controls stay a comfortable width,
        // centred, rather than stretching edge to edge.
        .frame(maxWidth: sideBySide ? 680 : 640)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .animation(.easeInOut(duration: 0.2), value: model.jumpBack.title)
        .animation(.easeInOut(duration: 0.2), value: model.placeNotice)
        .animation(.easeInOut(duration: 0.2), value: model.placeUndo)
        .animation(.easeInOut(duration: 0.2), value: model.placeOffer)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// The scrubber over the whole book, and where the reader is in it.
    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let scrubPercent {
                let preview = model.scrubPreview(atPercent: scrubPercent)
                HStack {
                    Text(preview.chapter ?? "").lineLimit(1)
                    Spacer(minLength: 8)
                    Text(preview.page ?? Percent.text(scrubPercent)).monospacedDigit()
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
            } else {
                HStack(spacing: 6) {
                    Text(pageText)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                        .monospacedDigit()
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: model.isLinked ? "checkmark.icloud" : "icloud.slash")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel(model.isLinked ? "Syncing to Book Worms" : "Not linked to Book Worms")
                }
            }
            scrubber
            Text(timeLeftText ?? " ")
                .font(.caption)
                .foregroundStyle(Theme.quietInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .opacity(scrubPercent == nil && timeLeftText != nil ? 1 : 0)
                .accessibilityHidden(timeLeftText == nil)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .readerGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    /// Below this width (a regular iPhone) the tools sit in a row above the progress card;
    /// at or above it (the Duo unfolded, either way up) beside it.
    static let sideBySideWidth: CGFloat = 560

    // MARK: - Shared controls

    private var closeButton: some View { closeButton(size: 44) }

    private func closeButton(size: CGFloat) -> some View {
        ReaderBarButton(systemImage: "xmark", label: "Close book", size: size) {
            model.flush()
            dismiss()
        }
    }

    private var bookmarkButton: some View { bookmarkButton(size: 44) }

    private func bookmarkButton(size: CGFloat) -> some View {
        ReaderBarButton(
            systemImage: model.isBookmarked ? "bookmark.fill" : "bookmark",
            label: model.isBookmarked ? "Remove bookmark" : "Bookmark this page",
            isOn: model.isBookmarked,
            size: size
        ) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            model.toggleBookmark()
        }
    }

    /// Comment on whole pages, beside the bookmark, when one of the reader's clubs is on the book.
    @ViewBuilder
    private func clubButton(size: CGFloat) -> some View {
        if model.clubMarks.isOn { ClubCommentButton(marks: model.clubMarks, size: size) }
    }

    /// Quick light/dark pages, like Apple Books' theme switch.
    private var darkPagesButton: some View { darkPagesButton(size: 44) }

    private func darkPagesButton(size: CGFloat) -> some View {
        ReaderBarButton(
            systemImage: isDarkPage ? "sun.max.fill" : "moon.fill",
            label: isDarkPage ? "Light pages" : "Dark pages",
            size: size
        ) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.easeInOut(duration: 0.25)) { model.toggleDarkPages() }
        }
    }

    /// "Your place is now Chapter 51", after Set My Place Here.
    @ViewBuilder
    private var placeNoticeView: some View {
        if let notice = model.placeNotice {
            Label(notice, systemImage: "mappin.and.ellipse")
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .readerGlass(in: Capsule())
                .transition(.opacity)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    // MARK: - Reading along

    /// The pill over the bare page is a wide one: the page number and the home bar make way.
    private var pillFillsFoot: Bool { !showsChrome && model.readAlong.saysWhatToDo }

    /// Over the bare page: at its foot on the left, clear of the page number.
    @ViewBuilder
    private func pagePill(_ insets: EdgeInsets) -> some View {
        // The page's own bottom margin (see PagedReaderController.metrics).
        let margin = max(36, insets.bottom + 14)
        readAlongPill(onShowControls: { withAnimation(.easeInOut(duration: 0.2)) { showsChrome = true } })
            .padding(.leading, max(20, insets.leading + 8))
            .padding(.trailing, max(20, insets.trailing + 8))
            // As high as it goes without touching the page's last line: further down it crowds the
            // screen's edge and its rounded corner.
            .padding(.bottom, max(4, margin - ReadAlongPill.height - 4))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            // Fading from one message to the next would show both at once.
            .animation(.easeInOut(duration: 0.2), value: model.readAlong.phase == .off)
    }

    @ViewBuilder
    private func readAlongPill(onShowControls: (() -> Void)?) -> some View {
        if model.readAlong.phase != .off {
            ReadAlongPill(readAlong: model.readAlong, onShowControls: onShowControls) { showsReadAlong = true }
        }
    }

    private func hideControls() {
        guard laptopCrease == nil else { return }
        withAnimation(.easeInOut(duration: 0.2)) { showsChrome = false }
    }

    private static let readAlongLabel = "Read along, or at a set pace"

    /// Down the Duo's side the tools' column is full, so this one has the free corner across
    /// from it, level with the light/dark switch.
    private func readAlongButton(size: CGFloat) -> some View {
        ReaderBarButton(systemImage: "headphones", label: Self.readAlongLabel, isOn: model.readAlong.isActive, size: size) {
            showsReadAlong = true
        }
        .accessibilityAddTraits(model.readAlong.isActive ? .isSelected : [])
    }

    /// "Back to page 212", after a jump.
    @ViewBuilder
    private var jumpBackPill: some View {
        if let back = model.jumpBack.title {
            ReaderJumpBackPill(title: back, onBack: { model.goBack() }, onDismiss: { model.dismissJumpBack() })
        }
    }

    /// "Go to page 212", for a page read later on another device.
    private var placeOfferPill: some View {
        ReaderPlaceOffer(title: model.placeOffer.offerTitle, onGo: { Task { await model.takePlaceOffer() } }, onDismiss: { model.dismissPlaceOffer() })
    }

    /// "Undo, back to 14%", after Set My Place Here moved the place.
    @ViewBuilder
    private var placeUndoPill: some View {
        if let undo = model.placeUndo.undoTitle {
            ReaderJumpBackPill(title: undo, onBack: { model.undoSetPlace() }, onDismiss: { model.dismissPlaceUndo() })
        }
    }

    /// The slider over the whole book, or a plain bar until positions can be mapped.
    @ViewBuilder
    private var scrubber: some View {
        if model.position(atPercent: 0) != nil {
            BookScrubber(
                percent: model.percent,
                ticks: model.chapterTicks,
                onChanged: { scrubPercent = $0 },
                onCommit: { model.scrub(toPercent: $0) }
            )
        } else {
            AuroraProgressBar(fraction: model.percent / 100)
                .padding(.vertical, 13)
        }
    }

    // MARK: - Laptop posture (iPhone Duo half open, upright)

    /// The crease when the Duo is propped open upright like a laptop, else nil.
    private var laptopCrease: CGRect? { foldPosture.isLaptop ? foldPosture.crease : nil }

    /// Half open like a laptop: the page fills the top half and the bottom half is a deck of
    /// controls, always on show, in the page's colour so the crease is a clean edge. The book's
    /// title, close and bookmark head the deck; the scrubber, tools and light/dark switch sit at
    /// its foot, nearest the hand, as they do at the bottom of the screen otherwise.
    private func laptopDeck(_ insets: EdgeInsets, size: CGSize, crease: CGRect) -> some View {
        VStack(spacing: 14) {
            if laptopDeckGrouped { Spacer(minLength: 0) }
            topBar
            if !laptopDeckGrouped { Spacer(minLength: 0) }
            bottomBar(width: size.width - insets.leading - insets.trailing)
        }
        .padding(.top, crease.maxY + 12)
        .padding(.bottom, max(insets.bottom, 14))
        .padding(.leading, insets.leading)
        .padding(.trailing, insets.trailing)
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(alignment: .bottom) {
            pageBackground.frame(height: max(0, size.height - crease.minY))
        }
    }

    /// DEBUG `-laptopDeck grouped`: title and tools together at the foot, for comparison.
    private var laptopDeckGrouped: Bool {
        #if DEBUG
        UserDefaults.standard.string(forKey: "laptopDeck") == "grouped"
        #else
        false
        #endif
    }

    // MARK: - Side rail (iPhone Duo)

    /// The iPhone Duo keeps its controls down the right, like Apple Books there (see
    /// ReaderRailMetrics). Other iPhones use the top and bottom bars.
    private func usesSideRail(_ insets: EdgeInsets, size: CGSize) -> Bool {
        ReaderRailMetrics.applies(insets: insets, size: size)
    }

    /// Where Apple Books puts its controls on the Duo (measured on Connor's): bookmark top
    /// left; the title and chapter top centre; close under the status items with the
    /// closed-book button below it (folded); the tools in one pill and the light/dark
    /// switch at the foot of the right column; the scrubber and page bottom centre (on the
    /// gutter of a two-page spread). The text runs under them with a soft fade.
    private func sideRail(_ insets: EdgeInsets, size: CGSize) -> some View {
        let rail = ReaderRailMetrics(insets: insets, size: size, statusItemsEnd: statusItems?.bottom(in: size),
                                     cameraFoot: cameraFoot)
        let column = rail.column
        let top = rail.top
        let button = rail.button
        let columnTrailing = rail.columnTrailing
        let spread = rail.spread
        // The bookmark's corner, with the comment button in it for a club's book.
        let corner = model.clubMarks.isOn ? button * 2 + 8 : button
        return ZStack {
            ReaderRailFades(page: pageBackground, column: column, top: top, bottom: max(insets.bottom, 14) + 2 + 96, spread: spread)

            // Top: bookmark on the left; the book and chapter centred over the text.
            ZStack(alignment: .topLeading) {
                if isReady {
                    VStack(spacing: 1) {
                        Text(model.title)
                            .font(Theme.display(15))
                            .lineLimit(1)
                        if let chapter = model.chapter {
                            Text(chapter)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Theme.quietInk)
                                .lineLimit(1)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .frame(height: button)
                    .padding(.leading, 20 + corner + 12)
                    .padding(.trailing, spread ? 20 + corner + 12 : column + 12)
                    .frame(maxWidth: .infinity)
                    HStack(spacing: 8) {
                        bookmarkButton(size: button)
                        clubButton(size: button)
                    }
                    .padding(.leading, 20)
                }
            }
            .padding(.top, top)
            .frame(maxHeight: .infinity, alignment: .top)
            .transition(.move(edge: .top).combined(with: .opacity))

            // The right column: close under the status items (and the closed-book button
            // when folded in book mode); the tools and the light/dark switch at the foot.
            let coverButton = isReady && fold == .folded && model.preferences.bookMode
            let fit = ReaderRailFit.fit(height: size.height, closeTop: rail.closeTop, cameraFoot: cameraFoot, button: button,
                                        coverButton: coverButton, switchButton: isReady, tools: isReady ? tools.count : 0)
            VStack(spacing: fit.gap) {
                VStack(spacing: ReaderRailFit.pairGap) {
                    closeButton(size: button)
                    if coverButton {
                        ReaderBarButton(systemImage: "book.closed", label: "Close to the cover", size: button) { closeToCover() }
                    }
                }
                Spacer(minLength: 0)
                if isReady {
                    ReaderToolCapsule(tools: tools, vertical: true, compact: fit.compact, rows: fit.toolRows)
                        .padding(.bottom, fit.underTools)
                    darkPagesButton(size: button)
                }
            }
            .padding(.top, fit.closeTop)
            .padding(.bottom, fit.foot)
            // A Live Activity starting or ending while the controls show moves them.
            .animation(reduceMotion ? nil : .snappy, value: fit)
            .padding(.trailing, columnTrailing)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .transition(.move(edge: .trailing).combined(with: .opacity))

            // Bottom: where the reader is, centred under the text (on the gutter of a spread).
            if isReady {
                readAlongButton(size: button)
                    .padding(.leading, 20)
                    .padding(.bottom, fit.foot)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                VStack(alignment: .leading, spacing: 10) {
                    Spacer(minLength: 0)
                    readAlongPill(onShowControls: nil)
                    placeNoticeView
                    placeUndoPill
                    placeOfferPill
                    if model.jumpBack.title != nil { jumpBackPill }
                    sideRailProgress
                        .frame(maxWidth: 280)
                        .frame(maxWidth: .infinity)
                }
                .padding(.leading, 70)
                .padding(.trailing, spread ? 70 : column + 12)
                .padding(.bottom, max(insets.bottom, 14) + 2)
                .animation(.easeInOut(duration: 0.2), value: model.jumpBack.title)
                .animation(.easeInOut(duration: 0.2), value: model.placeNotice)
                .animation(.easeInOut(duration: 0.2), value: model.placeUndo)
                .animation(.easeInOut(duration: 0.2), value: model.placeOffer)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .themedInk()
        .foregroundStyle(.primary)
        .ignoresSafeArea()
    }

    /// The scrubber, the page and the time left, under the text.
    private var sideRailProgress: some View {
        VStack(spacing: 4) {
            scrubber
            Text(scrubLabel ?? pageText)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.quietInk)
                .monospacedDigit()
                .lineLimit(1)
            if scrubPercent == nil, let timeLeftText {
                Text(timeLeftText)
                    .font(.caption)
                    .foregroundStyle(Theme.quietInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    // MARK: - Reading tools

    /// The tools across the bottom: the side column's, with Read along among them.
    private var barTools: [ReaderTool] {
        var tools = tools
        let themes = tools.firstIndex { $0.label == Self.themesLabel } ?? tools.endIndex
        tools.insert(ReaderTool(systemImage: "headphones", label: Self.readAlongLabel, isOn: model.readAlong.isActive) { showsReadAlong = true }, at: themes)
        return tools
    }

    private static let themesLabel = "Themes and settings"

    /// The reading tools in one glass capsule (ReaderToolCapsule): down the Duo's side
    /// column, or across the bottom everywhere else. Same order in every layout.
    private var tools: [ReaderTool] {
        var tools: [ReaderTool] = []
        if StorySoFar.isSupportedDevice {
            tools.append(ReaderTool(systemImage: "sparkles", label: "The Story So Far") { showsStory = true })
        }
        tools.append(ReaderTool(systemImage: "list.bullet", label: "Contents, bookmarks, highlights, quotes and words") { showsContents = true })
        tools.append(ReaderTool(systemImage: "magnifyingglass", label: "Search this book") { showsSearch = true })
        tools.append(ReaderTool(systemImage: "textformat.size", label: Self.themesLabel) { showsSettings = true })
        if model.canSetPlace {
            tools.append(ReaderTool(systemImage: "mappin.and.ellipse", label: "Set my place here") {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                model.setPlaceHere()
            })
        }
        return tools
    }

    /// While scrubbing: where letting go would land.
    private var scrubLabel: String? {
        guard let scrubPercent else { return nil }
        let preview = model.scrubPreview(atPercent: scrubPercent)
        return preview.page ?? Percent.text(scrubPercent)
    }

    /// "Page 212 of 540", else the percent until page numbers can be estimated.
    private var pageText: String {
        if let page = model.bookPage, let count = model.bookPageCount {
            return "Page \(page + 1) of \(count)"
        }
        return Percent.text(model.percent)
    }

    /// "12 min left in chapter · 4h 10m in book", or pages when the pace isn't known yet.
    private var timeLeftText: String? {
        var parts: [String] = []
        if let chapter = model.chapterTimeLeft {
            parts.append("\(PaceTracker.describe(chapter)) left in chapter")
        } else if let pages = model.chapterPagesLeft {
            parts.append("\(pages) \(pages == 1 ? "page" : "pages") left in chapter")
        }
        if let book = model.bookTimeLeft, book > 0 {
            parts.append("\(PaceTracker.describe(book)) in book")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Hosts the UIKit page controller and keeps it in step with the reader's settings.
struct PagedReaderHost: UIViewControllerRepresentable {
    let session: BookSession
    let model: ReaderModel
    let style: TextStyle
    let theme: ReaderTheme
    /// Your theme across the app: highlights and marks take its accent.
    let appTheme: PageTheme?
    let pageTurn: PageTurn
    let allowsSpreads: Bool
    /// Taps on the text may pick the line being heard (reading along).
    let picksLines: Bool
    /// The page asks for that line: a tap on text near its edges picks one as well.
    let wantsLine: Bool
    let hidesPageNumbers: Bool
    let hidesClubChips: Bool
    let onClubPanel: () -> Void
    let onTapCenter: () -> Void

    private var tapLine: ((Position) -> Bool)? {
        guard picksLines else { return nil }
        return { [weak model] position in
            guard let model, model.readAlong.tapped(line: position) else { return false }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            return true
        }
    }

    func makeUIViewController(context: Context) -> PagedReaderController {
        let controller = PagedReaderController(session: session, style: style, theme: theme, pageTurn: pageTurn, allowsSpreads: allowsSpreads)
        controller.onPositionChange = { [weak model] position, info in
            model?.positionChanged(position, info: info)
        }
        controller.onTapCenter = onTapCenter
        controller.onWillJump = { [weak model] in model?.willJump() }
        controller.onPickWord = { [weak model] picked in model?.pickedWord = picked }
        controller.onSelectionAction = { [weak model] action in model?.perform(action) }
        controller.highlightsProvider = { [weak model] chapter in model?.highlightSpans(inChapter: chapter) ?? [] }
        controller.highlighted = { [weak model] selected in model?.highlighted(selected) }
        controller.losesNote = { [weak model] selected in model?.losesNote(selected) ?? false }
        controller.clubMarksProvider = { [weak model] chapter in model?.clubMarks.spans(inChapter: chapter) ?? [] }
        controller.onOpenClubMark = { [weak model] id in model?.clubMarks.open(id) }
        controller.offersClubPanel = { [weak model] in model?.clubMarks.isOn ?? false }
        controller.quoteSource = { [weak model] in (model?.title ?? "", model?.author) }
        controller.runningTitleProvider = { [weak model] start, before in
            model?.runningTitle(at: start, before: before) ?? ""
        }
        controller.onTapLine = tapLine
        controller.wantsLine = wantsLine
        controller.hidesPageNumbers = hidesPageNumbers
        controller.hidesClubChips = hidesClubChips
        controller.onClubPanel = onClubPanel
        controller.onReaderMoved = { [weak model] in model?.readAlong.readerMoved() }
        controller.canShareCard = { [weak model] in model?.quoteAPI != nil }
        model.controller = controller
        controller.open(at: model.initialPosition ?? Position(index: 0, offset: 0))
        return controller
    }

    func updateUIViewController(_ controller: PagedReaderController, context: Context) {
        controller.onTapCenter = onTapCenter
        controller.onTapLine = tapLine
        controller.wantsLine = wantsLine
        controller.hidesPageNumbers = hidesPageNumbers
        controller.hidesClubChips = hidesClubChips
        controller.onClubPanel = onClubPanel
        controller.apply(style: style, theme: theme)
        controller.apply(appTheme: appTheme)
        controller.apply(pageTurn: pageTurn, allowsSpreads: allowsSpreads)
    }
}

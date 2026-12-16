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
    /// Where the scrubber is being dragged, 0...100, for the preview label.
    @State private var scrubPercent: Double?
    /// The screen's safe-area insets. Read from the reader itself: a view that ignores the
    /// safe area (like the controls' overlay) is told the insets are zero.
    @State private var safeInsets = EdgeInsets()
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.foldPosture) private var foldPosture

    init(book: LocalBook, library: LibraryStore, sessions: SessionLog, api: AuroraAPI?) {
        _model = State(initialValue: ReaderModel(book: book, library: library, sessions: sessions, api: api))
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
            .onAppear { UsageStats.readerOpened(.book) }
    }

    @ViewBuilder private var screenBody: some View {
        ZStack {
            // The Save Quote sheet hangs here, off the long chain of modifiers below.
            pageBackground.ignoresSafeArea().modifier(ReaderQuoteSheets(model: model))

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
                    pageTurn: model.preferences.pageTurn,
                    // Half open like a book, the crease is the gutter: always two pages.
                    allowsSpreads: model.preferences.spreads || foldPosture.isBook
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
                            .padding(.trailing, 28)
                            .accessibilityLabel("Bookmarked page")
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .onGeometryChange(for: EdgeInsets.self, of: { $0.safeAreaInsets }) { safeInsets = $0 }
        // Until the book is open (or if it can't be), keep the close button reachable.
        .overlay {
            // Full screen; the safe area's real insets choose the layout.
            GeometryReader { geo in
                let insets = safeInsets
                if let crease = laptopCrease {
                    laptopDeck(insets, size: geo.size, crease: crease)
                } else if usesSideRail(insets, size: geo.size) {
                    if showsChrome || !isReady { sideRail(insets, size: geo.size) }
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
        // Book mode: the closed book, over everything else.
        .overlay { bookCoverOverlay }
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { _ in foldChanged() }
        .onChange(of: bookCover) { _, cover in bookCoverChanged(cover) }
        // The closed book shows the status bar with its controls (Connor, 2026-12-16): on the
        // folded Duo hiding it collapses the side column the close and page buttons sit in.
        .statusBarHidden(bookCover == nil ? !showsChrome : !coverControlsShown)
        .preferredColorScheme(isDarkPage ? .dark : .light)
        .task { await model.load() }
        .task { await model.keepPresence() }
        .onAppear(perform: appeared)
        .onChange(of: colorScheme) { _, scheme in model.setSystemAppearance(isDark: scheme == .dark) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.resume() } else { model.flush() }
        }
        .onDisappear { model.flush() }
        .sheet(isPresented: $showsContents) { ReaderContentsSheet(model: model, isPresented: $showsContents) }
        .sheet(isPresented: $showsSettings) { ReaderSettingsSheet(model: model) }
        .sheet(isPresented: $showsStory) { StorySoFarSheet(source: { await model.storySource() }, worker: model.recaps) }
        .sheet(item: Binding(get: { model.pickedWord }, set: { model.pickedWord = $0 })) { picked in
            WordSheet(model: model, picked: picked)
        }
    }

    private func appeared() {
        model.setSystemAppearance(isDark: colorScheme == .dark)
        // Opened folded: show the cover first, like picking up a closed book.
        fold = FoldDetector.current()
        if fold == .folded, model.preferences.bookMode {
            bookCover = .opened
            model.isBookClosed = true
        }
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
    private func readFolded() {
        if case .closed = bookCover { model.resume() }
        withAnimation(.easeOut(duration: 0.25)) { bookCover = nil }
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
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .readerGlass(in: Capsule())
                .frame(maxWidth: 320)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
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
            placeNoticeView
            if model.jumpBack.title != nil { jumpBackPill }
            if sideBySide {
                HStack(alignment: .center, spacing: 10) {
                    progressCard
                    toolCapsule(vertical: false)
                    darkPagesButton
                }
            } else {
                HStack(spacing: 10) {
                    toolCapsule(vertical: false)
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
                    Text(preview.page ?? "\(Int(scrubPercent.rounded()))%").monospacedDigit()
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
                .foregroundStyle(.secondary)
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

    /// "Back to page 212", after a jump.
    @ViewBuilder
    private var jumpBackPill: some View {
        if let back = model.jumpBack.title {
            HStack(spacing: 0) {
                Button {
                    model.goBack()
                } label: {
                    Label(back, systemImage: "arrow.uturn.backward")
                        .font(.subheadline.weight(.semibold))
                        .padding(.leading, 16)
                        .padding(.trailing, 6)
                        .padding(.vertical, 11)
                }
                Button {
                    withAnimation { model.dismissJumpBack() }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .padding(.trailing, 14)
                        .padding(.leading, 4)
                        .padding(.vertical, 11)
                }
                .accessibilityLabel("Dismiss")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.primaryInk)
            .background(Theme.primary, in: Capsule())
            .shadow(color: .black.opacity(0.2), radius: 10, y: 3)
            .transition(.scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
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

    /// The iPhone Duo keeps its controls down the right, like Apple Books there: folded and
    /// unfolded sideways the status bar is a column down the right edge and the controls
    /// share it; unfolded upright (status bar back on top) they keep a column on the right
    /// below it. Other iPhones use the top and bottom bars.
    private func usesSideRail(_ insets: EdgeInsets, size: CGSize) -> Bool {
        let statusColumn = insets.trailing >= 50 && insets.leading < 20
        let duoUpright = UIDevice.current.userInterfaceIdiom == .phone
            && size.width >= 600 && size.height > size.width
        return statusColumn || duoUpright
    }

    /// Where Apple Books puts its controls on the Duo (measured on Connor's): bookmark top
    /// left; the title and chapter top centre; close under the status items with the
    /// closed-book button below it (folded); the tools in one pill and the light/dark
    /// switch at the foot of the right column; the scrubber and page bottom centre (on the
    /// gutter of a two-page spread). The text runs under them with a soft fade.
    private func sideRail(_ insets: EdgeInsets, size: CGSize) -> some View {
        let statusColumn = insets.trailing >= 50
        let column: CGFloat = statusColumn ? insets.trailing : 84
        // Close sits just under the status items: about 270pt down folded (window upright),
        // about 148 unfolded sideways, and just under the top status bar unfolded upright.
        let closeTop: CGFloat = statusColumn ? (size.height > size.width ? 246 : 124) : insets.top + 12
        let top = max(24, insets.top + 8)
        let button: CGFloat = 48
        let columnTrailing: CGFloat = 48 - button / 2
        let spread = size.width > size.height
        return ZStack {
            sideRailFades(column: column, top: top, bottom: max(insets.bottom, 14) + 2 + 96, spread: spread)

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
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .frame(height: button)
                    .padding(.leading, 20 + button + 12)
                    .padding(.trailing, spread ? 20 + button + 12 : column + 12)
                    .frame(maxWidth: .infinity)
                    bookmarkButton(size: button)
                        .padding(.leading, 20)
                }
            }
            .padding(.top, top)
            .frame(maxHeight: .infinity, alignment: .top)
            .transition(.move(edge: .top).combined(with: .opacity))

            // The right column: close under the status items (and the closed-book button
            // when folded in book mode); the tools and the light/dark switch at the foot.
            VStack(spacing: 11) {
                closeButton(size: button)
                if isReady, fold == .folded, model.preferences.bookMode {
                    ReaderBarButton(systemImage: "book.closed", label: "Close to the cover", size: button) { closeToCover() }
                }
                Spacer(minLength: 0)
                if isReady {
                    toolCapsule(vertical: true)
                        .padding(.bottom, 5)
                    darkPagesButton(size: button)
                }
            }
            .padding(.top, closeTop)
            .padding(.bottom, 24)
            .padding(.trailing, columnTrailing)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .transition(.move(edge: .trailing).combined(with: .opacity))

            // Bottom: where the reader is, centred under the text (on the gutter of a spread).
            if isReady {
                VStack(alignment: .leading, spacing: 10) {
                    Spacer(minLength: 0)
                    placeNoticeView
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
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .foregroundStyle(.primary)
        .ignoresSafeArea()
    }

    /// The scrubber, the page and the time left, under the text.
    private var sideRailProgress: some View {
        VStack(spacing: 4) {
            scrubber
            Text(scrubLabel ?? pageText)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
            if scrubPercent == nil, let timeLeftText {
                Text(timeLeftText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    /// The page colour fading in behind the controls, so the text that runs under them
    /// softens instead of colliding with the buttons.
    private func sideRailFades(column: CGFloat, top: CGFloat, bottom: CGFloat, spread: Bool) -> some View {
        let solid = pageBackground, clear = pageBackground.opacity(0)
        // Solid page colour behind the controls themselves (no text shows through under
        // them), then a short soft edge toward the text.
        func band(_ solidLength: CGFloat, _ softLength: CGFloat) -> some View {
            let total = solidLength + softLength
            return LinearGradient(stops: [.init(color: solid, location: 0),
                                          .init(color: solid, location: solidLength / total),
                                          .init(color: clear, location: 1)],
                                  startPoint: .top, endPoint: .bottom)
                .frame(height: total)
        }
        return ZStack {
            LinearGradient(colors: [clear, pageBackground.opacity(0.94)], startPoint: .leading, endPoint: .trailing)
                .frame(width: column + 28)
                .frame(maxWidth: .infinity, alignment: .trailing)
            band(top + 56, 22)
                .frame(maxHeight: .infinity, alignment: .top)
            // On a spread only behind the scrubber on the gutter, so each page's number
            // stays readable beside it; on a single page it also covers the page's own
            // number, which the label under the scrubber replaces.
            band(bottom, 22)
                .scaleEffect(y: -1)
                .mask { if spread { Capsule().frame(width: 400).blur(radius: 14) } else { Rectangle() } }
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.opacity)
    }

    // MARK: - Reading tools

    /// The reading tools in one glass capsule: down the folded Duo's side column, or across
    /// the bottom everywhere else. Same tools, same order, in every layout.
    private func toolCapsule(vertical: Bool) -> some View {
        Group {
            if vertical {
                VStack(spacing: 2) { toolButtons(vertical: true) }
                    .padding(.vertical, 6)
            } else {
                HStack(spacing: 2) { toolButtons(vertical: false) }
                    .padding(.horizontal, 6)
            }
        }
        .readerGlass(in: Capsule())
    }

    @ViewBuilder
    private func toolButtons(vertical: Bool) -> some View {
        if StorySoFar.isSupportedDevice {
            toolButton("sparkles", label: "The Story So Far", vertical: vertical) { showsStory = true }
        }
        toolButton("list.bullet", label: "Contents, bookmarks, highlights, quotes and words", vertical: vertical) { showsContents = true }
        toolButton("textformat.size", label: "Themes and settings", vertical: vertical) { showsSettings = true }
        if model.canSetPlace {
            toolButton("mappin.and.ellipse", label: "Set my place here", vertical: vertical) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                model.setPlaceHere()
            }
        }
    }

    /// One tool in the glass capsule.
    private func toolButton(_ systemImage: String, label: String, vertical: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.primary)
                .frame(width: vertical ? 48 : 46, height: vertical ? 46 : 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// While scrubbing: where letting go would land.
    private var scrubLabel: String? {
        guard let scrubPercent else { return nil }
        let preview = model.scrubPreview(atPercent: scrubPercent)
        return preview.page ?? "\(Int(scrubPercent.rounded()))%"
    }

    /// "Page 212 of 540", else the percent until page numbers can be estimated.
    private var pageText: String {
        if let page = model.bookPage, let count = model.bookPageCount {
            return "Page \(page + 1) of \(count)"
        }
        return "\(Int(model.percent.rounded(.down)))%"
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
    let pageTurn: PageTurn
    let allowsSpreads: Bool
    let onTapCenter: () -> Void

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
        controller.quoteSource = { [weak model] in (model?.title ?? "", model?.author) }
        controller.canShareCard = { [weak model] in model?.quoteAPI != nil }
        model.controller = controller
        controller.open(at: model.initialPosition ?? Position(index: 0, offset: 0))
        return controller
    }

    func updateUIViewController(_ controller: PagedReaderController, context: Context) {
        controller.onTapCenter = onTapCenter
        controller.apply(style: style, theme: theme)
        controller.apply(pageTurn: pageTurn, allowsSpreads: allowsSpreads)
    }
}

import ReaderKit
import SwiftUI

/// The comic reader, modelled on Panels: pages edge to edge on black, a tap shows the
/// controls, a thumbnail strip to jump around, and one or two pages at a time. Its controls
/// sit where the book reader's do (ReaderView): top and bottom bars on a phone, the right-hand
/// column on the iPhone Duo, and the bottom half when the Duo is propped open like a laptop.
struct ComicReaderView: View {
    @State private var model: ComicReaderModel
    @State private var showsChrome = false
    @State private var showsSettings = false
    @State private var showsContents = false
    @State private var safeInsets = EdgeInsets()
    /// Where the status items end in the Duo's side column; close sits under them.
    @State private var statusItems: StatusItemsEnd?
    /// What the front camera takes of that column's foot, folded and turned to the right.
    @State private var cameraFoot: CGFloat = 0
    /// The page the scrubber is being dragged to, for its label and preview.
    @State private var scrubPage: Int?
    @State private var viewHeight: CGFloat = 800
    /// Book mode on a foldable: the closed comic shown over the pages, if any.
    @State private var bookCover: BookCoverState?
    @State private var fold: FoldState = .unknown
    /// The cover art the reader chose for this copy, else the first page, at screen size.
    @State private var fullCover: UIImage?
    @State private var coverControlsShown = false
    @Environment(ShelfModel.self) private var shelf: ShelfModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.foldPosture) private var foldPosture

    /// Opens another comic in place of this one (the next issue).
    private let onOpen: ((LocalBook) -> Void)?

    init(book: LocalBook, library: LibraryStore, sessions: SessionLog, api: AuroraAPI?, onOpen: ((LocalBook) -> Void)? = nil) {
        self.onOpen = onOpen
        _model = State(initialValue: ComicReaderModel(book: book, library: library, sessions: sessions, api: api))
    }

    /// The next issue's card, when there is one and this reader can hand over to it.
    private var nextUp: ComicNextUp? {
        guard let onOpen else { return nil }
        return model.nextUpCard { next in
            model.flush()
            onOpen(next)
        }
    }

    private var isReady: Bool {
        if case .ready = model.loadState { return true }
        return false
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.loadState {
            case .loading:
                ProgressView().tint(.white)
            case .failed(let message):
                ContentUnavailableView("Can't open this comic", systemImage: "book.closed", description: Text(message))
                    .foregroundStyle(.white)
            case .ready:
                pages
                    // Half open like a laptop, the pages stay on the top half (see laptopDeck).
                    .frame(height: laptopCrease?.minY)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea()
            }
        }
        // A ribbon in the corner of a bookmarked page, as in the book reader.
        .overlay(alignment: .topTrailing) {
            if isReady, !showsChrome || laptopCrease != nil, model.isBookmarked {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(Theme.accent)
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .padding(.top, 10)
                            .padding(.trailing, 28)
                            .accessibilityLabel("Bookmarked page")
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .usageScreen("Reader")
        .onAppear {
            UsageStats.readerOpened(.comic)
            if ReaderChromeHarness.startsShown { showsChrome = true }
            appeared()
        }
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
            viewHeight = size.height
            pageAreaChanged(size)
            foldChanged()
        }
        .onChange(of: foldPosture) { _, _ in pageAreaChanged(nil) }
        .onGeometryChange(for: EdgeInsets.self, of: { $0.safeAreaInsets }) { safeInsets = $0 }
        .tracksStatusItems($statusItems)
        .tracksCameraFoot($cameraFoot)
        .overlay {
            // Full screen; the safe area's real insets choose the layout, as in the book reader.
            GeometryReader { geo in
                let insets = safeInsets
                if let crease = laptopCrease {
                    laptopDeck(insets, size: geo.size, crease: crease)
                } else if ReaderRailMetrics.applies(insets: insets, size: geo.size) {
                    if showsChrome || !isReady { sideRail(insets, size: geo.size) }
                } else {
                    VStack(spacing: 0) {
                        if showsChrome || !isReady { topBar }
                        Spacer(minLength: 0)
                        if showsChrome, isReady { scrubPreview(maxHeight: geo.size.height) }
                        if showsChrome, isReady { bottomBar(width: geo.size.width - insets.leading - insets.trailing) }
                    }
                    .safeAreaPadding(insets)
                }
            }
            .ignoresSafeArea()
        }
        // The controls are away when a book opens, so the offer has its own spot over the page.
        .overlay(alignment: .bottom) {
            ZStack { if !showsChrome, laptopCrease == nil { placeOfferPill } }
                .padding(.horizontal, 24)
                .padding(.bottom, 44)
                .settles(on: model.placeOffer)
        }
        // Book mode: the closed comic, over everything else.
        .overlay { bookCoverOverlay }
        .onChange(of: bookCover) { _, cover in model.isBookClosed = cover != nil && cover != .opening }
        .onReaderPage(isDark: true)
        .statusBarHidden(bookCover == nil ? !showsChrome : !coverControlsShown)
        .persistentSystemOverlays(showsChrome || bookCover != nil ? .automatic : .hidden)
        .task { await model.load() }
        .task { await model.keepPresence() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.resume() } else { model.flush() }
        }
        .onDisappear { model.flush() }
        .sheet(isPresented: $showsSettings) { ComicSettingsSheet(model: model) }
        .sheet(isPresented: $showsContents) { ComicContentsSheet(model: model, isPresented: $showsContents) }
    }

    @ViewBuilder private var pages: some View {
        if let cache = model.pageCache, model.vertical {
            ComicStripHost(model: model, cache: cache, nextUp: nextUp, onTapCenter: { toggleChrome() })
        } else if let cache = model.pageCache, !model.spreads.isEmpty {
            ComicPagesHost(model: model, cache: cache, nextUp: nextUp, onTapCenter: { toggleChrome() })
        }
    }

    // MARK: - Book mode (foldables), as in the book reader

    private func appeared() {
        // Opened folded: show the cover first, like picking up a closed comic.
        fold = FoldDetector.current()
        if fold == .folded, model.preferences.bookMode {
            bookCover = .opened
            model.isBookClosed = true
        }
    }

    @ViewBuilder
    private var bookCoverOverlay: some View {
        switch bookCover {
        case nil:
            EmptyView()
        case .opening:
            BookCoverSwing(cover: coverArt, title: model.title, author: model.author) {
                bookCover = nil
            }
        case .opened, .closed:
            BookCoverScreen(
                title: model.title,
                author: model.author,
                cover: coverArt,
                place: BookModeText.place(chapter: nil, bookPage: model.shownPage, bookPageCount: model.pageCount, percent: model.percent),
                percent: model.percent,
                sittingText: closedSittingText,
                onControlsChange: { coverControlsShown = $0 },
                onReadHere: readFolded,
                onClose: {
                    model.flush()
                    dismiss()
                }
            )
            .transition(.opacity)
            .task { await loadFullCover() }
        }
    }

    /// The reader's pick of cover art for this copy, else the comic's own cover.
    private var coverArt: UIImage? { fullCover ?? model.coverImage }

    private var chosenCoverURL: URL? {
        guard let entryId = model.shelfEntryId else { return nil }
        return shelf?.entries.first(where: { $0.id == entryId })?.ownCoverUrl.flatMap(URL.init(string:))
    }

    private func loadFullCover() async {
        guard fullCover == nil else { return }
        if let url = chosenCoverURL, let image = await CoverImages.image(for: url, maxPixels: 2400) {
            fullCover = image
        } else {
            fullCover = await model.fullCoverImage()
        }
    }

    private var closedSittingText: String? {
        guard case .closed(let sitting) = bookCover else { return nil }
        return BookModeText.sitting(sitting, bookPageCount: model.pageCount)
    }

    /// Unfolding opens the closed comic onto the page; folding while reading closes it.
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

    /// Closes the comic onto its cover, saving the place and the sitting, as folding does.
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

    private func toggleChrome() {
        withAnimation(.easeInOut(duration: 0.2)) { showsChrome.toggle() }
    }

    /// The space the pages get: the whole screen, or the top half when half open like a
    /// laptop. Decides Auto's one or two pages.
    private func pageAreaChanged(_ size: CGSize?) {
        let full = size ?? CGSize(width: lastSize.width, height: lastSize.height)
        lastSize = full
        if let crease = laptopCrease {
            model.setViewSize(CGSize(width: full.width, height: crease.minY))
        } else {
            model.setViewSize(full)
        }
    }

    @State private var lastSize: CGSize = .zero

    // MARK: - Top

    /// Close on the left, the comic's title in the middle, the bookmark on the right, as in
    /// the book reader.
    private var topBar: some View {
        HStack(alignment: .center, spacing: 10) {
            closeButton(size: 44)
            Spacer(minLength: 0)
            if isReady {
                titleCapsule
                Spacer(minLength: 0)
                bookmarkButton(size: 44)
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var titleCapsule: some View {
        Text(model.title)
            .font(Theme.display(14))
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .readerGlass(in: Capsule())
            .frame(maxWidth: 320)
    }

    private func closeButton(size: CGFloat) -> some View {
        ReaderBarButton(systemImage: "xmark", label: "Close comic", size: size) {
            model.flush()
            dismiss()
        }
    }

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

    // MARK: - Bottom

    /// Below this width the tools sit in a row above the progress card; at or above it (the
    /// Duo unfolded) beside it. The book reader's breakpoint.
    private static let sideBySideWidth = ReaderView.sideBySideWidth

    /// After a jump, "Back to page 12"; then the tools and the progress card, laid out as the
    /// book reader lays out its own.
    private func bottomBar(width: CGFloat) -> some View {
        let sideBySide = width >= Self.sideBySideWidth
        return VStack(alignment: .leading, spacing: 10) {
            placeOfferPill
            jumpBackPill
            if sideBySide {
                HStack(alignment: .center, spacing: 10) {
                    progressCard
                    toolCapsule(vertical: false)
                }
            } else {
                toolCapsule(vertical: false)
                progressCard
            }
        }
        .frame(maxWidth: sideBySide ? 680 : 640)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .animation(.easeInOut(duration: 0.2), value: model.jumpBackTitle)
        .animation(.easeInOut(duration: 0.2), value: model.placeOffer)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// The thumbnails, where the reader is, the scrubber and the time left.
    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsStrip { thumbnailStrip }
            HStack(spacing: 6) {
                Text(scrubLabel ?? model.pageText)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                    .lineLimit(1)
                Spacer(minLength: 4)
                syncIcon
            }
            scrubber
            Text(model.timeLeftText ?? " ")
                .font(.caption)
                .foregroundStyle(Theme.quietInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .opacity(scrubPage == nil && model.timeLeftText != nil ? 1 : 0)
                .accessibilityHidden(model.timeLeftText == nil)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .readerGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var syncIcon: some View {
        Image(systemName: model.isLinked ? "checkmark.icloud" : "icloud.slash")
            .font(.caption)
            .foregroundStyle(.tertiary)
            .accessibilityLabel(model.isLinked ? "Syncing to Book Worms" : "Not linked to Book Worms")
    }

    /// On a short screen (a phone on its side) the scrubber alone keeps the page in view.
    private var showsStrip: Bool { model.thumbnailCache != nil && viewHeight >= 520 }

    @ViewBuilder private var thumbnailStrip: some View {
        if let thumbs = model.thumbnailCache {
            ComicThumbnailStrip(model: model, cache: thumbs, scrubPage: scrubPage) { page in
                model.jump(toPage: page)
            }
        }
    }

    /// A bigger look at the page the scrubber is being dragged to.
    @ViewBuilder private func scrubPreview(maxHeight: CGFloat) -> some View {
        if let scrubPage, let thumbs = model.thumbnailCache, maxHeight >= 420 {
            ComicThumbnail(cache: thumbs, page: scrubPage, isCurrent: false, width: maxHeight >= 520 ? 132 : 96)
                .id(scrubPage)
                .shadow(color: .black.opacity(0.5), radius: 12, y: 4)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity)
                .transition(.opacity)
                .accessibilityHidden(true)
        }
    }

    /// The book reader's scrubber, over the pages: a page at a time, right to left for manga.
    @ViewBuilder private var scrubber: some View {
        if model.pageCount > 1 {
            let last = Double(model.pageCount - 1)
            BookScrubber(
                percent: Double(model.shownPage) / last * 100,
                ticks: [],
                onChanged: { percent in scrubPage = percent.map { page(atPercent: $0) } },
                onCommit: { percent in model.jump(toPage: page(atPercent: percent)) },
                reversed: model.stripRightToLeft,
                accessibilityName: "Page",
                accessibilityValueText: model.pageText,
                adjustStep: 100 / last
            )
        } else {
            AuroraProgressBar(fraction: model.percent / 100)
                .padding(.vertical, 13)
        }
    }

    private func page(atPercent percent: Double) -> Int {
        let last = max(0, model.pageCount - 1)
        return min(last, max(0, Int((percent / 100 * Double(last)).rounded())))
    }

    private var scrubLabel: String? {
        guard let scrubPage else { return nil }
        return "Page \(scrubPage + 1) of \(model.pageCount)"
    }

    /// "Back to page 12", after a jump.
    @ViewBuilder private var jumpBackPill: some View {
        if let back = model.jumpBackTitle {
            ReaderJumpBackPill(title: back, onBack: { model.goBack() }, onDismiss: { model.dismissJumpBack() })
        }
    }

    /// "Go to page 212", for a page read later on another device.
    private var placeOfferPill: some View {
        ReaderPlaceOffer(title: model.placeOffer.offerTitle, onGo: { model.takePlaceOffer() }, onDismiss: { model.dismissPlaceOffer() })
    }

    // MARK: - Reading tools

    /// The same glass capsule as the book reader's, with the comic's tools.
    private func toolCapsule(vertical: Bool) -> some View {
        ReaderToolCapsule(tools: tools, vertical: vertical)
    }

    private var tools: [ReaderTool] {
        var tools: [ReaderTool] = [
            ReaderTool(systemImage: "list.bullet", label: "Pages and bookmarks") { showsContents = true },
        ]
        if !model.vertical {
            let on = model.preferences.panelView
            tools.append(ReaderTool(systemImage: "rectangle.split.2x2", label: on ? "Turn off Panel View" : "Panel View", isOn: on) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                model.preferences.panelView.toggle()
            })
        }
        tools.append(ReaderTool(systemImage: "slider.horizontal.3", label: "Comic settings") { showsSettings = true })
        return tools
    }

    // MARK: - Laptop posture (iPhone Duo half open, upright)

    /// The crease when the Duo is propped open upright like a laptop, else nil.
    private var laptopCrease: CGRect? { foldPosture.isLaptop ? foldPosture.crease : nil }

    /// Half open like a laptop: the pages fill the top half and the bottom half holds the
    /// controls, always on show, as in the book reader.
    private func laptopDeck(_ insets: EdgeInsets, size: CGSize, crease: CGRect) -> some View {
        VStack(spacing: 14) {
            topBar
            Spacer(minLength: 0)
            if isReady { bottomBar(width: size.width - insets.leading - insets.trailing) }
        }
        .padding(.top, crease.maxY + 12)
        .padding(.bottom, max(insets.bottom, 14))
        .padding(.leading, insets.leading)
        .padding(.trailing, insets.trailing)
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(alignment: .bottom) {
            Color.black.frame(height: max(0, size.height - crease.minY))
        }
    }

    // MARK: - Side rail (iPhone Duo)

    /// The book reader's Duo layout (ReaderRailMetrics): bookmark top left and the title top
    /// centre; close under
    /// the status items and the tools at the foot of the right column; the thumbnails,
    /// scrubber and page bottom centre. Black bands behind them, as the book reader uses its
    /// page colour.
    private func sideRail(_ insets: EdgeInsets, size: CGSize) -> some View {
        let rail = ReaderRailMetrics(insets: insets, size: size, statusItemsEnd: statusItems?.bottom(in: size),
                                     cameraFoot: cameraFoot)
        let button = rail.button
        let bottomInset = max(insets.bottom, 14) + 2
        return ZStack {
            ReaderRailFades(page: .black, column: rail.column, top: rail.top, bottom: 0, spread: rail.spread, bottomBand: false)

            // Top: bookmark on the left; the comic's title centred over the page.
            ZStack(alignment: .topLeading) {
                if isReady {
                    Text(model.title)
                        .font(Theme.display(15))
                        .lineLimit(1)
                        .frame(height: button)
                        .padding(.leading, 20 + button + 12)
                        .padding(.trailing, rail.spread ? 20 + button + 12 : rail.column + 12)
                        .frame(maxWidth: .infinity)
                    bookmarkButton(size: button)
                        .padding(.leading, 20)
                }
            }
            .padding(.top, rail.top)
            .frame(maxHeight: .infinity, alignment: .top)
            .transition(.move(edge: .top).combined(with: .opacity))

            // The right column: close under the status items, the tools at the foot.
            let coverButton = isReady && fold == .folded && model.preferences.bookMode
            let fit = ReaderRailFit.fit(height: size.height, closeTop: rail.closeTop, cameraFoot: cameraFoot, button: button,
                                        coverButton: coverButton, switchButton: false, tools: isReady ? tools.count : 0)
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
                }
            }
            .padding(.top, fit.closeTop)
            .padding(.bottom, fit.foot)
            // A Live Activity starting or ending while the controls show moves them.
            .animation(reduceMotion ? nil : .snappy, value: fit)
            .padding(.trailing, rail.columnTrailing)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .transition(.move(edge: .trailing).combined(with: .opacity))

            // Bottom: the thumbnails, then where the reader is, on a glass card centred under
            // the page (the art shows around it, rather than under a black band).
            if isReady {
                VStack(alignment: .leading, spacing: 10) {
                    Spacer(minLength: 0)
                    scrubPreview(maxHeight: size.height)
                    placeOfferPill
                    jumpBackPill
                    VStack(spacing: 8) {
                        if showsStrip { thumbnailStrip }
                        sideRailProgress
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: 420)
                    .readerGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .frame(maxWidth: .infinity)
                }
                .padding(.leading, 20)
                .padding(.trailing, rail.spread ? 20 : rail.column + 12)
                .padding(.bottom, bottomInset)
                .animation(.easeInOut(duration: 0.2), value: model.jumpBackTitle)
                .animation(.easeInOut(duration: 0.2), value: model.placeOffer)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .themedInk()
        .foregroundStyle(.primary)
        .ignoresSafeArea()
    }

    /// The scrubber, the page and the time left, under the page.
    private var sideRailProgress: some View {
        VStack(spacing: 4) {
            scrubber
            Text(scrubLabel ?? model.pageText)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.quietInk)
                .monospacedDigit()
                .lineLimit(1)
            if scrubPage == nil, let time = model.timeLeftText {
                Text(time)
                    .font(.caption)
                    .foregroundStyle(Theme.quietInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
}

/// Small pages to jump between, with the one showing outlined. Panels' scrubber.
private struct ComicThumbnailStrip: View {
    let model: ComicReaderModel
    let cache: ComicPageCache
    /// The page the slider is being dragged to: the strip follows it.
    let scrubPage: Int?
    let onPick: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(0 ..< model.pageCount, id: \.self) { page in
                        Button { onPick(page) } label: {
                            ComicThumbnail(cache: cache, page: page, isCurrent: scrubPage.map { $0 == page } ?? model.isShowing(page))
                        }
                        .buttonStyle(.plain)
                        .id(page)
                        .accessibilityLabel("Page \(page + 1)")
                    }
                }
                .padding(.horizontal, 4)
            }
            .frame(height: 86)
            .environment(\.layoutDirection, model.stripRightToLeft ? .rightToLeft : .leftToRight)
            .onAppear { proxy.scrollTo(model.shownPage, anchor: .center) }
            .onChange(of: scrubPage) { _, page in
                if let page { proxy.scrollTo(page, anchor: .center) }
            }
            .onChange(of: model.shownPage) { _, page in
                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(page, anchor: .center) }
            }
        }
    }
}

struct ComicThumbnail: View {
    let cache: ComicPageCache
    let page: Int
    let isCurrent: Bool
    var width: CGFloat = 54
    @State private var image: UIImage?

    /// White on every page: the pill is dark in Paper too, where the text around it is dark.
    static let numberInk = Color.white
    static let numberPill = Color.black.opacity(0.55)

    var body: some View {
        ZStack(alignment: .bottom) {
            if let image {
                // Wide (two-page) spreads fit whole rather than cropped to a tall tile.
                Image(uiImage: image).resizable()
                    .aspectRatio(contentMode: image.size.width > image.size.height ? .fit : .fill)
            } else {
                Color.white.opacity(0.08)
            }
            Text("\(page + 1)")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(Self.numberInk)
                .padding(.horizontal, 5)
                .background(Self.numberPill, in: Capsule())
                .padding(.bottom, 3)
        }
        .frame(width: width, height: (width * 1.48).rounded())
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(isCurrent ? Theme.accent : Color.white.opacity(0.15), lineWidth: isCurrent ? 2.5 : 0.5)
        )
        .onAppear {
            guard image == nil else { return }
            cache.image(page: page, maxPixels: max(240, Int(width * 4.5)), crop: false) { image = $0 }
        }
    }
}

/// Hosts the vertical strip. It starts at the model's page and reports the page in view.
struct ComicStripHost: UIViewControllerRepresentable {
    let model: ComicReaderModel
    let cache: ComicPageCache
    let nextUp: ComicNextUp?
    let onTapCenter: () -> Void

    func makeUIViewController(context: Context) -> ComicStripController {
        let controller = ComicStripController(cache: cache, startPage: model.page, nextUp: nextUp)
        controller.onShowPage = { [weak model] page in model?.showing(page: page) }
        controller.onTapCenter = onTapCenter
        model.controller = controller
        return controller
    }

    func updateUIViewController(_ controller: ComicStripController, context: Context) {
        controller.onTapCenter = onTapCenter
    }
}

/// Hosts the UIKit pager and keeps it in step with the model's layout and settings.
struct ComicPagesHost: UIViewControllerRepresentable {
    let model: ComicReaderModel
    let cache: ComicPageCache
    let nextUp: ComicNextUp?
    let onTapCenter: () -> Void

    func makeUIViewController(context: Context) -> ComicPagesController {
        let controller = ComicPagesController(
            cache: cache,
            spreads: model.spreads,
            startSpread: ComicLayout.spreadIndex(of: model.page, in: model.spreads),
            rightToLeft: model.rightToLeft,
            crop: model.preferences.cropBorders,
            guided: model.preferences.panelView,
            nextUp: nextUp
        )
        controller.onShowSpread = { [weak model] index in model?.showing(spread: index) }
        controller.onTapCenter = onTapCenter
        model.controller = controller
        return controller
    }

    func updateUIViewController(_ controller: ComicPagesController, context: Context) {
        controller.onTapCenter = onTapCenter
        controller.update(
            spreads: model.spreads,
            page: model.page,
            rightToLeft: model.rightToLeft,
            crop: model.preferences.cropBorders,
            guided: model.preferences.panelView
        )
    }
}

import ReaderKit
import SwiftUI

/// The book reader: its page, what goes in its controls, and its sheets. Where the controls sit on
/// each screen, and the closed book, are `ReaderStageLayers`, which the comic reader has too.
struct ReaderView: View, ReaderScreen {
    @State var model: ReaderModel
    @State var stage = ReaderStage()
    @State private var showsContents = false
    @State private var showsSettings = false
    @State private var showsStory = false
    @State private var showsSearch = false
    @State private var showsReadAlong = false
    /// The last search, kept while the book is open.
    @State private var search = ReaderSearch()
    /// Where the scrubber is being dragged, 0...100, for the preview label.
    @State private var scrubPercent: Double?
    @Environment(ShelfModel.self) var shelf: ShelfModel?
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.dismiss) var dismiss
    /// The app's theme. "Auto" pages follow it (see `followApp`).
    @AppStorage(AppearancePrefs.themeKey) private var appTheme = "system"
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.foldPosture) var foldPosture

    init(book: LocalBook, library: LibraryStore, sessions: SessionLog, api: AuroraAPI?) {
        // The same one when Listening went on with this book closed.
        let model = ListeningOn.shared.model(for: book.id) ?? ReaderModel(book: book, library: library, sessions: sessions, api: api)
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

    let kind = "book"
    let isArt = false

    /// The page colour behind the pages, so the chrome and safe areas match the text.
    var pageColor: Color {
        Color(uiColor: model.theme.background.platformColor)
    }

    private var isDarkPage: Bool { model.theme.isDark }

    var body: some View {
        screenBody
            .usageScreen("Reader")
            .onAppear { UsageStats.readerOpened(.book) }
    }

    @ViewBuilder private var screenBody: some View {
        ZStack {
            // The Save Quote sheet hangs here, off the long chain of modifiers below.
            pageColor.ignoresSafeArea().modifier(ReaderQuoteSheets(model: model))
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
                    picksLines: !stage.showsChrome || laptopCrease != nil,
                    wantsLine: model.readAlong.phase == .needsLine,
                    hidesPageNumbers: pillFillsFoot,
                    hidesClubChips: stage.showsChrome && laptopCrease == nil,
                    onClubPanel: hideControls
                ) {
                    stage.toggleControls()
                }
                // Half open like a laptop, the page stays on the top half (see ReaderStageLayers).
                .frame(height: laptopCrease?.minY)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()
            }
        }
        .modifier(ReaderStageLayers(screen: self))
        .persistentSystemOverlays(pillFillsFoot ? .hidden : .automatic)
        .onReaderPage(isDark: isDarkPage)
        .preferredColorScheme(isDarkPage ? .dark : .light)
        .task { await model.load() }
        .task { await model.presence.keep() }
        .onAppear(perform: appeared)
        .onChange(of: appTheme) { followApp() }
        .onChange(of: scenePhase) { _, phase in
            // Not for a glance at Control Center, which only makes it inactive.
            if phase != .inactive { model.readAlong.appIsAway(phase == .background) }
            if phase == .active {
                // The phone's light or dark setting may have changed while the app was away.
                followApp()
                model.resume()
                // Folded or unfolded while the app was away, with no new size since.
                stage.foldChanged(model, reduceMotion: reduceMotion)
            } else {
                model.flush()
            }
        }
        .onDisappear { ListeningOn.shared.pageClosed(model) }
        .sheet(isPresented: $showsContents) { ReaderContentsSheet(model: model, isPresented: $showsContents) }
        .sheet(isPresented: $showsSettings) { ReaderSettingsSheet(model: model) }
        .sheet(isPresented: $showsSearch) { ReaderSearchSheet(model: model, search: search, isPresented: $showsSearch) }
        .sheet(isPresented: $showsReadAlong) { ReadAlongSheet(model: model, onStart: hideControls) }
        .sheet(isPresented: $showsStory) { StorySoFarSheet(source: { await model.storySource() }, worker: model.recaps) }
        .sheet(item: Binding(get: { model.pickedWord }, set: { model.pickedWord = $0 })) { picked in
            WordSheet(model: model, picked: picked)
        }
        // Again out here: `onReaderPage` above is inside the sheets' reach, so they never heard it.
        .environment(\.readerDepth, 1)
    }

    private func appeared() {
        followApp()
        ListeningOn.shared.pageOpened(model)
        if let words = ReaderSearchHarness.query {
            search.query = words
            showsSearch = true
        }
        stage.opened(model)
    }

    // MARK: - What goes in the controls

    /// The scrubber over the whole book, and where the reader is in it.
    var barCard: some View {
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
                    ReaderSyncIcon(isLinked: model.isLinked)
                }
            }
            scrubber
            ReaderTimeLeftLine(timeLeft: leftText, isScrubbing: scrubPercent != nil)
        }
        .readerControlsText()
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .readerGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    /// Any sheet over the page: each has a ✕ of its own.
    var sheetIsOpen: Bool {
        showsContents || showsSettings || showsSearch || showsReadAlong || showsStory || model.pickedWord != nil
            || model.quoteDraft != nil || model.quoteCard != nil || model.noteTarget != nil || model.clubMarks.showsSettings
    }

    /// Comment on whole pages, beside the bookmark, when one of the reader's clubs is on the book.
    var cornerButtonCount: Int { model.clubMarks.isOn ? 1 : 0 }

    @ViewBuilder
    func cornerButtons(size: CGFloat) -> some View {
        if model.clubMarks.isOn { ClubCommentButton(marks: model.clubMarks, size: size) }
    }

    /// Quick light/dark pages, like Apple Books' theme switch.
    let hasSwitch = true

    func switchButton(size: CGFloat) -> some View {
        ReaderBarButton(
            systemImage: isDarkPage ? "sun.max.fill" : "moon.fill",
            label: isDarkPage ? "Light pages" : "Dark pages",
            size: size
        ) {
            Haptics.tap()
            withAnimation(.easeInOut(duration: 0.25)) { model.toggleDarkPages() }
        }
    }

    // MARK: - Reading along

    /// The pill over the bare page is a wide one: the page number and the home bar make way.
    private var pillFillsFoot: Bool { !stage.showsChrome && model.readAlong.saysWhatToDo }

    /// Over the bare page: at its foot on the left, clear of the page number.
    func barePage(_ insets: EdgeInsets) -> some View {
        // The page's own bottom margin (see PagedReaderController.metrics).
        let margin = max(36, insets.bottom + 14)
        return readAlongPill(onShowControls: { withAnimation(.easeInOut(duration: 0.2)) { stage.showsChrome = true } })
            .padding(.leading, max(20, insets.leading + 8))
            .padding(.trailing, max(20, insets.trailing + 8))
            // As high as it goes without touching the page's last line: further down it crowds the
            // screen's edge and its rounded corner.
            .padding(.bottom, max(4, margin - ReadAlongPill.height - 4))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            // Fading from one message to the next would show both at once.
            .animation(.easeInOut(duration: 0.2), value: model.readAlong.hasPill)
    }

    @ViewBuilder
    private func readAlongPill(onShowControls: (() -> Void)?) -> some View {
        if model.readAlong.hasPill {
            ReadAlongPill(readAlong: model.readAlong, onShowControls: onShowControls) { showsReadAlong = true }
        }
    }

    /// Reading along, above what's just happened to the place.
    var firstNotice: some View { readAlongPill(onShowControls: nil) }
    var hasFirstNotice: Bool { model.readAlong.hasPill }

    var overControls: some View {
        ClubMarkNotice(marks: model.clubMarks).padding(.horizontal, 24).padding(.bottom, stage.showsChrome ? 150 : 44)
    }

    private func hideControls() {
        guard laptopCrease == nil else { return }
        withAnimation(.easeInOut(duration: 0.2)) { stage.showsChrome = false }
    }

    private static let readAlongLabel = "Read along, or at a set pace"

    /// Down the Duo's side the tools' column is full, so this one has the free corner across
    /// from it, level with the light/dark switch.
    func footButton(size: CGFloat) -> some View {
        ReaderBarButton(systemImage: "headphones", label: Self.readAlongLabel, isOn: model.readAlong.isActive, size: size) {
            showsReadAlong = true
        }
        .accessibilityAddTraits(model.readAlong.isActive ? .isSelected : [])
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

    /// The scrubber, the page and what is left, under the text.
    var railCard: some View {
        VStack(spacing: 4) {
            scrubber
            Text(scrubLabel ?? pageText)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.quietInk)
                .monospacedDigit()
                .lineLimit(1)
            ReaderTimeLeftLine(timeLeft: leftText, isScrubbing: scrubPercent != nil,
                               landing: scrubPercent.flatMap { model.scrubPreview(atPercent: $0).chapter })
        }
        .readerControlsText()
        .frame(maxWidth: 280)
    }

    // MARK: - Reading tools

    /// The tools across the bottom: the side column's, with Read along among them.
    var barTools: [ReaderTool] {
        var tools = tools
        let themes = tools.firstIndex { $0.label == Self.themesLabel } ?? tools.endIndex
        tools.insert(ReaderTool(systemImage: "headphones", label: Self.readAlongLabel, isOn: model.readAlong.isActive) { showsReadAlong = true }, at: themes)
        return tools
    }

    private static let themesLabel = "Themes and settings"

    /// The reading tools in one glass capsule (ReaderToolCapsule): down the Duo's side
    /// column, or across the bottom everywhere else. Same order in every layout.
    var tools: [ReaderTool] {
        var tools: [ReaderTool] = []
        if StorySoFar.isSupportedDevice {
            tools.append(ReaderTool(systemImage: "sparkles", label: "The Story So Far") { showsStory = true })
        }
        tools.append(ReaderTool(systemImage: "list.bullet", label: "Contents, bookmarks, highlights, quotes and words") { showsContents = true })
        tools.append(ReaderTool(systemImage: "magnifyingglass", label: "Search this book") { showsSearch = true })
        tools.append(ReaderTool(systemImage: "textformat.size", label: Self.themesLabel) { showsSettings = true })
        tools.append(.setPlace { model.setPlaceHere() })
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

    private var leftText: String? {
        ReaderPagesLeft.line(chapterPages: model.chapterPagesLeft, bookTime: model.bookTimeLeft)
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
            Haptics.tap()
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
        controller.quoteSource = { [weak model] in (model?.title ?? "", model?.author, model?.auroraBookId) }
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

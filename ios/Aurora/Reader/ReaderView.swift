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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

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
        ZStack {
            pageBackground.ignoresSafeArea()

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
                    allowsSpreads: model.preferences.spreads
                ) {
                    withAnimation(.easeInOut(duration: 0.2)) { showsChrome.toggle() }
                }
                .ignoresSafeArea()
            }
        }
        // A ribbon in the corner of a bookmarked page, like a real one.
        .overlay(alignment: .topTrailing) {
            if isReady, !showsChrome, model.isBookmarked {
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
        // Until the book is open (or if it can't be), keep the close button reachable.
        .overlay(alignment: .top) { if showsChrome || !isReady { topBar } }
        .overlay(alignment: .bottom) { if showsChrome { bottomBar } }
        .statusBarHidden(!showsChrome)
        .preferredColorScheme(isDarkPage ? .dark : .light)
        .task { await model.load() }
        .task { await model.keepPresence() }
        .onAppear { model.setSystemAppearance(isDark: colorScheme == .dark) }
        .onChange(of: colorScheme) { _, scheme in model.setSystemAppearance(isDark: scheme == .dark) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.resume() } else { model.flush() }
        }
        .onDisappear { model.flush() }
        .sheet(isPresented: $showsContents) { ReaderContentsSheet(model: model, isPresented: $showsContents) }
        .sheet(isPresented: $showsSettings) { ReaderSettingsSheet(model: model) }
        .sheet(isPresented: $showsStory) { StorySoFarSheet(source: { await model.storySource() }) }
        .sheet(item: Binding(get: { model.pickedWord }, set: { model.pickedWord = $0 })) { picked in
            WordSheet(model: model, picked: picked)
        }
    }

    /// Apple Books-style: close on the left, the book and chapter in the middle, and the
    /// contents, bookmark and appearance buttons on the right.
    private var topBar: some View {
        ZStack {
            VStack(spacing: 1) {
                Text(model.title).font(Theme.display(15)).lineLimit(1)
                if let chapter = model.chapter {
                    Text(chapter).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, StorySoFar.isSupportedDevice ? 184 : 140)
            HStack(spacing: 8) {
                ReaderBarButton(systemImage: "xmark", label: "Close book") {
                    model.flush()
                    dismiss()
                }
                Spacer()
                if isReady {
                    if StorySoFar.isSupportedDevice {
                        ReaderBarButton(systemImage: "sparkles", label: "The Story So Far") {
                            showsStory = true
                        }
                    }
                    ReaderBarButton(systemImage: "list.bullet", label: "Contents and bookmarks") {
                        showsContents = true
                    }
                    ReaderBarButton(
                        systemImage: model.isBookmarked ? "bookmark.fill" : "bookmark",
                        label: model.isBookmarked ? "Remove bookmark" : "Bookmark this page",
                        isOn: model.isBookmarked
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        model.toggleBookmark()
                    }
                    ReaderBarButton(systemImage: "textformat.size", label: "Appearance") {
                        showsSettings = true
                    }
                }
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .background(.regularMaterial)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    /// The scrubber over the whole book, where the reader is, and time left. After a jump a
    /// "Back to page 212" pill floats above it.
    private var bottomBar: some View {
        VStack(spacing: 10) {
            if let back = model.jumpBack.title {
                HStack(spacing: 0) {
                    Button {
                        model.goBack()
                    } label: {
                        Label(back, systemImage: "arrow.uturn.backward")
                            .font(.subheadline.weight(.semibold))
                            .padding(.leading, 14)
                            .padding(.trailing, 6)
                            .padding(.vertical, 8)
                    }
                    Button {
                        withAnimation { model.dismissJumpBack() }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .padding(.trailing, 12)
                            .padding(.leading, 4)
                            .padding(.vertical, 8)
                    }
                    .accessibilityLabel("Dismiss")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.primaryInk)
                .background(Theme.primary, in: Capsule())
                .transition(.scale.combined(with: .opacity))
            }
            VStack(spacing: 6) {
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
                if let scrubPercent {
                    let preview = model.scrubPreview(atPercent: scrubPercent)
                    HStack {
                        Text(preview.chapter ?? "").lineLimit(1)
                        Spacer(minLength: 8)
                        Text(preview.page ?? "\(Int(scrubPercent.rounded()))%").monospacedDigit()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                } else {
                    HStack(spacing: 12) {
                        Text(pageText).monospacedDigit().lineLimit(1)
                        if let text = timeLeftText {
                            Text("·").foregroundStyle(.tertiary)
                            Text(text).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: model.isLinked ? "checkmark.icloud" : "icloud.slash")
                            .accessibilityLabel(model.isLinked ? "Syncing to Book Worms" : "Not linked to Book Worms")
                        // Quick light/dark pages, like Apple Books' theme switch.
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.easeInOut(duration: 0.25)) { model.toggleDarkPages() }
                        } label: {
                            Image(systemName: isDarkPage ? "sun.max.fill" : "moon.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 34, height: 34)
                                .background(.thinMaterial, in: Circle())
                                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isDarkPage ? "Light pages" : "Dark pages")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
        }
        .animation(.easeInOut(duration: 0.2), value: model.jumpBack.title)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// "Page 212 of 540", else the percent until page numbers can be estimated.
    private var pageText: String {
        if let page = model.bookPage, let count = model.bookPageCount {
            return "Page \(page + 1) of \(count)"
        }
        return "\(Int(model.percent.rounded()))%"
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

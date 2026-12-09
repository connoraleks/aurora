import ReaderKit
import SwiftUI

struct ReaderView: View {
    @State private var model: ReaderModel
    /// The book opens straight to the page, like Apple Books; a tap shows the menu. The page
    /// is laid out once with the status bar hidden, so showing the menu never moves the text.
    @State private var showsChrome = false
    @State private var showsContents = false
    @State private var showsSettings = false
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
        // Until the book is open (or if it can't be), keep the close button reachable.
        .overlay(alignment: .top) { if showsChrome || !isReady { topBar } }
        .overlay(alignment: .bottom) { if showsChrome { bottomBar } }
        .statusBarHidden(!showsChrome)
        .preferredColorScheme(isDarkPage ? .dark : .light)
        .task { await model.load() }
        .onAppear { model.setSystemAppearance(isDark: colorScheme == .dark) }
        .onChange(of: colorScheme) { _, scheme in model.setSystemAppearance(isDark: scheme == .dark) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.resume() } else { model.flush() }
        }
        .onDisappear { model.flush() }
        .sheet(isPresented: $showsContents) { contents }
        .sheet(isPresented: $showsSettings) { ReaderSettingsSheet(model: model) }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                model.flush()
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel("Close book")

            VStack(alignment: .leading, spacing: 2) {
                Text(model.title).font(Theme.display(15)).lineLimit(1)
                if let chapter = model.chapter {
                    Text(chapter).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            Button { showsSettings = true } label: {
                Image(systemName: "textformat.size").frame(width: 40, height: 40)
            }
            .accessibilityLabel("Reading settings")
            Button { showsContents = true } label: {
                Image(systemName: "list.bullet").frame(width: 40, height: 40)
            }
            .accessibilityLabel("Contents")
            .disabled(model.tableOfContents.isEmpty)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            AuroraProgressBar(fraction: model.percent / 100)
            if let pageLabel = model.pageLabel {
                Text(pageLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            HStack(spacing: 12) {
                Text("\(Int(model.percent.rounded()))%").monospacedDigit()
                if let text = timeLeftText {
                    Text("·").foregroundStyle(.tertiary)
                    Text(text).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                Image(systemName: model.isLinked ? "checkmark.icloud" : "icloud.slash")
                    .accessibilityLabel(model.isLinked ? "Syncing to Aurora" : "Not linked to Aurora")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.regularMaterial)
        .transition(.move(edge: .bottom).combined(with: .opacity))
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

    private var contents: some View {
        NavigationStack {
            List(model.tableOfContents) { item in
                Button {
                    showsContents = false
                    model.go(to: item)
                } label: {
                    Text(item.title)
                        .foregroundStyle(.primary)
                        .padding(.leading, CGFloat(item.depth) * 16)
                }
            }
            .navigationTitle("Contents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showsContents = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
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

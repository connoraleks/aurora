import ReaderKit
import SwiftUI

/// The comic reader, modelled on Panels: pages edge to edge on black, a tap shows the
/// controls, a thumbnail strip to jump around, and one or two pages at a time. Its controls
/// and its closed cover sit where the book reader's do (`ReaderStageLayers`).
struct ComicReaderView: View, ReaderScreen {
    @State var model: ComicReaderModel
    @State var stage = ReaderStage()
    @State private var showsSettings = false
    @State private var showsContents = false
    /// The page the scrubber is being dragged to, for its label and preview.
    @State private var scrubPage: Int?
    @State private var viewHeight: CGFloat = 800
    @Environment(ShelfModel.self) var shelf: ShelfModel?
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.foldPosture) var foldPosture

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

    let kind = "comic"
    let isArt = true
    let pageColor = Color.black
    var sheetIsOpen: Bool { showsSettings || showsContents }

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
                    // Half open like a laptop, the pages stay on the top half (see ReaderStageLayers).
                    .frame(height: laptopCrease?.minY)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea()
            }
        }
        .usageScreen("Reader")
        .onAppear {
            UsageStats.readerOpened(.comic)
            stage.opened(model)
        }
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
            viewHeight = size.height
            pageAreaChanged(size)
        }
        .onChange(of: foldPosture) { _, _ in pageAreaChanged(nil) }
        .modifier(ReaderStageLayers(screen: self))
        .onReaderPage(isDark: true)
        // The clock and the battery too, white over the black.
        .preferredColorScheme(.dark)
        .persistentSystemOverlays(stage.showsChrome || stage.cover != nil ? .automatic : .hidden)
        .task { await model.load() }
        .task { await model.presence.keep() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.resume()
                // Folded or unfolded while the app was away, with no new size since.
                stage.foldChanged(model, reduceMotion: reduceMotion)
            } else {
                model.flush()
            }
        }
        .onDisappear { model.flush() }
        .sheet(isPresented: $showsSettings) { ComicSettingsSheet(model: model) }
        .sheet(isPresented: $showsContents) { ComicContentsSheet(model: model, isPresented: $showsContents) }
        // As in the book reader: the sheets are over a dark page.
        .environment(\.readerDepth, 1)
    }

    @ViewBuilder private var pages: some View {
        if let cache = model.pageCache, model.vertical {
            ComicStripHost(model: model, cache: cache, nextUp: nextUp, onTapCenter: { stage.toggleControls() })
        } else if let cache = model.pageCache, !model.spreads.isEmpty {
            ComicPagesHost(model: model, cache: cache, nextUp: nextUp, onTapCenter: { stage.toggleControls() })
        }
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

    // MARK: - What goes in the controls

    /// The thumbnails, where the reader is, the scrubber and the time left.
    var barCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsStrip { thumbnailStrip }
            HStack(spacing: 6) {
                Text(scrubLabel ?? model.pageText)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                    .lineLimit(1)
                Spacer(minLength: 4)
                ReaderSyncIcon(isLinked: model.isLinked)
            }
            scrubber
            ReaderTimeLeftLine(timeLeft: model.timeLeftText, isScrubbing: scrubPage != nil)
        }
        .readerControlsText()
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .readerGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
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
    @ViewBuilder func aboveNotices(height: CGFloat) -> some View {
        if let scrubPage, let thumbs = model.thumbnailCache, height >= 420 {
            ComicThumbnail(cache: thumbs, page: scrubPage, isCurrent: false, width: height >= 520 ? 132 : 96)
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

    // MARK: - Reading tools

    var tools: [ReaderTool] {
        var tools: [ReaderTool] = [
            ReaderTool(systemImage: "list.bullet", label: "Pages and bookmarks") { showsContents = true },
        ]
        if !model.vertical {
            let on = model.preferences.panelView
            tools.append(ReaderTool(systemImage: "rectangle.split.2x2", label: on ? "Turn off Panel View" : "Panel View", isOn: on) {
                Haptics.tap()
                model.preferences.panelView.toggle()
            })
        }
        tools.append(ReaderTool(systemImage: "slider.horizontal.3", label: "Comic settings") { showsSettings = true })
        tools.append(.setPlace { model.setPlaceHere() })
        return tools
    }

    /// The thumbnails and where the reader is, on a glass card (the art shows around it, rather
    /// than under a black band).
    var railCard: some View {
        VStack(spacing: 8) {
            if showsStrip { thumbnailStrip }
            VStack(spacing: 4) {
                scrubber
                Text(scrubLabel ?? model.pageText)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.quietInk)
                    .monospacedDigit()
                    .lineLimit(1)
                ReaderTimeLeftLine(timeLeft: model.timeLeftText, isScrubbing: scrubPage != nil)
            }
            .readerControlsText()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 420)
        .readerGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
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
                .lineLimit(1)
                .readerControlsText()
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

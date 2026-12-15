import ReaderKit
import SwiftUI

/// The comic reader, modelled on Panels: pages edge to edge on black, a tap shows the
/// controls, a thumbnail strip to jump around, and one or two pages at a time.
struct ComicReaderView: View {
    @State private var model: ComicReaderModel
    @State private var showsChrome = false
    @State private var safeInsets = EdgeInsets()
    /// The page the slider is being dragged to, for its label.
    @State private var scrubPage: Double?
    @State private var viewHeight: CGFloat = 800
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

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
                if let cache = model.pageCache, model.vertical {
                    ComicStripHost(model: model, cache: cache, nextUp: nextUp) {
                        withAnimation(.easeInOut(duration: 0.2)) { showsChrome.toggle() }
                    }
                    .ignoresSafeArea()
                } else if let cache = model.pageCache, !model.spreads.isEmpty {
                    ComicPagesHost(model: model, cache: cache, nextUp: nextUp) {
                        withAnimation(.easeInOut(duration: 0.2)) { showsChrome.toggle() }
                    }
                    .ignoresSafeArea()
                }
            }
        }
        .usageScreen("Reader")
        .onAppear { UsageStats.readerOpened(.comic) }
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
            model.setViewSize(size)
            viewHeight = size.height
        }
        .onGeometryChange(for: EdgeInsets.self, of: { $0.safeAreaInsets }) { safeInsets = $0 }
        .overlay {
            VStack(spacing: 0) {
                if showsChrome || !isReady { topBar }
                Spacer(minLength: 0)
                // A bigger look at the page the slider is being dragged to.
                if showsChrome, isReady, let scrubPage, let thumbs = model.thumbnailCache, viewHeight >= 420 {
                    ComicThumbnail(cache: thumbs, page: Int(scrubPage), isCurrent: false, width: viewHeight >= 520 ? 132 : 96)
                        .id(Int(scrubPage))
                        .shadow(color: .black.opacity(0.5), radius: 12, y: 4)
                        .padding(.bottom, 10)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
                if showsChrome, isReady { bottomBar }
            }
            .padding(.top, safeInsets.top)
            .padding(.bottom, safeInsets.bottom)
            .padding(.leading, safeInsets.leading)
            .padding(.trailing, safeInsets.trailing)
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .statusBarHidden(!showsChrome)
        .persistentSystemOverlays(showsChrome ? .automatic : .hidden)
        .task { await model.load() }
        .task { await model.keepPresence() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.resume() } else { model.flush() }
        }
        .onDisappear { model.flush() }
    }

    // MARK: - Top

    private var topBar: some View {
        HStack(spacing: 10) {
            ReaderBarButton(systemImage: "xmark", label: "Close comic") {
                model.flush()
                dismiss()
            }
            Spacer(minLength: 0)
            if isReady {
                Text(model.title)
                    .font(Theme.display(14))
                    .lineLimit(1)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .readerGlass(in: Capsule())
                    .frame(maxWidth: 320)
                Spacer(minLength: 0)
                settingsMenu
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var settingsMenu: some View {
        Menu {
            Section {
                Toggle(isOn: Binding(get: { model.vertical }, set: { model.setVertical($0) })) {
                    Label("Vertical scroll (webtoon)", systemImage: "arrow.up.and.down")
                }
            }
            // Turning pages, pairing them and trimming margins only apply page by page.
            if !model.vertical {
                Toggle(isOn: $model.preferences.panelView) {
                    Label("Panel View", systemImage: "rectangle.split.2x2")
                }
            }
            if !model.vertical, !model.preferences.panelView {
                Picker("Pages", selection: $model.preferences.spreadMode) {
                    ForEach(ComicSpreadMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.inline)
            }
            Section {
                if !model.vertical {
                    Toggle(isOn: Binding(get: { model.rightToLeft }, set: { _ in model.toggleDirection() })) {
                        Label("Right to left (manga)", systemImage: "arrow.left")
                    }
                    Toggle(isOn: $model.preferences.cropBorders) {
                        Label("Crop borders", systemImage: "crop")
                    }
                    Toggle(isOn: $model.preferences.coverAlone) {
                        Label("Cover on its own", systemImage: "book.closed")
                    }
                }
                Toggle(isOn: $model.preferences.keepAwake) {
                    Label("Keep screen on", systemImage: "sun.max")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .readerGlass(in: Circle(), interactive: true)
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Comic settings")
    }

    // MARK: - Bottom

    private var bottomBar: some View {
        VStack(spacing: 10) {
            // On a short screen (a phone on its side) the slider alone keeps the page in view.
            if let thumbs = model.thumbnailCache, viewHeight >= 520 {
                ComicThumbnailStrip(model: model, cache: thumbs, scrubPage: scrubPage.map { Int($0) }) { page in
                    model.jump(toPage: page)
                }
            }
            HStack(spacing: 10) {
                Text(scrubLabel ?? model.pageText)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: model.isLinked ? "checkmark.icloud" : "icloud.slash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(model.isLinked ? "Syncing to Book Worms" : "Not linked to Book Worms")
            }
            if model.pageCount > 1 {
                Slider(
                    value: Binding(
                        get: { scrubPage ?? Double(model.shownPage) },
                        set: { scrubPage = $0 }
                    ),
                    in: 0 ... Double(model.pageCount - 1),
                    step: 1
                ) { editing in
                    if !editing, let target = scrubPage {
                        model.jump(toPage: Int(target))
                        scrubPage = nil
                    }
                }
                .tint(Theme.accent)
                // A right-to-left comic's slider runs right to left too.
                .environment(\.layoutDirection, model.stripRightToLeft ? .rightToLeft : .leftToRight)
                .accessibilityLabel("Page")
                .accessibilityValue(model.pageText)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .readerGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var scrubLabel: String? {
        guard let scrubPage else { return nil }
        return "Page \(Int(scrubPage) + 1) of \(model.pageCount)"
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

private struct ComicThumbnail: View {
    let cache: ComicPageCache
    let page: Int
    let isCurrent: Bool
    var width: CGFloat = 54
    @State private var image: UIImage?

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
                .padding(.horizontal, 5)
                .background(.black.opacity(0.55), in: Capsule())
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

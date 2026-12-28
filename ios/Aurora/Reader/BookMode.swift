import SwiftUI
import UIKit

/// Book mode on a foldable (the iPhone Duo): a book opened folded shows its cover, unfolding
/// opens it to the reader's page, and folding mid-read closes it again (saving the place and
/// the sitting), like a paper book.
enum FoldState: Equatable {
    case folded
    case unfolded
    /// Not a foldable, or a window this can't read (a window sharing the screen, say).
    case unknown
}

enum FoldDetector {
    private static let foldsKey = "reader.deviceFolds"

    /// Model identifiers known to fold, so book mode works the first time, before the phone
    /// has been seen unfolded. (iPhone19,4 is the Duo this was built on.)
    private static let foldingModels: Set<String> = ["iPhone19,4"]

    /// Whether this phone folds: a known model, or seen unfolded before.
    static var deviceFolds: Bool {
        UserDefaults.standard.bool(forKey: foldsKey) || foldingModels.contains(modelIdentifier)
    }

    /// Reads the fold from the window and the screen it's on.
    ///
    /// No iPhone screen is 500 pt across its short side except the Duo's inner one (the
    /// biggest phones are 440), so a window that big is unfolded. Folded means a phone that
    /// folds, showing a full-screen window smaller than that. Anything else is `.unknown`,
    /// so a narrow window beside another app never reads as folded.
    static func state(window: CGSize, screen: CGSize, isPhone: Bool, deviceFolds: Bool) -> FoldState {
        guard isPhone, window.width > 0, window.height > 0 else { return .unknown }
        if min(window.width, window.height) >= 500 { return .unfolded }
        let fills = (abs(window.width - screen.width) < 2 && abs(window.height - screen.height) < 2)
            || (abs(window.width - screen.height) < 2 && abs(window.height - screen.width) < 2)
        guard fills, deviceFolds else { return .unknown }
        return .folded
    }

    /// The fold right now, from the app's key window.
    @MainActor
    static func current() -> FoldState { reading().fold }

    /// The fold, and whether the app is away (in the background). Then the window's size says
    /// nothing about the phone: iOS lays an app that just left out at both screens' sizes, for
    /// its app switcher pictures.
    @MainActor
    static func reading() -> (fold: FoldState, isAway: Bool) {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first,
              let scene = window.windowScene else { return (.unknown, false) }
        // The scene's own state: SwiftUI's scenePhase still says background when the size of a
        // phone folded or unfolded meanwhile comes in.
        let isAway = scene.activationState == .background
        let state = state(
            window: window.bounds.size,
            screen: scene.screen.bounds.size,
            isPhone: UIDevice.current.userInterfaceIdiom == .phone,
            deviceFolds: deviceFolds
        )
        if state == .unfolded, !isAway { UserDefaults.standard.set(true, forKey: foldsKey) }
        return (state, isAway)
    }

    private static let modelIdentifier: String = {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }()
}

/// What book mode shows over the pages.
enum BookCoverState: Equatable {
    /// The book was opened folded.
    case opened
    /// Folded mid-read: the book closed on this sitting.
    case closed(ReadingSession?)
    /// Unfolding: the cover swings open onto the page.
    case opening
}

/// What the phone's fold does to an open book or comic. Both readers go by this.
enum BookModeFold: Equatable {
    /// Unfolded with the cover up: the book opens onto the page.
    case opens
    /// Folded while reading: the book closes onto its cover.
    case closes

    /// Takes in a new window size, and says what it does. While the app is away it does nothing,
    /// so the reader comes back to the cover or the page as they left it. Ask again once the app
    /// is back, for a phone folded or unfolded meanwhile.
    static func change(
        _ fold: inout FoldState, to now: FoldState, isAway: Bool, cover: BookCoverState?, bookMode: Bool, isReady: Bool
    ) -> BookModeFold? {
        guard !isAway, now != fold else { return nil }
        let was = fold
        fold = now
        guard bookMode else { return nil }
        if now == .unfolded, let cover, cover != .opening { return .opens }
        if now == .folded, was == .unfolded, cover == nil, isReady { return .closes }
        return nil
    }
}

enum BookModeText {
    /// "Chapter 14 · page 212 of 480 · 44%", leaving out what isn't known yet.
    static func place(chapter: String?, bookPage: Int?, bookPageCount: Int?, percent: Double) -> String {
        var parts: [String] = []
        if let chapter, !chapter.isEmpty { parts.append(chapter) }
        if let bookPage, let bookPageCount, bookPageCount > 0 {
            parts.append("page \(min(bookPage + 1, bookPageCount)) of \(bookPageCount)")
        }
        parts.append(Percent.text(percent))
        return parts.joined(separator: " · ")
    }

    /// What the closed book says about the sitting it just ended.
    static func sitting(_ sitting: ReadingSession?, bookPageCount: Int?) -> String {
        guard let sitting, sitting.seconds >= 30 || sitting.percentRead > 0 else { return "Your place is saved" }
        let minutes = max(1, Int((sitting.seconds / 60).rounded()))
        if let bookPageCount, bookPageCount > 0 {
            let pages = Int((sitting.percentRead / 100 * Double(bookPageCount)).rounded())
            if pages > 0 {
                return "Saved · \(pages) \(pages == 1 ? "page" : "pages") in \(minutes) min"
            }
        }
        return "Saved · \(minutes) min reading"
    }
}

/// The art on a closed book or comic: the cover the reader sees everywhere else, which is their
/// pick for this copy, or the book's from before the file was added (`ShelfModel.coverURL(over:)`,
/// the `pick` here), else the file's own. With a pick, never the file's own while the pick
/// loads (it showed first and then swapped, Connor 2026-12-16): the copy Home or the Library
/// already drew stands in, or a plain dark cover until it comes.
struct ClosedCoverArt {
    /// Decoded at screen size (list covers are decoded at 900 px, which looks soft full screen).
    private var full: UIImage?
    /// Their pick couldn't be loaded (offline, say): the file's own cover instead.
    private var pickFailed = false

    @MainActor
    func image(pick: URL?, own: UIImage?) -> UIImage? {
        if let full { return full }
        if let pick, !pickFailed { return CoverImages.cachedAnySize(pick) }
        return own
    }

    /// The pick is still loading, with nothing to stand in for it.
    @MainActor
    func isWaiting(for pick: URL?) -> Bool {
        full == nil && pick != nil && !pickFailed && image(pick: pick, own: nil) == nil
    }

    /// Loads the full-screen art. `own` is the file's cover at that size, for a copy without a pick.
    @MainActor
    static func load(into art: Binding<ClosedCoverArt>, pick: URL?, own: @MainActor () async -> UIImage?) async {
        guard art.wrappedValue.full == nil else { return }
        if let pick {
            let image = await CoverImages.image(for: pick, maxPixels: 2400)
            withAnimation(.easeInOut(duration: 0.2)) {
                art.wrappedValue.full = image
                art.wrappedValue.pickFailed = image == nil
            }
        } else {
            let image = await own()
            art.wrappedValue.full = image
        }
    }
}

extension ShelfModel {
    /// The cover the reader sees everywhere else, when that isn't the one inside `file`: their
    /// pick of cover art, or the book's own cover from before the file was added.
    func coverURL(over file: LocalBook?) -> URL? {
        guard let file, let id = file.shelfEntryId, let entry = entries.first(where: { $0.id == id }),
              !file.showsItsCover(for: entry) else { return nil }
        return entry.coverUrl.flatMap(URL.init(string:))
    }
}

/// The closed book: its cover filling the whole folded screen, edge to edge, like holding
/// the book itself. A tap shows where the reader is and how to open it along the bottom,
/// for a few seconds.
struct BookCoverScreen: View {
    let title: String
    let author: String?
    let cover: UIImage?
    let place: String
    let percent: Double
    /// Set when the book closed on a sitting (folded mid-read).
    let sittingText: String?
    /// What VoiceOver calls the way out: "Close comic" for a comic.
    var closeLabel = "Close book"
    /// The reader's chosen cover art is still on its way: a plain dark cover, not a stand-in.
    var waitsForArt = false
    /// The controls came or went: the reader shows the status bar only with them (Connor,
    /// 2026-12-16), as hiding it collapses the Duo's side column the buttons sit in.
    var onControlsChange: (Bool) -> Void = { _ in }
    let onReadHere: () -> Void
    let onClose: () -> Void

    /// Just the cover until a tap (or with VoiceOver, so its controls can be found).
    @State private var showsDetails = UIAccessibility.isVoiceOverRunning
    @State private var hideTask: Task<Void, Never>?
    /// Pinch out to fill the screen (cropping the edges), pinch in to see the whole cover.
    @AppStorage("reader.bookModeCoverFills") private var fills = false
    /// The pinch in progress: the cover follows the fingers, then settles on whole or filled.
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.35, dampingFraction: 0.85)))
    private var pinch: CGFloat = 1
    /// The screen's safe areas: folded, the Duo's status column is the trailing one.
    @State private var insets = EdgeInsets()
    /// Where the status items end in that column.
    @State private var statusItems: StatusItemsEnd?
    /// How much of that column the front camera takes at its foot (see CameraFoot).
    @State private var cameraFoot: CGFloat = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            FullBookCover(
                title: title, author: author, image: cover, fills: fills, liveScale: pinch,
                titleTrailingInset: hasColumn ? 84 : 0, waitsForArt: waitsForArt
            )
                .ignoresSafeArea()
                .accessibilityLabel(author.map { "\(title) by \($0)" } ?? title)
                .accessibilityAction(named: fills ? "Show the whole cover" : "Fill the screen") {
                    fills.toggle()
                }
            if showsDetails {
                details
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onGeometryChange(for: [CGFloat].self) { proxy in
            let i = proxy.safeAreaInsets
            return [i.top, i.leading, i.bottom, i.trailing]
        } action: { v in
            insets = EdgeInsets(top: v[0], leading: v[1], bottom: v[2], trailing: v[3])
            if SheetCloseLayout.showsColumnButton(insets: insets) { sawColumn = true }
        }
        .tracksStatusItems($statusItems)
        .tracksCameraFoot($cameraFoot)
        .contentShape(Rectangle())
        .onTapGesture { setDetails(!showsDetails) }
        .simultaneousGesture(
            MagnifyGesture()
                .updating($pinch) { value, state, _ in
                    // Follow the fingers, with resistance past the useful range.
                    let m = value.magnification
                    state = m > 1 ? 1 + min(m - 1, 0.6) * 0.6 : 1 - min(1 - m, 0.4) * 0.6
                }
                .onEnded { value in
                    let fill = value.magnification > 1.06 ? true : value.magnification < 0.94 ? false : fills
                    guard fill != fills else { return }
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { fills = fill }
                }
        )
        // Swiping the cover aside opens the book here, like turning it over; swiping it down
        // puts the book away, as it does for any full-screen cover.
        .gesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                let (dx, dy) = (value.translation.width, value.translation.height)
                if dx < -60, abs(dy) < 80 {
                    onReadHere()
                } else if dy > 120, abs(dx) < 80 {
                    onClose()
                }
            }
        )
        // A way out, as in Apple Books on the Duo: with the controls, a round X just under
        // the status items in the side column, with the cover/page switch below it, at the same spots
        // as the reader's own close and closed-book buttons (ReaderView.sideRail). It goes
        // after the content shape and gestures above: the column is outside this view's
        // frame, and a content shape stops touches outside it reaching what's added inside
        // (the buttons drew but didn't work on Connor's Duo, 2026-12-16).
        .overlay {
            // The column itself, under the buttons: a tap there brings the controls up,
            // instead of falling through to the hidden page and
            // turning it (as it did with the controls hidden or fading).
            if hasColumn {
                // Only the column's strip takes touches (shape before the full-size frame),
                // so the cover keeps its pinch and swipes.
                Color.clear
                    .frame(width: 84)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    // Only brings them up: a tap meant for a button as it slides in keeps
                    // the controls up instead of hiding them again (a tap on the cover hides).
                    .onTapGesture { setDetails(true) }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            }
        }
        .overlay {
            // Always there, faded and slid in and out: hit testing goes by where they're
            // headed, so a tap lands the moment they start to appear (with a transition
            // they began off screen and the first half second of taps missed).
            if hasColumn {
                VStack(spacing: ReaderRailFit.pairGap) {
                    ReaderBarButton(systemImage: "xmark", label: closeLabel, size: 48, action: onClose)
                    ReaderBarButton(systemImage: "book.pages", label: "Open to your page", size: 48, action: onReadHere)
                }
                // Under the status items, lower when a Live Activity pushes them down; at the
                // top turned right, where the reader's own close goes too.
                .padding(.top, cameraFoot > 0 ? ReaderRailMetrics.cameraFootCloseTop
                    : max(ReaderRailMetrics.foldedCloseTop, statusItems?.bottom ?? 0))
                .padding(.trailing, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .ignoresSafeArea()
                .offset(x: showsDetails ? 0 : 24)
                .opacity(showsDetails ? 1 : 0)
                .allowsHitTesting(showsDetails)
                .accessibilityHidden(!showsDetails)
            }
        }
        .onChange(of: showsDetails) { _, shown in onControlsChange(shown) }
        .onReaderPage(isDark: true)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Read here", onReadHere)
        .accessibilityAction(named: closeLabel, onClose)
        // Show the controls for a moment, so how to read or leave is there to find.
        .onAppear {
            onControlsChange(showsDetails)
            setDetails(true)
        }
        .onDisappear { hideTask?.cancel() }
    }

    /// The folded Duo's side column, which gets the close and cover/page buttons. Kept once
    /// seen: with the controls hidden the status bar goes and the column with it, and the
    /// card shouldn't grow its own buttons for the moment before it comes back.
    private var hasColumn: Bool { sawColumn || SheetCloseLayout.showsColumnButton(insets: insets) }
    @State private var sawColumn = false

    /// Shows the details, and hides them again after a few seconds (not with VoiceOver).
    private func setDetails(_ show: Bool) {
        hideTask?.cancel()
        withAnimation(.easeInOut(duration: 0.25)) { showsDetails = show }
        guard show, !UIAccessibility.isVoiceOverRunning else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.5)) { showsDetails = false }
        }
    }

    private var details: some View {
        VStack(spacing: 10) {
            ProgressView(value: min(100, max(0, percent)), total: 100)
                .tint(Theme.accent)
                .accessibilityHidden(true)
            Text(place)
                .font(.footnote.weight(.medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if let sittingText {
                Label(sittingText, systemImage: "checkmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.success)
            }
            HStack(spacing: 10) {
                if hasColumn {
                    // The side column has close and open; one of each, not two.
                    Label("Unfold to read", systemImage: "book")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.quietInk)
                        .accessibilityHidden(true)
                } else {
                    Label("Unfold to read", systemImage: "book")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.quietInk)
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                    Button("Read here", action: onReadHere)
                        .buttonStyle(.pillSecondary)
                    Button("Close", action: onClose)
                        .buttonStyle(.pillSecondary)
                        .accessibilityLabel(closeLabel)
                }
            }
        }
        .themedInk()
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .readerGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .frame(maxWidth: 420)
    }
}

/// A book's cover on the whole screen, with a soft spine shadow down the left edge so it
/// reads as a closed book. `fills` crops it to the screen; otherwise the whole cover shows,
/// over a blurred copy of itself where its shape and the screen's differ. Without cover
/// art, a coloured cover with the title.
struct FullBookCover: View {
    let title: String
    let author: String?
    let image: UIImage?
    var fills = true
    /// A pinch in progress, scaling the cover live.
    var liveScale: CGFloat = 1
    /// Keeps the placeholder's title clear of controls down the right (the Duo's side column).
    var titleTrailingInset: CGFloat = 0
    /// Art is on its way: plain dark, not the made-up cover, so nothing flashes before it.
    var waitsForArt = false

    var body: some View {
        ZStack(alignment: .leading) {
            if let image {
                // One image whose fit changes, so switching animates as a smooth zoom.
                ZStack {
                    CoverFill(image: image)
                        .blur(radius: 40)
                        .overlay(Color.black.opacity(0.35))
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: fills ? .fill : .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .scaleEffect(liveScale)
                }
                .clipped()
            } else if waitsForArt {
                Color.black
            } else {
                placeholder
            }
            // The spine: a hinge crease and a little shade, as on a hardback.
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.38), location: 0),
                    .init(color: .white.opacity(0.08), location: 0.035),
                    .init(color: .black.opacity(0.12), location: 0.06),
                    .init(color: .clear, location: 0.12),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .allowsHitTesting(false)
        }
        .clipped()
    }

    private var placeholder: some View {
        let hue = Double(title.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % 360) / 360
        return ZStack {
            LinearGradient(
                colors: [Color(hue: hue, saturation: 0.35, brightness: 0.45), Color(hue: hue, saturation: 0.45, brightness: 0.14)],
                startPoint: .top,
                endPoint: .bottom
            )
            VStack(spacing: 14) {
                Text(title)
                    .font(Theme.display(34))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                if let author {
                    Text(author.uppercased())
                        .font(.system(size: 13, weight: .semibold))
                        .tracking(2)
                        .opacity(0.8)
                }
            }
            .foregroundStyle(.white)
            .padding(40)
            .padding(.trailing, titleTrailingInset)
        }
    }
}

/// Unfolding: the cover swings open on the hinge, showing the page under it. Unfolded and
/// sideways the cover is the right-hand page, hinged in the middle; held upright it covers
/// the screen, hinged at the left edge.
struct BookCoverSwing: View {
    let cover: UIImage?
    let title: String
    let author: String?
    let onFinished: () -> Void
    @State private var open = false

    static let duration: TimeInterval = 0.7

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let pageWidth = wide ? geo.size.width / 2 : geo.size.width
            let height = geo.size.height
            ZStack(alignment: .topLeading) {
                Color.black.opacity(open ? 0 : 0.35)
                FullBookCover(title: title, author: author, image: cover)
                    .frame(width: pageWidth, height: height)
                    .overlay(Color.black.opacity(open ? 0.45 : 0))
                    .rotation3DEffect(
                        .degrees(open ? -100 : 0),
                        axis: (x: 0, y: 1, z: 0),
                        anchor: .leading,
                        perspective: 0.45
                    )
                    .opacity(open ? 0 : 1)
                    .offset(x: wide ? pageWidth : 0)
            }
            .frame(width: geo.size.width, height: height, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.easeInOut(duration: Self.duration)) { open = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration) { onFinished() }
        }
    }
}

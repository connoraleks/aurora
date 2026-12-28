import ReaderKit
import SwiftUI

/// A slider over the whole book: a thin track with a tick at each chapter, filled with the
/// aurora gradient (or your theme's accent) up to the reader's place. Dragging previews where it lands; letting go
/// jumps there.
struct BookScrubber: View {
    /// 0...100.
    let percent: Double
    /// 0...1, where each chapter starts.
    let ticks: [Double]
    var onChanged: (Double?) -> Void
    var onCommit: (Double) -> Void
    /// Runs right to left (a manga's pages): 0 at the right edge.
    var reversed = false
    var accessibilityName = "Position in book"
    /// What VoiceOver reads for the value; the percent when nil.
    var accessibilityValueText: String?
    /// How far one swipe up or down with VoiceOver moves, in percent.
    var adjustStep: Double = 1

    @State private var dragPercent: Double?
    private let thumb: CGFloat = 18

    private var shown: Double { dragPercent ?? percent }

    var body: some View {
        let store = AppThemeStore.shared
        GeometryReader { geo in
            let usable = max(1, geo.size.width - thumb)
            let drawn = reversed ? 100 - shown : shown
            let x = thumb / 2 + CGFloat(drawn / 100) * usable
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(store.barTint == nil ? Theme.surfaceSunken : Theme.ink.opacity(0.22))
                    .frame(height: 4)
                    .padding(.horizontal, thumb / 2)
                // Filled from the start of the run: the left, or the right when reversed.
                Capsule()
                    .fill(Theme.aurora)
                    .frame(width: max(0, reversed ? usable - (x - thumb / 2) : x - thumb / 2), height: 4)
                    .offset(x: reversed ? x : thumb / 2)
                ForEach(Array(ticks.enumerated()), id: \.offset) { _, tick in
                    Capsule()
                        .fill(Theme.inkFaint)
                        .frame(width: 1.5, height: 9)
                        .offset(x: thumb / 2 + CGFloat(reversed ? 1 - tick : tick) * usable - 0.75)
                }
                Circle()
                    .fill(store.accent ?? Theme.baseSurfaceRaised)
                    .overlay(Circle().strokeBorder(Theme.lineStrong, lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .frame(width: dragPercent == nil ? thumb : thumb + 6, height: dragPercent == nil ? thumb : thumb + 6)
                    .offset(x: x - (dragPercent == nil ? thumb : thumb + 6) / 2)
                    .animation(.easeOut(duration: 0.12), value: dragPercent == nil)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = (value.location.x - thumb / 2) / usable
                        let along = min(1, max(0, Double(fraction))) * 100
                        let next = reversed ? 100 - along : along
                        if dragPercent == nil { Haptics.select() }
                        dragPercent = next
                        onChanged(next)
                    }
                    .onEnded { _ in
                        if let target = dragPercent { onCommit(target) }
                        dragPercent = nil
                        onChanged(nil)
                    }
            )
        }
        .frame(height: 30)
        .accessibilityElement()
        .accessibilityLabel(accessibilityName)
        .accessibilityValue(accessibilityValueText ?? "\(Percent.whole(percent)) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onCommit(min(100, percent + adjustStep))
            case .decrement: onCommit(max(0, percent - adjustStep))
            @unknown default: break
            }
        }
    }
}

/// A round glass button floating over the page, like Apple Books' reading controls.
struct ReaderBarButton: View {
    let systemImage: String
    let label: String
    var isOn = false
    /// On, it's filled with the accent rather than drawn in it: something it opened is showing.
    var fillsWhenOn = false
    /// 44pt over the page; 48 in the iPhone Duo's side column, like Apple Books there.
    var size: CGFloat = 44
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            // A bookmark fills in place: the two pictures cross-fade (the symbol "replace"
            // effect shrank one and grew the other, and ignored Reduce Motion).
            ZStack {
                Image(systemName: systemImage)
                    .id(systemImage)
                    .transition(.opacity)
            }
            .font(.system(size: size > 44 ? 19 : 17, weight: .semibold))
            .foregroundStyle(!isOn ? Color.primary : fillsWhenOn ? Theme.accentInk : Theme.accent)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: systemImage)
            .frame(width: size, height: size)
            .background(Circle().fill(isOn && fillsWhenOn ? Theme.accent : .clear))
            .contentShape(Circle())
            .readerGlass(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

extension View {
    /// The reader's ✕ while a sheet is open: gone, with its place kept. On the folded Duo a
    /// half-height sheet's own ✕ comes up right under it, and the two were one above the other.
    func makesWay(for sheetIsOpen: Bool) -> some View {
        opacity(sheetIsOpen ? 0 : 1)
            .allowsHitTesting(!sheetIsOpen)
            .accessibilityHidden(sheetIsOpen)
            .settles(on: sheetIsOpen)
    }

    /// Liquid Glass on iOS 26 and later; a frosted material with a hairline before that. In your
    /// theme's color when it has one, with text that reads on it.
    @ViewBuilder
    func readerGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            themedInk().themedGlass(in: shape, interactive: interactive)
        } else {
            themedInk().background(AppThemeStore.shared.barTint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.ultraThinMaterial), in: shape)
                .overlay(shape.stroke(Theme.line, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
                .onCard()
        }
    }
}

// MARK: - Layout shared by the book and comic readers

/// One reading tool in the glass capsule.
struct ReaderTool: Identifiable {
    let systemImage: String
    let label: String
    /// Drawn in the accent colour, for a tool that is a switch and is on.
    var isOn = false
    let action: () -> Void

    var id: String { label }

    /// Makes the page on screen the reader's place, in a book or a comic.
    @MainActor static func setPlace(_ setPlaceHere: @escaping () -> Void) -> ReaderTool {
        ReaderTool(systemImage: "mappin.and.ellipse", label: "Set my place here") {
            Haptics.tap()
            setPlaceHere()
        }
    }
}

/// The reading tools in one glass capsule: down the iPhone Duo's side column, or across the
/// bottom everywhere else. Same tools, same order, in every layout; the book and comic
/// readers both use it.
struct ReaderToolCapsule: View {
    let tools: [ReaderTool]
    let vertical: Bool
    /// Down a short side column: 44pt rows (still a full touch target) with no gaps.
    var compact = false
    /// How many rows there's room for, when that's fewer than the tools: the last row then
    /// becomes a menu holding the rest.
    var rows: Int?

    /// How tall the vertical capsule is.
    static func verticalHeight(tools: Int, compact: Bool) -> CGFloat {
        guard tools > 0 else { return 0 }
        return compact
            ? CGFloat(tools) * 44 + 8
            : CGFloat(tools) * 46 + CGFloat(tools - 1) * 2 + 12
    }

    /// How wide each tool is in a row.
    static func width(tools: Int) -> CGFloat { tools > 5 ? 44 : 46 }

    /// How many tools fit across a row this wide (one of them the menu, if that's fewer than
    /// there are). Only a zoomed display is too narrow for all of them.
    static func rows(tools: Int, across width: CGFloat) -> Int {
        max(1, min(tools, Int((width - 12 + 2) / (Self.width(tools: tools) + 2))))
    }

    var body: some View {
        Group {
            if vertical {
                VStack(spacing: compact ? 0 : 2) { buttons }
                    .padding(.vertical, compact ? 4 : 6)
            } else {
                HStack(spacing: 2) { buttons }
                    .padding(.horizontal, 6)
            }
        }
        .readerGlass(in: Capsule())
    }

    /// The tools with a row of their own.
    private var rowTools: [ReaderTool] {
        guard let rows, rows < tools.count else { return tools }
        return Array(tools.prefix(max(0, rows - 1)))
    }

    @ViewBuilder private var buttons: some View {
        let shown = rowTools
        ForEach(shown) { tool in
            Button(action: tool.action) { glyph(tool.systemImage, isOn: tool.isOn) }
                .buttonStyle(.plain)
                .accessibilityLabel(tool.label)
                .accessibilityAddTraits(tool.isOn ? .isSelected : [])
        }
        if shown.count < tools.count {
            Menu {
                ForEach(tools.dropFirst(shown.count)) { tool in
                    Button(action: tool.action) {
                        Label(tool.label, systemImage: tool.isOn ? "checkmark" : tool.systemImage)
                    }
                }
            } label: {
                glyph("ellipsis", isOn: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More tools")
        }
    }

    private func glyph(_ systemImage: String, isOn: Bool) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(isOn ? Theme.accent : Color.primary)
            // Six across still fit the narrowest iPhone beside the light/dark switch.
            .frame(width: vertical ? 48 : Self.width(tools: tools.count), height: vertical ? (compact ? 44 : 46) : 44)
            .contentShape(Rectangle())
    }
}

/// Where the iPhone Duo's side-column controls sit, as Apple Books places them there
/// (measured on Connor's). Folded and unfolded sideways the status bar is a column down the
/// right edge and the controls share it; unfolded upright (status bar back on top) they keep
/// a column on the right below it. Other iPhones use the top and bottom bars.
struct ReaderRailMetrics {
    /// The status bar is a column down the right edge.
    let statusColumn: Bool
    /// How wide the right-hand column is.
    let column: CGFloat
    /// Where close sits: just under the status items.
    let closeTop: CGFloat
    /// The top of the title row.
    let top: CGFloat
    /// Two pages side by side (wider than tall).
    let spread: Bool
    let button: CGFloat = 48
    var columnTrailing: CGFloat { 48 - button / 2 }

    /// Where close sits folded (window upright) and unfolded sideways when nothing pushes the
    /// status items down.
    static let foldedCloseTop: CGFloat = 246
    static let sidewaysCloseTop: CGFloat = 124
    /// And with the camera at the foot of the column (see CameraFoot): iOS hides the status
    /// items there, so close goes up level with the bookmark.
    static let cameraFootCloseTop: CGFloat = 24

    /// `statusItemsEnd` is where iOS says the status items end in the side column (see
    /// StatusItemsEnd); close moves down with them, never up past its usual place.
    init(insets: EdgeInsets, size: CGSize, statusItemsEnd: CGFloat? = nil, cameraFoot: CGFloat = 0) {
        statusColumn = insets.trailing >= 50
        column = statusColumn ? insets.trailing : 84
        // About 270pt down folded (window upright), about 148 unfolded sideways, and just
        // under the top status bar unfolded upright.
        let usual = cameraFoot > 0 ? Self.cameraFootCloseTop
            : size.height > size.width ? Self.foldedCloseTop : Self.sidewaysCloseTop
        closeTop = statusColumn ? max(usual, statusItemsEnd ?? 0) : insets.top + 12
        top = max(24, insets.top + 8)
        spread = size.width > size.height
    }

    /// Whether this screen gets the side column at all.
    static func applies(insets: EdgeInsets, size: CGSize) -> Bool {
        let statusColumn = insets.trailing >= 50 && insets.leading < 20
        let duoUpright = UIDevice.current.userInterfaceIdiom == .phone
            && size.width >= 600 && size.height > size.width
        return statusColumn || duoUpright
    }
}

/// How the side column's controls fit between the status items and the foot of the screen:
/// close (and the closed-book button) at the top, the tools and the light/dark switch at the
/// foot. When there's less room (five tools folded in book mode, or a Live Activity pushing
/// close down) the gaps close up first; then close tucks a little into the clear space iOS
/// keeps under the status items; and last, the tools that don't fit go in a menu.
struct ReaderRailFit: Equatable {
    var closeTop: CGFloat
    /// 44pt tool rows with no gaps between them.
    var compact = false
    /// Between the groups of controls.
    var gap: CGFloat = 11
    /// Extra space under the tools.
    var underTools: CGFloat = 5
    /// Under the last control.
    var foot: CGFloat = 24
    /// Rows in the tool capsule; fewer than the tools when some are in its menu.
    var toolRows: Int

    /// Between close and the closed-book button, the same as on the closed book's own
    /// controls (BookCoverScreen), so the two line up.
    static let pairGap: CGFloat = 11
    /// How far close may tuck into the space under the status items: iOS leaves about 28pt.
    static let tuck: CGFloat = 14

    /// Where the lowest control would end, foot included.
    func height(button: CGFloat, coverButton: Bool, switchButton: Bool) -> CGFloat {
        closeTop + button + (coverButton ? Self.pairGap + button : 0)
            + 2 * gap
            + ReaderToolCapsule.verticalHeight(tools: toolRows, compact: compact)
            + (switchButton ? underTools + gap + button : 0)
            + foot
    }

    /// `cameraFoot` is what the front camera takes of the column's foot (see CameraFoot).
    static func fit(height: CGFloat, closeTop: CGFloat, cameraFoot: CGFloat = 0, button: CGFloat = 48,
                    coverButton: Bool, switchButton: Bool, tools: Int) -> ReaderRailFit {
        func over(_ fit: ReaderRailFit) -> CGFloat {
            fit.height(button: button, coverButton: coverButton, switchButton: switchButton) - height
        }
        let foot = max(24, cameraFoot)
        let regular = ReaderRailFit(closeTop: closeTop, foot: foot, toolRows: tools)
        if over(regular) <= 0 { return regular }
        let compact = ReaderRailFit(closeTop: closeTop, compact: true, gap: 6, foot: foot, toolRows: tools)
        if over(compact) <= 0 { return compact }
        var tight = ReaderRailFit(closeTop: closeTop, compact: true, gap: 3, underTools: 0,
                                  foot: max(14, cameraFoot), toolRows: tools)
        // There's no clear space to tuck into with the status items gone (cameraFoot).
        if cameraFoot <= 0 { tight.closeTop -= min(tuck, max(0, over(tight))) }
        while over(tight) > 0, tight.toolRows > 1 { tight.toolRows -= 1 }
        return tight
    }
}

/// The page colour fading in behind the side-column controls, so whatever runs under them
/// softens instead of colliding with the buttons.
struct ReaderRailFades: View {
    let page: Color
    let column: CGFloat
    let top: CGFloat
    let bottom: CGFloat
    let spread: Bool
    /// The solid band along the bottom. The comic reader leaves it off: its bottom controls
    /// sit on a glass card, so the art isn't blacked out under them.
    var bottomBand = true

    var body: some View {
        let clear = page.opacity(0)
        ZStack {
            LinearGradient(colors: [clear, page.opacity(0.94)], startPoint: .leading, endPoint: .trailing)
                .frame(width: column + 28)
                .frame(maxWidth: .infinity, alignment: .trailing)
            band(top + 56, 22)
                .frame(maxHeight: .infinity, alignment: .top)
            // On a spread only behind the scrubber on the gutter, so each page stays readable
            // beside it; on a single page it also covers the page's own number, which the
            // label under the scrubber replaces.
            if bottomBand {
                band(bottom, 22)
                    .scaleEffect(y: -1)
                    .mask { if spread { Capsule().frame(width: 400).blur(radius: 14) } else { Rectangle() } }
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.opacity)
    }

    /// Solid page colour behind the controls themselves, then a short soft edge.
    private func band(_ solidLength: CGFloat, _ softLength: CGFloat) -> some View {
        let total = solidLength + softLength
        return LinearGradient(stops: [.init(color: page, location: 0),
                                      .init(color: page, location: solidLength / total),
                                      .init(color: page.opacity(0), location: 1)],
                              startPoint: .top, endPoint: .bottom)
            .frame(height: total)
    }
}

extension View {
    /// The words among the controls over a page (title, page, time left, the pills) follow the
    /// phone's text size up to here: larger, they were cut off and lay over the page's text.
    func readerControlsText() -> some View { dynamicTypeSize(...DynamicTypeSize.xxLarge) }
}

extension Theme {
    /// The book's or comic's title among the controls. `readerControlsText` doesn't reach display
    /// type, which reads the phone's text size itself.
    static func readerTitle(_ size: CGFloat) -> Font {
        display(size, design: AppThemeStore.shared.headingDesign, upTo: .extraExtraLarge)
    }
}

/// "Back to page 212", after a jump: tap to go back, or the x to dismiss it. Also "Go to page
/// 212", for a page read later on another device.
struct ReaderJumpBackPill: View {
    let title: String
    var detail: String?
    var systemImage = "arrow.uturn.backward"
    let onBack: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onBack) {
                Label { titleAndDetail } icon: { Image(systemName: systemImage) }
                    .font(.subheadline.weight(.semibold))
                    .padding(.leading, 16)
                    .padding(.vertical, 11)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            Button {
                Motion.run { onDismiss() }
            } label: {
                // A full 44 pt to aim at, with the mark at the pill's end.
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .padding(.trailing, 14)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Dismiss")
        }
        .readerControlsText()
        .buttonStyle(.plain)
        .foregroundStyle(Theme.primaryInk)
        .background(Theme.primary, in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 10, y: 3)
        .transition(.scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
    }

    private var titleAndDetail: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
            if let detail { Text(detail).font(.caption) }
        }
    }
}

/// "Go to page 212", when the account says after the book has opened that it was read there
/// later, on another device.
struct ReaderPlaceOffer: View {
    let title: String?
    let onGo: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        if let title {
            ReaderJumpBackPill(title: title, detail: "You read there on another device", systemImage: "ipad.and.iphone",
                               onBack: onGo, onDismiss: onDismiss)
        }
    }
}

/// "Your place is now Chapter 51", after "Set my place here".
struct ReaderPlaceNotice: View {
    let text: String?

    var body: some View {
        if let text {
            Label(text, systemImage: "mappin.and.ellipse")
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .readerControlsText()
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .readerGlass(in: Capsule())
                .transition(.opacity)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

/// The line under the scrubber: what is left (for a book, `ReaderPagesLeft`), or while the
/// scrubber is dragged the chapter it would land in. It keeps its room when there is nothing to
/// say, so the scrubber never moves under the finger.
struct ReaderTimeLeftLine: View {
    let timeLeft: String?
    var isScrubbing = false
    /// Where letting go lands, when nothing else on the card says it.
    var landing: String?

    private var text: String? { isScrubbing ? landing : timeLeft }

    var body: some View {
        Text(text ?? " ")
            .font(.caption)
            .foregroundStyle(Theme.quietInk)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityHidden(text == nil)
    }
}

/// Whether the place in this book or comic goes to Book Worms.
struct ReaderSyncIcon: View {
    let isLinked: Bool

    var body: some View {
        Image(systemName: isLinked ? "checkmark.icloud" : "icloud.slash")
            .font(.caption)
            .foregroundStyle(.tertiary)
            .accessibilityLabel(isLinked ? "Syncing to Book Worms" : "Not linked to Book Worms")
    }
}

/// The ribbon in the corner of a bookmarked page, like a real one: pinned to the screen's top
/// corner, above a book's top margin and over a comic's art.
struct ReaderBookmarkRibbon: View {
    /// Pass the reader's own, so the ribbon finds its place again when the phone folds.
    let fold: FoldState
    /// Over a comic's art, a shadow to stand out from it.
    var isOverArt = false

    /// 28pt from the edge, or beside the camera on the folded Duo, whose camera is in that
    /// corner (see DuoFrontCamera).
    private var trailing: CGFloat {
        guard fold == .folded, let camera = DuoFrontCamera.current() else { return 28 }
        return DuoFrontCamera.topTrailingInset(28, bounds: camera.window, camera: camera.corner)
    }

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.accent)
                    .shadow(color: .black.opacity(isOverArt ? 0.4 : 0), radius: 2)
                    .padding(.top, 10)
                    .padding(.trailing, trailing)
                    .accessibilityLabel("Bookmarked page")
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .transition(.opacity)
    }
}

/// DEBUG `-readerChrome 1`: open a reader with its controls showing, for screenshots.
enum ReaderChromeHarness {
    static var startsShown: Bool {
        #if DEBUG
        UserDefaults.standard.string(forKey: "readerChrome") == "1"
        #else
        false
        #endif
    }
}

/// Contents, bookmarks, highlights and saved words, in one sheet with a switch at the top.
struct ReaderContentsSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        case contents = "Contents"
        case bookmarks = "Bookmarks"
        case highlights = "Highlights"
        case words = "Words"
        var id: String { rawValue }
    }

    let model: ReaderModel
    @Binding var isPresented: Bool
    @State private var tab: Tab = .contents
    /// A highlight being saved as a quote, or a saved quote being changed.
    @State private var quoteDraft: QuoteDraft?
    @State private var quoteCard: QuoteCard.Request?
    /// A highlight whose note is being written.
    @State private var noteTarget: Annotation?
    /// The highlight or quote being asked about before it goes.
    @State private var removing: Annotation?
    @State private var deleting: SavedQuote?

    var body: some View {
        NavigationStack {
            Group {
                switch tab {
                case .contents: contents
                case .bookmarks: bookmarks
                case .highlights: highlights
                case .words: words
                }
            }
            .themedForm()
            // The questions a highlight and a quote ask on the book's page.
            .asksFirst("Remove this highlight?", about: $removing, confirm: "Remove",
                       message: "It goes from all your devices.") { model.remove([$0]) }
            .asksFirst("Delete this quote?", about: $deleting, confirm: "Delete") { model.delete($0) }
            .navigationTitle(model.title)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                Picker("Show", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .themedBar()
            }
            .sheetCloseToolbarItem(.trailing)
            .task { await model.loadQuotes() }
            .sheet(item: $quoteDraft) { draft in
                if let api = model.quoteAPI {
                    QuoteEditorSheet(api: api, draft: draft) { _ in Task { await model.loadQuotes() } }
                }
            }
            .sheet(item: $quoteCard) { request in
                if let api = model.quoteAPI {
                    QuoteCardSheet(api: api, request: request)
                }
            }
            .sheet(item: $noteTarget) { mark in
                MarkNoteSheet(excerpt: mark.excerpt, colour: mark.colour.flatMap(HighlightColour.init) ?? .yellow, note: mark.note) { note in
                    model.saveNote(note, for: mark.id)
                }
            }
        }
        .sheetClose("Done") { isPresented = false }
        .presentationDetents([.medium, .large])
    }

    private var contents: some View {
        let progress = model.contentsProgress()
        let items = model.tableOfContents
        return ScrollViewReader { proxy in
            List(Array(items.enumerated()), id: \.element.id) { index, item in
                Button {
                    isPresented = false
                    model.go(to: item)
                } label: {
                    contentsRow(item, fraction: progress.fractions[safe: index] ?? 0, isCurrent: progress.current == index)
                }
                .id(item.id)
                .themedRows(edgeToEdge: true)
            }
            .themedList()
            .onAppear {
                if let current = progress.current, items.indices.contains(current) {
                    proxy.scrollTo(items[current].id, anchor: .center)
                }
            }
        }
    }

    private func contentsRow(_ item: ReaderTOCItem, fraction: Double, isCurrent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.title)
                    .font(isCurrent ? .body.weight(.semibold) : .body)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if isCurrent {
                    ReaderHereLabel()
                }
            }
            if fraction > 0 {
                AuroraProgressBar(fraction: fraction, height: 2)
                    .opacity(fraction >= 1 ? 0.45 : 1)
            }
        }
        .themedInk()
        .padding(.leading, CGFloat(item.depth) * 16)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isCurrent ? "You're here" : fraction >= 1 ? "Read" : fraction > 0 ? "\(Int(fraction * 100)) percent read" : "")
    }

    @ViewBuilder
    private var bookmarks: some View {
        let marks = model.bookmarks
        if marks.isEmpty {
            ReaderNoBookmarks()
        } else {
            List {
                ForEach(marks) { mark in
                    Button {
                        isPresented = false
                        model.go(to: mark)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(mark.chapterTitle ?? "Bookmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer()
                                Text(mark.createdAt, format: .dateTime.month(.abbreviated).day())
                                    .font(.caption)
                                    .foregroundStyle(Theme.quietInk)
                            }
                            if !mark.excerpt.isEmpty {
                                Text(mark.excerpt)
                                    .font(.callout)
                                    .foregroundStyle(Theme.quietInk)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .themedInk()
                        .padding(.vertical, 2)
                    }
                    .themedRows(edgeToEdge: true)
                    .removesFromList { model.remove([mark]) }
                }
            }
            .themedList()
        }
    }
}

extension ReaderContentsSheet {
    /// Highlights (the reader's own, kept with their account and seen only by them) with their
    /// saved quotes from this book above them (shown on the book's page and their profile).
    @ViewBuilder
    var highlights: some View {
        let marks = model.highlights
        let quotes = model.quotes
        if marks.isEmpty, quotes.isEmpty {
            ContentUnavailableView(
                "No highlights or quotes yet",
                systemImage: "highlighter",
                description: Text("Hold a word on the page and drag to select a passage, then tap Highlight or Save Quote.")
            )
            .themedInk()
        } else {
            List {
                if !quotes.isEmpty {
                    Section("Saved quotes") {
                        ForEach(quotes) { quote in
                            Button {
                                isPresented = false
                                model.go(to: quote)
                            } label: {
                                SavedQuoteRow(quote: quote)
                            }
                            .themedRows(edgeToEdge: true)
                            // The same choices, in the same order, as the quote's ⋯ on the book's page.
                            .removesFromList("Delete", asks: true) { deleting = quote } menu: {
                                ShareLink(item: QuoteCopy.withLink(QuoteText.quote(quote.body, title: model.title, author: model.author), bookId: quote.bookId)) {
                                    Label("Share", systemImage: "square.and.arrow.up")
                                }
                                Button("Share as picture", systemImage: "photo") {
                                    quoteCard = QuoteCard.Request(body: quote.body, title: model.title, author: model.author, bookId: quote.bookId)
                                }
                                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = quote.body }
                                Button("Edit", systemImage: "pencil") { quoteDraft = model.makeQuoteDraft(editing: quote) }
                            }
                        }
                    }
                }
                if !marks.isEmpty {
                    // Under a heading only when the quotes above need telling apart.
                    if quotes.isEmpty {
                        highlightRows(marks)
                    } else {
                        Section("Highlights") { highlightRows(marks) }
                    }
                }
            }
            .themedList()
        }
    }

    private func highlightRows(_ marks: [Annotation]) -> some View {
        ForEach(marks) { mark in
            Button {
                isPresented = false
                model.go(to: mark)
            } label: {
                HighlightRow(mark: mark)
            }
            .themedRows(edgeToEdge: true)
            // As the highlight's ⋯ on the book's page, with what only the reader can do.
            .removesFromList("Remove", asks: true) { removing = mark } menu: {
                Button(mark.note?.isEmpty == false ? "Edit note" : "Add a note", systemImage: "note.text") { noteTarget = mark }
                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = mark.excerpt }
                if model.canSaveQuotes {
                    Button("Save quote", systemImage: "quote.opening") { quoteDraft = model.makeQuoteDraft(for: mark) }
                }
                ShareLink(item: QuoteCopy.withLink(model.quote(mark), bookId: model.auroraBookId)) { Label("Share", systemImage: "square.and.arrow.up") }
                if model.quoteAPI != nil {
                    Button("Share as picture", systemImage: "photo") {
                        quoteCard = QuoteCard.Request(body: mark.excerpt, title: model.title, author: model.author, bookId: model.auroraBookId)
                    }
                }
            }
            // The note is also one swipe away, for readers who never press and hold.
            .swipeActions(edge: .leading) {
                Button {
                    noteTarget = mark
                } label: {
                    Label("Note", systemImage: "note.text")
                }
                .tint(Theme.accent)
            }
        }
    }

    @ViewBuilder
    var words: some View {
        let saved = model.savedWords
        if saved.isEmpty {
            ContentUnavailableView(
                "No saved words yet",
                systemImage: "character.book.closed",
                description: Text("Press and hold a word on the page, then tap Look Up to save it.")
            )
            .themedInk()
        } else {
            List {
                ForEach(saved) { word in
                    Button {
                        isPresented = false
                        model.go(to: word)
                    } label: {
                        SavedWordRow(word: word)
                    }
                    .themedRows(edgeToEdge: true)
                    .removesFromList { model.remove([word]) }
                }
            }
            .themedList()
        }
    }
}

/// "You're here", beside the chapter or the bookmarked page on screen.
struct ReaderHereLabel: View {
    var body: some View {
        Text("You're here")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.accent)
    }
}

/// The Bookmarks list of a book or comic with none.
struct ReaderNoBookmarks: View {
    var body: some View {
        ContentUnavailableView(
            "No bookmarks yet",
            systemImage: "bookmark",
            description: Text("Tap the bookmark button while reading to save a page.")
        )
        .themedInk()
    }
}

extension View {
    /// How a row in a reader's lists goes away, the same in all of them: swipe it left, or hold it
    /// for a menu that ends in the same word. `asks` for what can't be made again with a tap (a
    /// highlight, a quote): `action` then asks first, so the row stays until the answer.
    func removesFromList<Items: View>(_ word: String = "Remove", asks: Bool = false, action: @escaping () -> Void,
                                      @ViewBuilder menu items: @escaping () -> Items = { EmptyView() }) -> some View {
        swipeActions(edge: .trailing) {
            Button(word, systemImage: "trash", role: asks ? nil : .destructive, action: action)
                .tint(.red)
        }
        .contextMenu {
            items()
            Button(word, systemImage: "trash", role: .destructive, action: action)
        }
    }
}

/// One saved quote in the reader's list: the passage, the reader's note, and where it's from.
struct SavedQuoteRow: View {
    let quote: SavedQuote

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "quote.opening")
                .font(.caption)
                .foregroundStyle(Theme.accent)
                .frame(width: 14)
                .padding(.top, 3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(quote.body)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .lineLimit(5)
                    .multilineTextAlignment(.leading)
                if let note = quote.note, !note.isEmpty {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Theme.quietInk)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                HStack {
                    Text(QuoteCopy.placeText(percent: quote.percent, label: quote.placeLabel) ?? "Quote")
                        .lineLimit(1)
                    Spacer()
                    if quote.isPrivate { Text("Only me") }
                }
                .font(.caption)
                .foregroundStyle(Theme.quietInk)
            }
        }
        .themedInk()
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Saved quote: \(quote.body)")
    }
}

/// The reader's Save Quote and share card sheets, and the notice when quotes can't be saved from this book.
struct ReaderQuoteSheets: ViewModifier {
    @Bindable var model: ReaderModel
    @Environment(ShelfModel.self) private var shelf: ShelfModel?

    func body(content: Content) -> some View {
        content
            .sheet(item: $model.quoteDraft) { draft in
                if let api = model.quoteAPI {
                    QuoteEditorSheet(api: api, draft: draft) { _ in Task { await model.loadQuotes() } }
                }
            }
            .sheet(item: $model.quoteCard) { request in
                if let api = model.quoteAPI {
                    QuoteCardSheet(api: api, request: withCover(request))
                }
            }
            .sheet(item: $model.noteTarget) { mark in
                MarkNoteSheet(excerpt: mark.excerpt, colour: mark.colour.flatMap(HighlightColour.init) ?? .yellow, note: mark.note) { note in
                    model.saveNote(note, for: mark.id)
                }
            }
            .alert(
                "Quotes need your library",
                isPresented: Binding(get: { model.quoteNotice != nil }, set: { if !$0 { model.quoteNotice = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.quoteNotice ?? "")
            }
    }

    /// The card shows the cover the reader chose for this copy, when the book is in their library.
    private func withCover(_ request: QuoteCard.Request) -> QuoteCard.Request {
        var filled = request
        if filled.coverUrl == nil, let entryId = model.shelfEntryId {
            filled.coverUrl = shelf?.entry(id: entryId)?.coverUrl
        }
        return filled
    }
}

/// One highlight in a list: its colour, the passage, and where it's from.
struct HighlightRow: View {
    let mark: Annotation

    private var colour: HighlightColour {
        mark.colour.flatMap(HighlightColour.init) ?? .yellow
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(uiColor: colour.swatch))
                .frame(width: 4)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(mark.excerpt)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .lineLimit(5)
                    .multilineTextAlignment(.leading)
                if let note = mark.note, !note.isEmpty {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Theme.quietInk)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                HStack {
                    Text(mark.chapterTitle ?? "Highlight")
                        .lineLimit(1)
                    Spacer()
                    Text(mark.createdAt, format: .dateTime.month(.abbreviated).day())
                }
                .font(.caption)
                .foregroundStyle(Theme.quietInk)
            }
        }
        .themedInk()
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            mark.note.flatMap { $0.isEmpty ? nil : $0 }.map { "\(colour.label) highlight: \(mark.excerpt). Your note: \($0)" }
                ?? "\(colour.label) highlight: \(mark.excerpt)"
        )
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

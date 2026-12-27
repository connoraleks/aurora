import SwiftUI
import os

/// How the iPhone Duo is held when its hinge is part-way open, so screens can lay out around
/// the crease instead of across it.
/// - `book`: the crease runs top to bottom (held sideways, like an open book). Two columns,
///   with the gap between them on the crease.
/// - `laptop`: the crease runs side to side (held upright and propped open). Content on the
///   top half, controls on the bottom half.
/// - `flat`: closed, fully open, or a device without a hinge. Nothing changes.
///
/// From the hinge APIs in iOS 27.1 (`onHingeChange` and the `.division` reserved region). Older
/// systems are always `flat`. In DEBUG, `-foldPosture book|laptop|flat` forces one, with the
/// crease across the middle of the window, for devices and simulators that can't fold.
enum FoldPosture: Equatable {
    case flat
    case book(crease: CGRect)
    case laptop(crease: CGRect)

    /// The crease in the window's coordinates (global), when part-way open.
    var crease: CGRect? {
        switch self {
        case .flat: nil
        case .book(let c), .laptop(let c): c
        }
    }

    var isBook: Bool { if case .book = self { true } else { false } }
    var isLaptop: Bool { if case .laptop = self { true } else { false } }

    /// The posture for a crease rect: taller than wide is a book's spine.
    static func from(crease: CGRect?) -> FoldPosture {
        guard let crease, !crease.isNull else { return .flat }
        return crease.height > crease.width ? .book(crease: crease) : .laptop(crease: crease)
    }

    #if DEBUG
    /// `-foldPosture book|laptop`: a 24pt crease across the middle of a window this size.
    static func forced(in size: CGSize) -> FoldPosture? {
        switch UserDefaults.standard.string(forKey: "foldPosture") {
        case "book": .book(crease: CGRect(x: size.width / 2 - 12, y: 0, width: 24, height: size.height))
        case "laptop": .laptop(crease: CGRect(x: 0, y: size.height / 2 - 12, width: size.width, height: 24))
        case "flat": .flat
        default: nil
        }
    }
    #endif
}

private struct FoldPostureKey: EnvironmentKey {
    static let defaultValue = FoldPosture.flat
}

private struct CreaseSidesKey: EnvironmentKey {
    static let defaultValue = SideStatusColumn.Sides()
}

extension EnvironmentValues {
    /// Sides of the current pane that meet the crease (see `CreaseSplit`). A `PageRow` fades
    /// its last few points there, as it does beside the Duo's status column, instead of
    /// cutting the item at the fold.
    var creaseSides: SideStatusColumn.Sides {
        get { self[CreaseSidesKey.self] }
        set { self[CreaseSidesKey.self] = newValue }
    }

    /// See `FoldPosture`. Set once at the root with `tracksFoldPosture()`.
    var foldPosture: FoldPosture {
        get { self[FoldPostureKey.self] }
        set { self[FoldPostureKey.self] = newValue }
    }
}

extension View {
    /// Reads the hinge and puts the posture in the environment for everything below.
    func tracksFoldPosture() -> some View { modifier(TracksFoldPosture()) }
}

private struct TracksFoldPosture: ViewModifier {
    @State private var posture = FoldPosture.flat

    func body(content: Content) -> some View {
        content
            .environment(\.foldPosture, posture)
            .background {
                if #available(iOS 27.1, *) {
                    HingeReader(posture: $posture)
                } else {
                    #if DEBUG
                    GeometryReader { proxy in
                        Color.clear.onAppear { posture = FoldPosture.forced(in: proxy.size) ?? .flat }
                    }
                    .ignoresSafeArea()
                    #endif
                }
            }
    }
}

@available(iOS 27.1, *)
private struct HingeReader: View {
    @Binding var posture: FoldPosture
    @State private var partlyOpen = false
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "aurora", category: "fold")

    var body: some View {
        GeometryReader { proxy in
            let crease = proxy.reservedRegions(kind: .division).first(where: \.isActive)?.frame
            let found = resolve(crease: crease, size: proxy.size)
            Color.clear
                .onChange(of: found, initial: true) { _, new in
                    if new != posture {
                        Self.log.debug("posture \(String(describing: new), privacy: .public) open=\(partlyOpen) crease=\(String(describing: crease), privacy: .public)")
                        posture = new
                    }
                }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onHingeChange { _, new in
            partlyOpen = new.hinge?.status == .partiallyOpen
        }
    }

    private func resolve(crease: CGRect?, size: CGSize) -> FoldPosture {
        #if DEBUG
        if let forced = FoldPosture.forced(in: size) { return forced }
        #endif
        return partlyOpen ? FoldPosture.from(crease: crease) : .flat
    }
}

/// Two panes either side of the crease: side by side for a book, one above the other for a
/// laptop. Each pane ends at the crease; nothing is drawn on it.
struct CreaseSplit<First: View, Second: View>: View {
    let crease: CGRect
    @ViewBuilder var first: First
    @ViewBuilder var second: Second

    var body: some View {
        GeometryReader { geo in
            let frame = geo.frame(in: .global)
            if crease.height > crease.width {
                HStack(spacing: 0) {
                    first.frame(width: max(0, crease.minX - frame.minX))
                    Color.clear.frame(width: crease.width)
                    second.frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    first.frame(height: max(0, crease.minY - frame.minY))
                    Color.clear.frame(height: crease.height)
                    second.frame(maxHeight: .infinity)
                }
            }
        }
    }
}

// MARK: - Laying a page out around the crease

/// Where a two-column page's gutter goes when the Duo is half open like a book: the first
/// column ends a little before the crease and the second starts a little after it, so no card
/// runs across the fold. Nil when flat, or when the crease isn't well inside `frame` (a page
/// too narrow to split, or one that sits wholly in one pane).
struct CreaseGutter: Equatable {
    /// The first column's width, from the frame's leading edge to just before the crease.
    var leadingWidth: CGFloat
    /// From the first column to the second: the crease plus a margin either side.
    var spacing: CGFloat

    /// Space kept clear between a column and the crease.
    static let margin: CGFloat = 12

    init?(_ posture: FoldPosture, in frame: CGRect, minimumColumn: CGFloat = 200) {
        guard case .book(let crease) = posture, frame.width > 0,
              crease.minX - Self.margin - frame.minX >= minimumColumn,
              frame.maxX - (crease.maxX + Self.margin) >= minimumColumn else { return nil }
        leadingWidth = crease.minX - Self.margin - frame.minX
        spacing = crease.width + Self.margin * 2
    }

    /// The part of a measured frame the gutter depends on: x and width, rounded to whole
    /// points, with y and height dropped. Stored in state, so scrolling and sub-point
    /// rounding don't rewrite it and re-lay out the page.
    static func across(_ frame: CGRect) -> CGRect {
        CGRect(x: frame.minX.rounded(), y: 0, width: frame.width.rounded(), height: 0)
    }
}

/// Two columns either side of the crease, at exactly the width offered: the first at
/// `leadingWidth`, the second filling the rest after `spacing`. Unlike an HStack it never
/// reports more than the offered width, even when the second column's content is wider, so
/// the view's position (which the gutter is computed from) can't depend on its content.
struct CreaseColumnsLayout: Layout {
    let leadingWidth: CGFloat
    let spacing: CGFloat

    func trailingWidth(in width: CGFloat) -> CGFloat { max(0, width - leadingWidth - spacing) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? (leadingWidth + spacing + (subviews.dropFirst().first?.sizeThatFits(.unspecified).width ?? 0))
        let widths = [leadingWidth, trailingWidth(in: width)]
        let height = zip(subviews, widths)
            .map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
            .max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = [leadingWidth, trailingWidth(in: bounds.width)]
        let xs = [bounds.minX, bounds.minX + leadingWidth + spacing]
        for (index, subview) in subviews.prefix(2).enumerated() {
            subview.place(at: CGPoint(x: xs[index], y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: widths[index], height: nil))
        }
    }
}

/// The two columns of a wide page (a book page, Friends, Clubs, a profile). Flat, either a
/// fixed-width first column beside a flexible one (`.side`) or the two one above the other
/// (`.stacked`), as the page had them. Half open like a book, the gutter sits on the crease
/// (`CreaseGutter`), and rows that scroll sideways fade at the fold (`creaseSides`).
struct PageColumns<Leading: View, Trailing: View>: View {
    enum Flat: Equatable {
        case side(leadingWidth: CGFloat, spacing: CGFloat)
        case stacked(spacing: CGFloat)
    }

    var flat: Flat = .side(leadingWidth: 360, spacing: 24)
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(\.foldPosture) private var posture
    @State private var frame: CGRect = .zero

    var body: some View {
        Group {
            if let gutter = CreaseGutter(posture, in: frame) {
                // Always exactly the width offered, whatever the columns hold. An HStack grew
                // when the second column's content was wider than its share; the page then
                // re-centred, which moved this view, which moved the gutter, and so on: a
                // layout loop that froze the app when it was folded (see `CreaseColumnsLayout`).
                let layout = CreaseColumnsLayout(leadingWidth: gutter.leadingWidth, spacing: gutter.spacing)
                layout {
                    column(leading, width: gutter.leadingWidth, crease: .init(trailing: true))
                    // Its share exactly, from the gutter: anything wider runs on to the right.
                    column(trailing, width: layout.trailingWidth(in: frame.width), crease: .init(leading: true))
                }
            } else {
                switch flat {
                case .side(let width, let spacing):
                    HStack(alignment: .top, spacing: spacing) {
                        leading.frame(width: width).keepsOwnHeight()
                        trailing.frame(maxWidth: .infinity).keepsOwnHeight()
                    }
                case .stacked(let spacing):
                    VStack(alignment: .leading, spacing: spacing) {
                        leading
                        trailing
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        // Only where it sits across the window: scrolling (its y) changes nothing here.
        .onGeometryChange(for: CGRect.self, of: { CreaseGutter.across($0.frame(in: .global)) }) { frame = $0 }
    }

    private func column(_ content: some View, width: CGFloat?, crease: SideStatusColumn.Sides) -> some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(width: width, alignment: .topLeading)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .topLeading)
            .environment(\.creaseSides, crease)
    }
}

/// See `View.readableColumn`: a capped column, centred when flat, and kept to one pane (the
/// wider) when the Duo is half open like a book, instead of centred across the fold.
private struct ReadableColumn: ViewModifier {
    let width: CGFloat
    var splits = false
    @Environment(\.foldPosture) private var posture
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        // Content that splits itself at the crease (`PageColumns`) takes both panes.
        let pane = splits ? nil : Self.pane(posture, in: frame)
        let width = splits && posture.isBook ? .infinity : width
        return content
            .frame(maxWidth: min(width, pane?.width ?? .infinity))
            .environment(\.creaseSides, pane?.sides ?? .init())
            .frame(maxWidth: .infinity, alignment: pane?.alignment ?? .center)
            .onGeometryChange(for: CGRect.self, of: { CreaseGutter.across($0.frame(in: .global)) }) { frame = $0 }
    }

    /// The wider of the two panes inside `frame`, when the crease runs through it.
    static func pane(_ posture: FoldPosture, in frame: CGRect) -> (width: CGFloat, alignment: Alignment, sides: SideStatusColumn.Sides)? {
        guard case .book(let crease) = posture, frame.width > 0,
              crease.minX > frame.minX, crease.maxX < frame.maxX else { return nil }
        let left = crease.minX - frame.minX, right = frame.maxX - crease.maxX
        return left >= right
            ? (left, .leading, .init(trailing: true))
            : (right, .trailing, .init(leading: true))
    }
}

extension View {
    /// For a column beside another in an HStack. The stack offers both the height of the taller
    /// one, and anything that can grow takes it, from the cards below too (a Spacer in a row made
    /// with `AnyLayout` can grow downward as well as sideways): opening a long summary on the
    /// right stretched the card on the left.
    func keepsOwnHeight() -> some View { fixedSize(horizontal: false, vertical: true) }

    /// Caps the content at a readable width and centers it in a wider window. Phones are
    /// narrower than the cap, so nothing changes there. On a Duo half open like a book the
    /// column keeps to one side of the crease (the wider pane) instead.
    func readableColumn(_ width: CGFloat = WideLayout.readableWidth) -> some View {
        modifier(ReadableColumn(width: width))
    }

    /// `readableColumn` for a page that splits itself either side of the crease
    /// (`PageColumns`): capped and centred when flat, both panes when half open like a book.
    func readableColumn(_ width: CGFloat = WideLayout.readableWidth, splitsAtCrease: Bool) -> some View {
        modifier(ReadableColumn(width: width, splits: splitsAtCrease))
    }
}

/// See `View.beforeCrease`: when the Duo is half open like a book and the crease runs through
/// this view, it stops `margin` points short of the crease, in the left pane.
private struct BeforeCrease: ViewModifier {
    let margin: CGFloat
    @Environment(\.foldPosture) private var posture
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        let width = Self.width(posture, in: frame, margin: margin)
        content
            .frame(maxWidth: width ?? .infinity, alignment: .leading)
            .environment(\.creaseSides, width == nil ? .init() : .init(trailing: true))
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGRect.self, of: { CreaseGutter.across($0.frame(in: .global)) }) { frame = $0 }
    }

    static func width(_ posture: FoldPosture, in frame: CGRect, margin: CGFloat) -> CGFloat? {
        guard case .book(let crease) = posture, frame.width > 0,
              crease.minX > frame.minX, crease.maxX < frame.maxX else { return nil }
        return max(0, crease.minX - margin - frame.minX)
    }
}

extension View {
    /// Keeps a full-width control (a segmented switch, a row of pills) in the left pane when
    /// the Duo is half open like a book, instead of running across the crease. A side-scrolling
    /// row fades at its end there (`creaseSides`). Flat, nothing changes.
    func beforeCrease(margin: CGFloat = CreaseGutter.margin) -> some View {
        modifier(BeforeCrease(margin: margin))
    }
}

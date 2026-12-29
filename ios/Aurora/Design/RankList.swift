import SwiftUI
import UIKit

/// Books in order, moved by hand. The numbers stay where they are and the books slide between
/// them. A row lifts right away by its handle, and after a short hold anywhere else, so a quick
/// swipe still scrolls the page. VoiceOver moves a row by its handle: swipe up or down on it.
/// The website's is src/components/ui/rank-list.tsx.
struct RankList<Row: View>: View {
    let ids: [UUID]
    /// What the empty place after the last one says; nil when there's nothing left to put there.
    let next: String?
    /// Names a row for VoiceOver: "Move Dune".
    let title: (UUID) -> String
    /// To another place; 0 is first.
    let onMove: (UUID, Int) -> Void
    let onLeaveOut: (UUID) -> Void
    /// The cover and the words, which can be a link.
    @ViewBuilder let row: (UUID) -> Row

    private struct Held {
        let id: UUID
        let from: Int
        var at: Int
        let byHandle: Bool
        let start: CGFloat
    }

    @State private var held: Held?
    /// How far the held row is from where it was, with the page's own scrolling in it.
    @State private var moved: CGFloat = 0
    @State private var rowHeight: CGFloat = 0
    @State private var edge = EdgeScroll()

    var body: some View {
        let places = ids.count + (next == nil ? 0 : 1)
        RankLayout {
            ForEach(0 ..< places, id: \.self) { i in
                Text("\(i + 1)")
                    .font(Theme.display(22))
                    .foregroundStyle(i == 0 ? Theme.accent : Theme.inkFaint)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .accessibilityHidden(true)
                    .layoutValue(key: RankPlace.self, value: RankPlace.Value(index: i, isNumber: true))
            }
            if let next {
                Text(next)
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .multilineTextAlignment(.center)
                    .padding(8)
                    // As tall as a row, so the page keeps still when the first book lands here.
                    .frame(maxWidth: .infinity, minHeight: 88, maxHeight: .infinity)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    .accessibilityHidden(true)
                    .layoutValue(key: RankPlace.self, value: RankPlace.Value(index: ids.count, isNumber: false))
            }
            ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                card(id, i)
                    .offset(y: held?.id == id ? moved : 0)
                    .zIndex(held?.id == id ? 1 : 0)
                    .layoutValue(key: RankPlace.self, value: RankPlace.Value(index: place(of: i), isNumber: false))
            }
        }
        .onChange(of: ids) {
            // The list changed under the finger (the page loaded again).
            if held != nil { letGo() }
        }
        .onDisappear { edge.end() }
    }

    /// Where a row stands while one is held: the others close up behind it and make room for it.
    /// The held one keeps its own place and is moved by the finger from there.
    private func place(of i: Int) -> Int {
        guard let held, i != held.from else { return i }
        if i > held.from, i <= held.at { return i - 1 }
        if i < held.from, i >= held.at { return i + 1 }
        return i
    }

    private func card(_ id: UUID, _ i: Int) -> some View {
        let lifted = held?.id == id
        return HStack(spacing: 0) {
            row(id).frame(maxWidth: .infinity, alignment: .leading)
            Button { onLeaveOut(id) } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.inkMuted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Leave out \(title(id))")
            Image(systemName: "line.3.horizontal")
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.inkMuted)
                .frame(width: 44)
                .frame(minHeight: 44, maxHeight: .infinity)
                .contentShape(Rectangle())
                .modifier(Lifts(after: 0) { follow($0, id, byHandle: true) })
                .accessibilityElement()
                .accessibilityLabel("Move \(title(id))")
                .accessibilityValue("Place \(i + 1) of \(ids.count)")
                .accessibilityAdjustableAction { direction in
                    let to = direction == .increment ? i - 1 : i + 1
                    if ids.indices.contains(to) { onMove(id, to) }
                }
        }
        .padding(.leading, 8)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(lifted ? Theme.surfaceRaised : Theme.surfaceSunken))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(lifted ? Theme.lineStrong : Theme.line))
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { rowHeight = $0 }
        .shadow(color: .black.opacity(lifted ? 0.35 : 0), radius: 14, y: 8)
        .scaleEffect(lifted ? 1.02 : 1)
        .modifier(Lifts(after: 0.22) { follow($0, id, byHandle: false) })
    }

    // MARK: The hand

    private func follow(_ hand: Hand, _ id: UUID, byHandle: Bool) {
        switch hand {
        case .lifts(let point, let window):
            guard held == nil, let from = ids.firstIndex(of: id) else { return }
            edge.begin(at: point, in: window) { keepUp() }
            moved = 0
            Haptics.pickUp()
            Motion.run { held = Held(id: id, from: from, at: from, byHandle: byHandle, start: point.y) }
        case .moves(let y):
            guard held?.id == id, held?.byHandle == byHandle else { return }
            edge.finger = y
            keepUp()
        case .drops:
            guard let held, held.id == id, held.byHandle == byHandle else { return }
            Haptics.tap()
            Motion.run {
                if held.at != held.from { onMove(id, held.at) }
                letGo()
            }
        case .stops:
            guard held?.id == id, held?.byHandle == byHandle else { return }
            Motion.run { letGo() }
        }
    }

    /// The row goes where the finger is, and the others make room.
    private func keepUp() {
        guard let held, rowHeight > 0 else { return }
        let step = rowHeight + RankLayout.gap
        let first = -CGFloat(held.from) * step, last = CGFloat(ids.count - 1 - held.from) * step
        // A little past either end, and no farther.
        moved = min(last + 12, max(first - 12, edge.finger - held.start + edge.scrolled))
        let at = min(ids.count - 1, max(0, held.from + Int((moved / step).rounded())))
        guard at != held.at else { return }
        Haptics.select()
        Motion.run { self.held?.at = at }
    }

    private func letGo() {
        edge.end()
        held = nil
        moved = 0
    }
}

// MARK: - Places

/// Which place a view of the list stands in, and whether it's the number or what stands beside it.
private struct RankPlace: LayoutValueKey {
    struct Value {
        var index = 0
        var isNumber = false
    }

    static let defaultValue = Value()
}

/// Numbers down the side and a row beside each, all as tall as the tallest, so a row fits any place.
private struct RankLayout: Layout {
    static let gap: CGFloat = 8

    private func measures(_ width: CGFloat, _ subviews: Subviews) -> (gutter: CGFloat, height: CGFloat, places: Int) {
        var number: CGFloat = 22, height: CGFloat = 0, places = 0
        for view in subviews where view[RankPlace.self].isNumber {
            number = max(number, view.sizeThatFits(.unspecified).width)
        }
        let gutter = number + 10
        for view in subviews {
            places = max(places, view[RankPlace.self].index + 1)
            guard !view[RankPlace.self].isNumber else { continue }
            height = max(height, view.sizeThatFits(ProposedViewSize(width: max(0, width - gutter), height: nil)).height)
        }
        return (gutter, height, places)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
        let (_, height, places) = measures(width, subviews)
        return CGSize(width: width, height: places == 0 ? 0 : CGFloat(places) * (height + Self.gap) - Self.gap)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (gutter, height, _) = measures(bounds.width, subviews)
        for view in subviews {
            let place = view[RankPlace.self]
            let top = bounds.minY + CGFloat(place.index) * (height + Self.gap)
            if place.isNumber {
                view.place(at: CGPoint(x: bounds.minX + (gutter - 10) / 2, y: top + height / 2), anchor: .center, proposal: .unspecified)
            } else {
                view.place(at: CGPoint(x: bounds.minX + gutter, y: top), anchor: .topLeading,
                           proposal: ProposedViewSize(width: max(0, bounds.width - gutter), height: height))
            }
        }
    }
}

// MARK: - Lifting

/// What a finger does with a row. Heights are the window's.
private enum Hand {
    case lifts(CGPoint, UIWindow?)
    case moves(CGFloat)
    case drops
    /// Taken away: a call came in, the page went.
    case stops
}

/// A press that lifts what it's on after `after` seconds and then follows the finger; moving
/// sooner scrolls the page. A SwiftUI drag on a whole row kept the page from scrolling (see
/// SidewaysSwipe), so it's UIKit's own press. Before iOS 18 only the handle lifts.
private struct Lifts: ViewModifier {
    let after: TimeInterval
    let hand: (Hand) -> Void
    @State private var down = false

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(PressAndMove(after: after, hand: hand))
        } else if after == 0 {
            content.highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { value in
                        if !down {
                            down = true
                            hand(.lifts(value.startLocation, nil))
                        }
                        hand(.moves(value.location.y))
                    }
                    .onEnded { _ in
                        down = false
                        hand(.drops)
                    }
            )
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct PressAndMove: UIGestureRecognizerRepresentable {
    let after: TimeInterval
    let hand: (Hand) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = after
        press.allowableMovement = 8
        return press
    }

    func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
        let point = press.location(in: nil)
        switch press.state {
        case .began: hand(.lifts(point, press.view?.window))
        case .changed: hand(.moves(point.y))
        case .ended: hand(.drops)
        case .cancelled, .failed: hand(.stops)
        default: break
        }
    }
}

/// Scrolls the page while a held row is near its top or bottom, so a long list can be crossed in
/// one go.
@MainActor
private final class EdgeScroll: NSObject {
    /// The finger's height in the window.
    var finger: CGFloat = 0
    /// How far the page has gone since the row was lifted.
    private(set) var scrolled: CGFloat = 0
    private weak var page: UIScrollView?
    private var clock: CADisplayLink?
    private var onScroll: () -> Void = {}

    /// This close to an edge of what shows of the page.
    private static let reach: CGFloat = 90
    /// At the very edge, in points a second.
    private static let speed: CGFloat = 700

    func begin(at point: CGPoint, in window: UIWindow?, onScroll: @escaping () -> Void) {
        end()
        finger = point.y
        scrolled = 0
        var view = window?.hitTest(point, with: nil)
        while let here = view, !(here is UIScrollView) { view = here.superview }
        guard let found = view as? UIScrollView else { return }
        page = found
        self.onScroll = onScroll
        let clock = CADisplayLink(target: self, selector: #selector(tick))
        clock.add(to: .main, forMode: .common)
        self.clock = clock
    }

    func end() {
        clock?.invalidate()
        clock = nil
        page = nil
        onScroll = {}
    }

    @objc private func tick(_ clock: CADisplayLink) {
        guard let page else { return end() }
        let inset = page.adjustedContentInset
        let shown = page.convert(page.bounds, to: nil).inset(by: inset)
        let pull = finger < shown.minY + Self.reach ? (finger - shown.minY - Self.reach) / Self.reach
            : finger > shown.maxY - Self.reach ? (finger - shown.maxY + Self.reach) / Self.reach : 0
        guard pull != 0 else { return }
        let top = -inset.top, bottom = max(top, page.contentSize.height + inset.bottom - page.bounds.height)
        let from = page.contentOffset.y
        let to = min(bottom, max(top, from + min(1, max(-1, pull)) * Self.speed * CGFloat(clock.targetTimestamp - clock.timestamp)))
        guard abs(to - from) > 0.1 else { return }
        page.contentOffset.y = to
        scrolled += to - from
        onScroll()
    }
}

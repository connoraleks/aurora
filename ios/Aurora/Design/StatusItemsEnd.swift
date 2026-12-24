import SwiftUI

/// Where the status items (clock, battery, signal) end in the iPhone Duo's side column.
///
/// Folded and unfolded sideways the status bar is a column down the right edge, and a Live
/// Activity or Now Playing pill at its top pushes the clock and battery about 100pt down.
/// iOS moves its own toolbar buttons out of the way; a button the app draws there has to move
/// itself, or it ends up under the battery where it can't be seen or tapped (the reader's
/// close button did, Connor, 2026-12-23). From iOS 27.1 the column's status items are an
/// occlusion region, which grows and shrinks with the pill.
struct StatusItemsEnd: Equatable {
    /// The window this was read in: folding or turning the phone makes it out of date.
    var size: CGSize
    /// From the top of the window.
    var bottom: CGFloat

    /// The end of the status items, if it was read in a window of this size.
    func bottom(in size: CGSize) -> CGFloat? {
        abs(size.width - self.size.width) < 1 && abs(size.height - self.size.height) < 1 ? bottom : nil
    }

    /// Finds the status items among the window's occluded areas. nil when they aren't in a
    /// side column or aren't showing: with the status bar hidden only the camera is left
    /// (ending 82pt down folded), and upright and unfolded they run along the top (82pt too).
    static func find(in regions: [CGRect], size: CGSize) -> StatusItemsEnd? {
        let column = regions.filter { region in
            region.maxX >= size.width - 2 && region.width <= 160 && region.minY < 120
        }
        guard let bottom = column.map(\.maxY).max(), bottom >= 100, bottom < size.height * 0.75 else { return nil }
        return StatusItemsEnd(size: size, bottom: bottom.rounded(.up))
    }
}

extension View {
    /// Keeps `end` at the end of the side column's status items. While they're hidden it keeps
    /// the last value, so controls don't jump as they fade in and out with the status bar.
    /// Put it on a full-screen view. Does nothing before iOS 27.1 or where there's no column.
    func tracksStatusItems(_ end: Binding<StatusItemsEnd?>) -> some View {
        modifier(TracksStatusItems(end: end))
    }
}

private struct TracksStatusItems: ViewModifier {
    @Binding var end: StatusItemsEnd?

    /// Whether the status items now end higher than remembered for this window.
    private func isRise(_ new: StatusItemsEnd) -> Bool {
        guard let last = end?.bottom(in: new.size) else { return false }
        return new.bottom < last
    }

    func body(content: Content) -> some View {
        content.background {
            if #available(iOS 27.1, *) {
                GeometryReader { proxy in
                    let regions = proxy.reservedRegions(kind: .occlusion).filter(\.isActive).map(\.frame)
                    let found = StatusItemsEnd.find(in: regions, size: proxy.size)
                    Color.clear
                        .onChange(of: found, initial: true) { _, new in
                            if let new, new != end, !isRise(new) { end = new }
                        }
                        // As the status bar hides or shows, iOS reports the column without the
                        // pill for a moment. Only a rise that lasts is the pill going away.
                        .task(id: found) {
                            guard let found, isRise(found) else { return }
                            try? await Task.sleep(for: .milliseconds(250))
                            if !Task.isCancelled { end = found }
                        }
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

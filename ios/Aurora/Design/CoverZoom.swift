import SwiftUI

/// A tapped cover grows into its book's page, and the page goes back into the cover when you
/// leave it: iOS's own zoom (iOS 18 and later; before that the page slides in as it always
/// did). The website glides the clicked cover to the book page's cover (cover-morph.tsx).
///
/// How the pieces meet:
/// - a tab's stack is a scope (`popsToRoot` adds it): one namespace and a note of the cover
///   last pressed for each book. A sheet opened over the tab would inherit it, so `sheetClose`
///   takes it away: pages in a sheet's stack open as before.
/// - a link whose label shows the book's cover says `.zoomsFromCover(of:)` in place of
///   `.buttonStyle(.plain)`. A card that opens the page from a tap says `.opensBookPage`.
/// - `BookCoverView` inside such a link is where the page grows from, by itself. Anything
///   else that stands for the book there (a spine) says `.coverZoomSource()`.
/// - the book page says `.growsFromCover(of:)` where the stack's destinations are declared.
///
/// The same book is often on a screen twice (two genres of a bookcase, a shelf and Up next),
/// so every link is a place of its own and the page grows from the one that was pressed. A
/// page opened any other way (a notification, a menu) has no cover to grow from and slides in.
struct CoverZoomID: Hashable {
    let book: UUID
    /// The link that was pressed: no two share one.
    let site: Namespace.ID
}

/// The cover last pressed for each book on one stack.
@MainActor final class CoverZoomTaps {
    private var pressed: [UUID: CoverZoomID] = [:]

    nonisolated init() {}

    func press(_ id: CoverZoomID) { pressed[id.book] = id }
    func last(_ book: UUID) -> CoverZoomID? { pressed[book] }
    /// The page that opens takes the note with it, so a later page of the same book, opened
    /// some other way, doesn't grow from a cover nobody pressed.
    func take(_ book: UUID) -> CoverZoomID? { pressed.removeValue(forKey: book) }
}

/// One stack's zoom: handed down to its first screen and to every page it opens.
struct CoverZoom {
    /// Off, every page slides in as before (the one switch, should the zoom misbehave).
    static let isOn = true

    let namespace: Namespace.ID
    let taps: CoverZoomTaps
}

extension EnvironmentValues {
    @Entry var coverZoom: CoverZoom?
    /// Inside a link that zooms: the place its cover is the source of.
    @Entry var coverZoomSource: CoverZoomID?
}

extension View {
    /// On a navigation stack: pages of books opened on it grow from the cover that was tapped.
    func coverZoomScope() -> some View { modifier(CoverZoomScope()) }

    /// On a link to a book's page whose label shows the book's cover, in place of
    /// `.buttonStyle(.plain)`: the page grows from that cover.
    func zoomsFromCover(of bookId: UUID) -> some View { modifier(CoverZoomLink(bookId: bookId)) }

    /// On a card that opens a book's page from a tap of its own, in place of `.onTapGesture`:
    /// the page grows from the card's cover.
    func opensBookPage(of bookId: UUID, perform open: @escaping () -> Void) -> some View {
        modifier(CoverZoomTap(bookId: bookId, open: open))
    }

    /// On what stands for the book inside such a link when it isn't a `BookCoverView` (which
    /// says this itself): a spine on a shelf.
    func coverZoomSource() -> some View { modifier(CoverZoomSourceMark()) }

    /// On a book's page, where the stack's destinations are declared: it grows from the cover
    /// that was tapped to open it, and goes back into it.
    func growsFromCover(of bookId: UUID) -> some View { modifier(CoverZoomPage(bookId: bookId)) }
}

private struct CoverZoomScope: ViewModifier {
    @Namespace private var namespace
    @State private var taps = CoverZoomTaps()

    func body(content: Content) -> some View {
        content.environment(\.coverZoom, CoverZoom.isOn ? CoverZoom(namespace: namespace, taps: taps) : nil)
    }
}

private struct CoverZoomLink: ViewModifier {
    let bookId: UUID
    @Environment(\.coverZoom) private var zoom
    @Namespace private var site

    func body(content: Content) -> some View {
        let id = CoverZoomID(book: bookId, site: site)
        content
            .buttonStyle(CoverZoomPress { zoom?.taps.press(id) })
            .environment(\.coverZoomSource, zoom == nil ? nil : id)
    }
}

/// `.plain`, and notes which cover was pressed before the link opens the page.
private struct CoverZoomPress: PrimitiveButtonStyle {
    let press: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) {
            press()
            configuration.trigger()
        } label: {
            configuration.label
        }
        .buttonStyle(.plain)
    }
}

private struct CoverZoomTap: ViewModifier {
    let bookId: UUID
    let open: () -> Void
    @Environment(\.coverZoom) private var zoom
    @Namespace private var site

    func body(content: Content) -> some View {
        let id = CoverZoomID(book: bookId, site: site)
        content
            .environment(\.coverZoomSource, zoom == nil ? nil : id)
            .onTapGesture {
                zoom?.taps.press(id)
                open()
            }
    }
}

private struct CoverZoomSourceMark: ViewModifier {
    @Environment(\.coverZoom) private var zoom
    @Environment(\.coverZoomSource) private var id

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let zoom, let id {
            content.matchedTransitionSource(id: id, in: zoom.namespace)
        } else {
            content
        }
    }
}

struct CoverZoomPage: ViewModifier {
    let bookId: UUID
    @Environment(\.coverZoom) private var zoom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The cover this page came out of, settled when it first shows, so it goes back into the
    /// same one whatever is pressed while it's open.
    @State private var source: CoverZoomID?
    @State private var settled = false

    func body(content: Content) -> some View {
        // Before it has shown, the note itself: the answer `onAppear` is about to keep.
        let from = settled ? source : CoverZoomPage.source(zoom, bookId: bookId, reduceMotion: reduceMotion, take: false)
        Group {
            if #available(iOS 18.0, *), let zoom, let from {
                content.navigationTransition(.zoom(sourceID: from, in: zoom.namespace))
            } else {
                content
            }
        }
        .onAppear {
            guard !settled else { return }
            source = CoverZoomPage.source(zoom, bookId: bookId, reduceMotion: reduceMotion, take: true)
            settled = true
        }
    }

    /// With Reduce Motion the page doesn't zoom: it comes in the way the system then shows
    /// any page.
    @MainActor static func source(_ zoom: CoverZoom?, bookId: UUID, reduceMotion: Bool, take: Bool) -> CoverZoomID? {
        guard let zoom, !reduceMotion else { return nil }
        return take ? zoom.taps.take(bookId) : zoom.taps.last(bookId)
    }
}

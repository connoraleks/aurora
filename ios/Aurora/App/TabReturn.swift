import SwiftUI

/// Which tab the reader was on when a link in the app took them to another one (Home's "See all
/// 3 clubs", a tag on a book's page, "Add a book" in the Library), so the tab it led to can offer
/// an arrow back to it. Canceling the search goes back too (SearchView). Only while that tab
/// shows: leaving it, however it's left, is the end of it.
struct TabReturn: Equatable {
    private(set) var origin: MainTabView.Tab?
    private var destination: MainTabView.Tab?

    /// A link moved the reader from one tab to another. One that stays on the tab leaves the way
    /// back as it was.
    mutating func followed(from: MainTabView.Tab, to: MainTabView.Tab) {
        guard from != to else { return }
        origin = from
        destination = to
    }

    /// `tab` shows now.
    mutating func showing(_ tab: MainTabView.Tab) {
        if tab != destination { self = TabReturn() }
    }
}

/// The way back a tab's first screen draws (TabRootToolbar).
struct TabBack {
    /// The tab's name, for VoiceOver: "Back to Home".
    let title: String
    let go: () -> Void
}

extension EnvironmentValues {
    /// Set by MainTabView while a link from another tab is what brought this one up.
    @Entry var tabBack: TabBack?
}

/// The arrow back to the tab the reader came from, where a pushed page has its Back.
struct TabBackButton: View {
    let back: TabBack

    var body: some View {
        Button(action: back.go) {
            Image(systemName: "chevron.backward").foregroundStyle(Theme.ink).toolbarGlyph()
        }
        .accessibilityLabel("Back to \(back.title)")
    }
}

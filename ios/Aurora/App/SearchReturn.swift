/// Which tab the reader was on when something in the app opened Search for them ("Add a book"
/// in the Library), so canceling the search takes them back there. Opened from its own tab,
/// Search has nowhere to go back to.
struct SearchReturn: Equatable {
    private(set) var tab: MainTabView.Tab?

    /// Something on `tab` is opening Search.
    mutating func opened(from tab: MainTabView.Tab) {
        if tab != .search { self.tab = tab }
    }

    /// `tab` shows now. Leaving Search, however it's left, is the end of it.
    mutating func showing(_ tab: MainTabView.Tab) {
        if tab != .search { self.tab = nil }
    }
}

/// The way back SearchView is given.
struct SearchBack {
    /// The tab's name, for VoiceOver: "Back to Library".
    let title: String
    let go: () -> Void
}

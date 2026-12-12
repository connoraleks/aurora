#if DEBUG
import Supabase
import SwiftUI

/// Debug-only screens for checking sheet layouts on the simulator without signing in.
/// Launch with `-layoutHarness <mode>`; it opens the account sheet and then the profile
/// by itself, so `xcrun simctl io booted screenshot` can capture the result.
///   current: the profile as its own sheet over the account sheet (what PR 82 shipped)
///   push:    the profile pushed inside the account sheet (the fix)
///   tab:     the profile pushed in a plain navigation stack (Friends tab baseline)
enum LayoutHarness {
    static var mode: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-layoutHarness"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static let api = AuroraAPI(client: SupabaseClient(supabaseURL: URL(string: "https://example.invalid")!, supabaseKey: "harness"))

    static let page = PersonPage(
        person: .init(id: UUID(), username: "connoraleks", displayName: "Connor Aleks", avatarUrl: nil,
                      bio: "Reading my way through Dungeon Crawler Carl.", favoriteGenres: ["Fantasy", "Sci-fi"]),
        isMe: true, canSeeShelf: true, acceptsFriendRequests: true, friendship: nil,
        sharedClubs: [], shelf: [], collections: [],
        goal: (year: 2026, books: 30, finished: 12),
        summary: ReaderSummary(booksThisYear: 12, booksAllTime: 140, streak: 5, daysThisWeek: 4)
    )
}

struct LayoutHarnessView: View {
    let mode: String
    @State private var showsAccount = false

    var body: some View {
        if mode == "tab" {
            NavigationStack {
                List { NavigationLink("Profile") { PersonView(api: LayoutHarness.api, username: "connoraleks", preview: LayoutHarness.page) } }
            }
        } else {
            Color.black.ignoresSafeArea()
                .task {
                    try? await Task.sleep(for: .milliseconds(600))
                    showsAccount = true
                }
                .sheet(isPresented: $showsAccount) { HarnessAccountSheet(mode: mode) }
        }
    }
}

private struct HarnessAccountSheet: View {
    let mode: String
    @State private var showsProfile = false
    @State private var detent: PresentationDetent = .medium

    var body: some View {
        NavigationStack {
            List {
                Button("Connor Aleks · View profile") { showsProfile = true }
                Text("Settings")
                Text("Sign out")
            }
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") {} } }
            .navigationDestination(isPresented: mode == "push" ? $showsProfile : .constant(false)) {
                PersonView(api: LayoutHarness.api, username: "connoraleks", preview: LayoutHarness.page)
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .onChange(of: showsProfile) { _, open in if open { detent = .large } }
        .task {
            try? await Task.sleep(for: .milliseconds(1200))
            showsProfile = true
        }
        .sheet(isPresented: mode == "current" ? $showsProfile : .constant(false)) {
            NavigationStack {
                PersonView(api: LayoutHarness.api, username: "connoraleks", preview: LayoutHarness.page) { showsProfile = false }
            }
        }
    }
}
#endif

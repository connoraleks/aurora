import SwiftUI

/// A reader's trophies, pushed on any stack: yours with no reader, else those of somebody whose
/// library you can see. The website's /people/<name>/trophies.
struct TrophiesRoute: Hashable, Codable {
    /// Whose, as their books in numbers are named.
    typealias Reader = NumbersRoute.Reader

    var reader: Reader? = nil
    /// The one to show big at the top: the trophy tapped in Activity.
    var opensOn: String? = nil
}

/// All of a reader's trophies, behind the number on their profile and behind a trophy in
/// Activity. It opens for everybody who can see their library, also when they took the
/// Achievements card off their page: that only tidies the page.
struct TrophiesView: View {
    let api: AuroraAPI
    let route: TrophiesRoute
    @State private var entries: [AchievementBoardEntry]?
    @State private var failed = false
    @State private var selected: AchievementBoardEntry?

    private var isMe: Bool { route.reader == nil }

    var body: some View {
        ScrollView {
            Group {
                if let entries {
                    content(entries, AchievementBoardEntry.shown(entries, isMe: isMe))
                } else if failed {
                    TryAgainView(message: "Couldn't load \(isMe ? "your" : "these") trophies.") { await load() }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else {
                    LoadingPanels(heights: [220, 320])
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableColumn()
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle(route.reader.map { "\(Words.possessive($0.firstName)) trophies" } ?? "Your trophies")
        .navigationBarTitleDisplayMode(.inline)
        .usageScreen("Trophies")
        .refreshable { await load() }
        .task { await load() }
        .achievementDetails($selected, api: api, entries: entries ?? [], isMe: isMe) { await load() }
    }

    @ViewBuilder
    private func content(_ entries: [AchievementBoardEntry], _ shown: [AchievementBoardEntry]) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if let first = shown.first(where: { $0.key == route.opensOn }) {
                AchievementDetails(api: api, entry: first, isMe: isMe, pinnedKeys: entries.pinnedKeys, stampSize: 88) { await load() }
                    .glassPanel()
            }
            VStack(alignment: .leading, spacing: 16) {
                if entries.isEmpty {
                    // Their library was closed to you since the page before this one was drawn.
                    EmptyNote("These trophies aren't shared with you.")
                } else if shown.isEmpty {
                    EmptyNote("\(route.reader?.firstName ?? "This reader") hasn't earned any yet.")
                } else {
                    Text("\(entries.filter(\.earned).count) earned").font(.footnote).foregroundStyle(Theme.inkFaint)
                    AchievementList(entries: shown, isMe: isMe) { selected = $0 }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
        }
    }

    private func load() async {
        do {
            let reader: UUID
            if let id = route.reader?.id { reader = id } else { reader = try await api.currentUserId() }
            let fresh = try await api.achievementBoard(userId: reader)
            guard !Task.isCancelled else { return }
            Motion.run { entries = fresh }
            failed = false
        } catch {
            if !Task.isCancelled { failed = entries == nil }
        }
    }
}

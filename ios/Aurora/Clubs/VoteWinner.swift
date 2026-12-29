import SwiftUI

/// The Winner step while it's news: the book, and the way on to it. It waits in Up next until an
/// admin starts it from here, since the club may still be reading another. Under it, how the vote
/// went. The website's is src/app/(app)/clubs/[clubId]/vote/winner.tsx.
struct VoteWinner: View {
    let api: AuroraAPI
    let detail: RoundDetail
    let chosen: Nomination
    let club: AuroraAPI.ClubDetail
    /// Everyone's place in the book being read, as far as you may see it.
    let progress: [MemberProgress]
    let me: UUID?
    let steps: AnyView
    /// Something changed that the page has to load again.
    let onChange: () async -> Void
    @Environment(ShelfModel.self) private var shelf
    @State private var logging: ShelfEntry?
    @State private var error: String?

    private var place: ClubBook? { club.books.first { $0.bookId == chosen.bookId } }
    private var ballots: Int { detail.results.first?.ballots ?? 0 }
    private var done: Int { progress.filter { $0.status == "finished" }.count }
    private var count: String { ClubBooks.finishedCount(done, of: club.members.count) }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            steps
            heading
            if let place {
                if place.status == "current" {
                    reading(place)
                } else if club.myRole.isAdmin {
                    StartClubBook(api: api, book: place, current: club.current?.book.title, onStarted: onChange) {
                        if let current = club.current { stillReading(current) }
                    }
                } else {
                    waiting
                }
            }
            if ballots > 0 {
                RowDivider()
                VStack(alignment: .leading, spacing: 14) {
                    Text("How the vote went").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                        .accessibilityAddTraits(.isHeader)
                    RoundResults(detail: detail, named: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .sheet(item: $logging) { entry in
            LogProgressSheet(api: api, entry: entry, via: .club) {
                await shelf.refresh()
                await onChange()
            }
        }
        .errorAlert($error)
    }

    private var heading: some View {
        let today = FinishDateSheet.localDay.string(from: .now)
        let started = place?.status == "current" ? ClubBooks.startedLine(startedAt: place?.startedAt, finishBy: place?.finishBy, today: today) : ""
        // Where it is has a place of its own under this.
        let picked = "\(detail.round.title). \(BookVote.winnerLine(ballots: ballots, nominations: detail.nominations.count, place: nil))"
        return VStack(spacing: 20) {
            VStack(spacing: 4) {
                Text(BookVote.winnerTitle(chosen.book.title, ballots: ballots, place: place?.status))
                    .font(Theme.display(26)).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(started.isEmpty ? picked : started).font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            BookPageLink(bookId: chosen.bookId, fromCover: true) {
                BookCoverView(title: chosen.book.title, author: chosen.book.authors.first, url: chosen.book.coverURL, width: 140)
            }
            .bookMenu(bookId: chosen.bookId, title: chosen.book.title, author: chosen.book.authors.first, coverURL: chosen.book.coverURL)
            .accessibilityLabel(chosen.book.title)
            .background { Ellipse().fill(Theme.accent.opacity(0.35)).blur(radius: 34).padding(-14).accessibilityHidden(true) }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: The club is reading it

    private func reading(_ book: ClubBook) -> some View {
        let isReading = shelf.entry(bookId: book.bookId) != nil || progress.contains { $0.userId == me && $0.status != "want_to_read" }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { readingButtons(book, isReading: isReading, wide: false) }
            VStack(spacing: 10) { readingButtons(book, isReading: isReading, wide: true) }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func readingButtons(_ book: ClubBook, isReading: Bool, wide: Bool) -> some View {
        Button(isReading ? "Log progress" : "Start reading") {
            Task {
                await perform($error) { logging = try await shelf.takeUp(book.bookId, api: api) }
                await onChange()
            }
        }
        .buttonStyle(wide ? .pillWide : .pill)
        NavigationLink("Discussion", value: ClubRoute.discussion(clubId: club.id, clubBookId: book.id))
            .buttonStyle(wide ? .pillSecondaryWide : .pillSecondary)
    }

    // MARK: It waits

    private func stillReading(_ current: ClubBook) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                BookCoverLink(bookId: current.bookId, book: current.book, width: 38)
                NavigationLink(value: ClubRoute.books(club.id)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("You're still reading \(current.book.title)").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(count).font(.footnote).foregroundStyle(Theme.inkMuted)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows where everyone is")
            }
            FinishedPieces(done: done, members: club.members.count)
        }
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("It's up next").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(ClubBooks.startsWhen(club.current?.book.title, count: count)).font(.footnote).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if club.current != nil { FinishedPieces(done: done, members: club.members.count) }
            NavigationLink("Get a copy", value: BookRoute(bookId: chosen.bookId)).buttonStyle(.smallPill)
        }
        .sunkenPanel()
    }
}

/// A piece for each member, lit for each who has finished. The words beside it say the same, and
/// stand alone in a big club.
private struct FinishedPieces: View {
    let done: Int
    let members: Int

    var body: some View {
        if members <= 24 {
            HStack(spacing: 5) {
                ForEach(0 ..< members, id: \.self) { i in
                    Capsule().fill(i < done ? Theme.success : Theme.ink.opacity(0.1)).frame(height: 6)
                }
            }
            .accessibilityHidden(true)
        }
    }
}

extension ShelfModel {
    /// "Log progress" or "Start reading" on a club's book: your copy to log, or nil once it's on
    /// your shelf for the first time.
    func takeUp(_ bookId: UUID, api: AuroraAPI) async throws -> ShelfEntry? {
        if let mine = entry(bookId: bookId) { return mine }
        // It may be there already, before your library has loaded.
        await refresh()
        if let mine = entry(bookId: bookId) { return mine }
        _ = try await api.shelve(bookId: bookId, via: .club)
        await refresh()
        return nil
    }
}

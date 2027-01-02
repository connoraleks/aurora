import SwiftUI

// The top of a club's page (its name and the book it's reading) and its room, a card further down
// (Domain/ClubRoom.swift has what they show). The website draws the same cards
// (src/components/club-room.tsx, .room-shelf in globals.css).

/// The club's page in its own color, or for a club without one your app's look. Either way the
/// book it's reading glows at the top and the ones it finished along the bottom, as a profile
/// glows with its Top 8.
private struct ClubPage: ViewModifier {
    let theme: PageTheme?
    let books: [SpaceBook]
    /// The covers the page glows with in your app's look; `pageThemed` loads its own.
    @State private var art: [UIImage] = []

    func body(content: Content) -> some View {
        if let theme {
            content.pageThemed(ProfileSpace(theme: theme, topBooks: books))
        } else {
            let glow = GlowBook.list(books)
            content
                .ambientBackground(cover: art.first, shelf: Array(art.dropFirst()))
                .task(id: glow) {
                    let loaded = await GlowBook.art(glow).images
                    if !Task.isCancelled { Motion.run { art = loaded } }
                }
        }
    }
}

extension View {
    /// Colors a club's page and lights it with its books. Goes right on its scroll view: the page
    /// starts over when the color arrives, and what loads it must not.
    func clubPage(_ theme: PageTheme?, books: [SpaceBook]) -> some View { modifier(ClubPage(theme: theme, books: books)) }
}

/// How large everything on the room's shelves is, from the width of the card: all of it fits on
/// one board on the narrowest phone, and stops growing at a size that suits a hand.
struct RoomSizes: Equatable {
    let width: CGFloat

    private func size(_ most: CGFloat, _ share: CGFloat) -> CGFloat { min(most, (width * share).rounded(.down)) }

    /// The book the club finished last.
    var lit: CGFloat { size(112, 0.275) }
    var side: CGFloat { size(72, 0.175) }
    /// Where a book would stand.
    var empty: CGFloat { size(88, 0.215) }
    var keepsake: CGFloat { size(52, 0.129) }
    var seal: CGFloat { size(54, 0.139) }
    var frame: CGFloat { size(52, 0.134) }
    var gap: CGFloat { size(12, 0.024) }
    /// What stands at the ends keeps clear of the card's edge.
    var edge: CGFloat { size(16, 0.01) }
}

/// A lit shelf from one edge of its card to the other, with whatever stands on it.
struct RoomShelf<Content: View>: View {
    let style: ShelfLook.Style
    let sizes: RoomSizes
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: sizes.gap) { content }
                .padding(.horizontal, sizes.edge)
                .frame(maxWidth: .infinity)
            if let material = style.material { ShelfBoard(material: material, height: 14) }
        }
        .background { RoomLight().padding(.top, -40).padding(.bottom, -8) }
        // Past the card's padding, to its edges.
        .padding(.horizontal, -ClubRoomCard.padding)
    }
}

/// The lamp over a shelf: candle-warm at night, daylight on Paper.
private struct RoomLight: View {
    @Environment(\.colorScheme) private var scheme
    private static let lamp = Color(UIColor.hex(0xFFE8BE))
    private static let day = Color(UIColor.hex(0xFFF6E0))

    var body: some View {
        let dark = scheme == .dark
        let light = dark ? Self.lamp : Self.day
        EllipticalGradient(stops: [
            .init(color: light.opacity(dark ? 0.4 : 0.95), location: 0),
            .init(color: light.opacity(dark ? 0.13 : 0.4), location: 0.55),
            .init(color: light.opacity(0), location: 1),
        ])
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The club's emblem, name and motto over its page.
struct ClubHeading: View {
    let club: AuroraAPI.ClubDetail

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ClubEmblemView(look: club.look, clubName: club.name, size: 68)
                .shadow(color: .black.opacity(0.3), radius: 6, y: 4)
            VStack(alignment: .leading, spacing: 6) {
                Text(club.name).font(Theme.display(28)).foregroundStyle(Theme.ink).lineLimit(3).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                ClubMottoView(look: club.look)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The first card of the page: the book the club is reading, everyone's place in it, and what to
/// do about it. Under it the vote's winner, while it waits to be started.
struct ClubBookCard: View {
    static let padding: CGFloat = 18

    let api: AuroraAPI
    let club: AuroraAPI.ClubDetail
    let finished: [ClubBook]
    let progress: [MemberProgress]
    /// Unread comments and replies per club book.
    let unread: [UUID: Int]
    let me: UUID?
    /// The current book is on your shelf, so you log it rather than start it.
    let isReading: Bool
    /// The vote's winner, while it waits in Up next.
    let waiting: (book: ClubBook, nominations: Int)?
    let onStarted: () async -> Void
    let onChoose: () -> Void
    let onDate: (ClubBook) -> Void
    let onRead: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.pageTheme) private var pageTheme
    @State private var width: CGFloat = 342

    private var isAdmin: Bool { club.myRole.isAdmin }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        VStack(alignment: .leading, spacing: 16) {
            if let current = club.current { thisWeek(current) } else { noBook }
            if let waiting {
                WaitingWinnerRow(
                    api: api, clubId: club.id, book: waiting.book, nominations: waiting.nominations,
                    isAdmin: isAdmin, current: club.current?.book.title, onStarted: onStarted
                )
                .boxed()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Self.padding)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .background { GlassFill(shape: shape) }
        .clipShape(shape)
        .overlay { shape.stroke((pageTheme?.tint ?? Theme.accent).opacity(0.45), lineWidth: 1).allowsHitTesting(false) }
        .onCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("This week's book")
    }

    /// With room to spare everything stands beside the cover; on a phone everyone's place gets the
    /// card's whole width under it.
    @ViewBuilder private func thisWeek(_ current: ClubBook) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 12) {
                cover(current, width: 84)
                title(current)
                places(current)
            }
        } else if width >= 520 {
            HStack(alignment: .top, spacing: 20) {
                cover(current, width: 112)
                VStack(alignment: .leading, spacing: 10) {
                    title(current)
                    places(current)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 14) {
                    cover(current, width: 84)
                    title(current)
                }
                places(current)
            }
        }
    }

    /// The name beside it leads to the same page: VoiceOver stops there.
    private func cover(_ current: ClubBook, width: CGFloat) -> some View {
        let book = SpaceBook(current.book)
        return BookPageLink(bookId: book.id, fromCover: true) {
            BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: width, lit: true)
        }
        .bookMenu(bookId: book.id, title: book.title, author: book.authors.first, coverURL: book.coverURL)
        .accessibilityHidden(true)
    }

    private func title(_ current: ClubBook) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeaderRow {
                BookTitleLink(bookId: current.bookId, title: current.book.title, size: 24)
            } trailing: {
                if width >= 520 { ClubFinishByLine(book: current, canEdit: isAdmin) { onDate(current) } }
            }
            if !current.book.authors.isEmpty {
                Text(current.book.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.inkMuted)
                    .lineLimit(2).padding(.top, -6)
            }
            if width < 520 { ClubFinishByLine(book: current, canEdit: isAdmin) { onDate(current) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func places(_ current: ClubBook) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let race = progress
                .filter { $0.status != "want_to_read" || $0.progressPercent > 0 }
                // The line shows where everyone is, not how the week went (that's on the Books page).
                .map { RaceRow(userId: $0.userId, progressPercent: $0.progressPercent, status: $0.status, weekAgoPercent: $0.progressPercent) }
            if !race.isEmpty { RaceLineView(rows: race, club: club, me: me, filled: true) }
            SectionHeaderRow(alignment: .center) {
                booksLink(ClubHub.standing(
                    progress.map { ClubHub.Standing(userId: $0.userId, percent: $0.progressPercent) },
                    me: me,
                    nameOf: { club.name(of: $0) }
                ))
                .accessibilityHint("Shows where everyone is")
            } trailing: {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { buttons(current) }
                    VStack(alignment: .leading, spacing: 8) { buttons(current) }
                }
            }
        }
    }

    @ViewBuilder private func buttons(_ current: ClubBook) -> some View {
        NavigationLink(value: ClubRoute.discussion(clubId: club.id, clubBookId: current.id)) { DiscussionLabel(unread: unread[current.id]) }
            .buttonStyle(.smallPill(selected: true))
            .accessibilityLabel(unread[current.id].map { "Discussion, \($0) new" } ?? "Discussion")
        Button(isReading ? "Log progress" : "Start reading", action: onRead)
            .buttonStyle(.smallPill)
    }

    private var noBook: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No book picked yet").font(Theme.display(20)).foregroundStyle(Theme.ink)
            Text(isAdmin ? "Choose the club's next read, or put a few up next." : "An admin will pick the next read.")
                .font(.footnote).foregroundStyle(Theme.inkMuted)
            SectionHeaderRow(alignment: .center) {
                booksLink(ClubHub.books(upNext: club.upNext.first?.book.title, finished: finished.count))
            } trailing: {
                if isAdmin { Button("Choose a book", action: onChoose).buttonStyle(.smallPill(selected: true)) }
            }
        }
    }

    /// A line to the club's Books page: a full 44 pt row with a chevron, so it reads as something
    /// to tap. New comments on a finished book light it; the current book's show on Discussion.
    private func booksLink(_ line: String) -> some View {
        let new = finished.reduce(0) { $0 + (unread[$1.id] ?? 0) }
        return NavigationLink(value: ClubRoute.books(club.id)) {
            HStack(spacing: 6) {
                Text(line).font(.footnote).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.leading)
                if new > 0 { CountBadge(count: new, word: "new").fixedSize() }
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The club's room: its shelf with the books it read together, its seals and members' portraits,
/// and what to do with the room.
struct ClubRoomCard: View {
    static let padding = ClubBookCard.padding

    let club: AuroraAPI.ClubDetail
    let look: RoomLook
    let quests: [QuestRow]
    /// Latest first.
    let finished: [ClubBook]
    let onAddPast: () -> Void
    let onDecorate: () -> Void
    let onCard: () -> Void

    @State private var width: CGFloat = 400

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text(RoomWords.room).font(Theme.display(22)).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                books
                portraits
                if let about = club.description, !about.isEmpty {
                    Text(about).font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Self.padding)
            ProfileActionRow(actions: actions)
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .background { GlassFill(shape: shape) }
        .clipShape(shape)
        .overlay { shape.stroke(Theme.line, lineWidth: 1).allowsHitTesting(false) }
        .onCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(Words.possessive(club.name)) room")
    }

    private var actions: [ProfileAction] {
        let card = ProfileAction(RoomWords.card, symbol: "person.text.rectangle", run: onCard)
        guard club.myRole.isAdmin else { return [card] }
        return [
            ProfileAction(ClubPastBooks.title, symbol: "text.badge.plus", run: onAddPast),
            ProfileAction(RoomWords.decorate, symbol: "paintbrush", spoken: "Decorate the club room", run: onDecorate),
            card,
        ]
    }

    // MARK: The top shelf

    private var books: some View {
        let sizes = RoomSizes(width: width)
        let favorite = finished.first { $0.isFavorite == true }?.bookId
        let shelf = ClubRoom.shelf(current: club.current.map { SpaceBook($0.book) }, finished: finished.map { SpaceBook($0.book) }, favorite: favorite)
        return VStack(alignment: .leading, spacing: 10) {
            RoomShelf(style: look.shelf, sizes: sizes) {
                keepsake(0, sizes)
                if let last = shelf.last { book(last, width: sizes.lit, starred: last.id == favorite) }
                ForEach(shelf.others) { book($0, width: sizes.side, starred: $0.id == favorite) }
                if shelf.last == nil, shelf.others.isEmpty { emptyPlace(sizes) }
                keepsake(1, sizes)
            }
            if let last = finished.first(where: { $0.bookId == shelf.last?.id }) {
                NavigationLink(value: ClubRoute.discussion(clubId: club.id, clubBookId: last.id)) {
                    (Text("\(RoomWords.finished) ").foregroundStyle(Theme.inkMuted) + Text(last.book.title).fontWeight(.semibold).foregroundStyle(Theme.ink))
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -10)
                .accessibilityHint("Opens the discussion")
            } else {
                Text(RoomWords.firstBook).font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func book(_ book: SpaceBook, width: CGFloat, starred: Bool) -> some View {
        BookPageLink(bookId: book.id, fromCover: true) {
            BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: width, lit: true)
        }
        .bookMenu(bookId: book.id, title: book.title, author: book.authors.first, coverURL: book.coverURL)
        .overlay(alignment: .topTrailing) { if starred { favoriteStar } }
    }

    /// A gold star pinned to the club's favorite.
    private var favoriteStar: some View {
        Image(systemName: "star.fill")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(AchievementStamp.ink)
            .frame(width: 24, height: 24)
            .background(AchievementStamp.goldFrame, in: Circle())
            .shadow(color: .black.opacity(0.4), radius: 2.5, y: 2)
            .offset(x: 8, y: -8)
            .allowsHitTesting(false)
            .accessibilityLabel(ClubPastBooks.favorite)
    }

    @ViewBuilder private func keepsake(_ end: Int, _ sizes: RoomSizes) -> some View {
        // An empty end still takes its room, so the books stay in the middle.
        if look.keepsakes.indices.contains(end) {
            KeepsakeView(keepsake: look.keepsakes[end]).frame(width: sizes.keepsake, height: sizes.keepsake * 1.5)
                .shadow(color: .black.opacity(0.35), radius: 3, y: 3)
        } else {
            Color.clear.frame(width: sizes.keepsake, height: 1).accessibilityHidden(true)
        }
    }

    /// Where the club's first finished book will stand.
    private func emptyPlace(_ sizes: RoomSizes) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(Theme.inkFaint, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .frame(width: sizes.empty, height: sizes.empty * 1.5)
            .padding(.bottom, 4)
            .accessibilityHidden(true)
    }

    // MARK: The second shelf

    private var portraits: some View {
        let sizes = RoomSizes(width: width)
        let shown = ClubRoom.portraits(seals: quests.filter(\.completed), members: club.members)
        return RoomShelf(style: look.shelf, sizes: sizes) {
            ForEach(shown.seals) { SealStamp(quest: $0, size: sizes.seal) }
            ForEach(shown.members) { member in
                PersonLink(username: member.profile?.username) {
                    AvatarImage(url: member.profile?.avatarUrl, name: member.name, framed: true)
                        .frame(width: sizes.frame, height: sizes.frame * 1.1)
                }
                .accessibilityLabel(member.name)
            }
            if shown.more > 0 {
                NavigationLink(value: ClubRoute.people(club.id)) {
                    Rectangle().fill(Theme.surfaceRaised)
                        .overlay {
                            Text("+\(Words.formatCount(shown.more))")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                .lineLimit(1).minimumScaleFactor(0.4)
                                .padding(.horizontal, 2)
                        }
                        .pictureFrame()
                        .frame(width: sizes.frame, height: sizes.frame * 1.1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(Words.formatCount(shown.more)) more members")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Seals and members")
    }
}

extension SpaceBook {
    /// A club's book, with the cover it has on every club screen.
    init(_ book: BookSummary) {
        self.init(id: book.id, title: book.title, authors: book.authors, coverUrl: book.coverUrl)
    }
}

/// A quest as the seal it leaves: gold once the club completed it, a faint outline until then.
struct SealStamp: View {
    let quest: QuestRow
    var size: CGFloat = 54

    var body: some View {
        Color.clear.frame(width: size, height: size)
            .overlay { AchievementStamp(symbol: quest.sealSymbol, tone: quest.completed ? .gold : .locked, size: size) }
            .accessibilityElement()
            .accessibilityLabel(quest.completed ? quest.sealLabel : "Not yet: \(quest.title)")
            .accessibilityAddTraits(.isImage)
    }
}

/// The club's card: a picture to share with its emblem, what it has read and covers it has in
/// common. It names nobody and carries no link; an admin can go on to invite someone from here.
struct ClubCardSheet: View {
    let api: AuroraAPI
    let club: AuroraAPI.ClubDetail
    /// Closes this and opens Invite people.
    let onInvite: () -> Void
    /// Night or Paper as picked for the app, whatever the page's own color is.
    @Environment(\.cardScheme) private var appScheme

    var body: some View {
        let request = ShareCard.Request(.clubCard(clubId: club.id, clubName: club.name))
        SharePictureSheet(
            title: RoomWords.card,
            footnote: request.footnote,
            fileName: request.fileName,
            accessibilityLabel: request.accessibilityLabel,
            link: request.link,
            extra: club.myRole.isAdmin ? AnyView(SectionHeaderRow(alignment: .center) {
                Text(RoomWords.invitePrompt).font(.subheadline).foregroundStyle(Theme.inkMuted)
            } trailing: {
                Button(RoomWords.inviteButton, action: onInvite).buttonStyle(.smallPill)
            }) : nil,
            startLook: appScheme == .light ? .paper : .night
        ) { shape, look in
            try await api.shareCard(request, shape: shape, look: look)
        }
    }
}

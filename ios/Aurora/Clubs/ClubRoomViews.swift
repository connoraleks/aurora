import SwiftUI

// The top of a club's page (its covers, name and tabs), the book it's reading, and its shelf
// (Domain/ClubRoom.swift and ClubTabs.swift have what they show). The website draws the same
// (src/components/club-room.tsx and club-tabs.tsx, .room-shelf in globals.css).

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

/// How large everything on a board of the club's shelf is, from its width: three books and both
/// keepsakes fit on the narrowest phone, six on a wide screen, and they stop growing at a size that
/// suits a hand.
struct RoomSizes: Equatable {
    let width: CGFloat
    /// Six books on the board, not three.
    var six = false

    private func size(_ most: CGFloat, _ share: CGFloat, _ shareOfSix: CGFloat) -> CGFloat {
        min(most, (width * (six ? shareOfSix : share)).rounded(.down))
    }

    var book: CGFloat { size(108, 0.21, 0.115) }
    var keepsake: CGFloat { size(52, 0.11, 0.065) }
    var gap: CGFloat { size(16, 0.028, 0.02) }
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

/// The top of a club's page, the same on every tab: its books across it as a profile has its
/// reader's, and its emblem hanging up into them beside its name and motto. The tabs are under it,
/// or on a wide screen inside it, beside the name.
struct ClubHeader: View {
    let club: AuroraAPI.ClubDetail
    let banner: [SpaceBook]
    /// The tabs take the card's lower right corner.
    let holdsTabs: Bool
    let wide: Bool

    static let inset: CGFloat = 18
    @Environment(\.pageTheme) private var pageTheme
    @Environment(\.dynamicTypeSize) private var typeSize

    /// How far down the covers reach. Lower than a profile's: the book has to fit under this.
    private var bannerHeight: CGFloat { wide ? 104 : 88 }
    private var emblem: CGFloat { banner.isEmpty ? 68 : wide ? 96 : 84 }

    /// From the card's bottom up to where the tabs start inside it.
    static func tabsRise(overBanner: Bool) -> CGFloat { ClubTabBar.height + (overBanner ? inset : 26) }

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        let over = !banner.isEmpty
        let row = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: over ? .bottom : .center, spacing: 14))
        row {
            if club.look.emblem != nil {
                ClubEmblemView(look: club.look, clubName: club.name, size: emblem)
                    .shadow(color: .black.opacity(0.35), radius: 7, y: 5)
                    // Up into the covers, without making the card taller.
                    .padding(.top, over ? -emblem * 0.55 : 0)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(club.name).font(Theme.display(28)).foregroundStyle(Theme.ink).lineLimit(3).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                ClubMottoView(look: club.look)
            }
        }
        .frame(maxWidth: .infinity, minHeight: wide ? (over ? 54 : 68) : nil, alignment: .leading)
        .padding(.trailing, holdsTabs ? ClubTabBar.width + 14 : 0)
        // No word on a cover: the name starts where they have faded out.
        .padding(.top, over ? bannerHeight + 6 - Self.inset : 0)
        .padding(Self.inset)
        .background(ThemedHeaderBackground(tint: pageTheme?.tint ?? Theme.accent, banner: banner, bannerHeight: bannerHeight))
        .onCard()
    }
}

/// Reading, Shelf and Members: one capsule that stays at the top while the page scrolls.
struct ClubTabBar: View {
    @Binding var open: ClubTab
    /// What waits for you on Reading, a count on it while you're on another.
    let waits: Int

    static let height: CGFloat = 52
    /// Inside the header of a wide screen.
    static let width: CGFloat = 320
    private static let edge: CGFloat = 4
    @Environment(\.pageTheme) private var pageTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ClubTab.allCases) { tab($0) }
        }
        // The pill slides over; the page under it changes at once.
        .animation(reduceMotion ? nil : Motion.settle, value: open)
        .padding(Self.edge)
        .frame(height: Self.height)
        // Cards pass under it: the page's own color, where it has one, or frosted glass.
        .background {
            if let bar = pageTheme?.wash?.bar { Capsule().fill(bar) } else { Capsule().fill(Theme.frost) }
        }
        .overlay { Capsule().stroke(Theme.line, lineWidth: 1).allowsHitTesting(false) }
        .onCard()
        // Three words in a row: they stop growing, and a long press shows them large.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ClubTabs.tabs)
        .accessibilityAddTraits(.isTabBar)
    }

    private func tab(_ tab: ClubTab) -> some View {
        let isOpen = tab == open
        let count = tab == .reading && !isOpen ? waits : 0
        return Button { open = tab } label: {
            HStack(spacing: 6) {
                Text(tab.label).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                if count > 0 { CountBadge(count: count).layoutPriority(1) }
            }
            .foregroundStyle(isOpen ? AnyShapeStyle(.pagePrimaryInk) : AnyShapeStyle(Theme.inkMuted))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if isOpen { Capsule().fill(.pagePrimary).matchedGeometryEffect(id: "open", in: pill) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count > 0 ? "\(tab.label), \(Words.formatCount(count)) new" : tab.label)
        .accessibilityInputLabels([tab.label])
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Text(tab.label) }
    }
}

/// The first card of Reading: the book the club is reading, everyone's place in it, and what to do
/// about it. Under it the next meeting, and the vote's winner while it waits to be started.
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
    let onRsvp: @MainActor (Meeting, RsvpResponse?) async -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.pageTheme) private var pageTheme
    @State private var width: CGFloat = 342

    private var isAdmin: Bool { club.myRole.isAdmin }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        VStack(alignment: .leading, spacing: 16) {
            if let current = club.current { thisWeek(current) } else { noBook }
            if let next = club.meetings.first {
                NextMeetingRow(clubId: club.id, meeting: next, me: me) { await onRsvp(next, $0) }.boxed()
            }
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

/// The next meeting, under the book it's about. Asks whether you can make it until you said so; a
/// club that runs on a finish date and its comments needn't hear about meetings at all.
private struct NextMeetingRow: View {
    let clubId: UUID
    let meeting: Meeting
    let me: UUID?
    let onRsvp: @MainActor (RsvpResponse?) async -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let mine = meeting.mine(me)
        let time = MeetingTime.text(meeting.start)
        let detail = [meeting.title, meeting.location, meeting.rsvpSummary].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
        let answer = mine.flatMap { RsvpButtons.label($0) }
        VStack(alignment: .leading, spacing: 10) {
            RowDivider()
            NavigationLink(value: ClubRoute.meeting(clubId: clubId, meetingId: meeting.id)) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(time).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(detail).font(.footnote).foregroundStyle(Theme.inkMuted)
                        if let answer, typeSize.isAccessibilitySize { TagBadge(text: answer, accent: mine == "going") }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if let answer, !typeSize.isAccessibilitySize { TagBadge(text: answer, accent: mine == "going").layoutPriority(1) }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(["Next meeting", time, detail, answer].compactMap { $0 }.joined(separator: ", "))
            if mine == nil { RsvpButtons(mine: nil, onChange: onRsvp) }
        }
    }
}

/// The club's shelf: the books it read together, latest first, three to a board on a phone and all
/// six on one where there's room, with a keepsake at each end and a star on its favorite.
struct ClubShelfCard: View {
    static let padding = ClubBookCard.padding

    let club: AuroraAPI.ClubDetail
    let look: RoomLook
    /// Latest first.
    let finished: [ClubBook]
    let onAddPast: () -> Void
    let onDecorate: () -> Void
    let onCard: () -> Void

    @State private var width: CGFloat = 400
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let favorite = finished.first { $0.isFavorite == true }?.bookId
        let books = ClubRoom.shelf(current: club.current.map { SpaceBook($0.book) }, finished: finished.map { SpaceBook($0.book) }, favorite: favorite)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                heading
                boards(books, favorite: favorite)
                    // From one edge of the card to the other.
                    .padding(.horizontal, -Self.padding)
                if books.isEmpty {
                    Text(RoomWords.firstBook).font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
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

    private var heading: some View {
        SectionHeaderRow {
            Text(ClubTabs.readTogether).font(Theme.display(22)).foregroundStyle(Theme.ink)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .accessibilityAddTraits(.isHeader)
        } trailing: {
            if !finished.isEmpty {
                // All of them, each with its discussion.
                NavigationLink(value: ClubRoute.books(club.id)) {
                    MoreLabel(Words.counted(finished.count, "book"), color: Theme.inkMuted)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -12)
                .accessibilityHint("Shows every book the club read")
            }
        }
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

    // MARK: The boards

    private func boards(_ books: [SpaceBook], favorite: UUID?) -> some View {
        let six = width >= 600 && books.count > 3
        let rows = six || books.count <= 3 ? [books] : [Array(books.prefix(3)), Array(books.dropFirst(3))]
        let sizes = RoomSizes(width: width, six: six)
        return VStack(spacing: 20) {
            ForEach(rows.indices, id: \.self) { row in
                VStack(spacing: 8) {
                    VStack(spacing: 0) {
                        HStack(alignment: .bottom, spacing: sizes.gap) {
                            keepsake(0, shown: row == 0, sizes)
                            ForEach(rows[row]) { book($0, width: sizes.book, starred: $0.id == favorite) }
                            if books.isEmpty { emptyPlace(sizes) }
                            keepsake(1, shown: row == rows.count - 1, sizes)
                        }
                        if let material = look.shelf.material { ShelfBoard(material: material, height: 14) }
                    }
                    .background { RoomLight().padding(.top, -40).padding(.bottom, -8) }
                    months(rows[row], sizes)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func book(_ book: SpaceBook, width: CGFloat, starred: Bool) -> some View {
        let when = finished.first { $0.bookId == book.id }?.when.text(long: true)
        return BookPageLink(bookId: book.id, fromCover: true) {
            BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: width, lit: true)
        }
        .bookMenu(bookId: book.id, title: book.title, author: book.authors.first, coverURL: book.coverURL)
        .accessibilityLabel([book.title, when, starred ? ClubPastBooks.favorite : nil].compactMap { $0 }.joined(separator: ", "))
        .overlay(alignment: .topTrailing) { if starred { favoriteStar } }
    }

    /// When the club read each, under it. The covers say it to VoiceOver. Left out at the largest
    /// text sizes, where it's wider than a cover; the Books page has it.
    @ViewBuilder private func months(_ books: [SpaceBook], _ sizes: RoomSizes) -> some View {
        let whens = books.map { book in finished.first { $0.bookId == book.id }?.when.text() }
        if !typeSize.isAccessibilitySize, whens.contains(where: { $0 != nil }) {
            HStack(alignment: .top, spacing: sizes.gap) {
                ForEach(whens.indices, id: \.self) { i in
                    Text(whens[i] ?? " ").font(.caption).foregroundStyle(Theme.inkMuted)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: sizes.book)
                }
            }
            .accessibilityHidden(true)
        }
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
            // The cover it's pinned to says so.
            .accessibilityHidden(true)
    }

    /// An end of a board. With nothing there it still takes its room, so the books of both boards
    /// stand under each other.
    @ViewBuilder private func keepsake(_ end: Int, shown: Bool, _ sizes: RoomSizes) -> some View {
        if shown, look.keepsakes.indices.contains(end) {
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
            .frame(width: sizes.book, height: sizes.book * 1.5)
            .padding(.bottom, 4)
            .accessibilityHidden(true)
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

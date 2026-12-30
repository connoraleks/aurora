import SwiftUI

// The cards of a book's page (BookDetailView), the same for a book in your library and one
// you haven't added: the header, "About this book", "With your people" and
// "More". Matches src/app/(app)/books/[bookId]/sections.tsx and more-list.tsx.

/// How the page is arranged at a given width: one column on a phone, two columns of cards on
/// the unfolded Duo, and the header beside the cards on wider screens. With accessibility text
/// sizes the header stays on top and the cards get twice the width: in a 360-point column, or
/// half of an upright iPad, the status card wrapped to a word or two a line and club names
/// were cut off.
enum BookPageLayout: Equatable {
    case single
    case twoCards
    case sideBySide(twoCards: Bool)

    init(width: CGFloat, largeText: Bool = false) {
        if largeText {
            self = width >= 1150 ? .twoCards : .single
        } else if width >= 840 {
            self = .sideBySide(twoCards: width >= 1150)
        } else if width >= 600 {
            self = .twoCards
        } else {
            self = .single
        }
    }

    var isWide: Bool { self != .single }
}

/// A small round photo with the person's initial behind it.
struct SmallAvatar: View {
    let url: String?
    let name: String
    var size: CGFloat = 32

    @Environment(\.pageSide) private var pageSide

    var body: some View {
        ZStack {
            // Solid underneath: the soft accent is see-through in Night, and stacked avatars
            // would show the one below through it.
            Circle().fill(Theme.bg)
            Circle().fill(Theme.accentSoft)
            Text(name.first.map { String($0).uppercased() } ?? "?")
                .font(Theme.displayFixed(size * 0.55))
                .foregroundStyle(Theme.accent)
            if let url, let parsed = URL(string: url) {
                AsyncImage(url: parsed) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
            }
        }
        // The disc is the page's color, on a card too, so the initial is the page's.
        .onPage(side: pageSide)
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Theme.line, lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// A titled glass card, the page's building block.
struct BookPageCard<Aside: View, Content: View>: View {
    let title: String
    let aside: Aside
    let content: Content

    init(title: String, @ViewBuilder aside: () -> Aside, @ViewBuilder content: () -> Content) {
        self.title = title
        self.aside = aside()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(Theme.display(20)).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                aside
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }
}

extension BookPageCard where Aside == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, aside: { EmptyView() }, content: content)
    }
}

// MARK: - Header

/// Cover on the left; genres, title, author, year and pages, the headline rating and the
/// friends who have it on the right.
struct BookPageHero: View {
    let title: String
    let authors: [String]
    var coverImage: UIImage?
    var coverURL: URL?
    /// "Graphic novel", "Manga"… for a comic.
    var kindLabel: String?
    let model: BookPageModel
    var wide = false
    /// Set for a book of yours: the cover opens "Choose cover art".
    var onCover: (() -> Void)?
    var onRating: () -> Void = {}
    var onPeople: () -> Void = {}
    /// Your own tags on your copy, as small ribbons under the facts; one opens the Library on it.
    var tags: [String] = []
    var onTag: (String) -> Void = { _ in }
    /// Your copy is private: a quiet line says only you see it.
    var isPrivate = false
    @Environment(\.dynamicTypeSize) private var typeSize

    /// At accessibility sizes the cover goes above the text, which then gets the full width
    /// instead of a narrow column beside the cover.
    private var stacked: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        layout {
            cover
            VStack(alignment: .leading, spacing: 6) {
                chips
                Text(title)
                    .font(Theme.display(wide ? 30 : 24))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if !authors.isEmpty {
                    AuthorLinks(authors: authors)
                }
                if let meta {
                    Text(meta).font(.footnote).foregroundStyle(Theme.inkFaint)
                }
                if isPrivate {
                    Label("Private: only you see this book", systemImage: "lock")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                BookTagRibbons(tags: tags, open: onTag)
                signals
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var cover: some View {
        let art = BookCoverView(title: title, author: authors.first, image: coverImage, url: coverURL, width: wide || stacked ? 140 : 112)
        if let onCover {
            Button(action: onCover) {
                // Top corner: a cover drawn from the title keeps its title and author along the bottom.
                art.overlay(alignment: .topTrailing) {
                    Image(systemName: "pencil")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Theme.frost))
                        .overlay(Circle().stroke(Theme.lineStrong))
                        .onCard()
                        .padding(6)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose cover art")
        } else {
            art
        }
    }

    @ViewBuilder
    private var chips: some View {
        let genres = Array((model.details?.genres ?? []).prefix(3))
        if kindLabel != nil || !genres.isEmpty {
            FlowLayout(spacing: 6) {
                if let kindLabel { chip(kindLabel).padding(.vertical, 7) }
                // Each genre opens Discover on it, as on the website.
                ForEach(genres, id: \.slug) { genre in
                    NavigationLink(value: GenreRoute(slug: genre.slug)) {
                        chip(genre.label)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // A 44 pt tap area. Most of its extra room stays, so lines of chips sit far
                    // enough apart not to share a tap.
                    .padding(.vertical, -3)
                    .accessibilityHint("Finds more books in this genre")
                }
            }
            .padding(.vertical, -7)
            // Labels, not reading text: they stop growing at the first accessibility size.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.bottom, 2)
        }
    }

    private func chip(_ label: String) -> some View {
        Text(label)
            .font(.caption.weight(.medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Theme.surface))
            .overlay(Capsule().stroke(Theme.line))
            .onCard()
    }

    /// "1895 · 118 pages · 19 chapters · 3h 31m audio"
    private var meta: String? {
        guard let details = model.details else { return nil }
        var parts: [String] = []
        if let year = details.publishedYear { parts.append(String(year)) }
        if let pages = details.pageCount, pages > 0 { parts.append(Words.formatCount(pages) + " pages") }
        if let chapters = details.chapterCount, chapters > 0 { parts.append(chapters == 1 ? "1 chapter" : "\(chapters) chapters") }
        if let audio = details.audioSeconds, audio > 0 { parts.append("\(LogProgressSheet.hmWords(audio)) audio") }
        return parts.isEmpty ? nil : BookPageHero.joinFacts(parts)
    }

    /// Each fact stays whole ("384 pages"), and a wrapped line starts with the dot rather
    /// than leaving one dangling at the end: "1897" / "· 384 pages".
    static func joinFacts(_ parts: [String]) -> String {
        parts.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: " ·\u{00A0}")
    }

    @ViewBuilder
    private var signals: some View {
        let summary = BookPageCopy.peopleSummary(model.people)
        if model.headline != nil || summary != nil {
            FlowLayout(spacing: 12) {
                if let top = model.headline {
                    Button(action: onRating) {
                        HStack(spacing: 4) {
                            Text("★ " + String(format: "%.1f", top.average))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                            Text("(\(BookPageCopy.compactCount(top.count)))")
                                .font(.caption)
                                .foregroundStyle(Theme.inkFaint)
                        }
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(String(format: "%.1f", top.average)) stars from \(Words.formatCount(top.count)) ratings on \(top.source)")
                }
                if let summary {
                    Button(action: onPeople) {
                        HStack(spacing: 6) {
                            HStack(spacing: -6) {
                                ForEach(Array(model.people.prefix(3))) { person in
                                    SmallAvatar(url: person.avatarUrl, name: person.displayName, size: 22)
                                }
                            }
                            Text(summary).font(.caption).foregroundStyle(Theme.inkFaint)
                        }
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(summary) with this book")
                }
            }
        }
    }
}

// MARK: - With your people

/// Your clubs reading this book (meeting, where everyone is, the discussion) and the friends
/// and clubmates who have it, with what they thought.
struct BookPeopleCard: View {
    let api: AuroraAPI
    let bookId: UUID
    let model: BookPageModel
    /// The reader's own name and photo, for their place on a club's line.
    var viewerName: String?
    var viewerAvatar: String?
    /// "you'll be about 80% in", for the next meeting, when the reader's pace is known.
    var meetingNote: String?
    /// Whether Finish times are open. The page owns it, so the pace note above can open them.
    @Binding var timesOpen: Bool
    @State private var reporting: ReportTarget?
    @State private var showsEveryone = false
    @State private var error: String?

    private struct ReportTarget: Identifiable {
        let id: UUID
    }

    fileprivate struct Row: Identifiable {
        let id: UUID
        let name: String
        let username: String?
        let avatarUrl: String?
        /// "reading", "finished", "want_to_read" or "did_not_finish".
        let status: String
        let line: String
        let note: String?
        let rating: Int?
        let review: FriendReview?
        /// Their finished, rated or reviewed copy: brings the cheers and the replies.
        let card: ReviewCard?

        /// What they wrote, on this entry or on another edition of the book.
        var words: String? {
            [review?.review, card?.review].compactMap { $0 }.first { !$0.isEmpty }
        }
    }

    private var cardBy: [UUID: ReviewCard] {
        Dictionary(model.cards.map { ($0.user.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Your own, once friends have cheered or answered it. Its words are in "Your review" above.
    private var mine: ReviewCard? {
        guard let me = model.me, let own = cardBy[me], !own.cheers.isEmpty || own.replyCount > 0 else { return nil }
        return own
    }

    private var rows: [Row] {
        let cardBy = self.cardBy
        let reviewBy = Dictionary(model.reviews.map { ($0.userId, $0) }, uniquingKeysWith: { first, _ in first })
        let known = Set(model.people.map(\.userId))
        var rows: [Row] = model.people.map { person in
            Row(
                id: person.userId,
                name: person.displayName,
                username: person.username,
                avatarUrl: person.avatarUrl,
                status: person.status,
                line: BookPageCopy.personLine(status: person.status, percent: person.progressPercent),
                note: BookPageCopy.personNote(status: person.status, format: person.format),
                rating: person.rating ?? cardBy[person.userId]?.rating,
                review: reviewBy[person.userId],
                card: cardBy[person.userId]
            )
        }
        // Readers with public shelves who reviewed it, as before.
        for review in model.reviews where !known.contains(review.userId) {
            rows.append(Row(
                id: review.userId,
                name: review.profile.displayName,
                username: review.profile.username,
                avatarUrl: review.profile.avatarUrl,
                status: review.status == "did_not_finish" ? "did_not_finish" : "finished",
                line: review.status == "did_not_finish" ? "didn't finish it" : "reviewed it",
                note: nil,
                rating: review.rating,
                review: review,
                card: cardBy[review.userId]
            ))
        }
        return rows
    }

    private var faces: [UUID: BookRaceLine.Face] {
        var faces: [UUID: BookRaceLine.Face] = [:]
        for person in model.people {
            faces[person.userId] = BookRaceLine.Face(name: person.displayName, avatarUrl: person.avatarUrl)
        }
        if let me = model.me {
            faces[me] = BookRaceLine.Face(name: viewerName ?? "You", avatarUrl: viewerAvatar)
        }
        return faces
    }

    var body: some View {
        let rows = self.rows
        // One written review stays in view; everyone else folds into a single line, so the
        // card is short however many friends have the book. A lone person needs no fold.
        let featured = rows.first { $0.words != nil }
        let rest = rows.filter { $0.id != featured?.id }
        let lone = featured == nil && rest.count == 1
        let shown = featured.map { [$0] } ?? (lone ? rest : [])
        let folded = lone ? [] : rest
        let mine = self.mine
        BookPageCard(title: "With your people") {
            if !model.peopleLoaded {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 6)
            } else if model.clubs.isEmpty && rows.isEmpty && mine == nil && model.finishTimes.isEmpty {
                empty
            } else {
                ForEach(Array(model.clubs.enumerated()), id: \.element.id) { index, club in
                    if index > 0 { RowDivider() }
                    clubBlock(club)
                }
                if !model.clubs.isEmpty && (!rows.isEmpty || mine != nil) { RowDivider() }
                if let mine {
                    ownRow(mine)
                    if !rows.isEmpty { RowDivider() }
                }
                if !shown.isEmpty { people(shown) }
                if !folded.isEmpty {
                    if !shown.isEmpty { RowDivider() }
                    everyoneElse(folded)
                    if showsEveryone { people(folded) }
                }
                if !model.finishTimes.isEmpty {
                    if !model.clubs.isEmpty || !rows.isEmpty || mine != nil { RowDivider() }
                    FinishTimesFold(times: model.finishTimes, me: model.me, isOpen: $timesOpen)
                        .id("finish-times")
                        .boxed()
                }
            }
        }
        .sheet(item: $reporting) { target in
            ReportSheet(api: api, subject: .user, subjectId: target.id, title: "Report review")
        }
        .errorAlert($error)
    }

    /// "Your review ★★★★★" with the cheers friends gave it and the way to their replies.
    private func ownRow(_ card: ReviewCard) -> some View {
        HStack(alignment: .top, spacing: 12) {
            SmallAvatar(url: viewerAvatar, name: viewerName ?? "You")
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Your \(ReviewAnswers.part(review: card.review, rating: card.rating).rawValue)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Spacer(minLength: 0)
                    if let rating = card.rating { Stars(rating: rating, size: 12) }
                }
                ReviewBody(card: card, me: model.me, filterProfanity: model.filterProfanity, words: false, shown: .constant(true)) { _, _ in }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
    }

    private func cheer(_ cheer: Cheer, on card: ReviewCard, give: Bool) {
        Task {
            if await !model.cheer(cheer, on: card, give: give, api: api) { error = "Couldn't send that cheer." }
        }
    }

    private func people(_ rows: [Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                BookPersonRow(row: row, me: model.me, filterProfanity: model.filterProfanity, onCheer: { kind, give in
                    if let card = row.card { cheer(kind, on: card, give: give) }
                }) {
                    reporting = ReportTarget(id: row.id)
                }
                if row.id != rows.last?.id { RowDivider() }
            }
        }
    }

    /// "Priya, Leo and Mara are reading it", with their photos: opens the full list.
    private func everyoneElse(_ rows: [Row]) -> some View {
        let line = BookPageCopy.peopleFoldLine(rows.map { (name: $0.name, status: $0.status) }) ?? ""
        return Button {
            Motion.run { showsEveryone.toggle() }
        } label: {
            HStack(spacing: 10) {
                HStack(spacing: -6) {
                    ForEach(rows.prefix(3)) { row in
                        SmallAvatar(url: row.avatarUrl, name: row.name, size: 26)
                    }
                }
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkFaint)
                    .rotationEffect(.degrees(showsEveryone ? 90 : 0))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(line)
        .accessibilityValue(showsEveryone ? "Expanded" : "Collapsed")
        .accessibilityHint("Shows where each of them is")
    }

    private var empty: some View {
        HStack(spacing: 12) {
            Text("None of your friends or clubs have this one yet.")
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            ShareLink(item: AppConfig.bookURL(bookId)) {
                Label("Share it", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.smallPill)
        }
    }

    private func meetingLine(_ club: BookClubContext, _ meeting: BookMeeting) -> String {
        let day = meeting.date.map { $0.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) } ?? ""
        // "Meets Sat, Dec 19 · you'll be about 63% in": the pace goes with the next meeting only.
        if let meetingNote, meeting.id == model.nextMeeting?.id { return "Meets \(day) · \(meetingNote)" }
        return "Meets \(day)"
    }

    private func clubBlock(_ club: BookClubContext) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "person.2.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accentSoft))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    NavigationLink(value: ClubRoute.club(club.clubId)) {
                        (Text(club.clubName).fontWeight(.semibold) + Text(" " + BookPageCopy.clubLine(status: club.status)))
                            .font(.subheadline)
                            .foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.leading)
                            // Wrap rather than end in "…": in the iPad mini's half-width card the
                            // link kept it to one line ("App Review Book Club is reading...").
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(.plain)
                    if let meeting = club.meeting {
                        Text(meetingLine(club, meeting))
                            .font(.caption)
                            .foregroundStyle(Theme.inkFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            if club.race.count > 1 {
                BookRaceLine(rows: club.race, faces: faces, me: model.me)
            }
            // Side by side when both labels fit, else stacked ("Discussion · 3 new" is long).
            BookButtonPair {
                NavigationLink(value: ClubRoute.discussion(clubId: club.clubId, clubBookId: club.clubBookId)) {
                    Label(club.newComments > 0 ? "Discussion · \(club.newComments) new" : "Discussion", systemImage: "bubble.left")
                        .fixedSize()
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.smallPill(selected: club.newComments > 0))
            } second: {
                if let meeting = club.meeting {
                    NavigationLink(value: ClubRoute.meeting(clubId: club.clubId, meetingId: meeting.id)) {
                        Label("Meeting", systemImage: "calendar").fixedSize().frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.smallPill)
                }
            }
        }
    }
}

/// One friend or clubmate: where they are, their stars, and their review if they wrote one.
private struct BookPersonRow: View {
    let row: BookPeopleCard.Row
    var me: UUID?
    var filterProfanity = true
    var onCheer: (Cheer, Bool) -> Void = { _, _ in }
    var onReport: () -> Void
    @State private var revealed = false
    /// The reader asked to see the review past the spoiler shield.
    @State private var shown = false

    /// With a card, ReviewBody shows the moods and the words itself (covered while you're
    /// partway through the book).
    private var tags: [String] {
        guard let review = row.review, row.card == nil else { return [] }
        return review.moods + [review.pace.map { "\($0) pace" }].compactMap { $0 }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            avatar
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    headline
                    Spacer(minLength: 0)
                    if let rating = row.rating { Stars(rating: rating, size: 12) }
                }
                if row.review?.status == "did_not_finish", row.line != "didn't finish it" {
                    Text("Didn't finish").font(.caption.weight(.medium)).foregroundStyle(Theme.inkFaint)
                }
                if let note = row.note {
                    Text(note).font(.caption).foregroundStyle(Theme.inkFaint)
                }
                if !tags.isEmpty {
                    Text(tags.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkFaint)
                }
                if let card = row.card {
                    ReviewBody(card: card, me: me, filterProfanity: filterProfanity, shown: $shown, onCheer: onCheer)
                        .padding(.top, 2)
                }
                if row.card == nil, let review = row.review, let text = review.review, !text.isEmpty {
                    if review.reviewHasSpoilers, !revealed {
                        Button("Contains spoilers. Show review") { revealed = true }
                            .font(.footnote)
                            .foregroundStyle(Theme.inkFaint)
                    } else {
                        Text(DiscussionCopy.display(text, filter: filterProfanity))
                            .font(.footnote)
                            .foregroundStyle(Theme.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if row.words != nil {
                    Button("Report review", action: onReport)
                        .font(.caption)
                        .foregroundStyle(Theme.inkFaint)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var avatar: some View {
        let photo = SmallAvatar(url: row.avatarUrl, name: row.name)
        if let username = row.username {
            NavigationLink(value: PersonRoute(username: username)) { photo }
                .buttonStyle(.plain)
                .accessibilityLabel("\(row.name)'s profile")
        } else {
            photo
        }
    }

    @ViewBuilder
    private var headline: some View {
        let text = (Text(row.name).fontWeight(.semibold) + Text(" " + row.line))
            .font(.subheadline)
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        if let username = row.username {
            NavigationLink(value: PersonRoute(username: username)) { text }.buttonStyle(.plain)
        } else {
            text
        }
    }
}

/// Everyone in a club on one line, photos at their place in the book. A lighter cousin of
/// the club page's RaceLineView on the same `RaceTrack`, fed by the people on this page.
struct BookRaceLine: View {
    struct Face {
        let name: String
        let avatarUrl: String?
    }

    let rows: [RaceRow]
    let faces: [UUID: Face]
    let me: UUID?
    /// "Priya passed you this week." under the line. Off on Home's book card, which has no room.
    var showsPassed = true
    /// Doubles as your progress bar: colored up to you, on a line that shows in every theme.
    var filled = false

    private let photo: CGFloat = 26

    var body: some View {
        let passed = showsPassed ? RaceRow.passedYou(rows, me: me) : []
        VStack(alignment: .leading, spacing: 8) {
            RaceTrack(rows: rows, me: me, photo: photo, filled: filled, track: filled ? Theme.lineStrong : Theme.surfaceSunken, name: { name($0) }) { face($0) }
                .frame(height: photo + 4)

            if let first = passed.first {
                Text(passed.count == 1
                    ? "\(firstName(first)) passed you this week."
                    : "\(firstName(first)) and \(passed.count - 1) other\(passed.count > 2 ? "s" : "") passed you this week.")
                    .font(.caption)
                    .foregroundStyle(Theme.inkMuted)
            }
        }
    }

    private func face(_ id: UUID) -> some View {
        SmallAvatar(url: faces[id]?.avatarUrl, name: faces[id]?.name ?? "?", size: photo)
            .overlay(Circle().strokeBorder(id == me ? Theme.accent : Theme.lineStrong, lineWidth: id == me ? 2 : 1))
    }

    private func name(_ id: UUID) -> String { Self.name(id, faces: faces, me: me) }
    static func name(_ id: UUID, faces: [UUID: Face], me: UUID?) -> String { id == me ? "You" : (faces[id]?.name ?? "A clubmate") }
    private func firstName(_ id: UUID) -> String { faces[id].map { Words.firstName($0.name) } ?? "Someone" }
}

// MARK: - About this book

/// What the book is about (four lines, then "Read more", with who the description is from on
/// the same line), its series, and what readers say folded into one line of ratings.
struct BookAboutCard: View {
    let api: AuroraAPI
    let bookId: UUID
    let details: BookDetails
    var ratings: BookRatings?
    /// For a trade: the single issues it collects.
    var collects: CollectsProgress? = nil
    /// Whether the ratings line is open. The page owns it, so a tap on the header's rating opens it.
    @Binding var readersOpen: Bool
    @State private var expanded = false

    var body: some View {
        BookPageCard(title: "About this book") {
            if let description = details.description, !description.isEmpty {
                let long = description.count > 160
                VStack(alignment: .leading, spacing: 8) {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        .lineSpacing(3)
                        .lineLimit(expanded ? nil : 4)
                        .fixedSize(horizontal: false, vertical: true)
                    if long || details.descriptionCredit != nil {
                        // "Read more" and the credit share a line; with large text the credit drops under it.
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                if long { readMore }
                                Spacer(minLength: 0)
                                credit
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                if long { readMore }
                                credit
                            }
                        }
                    }
                }
            } else {
                Text("No description for this one yet.").font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            SeriesLineView(api: api, bookId: bookId, alignment: .leading)
            if let collects { CollectsLine(collects: collects) }
            if let awards = details.awards, !awards.isEmpty { BookAwardLines(awards: awards) }
            if let ratings, !ratings.isEmpty {
                BookReadersFold(ratings: ratings, open: $readersOpen)
            }
        }
    }

    private var readMore: some View {
        Button(expanded ? "Show less" : "Read more") {
            Motion.run { expanded.toggle() }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.accent)
        .frame(minHeight: 28)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var credit: some View {
        if let credit = details.descriptionCredit {
            Text(credit).font(.caption).foregroundStyle(Theme.inkFaint).tint(Theme.inkMuted)
        }
    }
}

/// A trade's single issues: "Collects World War Hulk #1–5", and when the reader already read
/// some of them as issues, how many, so the same story isn't logged twice by accident.
struct CollectsLine: View {
    let collects: CollectsProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Collects \(collects.label)").foregroundStyle(Theme.inkMuted)
            if let read = collects.readLine { Text(read).foregroundStyle(Theme.ink) }
            // The list is CC BY-SA data from the Grand Comics Database: credit it, linked.
            if let url = collects.gcdURL {
                Link(destination: url) {
                    (Text("Issue list from the ") + Text("Grand Comics Database").underline())
                        .foregroundStyle(Theme.inkFaint)
                }
                .font(.caption)
            }
        }
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension BookDetails {
    /// Anything for "About this book" to show.
    var hasAbout: Bool {
        description?.isEmpty == false || (pageCount ?? 0) > 0 || publishedYear != nil || (audioSeconds ?? 0) > 0 || awards?.isEmpty == false
    }
}

// MARK: - What readers say

/// What readers say, folded into "About this book": one line of ratings (Book Worms readers,
/// then the outside source), which opens to every source side by side, each named and
/// linked. Numbers only, no names. Matches ReadersFold on the website.
struct BookReadersFold: View {
    let ratings: BookRatings
    @Binding var open: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let pace = ["slow": "slow-paced", "medium": "medium-paced", "fast": "fast-paced"]

    var body: some View {
        let chips = BookPageCopy.ratingChips(ratings)
        VStack(alignment: .leading, spacing: 10) {
            RowDivider()
            Button {
                Motion.run { open.toggle() }
            } label: {
                HStack(spacing: 8) {
                    if chips.isEmpty {
                        Text("What readers say").font(.subheadline).foregroundStyle(Theme.inkMuted)
                        Spacer(minLength: 4)
                    } else {
                        // Wraps to a second line rather than squeezing a source's name.
                        FlowLayout(spacing: 14) {
                            ForEach(chips) { chip in
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text("★").font(.footnote).foregroundStyle(Theme.accent)
                                    Text(chip.value).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                    Text(chip.source).font(.caption).foregroundStyle(Theme.inkFaint)
                                }
                                .lineLimit(1)
                                .fixedSize()
                            }
                        }
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.inkFaint)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spoken(chips))
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .accessibilityHint("Shows every source")
            if open { sources }
            if let words {
                Text(words).font(.caption).foregroundStyle(Theme.inkFaint).fixedSize(horizontal: false, vertical: true)
            }
            if open, let credits {
                Text(credits).font(.caption).foregroundStyle(Theme.inkFaint).fixedSize(horizontal: false, vertical: true)
            }
        }
        .id("readers")
    }

    private func spoken(_ chips: [BookPageCopy.RatingChip]) -> String {
        chips.isEmpty
            ? "What readers say"
            : "What readers say: " + chips.map { "\($0.value) stars on \($0.source)" }.joined(separator: ", ")
    }

    /// One source under another at accessibility sizes: three columns broke "ratings" into
    /// "rat-ings" and "Library" into "Li-brar-y".
    private var sources: some View {
        AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))) {
            if let bw = ratings.bookWorms {
                if let average = bw.average {
                    source(value: String(format: "%.1f", average), name: "Book Worms",
                           note: "\(bw.ratingsCount) \(bw.ratingsCount == 1 ? "rating" : "ratings")")
                } else {
                    source(value: String(bw.readers), star: false, name: "Book Worms", note: bw.readers == 1 ? "reader" : "readers")
                }
            }
            if let ol = ratings.openLibrary {
                if ol.count > 0 {
                    source(value: String(format: "%.1f", ol.average), name: "Open Library",
                           note: Words.counted(ol.count, "rating"), link: URL(string: ol.url))
                } else {
                    source(value: BookPageCopy.compactCount(ol.wantToRead ?? 0), star: false, name: "Open Library",
                           note: "want to read it", link: URL(string: ol.url))
                }
            }
            if let google = ratings.google {
                source(value: String(format: "%.1f", google.average), name: "Google Books",
                       note: Words.counted(google.count, "rating"), link: google.url.flatMap(URL.init))
            }
        }
    }

    /// "Book Worms readers call it reflective, dark, fast-paced." Always in view.
    private var words: String? {
        guard let bw = ratings.bookWorms else { return nil }
        let words = bw.moods + [bw.pace.flatMap { Self.pace[$0] }].compactMap { $0 }
        return words.isEmpty ? nil : "Book Worms readers call it \(words.joined(separator: ", "))."
    }

    private var credits: String? {
        var parts: [String] = []
        if let ol = ratings.openLibrary, ol.count > 0, let want = ol.wantToRead, want > 0 {
            parts.append("\(Words.formatCount(want)) want to read it on Open Library.")
        }
        if ratings.google != nil { parts.append("Google rating powered by Google.") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private func source(value: String, star: Bool = true, name: String, note: String, link: URL? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(Theme.display(24)).foregroundStyle(Theme.ink).lineLimit(1)
                if star {
                    Text("★").font(.subheadline).foregroundStyle(Theme.accent).accessibilityHidden(true)
                }
            }
            if let link {
                Link(name, destination: link)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .underline()
            } else {
                Text(name).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink)
            }
            Text(note).font(.caption).foregroundStyle(Theme.inkFaint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - More

/// The last card: everything that isn't the summary or your people, one row each (quotes, your
/// highlights, shelves, chapters, the spoiler shield, where to get a copy, the reading log). A row opens
/// in place. Matches MoreList on the website.
struct BookMoreCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        BookPageCard(title: "More") {
            VStack(alignment: .leading, spacing: 0) { content }
        }
    }
}

/// What every row of "More" shows when closed: an icon, its name, a short value, and
/// whatever sits at the end (an arrow, a switch).
struct BookMoreRowLabel<Trailing: View>: View {
    let icon: String
    let label: String
    var value: String?
    let trailing: Trailing
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Grows with the text, so a large icon never touches the words.
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth: CGFloat = 22

    init(icon: String, label: String, value: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.icon = icon
        self.label = label
        self.value = value
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            if typeSize.isAccessibilitySize {
                stacked
            } else {
                // The value sits beside the name when both fit on a line, and under it when
                // they don't (a long list of shelves, a half-width card on the unfolded Duo),
                // so nothing is cut off.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        name.lineLimit(1).fixedSize()
                        Spacer(minLength: 8)
                        if let value {
                            Text(value).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(1).fixedSize()
                        }
                    }
                    stacked
                }
            }
            trailing
        }
        .padding(.vertical, 6)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private var name: some View {
        Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
    }

    /// The name with its value under it.
    private var stacked: some View {
        VStack(alignment: .leading, spacing: 2) {
            name.fixedSize(horizontal: false, vertical: true)
            if let value {
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A row of "More" that opens in place to show its content under it.
struct BookMoreRow<Content: View>: View {
    let icon: String
    let label: String
    var value: String?
    /// False for the card's first row, which needs no line above it.
    var divider: Bool
    let content: Content
    @State private var open = false

    init(icon: String, label: String, value: String? = nil, divider: Bool = true, @ViewBuilder content: () -> Content) {
        self.icon = icon
        self.label = label
        self.value = value
        self.divider = divider
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if divider { RowDivider() }
            Button {
                Motion.run { open.toggle() }
            } label: {
                BookMoreRowLabel(icon: icon, label: label, value: value) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.inkFaint)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(value.map { "\(label), \($0)" } ?? label)
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                VStack(alignment: .leading, spacing: 12) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
            }
        }
    }
}

/// A row of "More" that goes to its own screen.
struct BookMoreLinkRow<Destination: View>: View {
    let icon: String
    let label: String
    var value: String?
    let destination: Destination

    init(icon: String, label: String, value: String? = nil, @ViewBuilder destination: () -> Destination) {
        self.icon = icon
        self.label = label
        self.value = value
        self.destination = destination()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RowDivider()
            NavigationLink {
                destination
            } label: {
                BookMoreRowLabel(icon: icon, label: label, value: value) {
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(value.map { "\(label), \($0)" } ?? label)
        }
    }
}

/// A row of "More" that opens a sheet.
struct BookMoreSheetRow: View {
    let icon: String
    let label: String
    var value: String?
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RowDivider()
            Button(action: action) {
                BookMoreRowLabel(icon: icon, label: label, value: value) {
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(value.map { "\(label), \($0)" } ?? label)
        }
    }
}

/// A row of "More" that is a switch, with a line saying what it's doing now.
struct BookMoreToggleRow: View {
    let icon: String
    let label: String
    let note: String
    @Binding var isOn: Bool
    /// Grows with the text, as in the other rows (`BookMoreRowLabel`).
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RowDivider()
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                    .frame(width: iconWidth)
                    .accessibilityHidden(true)
                Toggle(isOn: $isOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(Theme.inkFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.accent)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 48)
        }
    }
}

// MARK: - Reading log

/// The reading log's row in "More": closed it says where you last were; open it lists your
/// entries, newest first: the latest three, the rest behind "Show all".
struct BookReadingLogRow: View {
    let events: [ProgressEvent]
    var startedOn: String?
    var today: String
    var onUndo: (ProgressEvent) -> Void
    @State private var showsAll = false
    /// The entry "Undo" was tapped on: it asks before the entry is deleted.
    @State private var undoing: ProgressEvent?

    private let shown = 3

    /// "Page 50 on Dec 14", or "Nothing yet".
    private var latest: String {
        guard let last = events.first else { return "Nothing yet" }
        let day = Timestamp.short(last.createdAt)
        return day.isEmpty ? last.summary : "\(last.summary) on \(day)"
    }

    var body: some View {
        let visible = showsAll ? events : Array(events.prefix(shown))
        BookMoreRow(icon: "clock", label: "Reading log", value: latest) {
            if let startedOn {
                Text("Started \(BookPageCopy.shortDay(startedOn, today: today))").font(.caption).foregroundStyle(Theme.inkFaint)
            }
            if events.isEmpty {
                Text("Your log entries will show up here.").font(.footnote).foregroundStyle(Theme.inkMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, event in
                        LogEntryRow(event: event, previousPage: index + 1 < events.count ? events[index + 1].page : nil,
                                    when: Timestamp.short(event.createdAt)) { undoing = event }
                        if index < visible.count - 1 { RowDivider() }
                    }
                }
                if events.count > shown {
                    Button(showsAll ? "Show fewer" : "Show all \(events.count)") {
                        Motion.run { showsAll.toggle() }
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                }
            }
        }
        .asksFirst("Delete this entry?", about: $undoing, confirm: "Delete",
                   message: "It comes off your reading log, with its note.") { onUndo($0) }
    }
}

/// One entry of a reading log, with Delete: on a book's page (`when` is its date) and under a
/// day of the reading history (`when` is its time of day). `previousPage` is the page of the
/// entry before it in the same book. Delete only says so (`onDelete`): the list asks first.
struct LogEntryRow: View {
    let event: ProgressEvent
    var previousPage: Int?
    let when: String
    var onDelete: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// "+22 pages · 42%" for an entry, and what follows: its chapter and the time read.
    private var detail: (numbers: String, rest: String?) {
        var parts: [String] = []
        if let delta = BookPageCopy.pagesDelta(page: event.page, previousPage: previousPage) { parts.append(delta) }
        if event.page != nil || event.positionSeconds != nil { parts.append(Percent.text(event.percent)) }
        return (parts.joined(separator: " · "), BookPageCopy.logRest(chapter: event.chapterLabel, minutes: event.minutes))
    }

    private func detailText(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Theme.inkFaint)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        let extra = detail
        let line = [extra.numbers, extra.rest ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        // The date and Delete are smaller text: they share the first line's baseline, not its top.
        // At accessibility sizes they have a line of their own under the rest.
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(event.summary).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    .lineLimit(1).layoutPriority(1) // "Page 161" stays on one line
                if let rest = extra.rest, !extra.numbers.isEmpty {
                    // "+22 pages · 42% · Chapter 12 · 25 min" on one line when it fits; in a narrow
                    // column the chapter and time take their own line rather than being cut off.
                    ViewThatFits(in: .horizontal) {
                        Text(line).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(1)
                        VStack(alignment: .leading, spacing: 2) {
                            detailText(extra.numbers)
                            detailText(rest)
                        }
                    }
                } else if !line.isEmpty {
                    detailText(line)
                }
                if let note = event.note, !note.isEmpty {
                    Text(note).font(.footnote).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !stacked { Spacer(minLength: 0) }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(when).font(.caption).foregroundStyle(Theme.inkFaint)
                if stacked { Spacer(minLength: 0) }
                // "Delete", as its question and its confirm button say (it used to say "Undo").
                // The word is small; the room around it, 44 points for a finger, moves nothing.
                Button(action: onDelete) {
                    Text("Delete")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .fixedSize()
                        .padding(.vertical, 15)
                        .padding(.horizontal, 5)
                        .contentShape(Rectangle())
                }
                .padding(.vertical, -15)
                .padding(.horizontal, -5)
                .accessibilityLabel("Delete this entry")
            }
        }
        .padding(.vertical, 9)
    }
}

// MARK: - Rating

/// Five stars that save on one tap: the left half of a star is a half star. Taps only (no
/// drag), so scrolling the page past them can't set a rating. Tapping your rating clears it.
struct QuickRateStars: View {
    let rating: Int?
    var size: CGFloat = 28
    var onRate: (Int?) -> Void

    var body: some View {
        let current = rating ?? 0
        HStack(spacing: 2) {
            ForEach(1 ... 5, id: \.self) { star in
                let filled = current >= star * 2
                let half = !filled && current == star * 2 - 1
                Image(systemName: filled ? "star.fill" : half ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(filled || half ? Theme.accent : Theme.inkFaint)
                    .frame(width: size + 6, height: size + 14)
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { tap in
                        let next = tap.location.x < (size + 6) / 2 ? star * 2 - 1 : star * 2
                        onRate(next == current ? nil : next)
                    })
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Your rating")
        .accessibilityValue(current > 0 ? Review.formatStars(current) : "Not rated")
        .accessibilityAdjustableAction { direction in
            let next = min(10, max(0, current + (direction == .increment ? 1 : -1)))
            onRate(next == 0 ? nil : next)
        }
    }
}

import SwiftUI

// The cards of a book's page, shared by a book in your library (BookDetailView) and one you
// haven't added (BookPreviewView). Matches src/app/(app)/books/[bookId]/sections.tsx.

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

    var body: some View {
        ZStack {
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
                    Text(authors.joined(separator: ", "))
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let meta {
                    Text(meta).font(.footnote).foregroundStyle(Theme.inkFaint)
                }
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
                        .background(Circle().fill(.ultraThinMaterial))
                        .overlay(Circle().stroke(Theme.lineStrong))
                        .padding(6)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose cover art")
        } else {
            art
        }
    }

    private var chipLabels: [String] {
        var labels: [String] = []
        if let kindLabel { labels.append(kindLabel) }
        if let genres = model.details?.genres {
            labels.append(contentsOf: genres.prefix(3).map(\.label))
        }
        return labels
    }

    @ViewBuilder
    private var chips: some View {
        let labels = chipLabels
        if !labels.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(labels, id: \.self) { label in
                    Text(label)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Theme.surface))
                        .overlay(Capsule().stroke(Theme.line))
                }
            }
            // Labels, not reading text: they stop growing at the first accessibility size.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.bottom, 2)
        }
    }

    /// "1895 · 118 pages · 3h 31m audio"
    private var meta: String? {
        guard let details = model.details else { return nil }
        var parts: [String] = []
        if let year = details.publishedYear { parts.append(String(year)) }
        if let pages = details.pageCount, pages > 0 { parts.append("\(pages.formatted()) pages") }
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
                    .accessibilityLabel("\(String(format: "%.1f", top.average)) stars from \(top.count.formatted()) ratings on \(top.source)")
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
    @State private var reporting: ReportTarget?

    private struct ReportTarget: Identifiable {
        let id: UUID
    }

    fileprivate struct Row: Identifiable {
        let id: UUID
        let name: String
        let username: String?
        let avatarUrl: String?
        let line: String
        let note: String?
        let rating: Int?
        let review: FriendReview?
    }

    private var rows: [Row] {
        let reviewBy = Dictionary(model.reviews.map { ($0.userId, $0) }, uniquingKeysWith: { first, _ in first })
        let known = Set(model.people.map(\.userId))
        var rows: [Row] = model.people.map { person in
            Row(
                id: person.userId,
                name: person.displayName,
                username: person.username,
                avatarUrl: person.avatarUrl,
                line: BookPageCopy.personLine(status: person.status, percent: person.progressPercent),
                note: BookPageCopy.personNote(status: person.status, format: person.format),
                rating: person.rating,
                review: reviewBy[person.userId]
            )
        }
        // Readers with public shelves who reviewed it, as before.
        for review in model.reviews where !known.contains(review.userId) {
            rows.append(Row(
                id: review.userId,
                name: review.profile.displayName,
                username: review.profile.username,
                avatarUrl: review.profile.avatarUrl,
                line: review.status == "did_not_finish" ? "didn't finish it" : "reviewed it",
                note: nil,
                rating: review.rating,
                review: review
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
        BookPageCard(title: "With your people") {
            if !model.peopleLoaded {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 6)
            } else if model.clubs.isEmpty && rows.isEmpty {
                empty
            } else {
                ForEach(Array(model.clubs.enumerated()), id: \.element.id) { index, club in
                    if index > 0 { RowDivider() }
                    clubBlock(club)
                }
                if !model.clubs.isEmpty && !rows.isEmpty { RowDivider() }
                if !rows.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(rows) { row in
                            BookPersonRow(row: row, filterProfanity: model.filterProfanity) {
                                reporting = ReportTarget(id: row.id)
                            }
                            if row.id != rows.last?.id { RowDivider() }
                        }
                    }
                }
            }
        }
        .sheet(item: $reporting) { target in
            ReportSheet(api: api, subject: .user, subjectId: target.id, title: "Report review")
        }
    }

    private var empty: some View {
        HStack(spacing: 12) {
            Text("None of your friends or clubs have this one yet.")
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            ShareLink(item: AppConfig.webURL.appending(path: "books/\(bookId.uuidString.lowercased())")) {
                Label("Share it", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.smallPill)
        }
    }

    private func meetingLine(_ club: BookClubContext, _ meeting: BookMeeting) -> String {
        let day = meeting.date.map { $0.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) } ?? ""
        // The pace note ("you'll be about 63% in") is already on the progress card above.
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
                        Text(meetingLine(club, meeting)).font(.caption).foregroundStyle(Theme.inkFaint)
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
    var filterProfanity = true
    var onReport: () -> Void
    @State private var revealed = false

    private var tags: [String] {
        guard let review = row.review else { return [] }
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
                if let review = row.review, let text = review.review, !text.isEmpty {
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
/// the club page's RaceLineView, fed by the people on this page.
struct BookRaceLine: View {
    struct Face {
        let name: String
        let avatarUrl: String?
    }

    let rows: [RaceRow]
    let faces: [UUID: Face]
    let me: UUID?

    private let photo: CGFloat = 26
    private let step: CGFloat = 28

    var body: some View {
        let markers = RaceRow.markers(rows)
        let tallest = CGFloat(markers.map(\.stack).max() ?? 0)
        let passed = RaceRow.passedYou(rows, me: me)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let usable = max(1, geo.size.width - photo)
                ZStack(alignment: .bottomLeading) {
                    Capsule().fill(Theme.surfaceSunken)
                        .frame(height: 5)
                        .padding(.horizontal, photo / 2)
                        .padding(.bottom, 10)
                    ForEach(markers) { marker in
                        face(marker.row.userId)
                            .offset(x: CGFloat(marker.row.position / 100) * usable, y: -(CGFloat(marker.stack) * step))
                            .zIndex(marker.row.userId == me ? 10 : Double(5 - marker.stack))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .frame(height: photo + 4 + tallest * step)
            .accessibilityElement()
            .accessibilityLabel(markers.map { "\(name($0.row.userId)) \($0.row.finished ? "finished" : "\(Int($0.row.position))%")" }.joined(separator: ", "))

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

    private func name(_ id: UUID) -> String { id == me ? "You" : (faces[id]?.name ?? "A clubmate") }
    private func firstName(_ id: UUID) -> String {
        faces[id]?.name.split(separator: " ").first.map(String.init) ?? "Someone"
    }
}

// MARK: - About this book

/// Description (five lines, then "Read more"), the facts (pages, year, audiobook length) and the series.
struct BookAboutCard: View {
    let api: AuroraAPI
    let bookId: UUID
    let details: BookDetails
    @State private var expanded = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Fact: Identifiable {
        let value: String
        let label: String
        var id: String { label }
    }

    private var facts: [Fact] {
        var facts: [Fact] = []
        if let pages = details.pageCount, pages > 0 { facts.append(Fact(value: pages.formatted(), label: "pages")) }
        if let year = details.publishedYear { facts.append(Fact(value: String(year), label: "published")) }
        if let audio = details.audioSeconds, audio > 0 { facts.append(Fact(value: LogProgressSheet.hmWords(audio), label: "audiobook")) }
        return facts
    }

    var body: some View {
        let facts = self.facts
        BookPageCard(title: "About this book") {
            if let description = details.description, !description.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        .lineSpacing(3)
                        .lineLimit(expanded ? nil : 5)
                        .fixedSize(horizontal: false, vertical: true)
                    if description.count > 220 {
                        Button(expanded ? "Show less" : "Read more") {
                            withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    }
                }
            } else {
                Text("No description for this one yet.").font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            if !facts.isEmpty {
                RowDivider()
                if typeSize.isAccessibilitySize {
                    // One fact a line ("248 pages"): side by side the labels broke ("pub-lished").
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(facts) { fact in
                            (Text(fact.value).font(Theme.display(18)).foregroundColor(Theme.ink)
                                + Text(" " + fact.label).font(.caption).foregroundColor(Theme.inkFaint))
                                .accessibilityElement(children: .combine)
                        }
                    }
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(facts) { fact in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(fact.value).font(Theme.display(18)).foregroundStyle(Theme.ink)
                                Text(fact.label).font(.caption).foregroundStyle(Theme.inkFaint)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            SeriesLineView(api: api, bookId: bookId, alignment: .leading)
            if let credit = details.descriptionCredit {
                Text(credit).font(.caption).foregroundStyle(Theme.inkFaint).tint(Theme.inkMuted)
            }
        }
    }
}

extension BookDetails {
    /// Anything for "About this book" to show.
    var hasAbout: Bool {
        description?.isEmpty == false || (pageCount ?? 0) > 0 || publishedYear != nil || (audioSeconds ?? 0) > 0
    }
}

// MARK: - What readers say

/// Book Worms readers (numbers only, no names), Open Library and Google Books ratings side
/// by side, each with its source named and linked. Matches the website's card.
struct WhatReadersSayView: View {
    let ratings: BookRatings?
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let pace = ["slow": "slow-paced", "medium": "medium-paced", "fast": "fast-paced"]

    var body: some View {
        if let ratings, !ratings.isEmpty {
            BookPageCard(title: "What readers say") {
                // One source under another at accessibility sizes: three columns broke
                // "ratings" into "rat-ings" and "Library" into "Li-brar-y".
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
                                   note: "\(ol.count.formatted()) \(ol.count == 1 ? "rating" : "ratings")", link: URL(string: ol.url))
                        } else {
                            source(value: BookPageCopy.compactCount(ol.wantToRead ?? 0), star: false, name: "Open Library",
                                   note: "want to read it", link: URL(string: ol.url))
                        }
                    }
                    if let google = ratings.google {
                        source(value: String(format: "%.1f", google.average), name: "Google Books",
                               note: "\(google.count.formatted()) \(google.count == 1 ? "rating" : "ratings")", link: google.url.flatMap(URL.init))
                    }
                }
                if let footnote = footnote(ratings) {
                    Text(footnote).font(.caption).foregroundStyle(Theme.inkFaint).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func footnote(_ ratings: BookRatings) -> String? {
        var parts: [String] = []
        if let bw = ratings.bookWorms {
            let words = bw.moods + [bw.pace.flatMap { Self.pace[$0] }].compactMap { $0 }
            if !words.isEmpty { parts.append("Book Worms readers call it \(words.joined(separator: ", ")).") }
        }
        if let ol = ratings.openLibrary, ol.count > 0, let want = ol.wantToRead, want > 0 {
            parts.append("\(want.formatted()) want to read it on Open Library.")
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

// MARK: - Reading log

/// Your log entries, newest first: the latest three, the rest behind "Show all".
struct BookReadingLogCard: View {
    let events: [ProgressEvent]
    var startedOn: String?
    var today: String
    var onUndo: (ProgressEvent) -> Void
    @State private var showsAll = false

    private let shown = 3

    var body: some View {
        let visible = showsAll ? events : Array(events.prefix(shown))
        BookPageCard(title: "Reading log") {
            if let startedOn {
                Text("Started \(BookPageCopy.shortDay(startedOn, today: today))").font(.caption).foregroundStyle(Theme.inkFaint)
            }
        } content: {
            if events.isEmpty {
                Text("Your log entries will show up here.").font(.footnote).foregroundStyle(Theme.inkMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, event in
                        row(event, previous: index + 1 < events.count ? events[index + 1] : nil)
                        if index < visible.count - 1 { RowDivider() }
                    }
                }
                if events.count > shown {
                    Button(showsAll ? "Show fewer" : "Show all \(events.count)") {
                        withAnimation(.easeInOut(duration: 0.2)) { showsAll.toggle() }
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private func detail(_ event: ProgressEvent, previous: ProgressEvent?) -> String {
        var parts: [String] = []
        if let delta = BookPageCopy.pagesDelta(page: event.page, previousPage: previous?.page) { parts.append(delta) }
        if event.page != nil || event.positionSeconds != nil { parts.append("\(Int(event.percent.rounded(.down)))%") }
        if let chapter = event.chapterLabel, !chapter.isEmpty { parts.append(chapter) }
        return parts.joined(separator: " · ")
    }

    private func row(_ event: ProgressEvent, previous: ProgressEvent?) -> some View {
        let extra = detail(event, previous: previous)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(event.summary).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    .lineLimit(1).layoutPriority(1) // "Page 161" stays on one line
                if !extra.isEmpty {
                    Text(extra).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(2)
                }
                if let note = event.note, !note.isEmpty {
                    Text(note).font(.footnote).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Text(Timestamp.short(event.createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
            Button("Undo") { onUndo(event) }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("Delete this entry")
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

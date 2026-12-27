import Foundation
import Observation
import ReaderKit
import SwiftUI

/// What the reader's clubs said about the open book, on its pages: the marks `ClubFeed` reads,
/// where each one is in this copy, and saying something back.
@MainActor
@Observable
final class ClubMarks {
    let feed: ClubFeed
    var clubs: [BookClubRead] { feed.clubs }
    /// The comment being written (its sheet is open).
    var draft: PassageDraft?
    /// The mark that was tapped (its sheet is open).
    var opened: OpenedMark?
    var showsSettings = false
    /// "Posted to Thursday Night Readers", or why something wasn't saved.
    private(set) var notice: String?

    /// The page on screen, in the measures the database uses.
    struct Page: Equatable {
        var chapter: Int
        /// The text it shows (canonical, end exclusive), and how many pages of it are side by side.
        var text: Range<Int>
        var pages: Int
        /// Looking around away from their place: that isn't reading.
        var isBrowsing: Bool
        /// The book page, from 1, once it can be estimated.
        var number: Int?
        var count: Int?
    }

    var api: AuroraAPI? { feed.api }
    @ObservationIgnored private var session: BookSession?
    @ObservationIgnored private var page: Page?
    /// How far the reader's saved place is.
    @ObservationIgnored private var place: () -> Double = { 0 }
    /// Where each contents entry starts, with its title.
    @ObservationIgnored private var chapters: () -> [(title: String, startPercent: Double)] = { [] }
    @ObservationIgnored private var chapterTitle: (Position) -> String? = { _ in nil }
    @ObservationIgnored private var pageBefore: (Position) -> Position? = { _ in nil }
    @ObservationIgnored private var redraw: () -> Void = {}

    /// An emoji just left, on the page before it's saved.
    @ObservationIgnored private var pending: [ClubFeed.Mark] = []
    /// Where a passage's words are in this copy. Nil once looked for and not found.
    @ObservationIgnored private var places: [UUID: PassagePlace?] = [:]
    @ObservationIgnored private var placing = false
    @ObservationIgnored private var prefs = ClubMarkPrefs.load()

    /// How far from what's showing words are looked up: a few pages' worth either way.
    private static let nearby = 8.0

    /// Whether a passage is close enough to look up. Measured from both ends of what's showing:
    /// in a short book, two facing pages alone are more than `nearby` long.
    static func isNear(_ percent: Double, showing: (from: Double, to: Double)) -> Bool {
        percent >= showing.from - nearby && percent <= showing.to + nearby
    }

    /// The database keeps two decimals, rounded up: this much less is surely inside the passage.
    private static let step = 0.011

    init(api: AuroraAPI?) {
        feed = ClubFeed(api: api)
    }

    /// The book is open and measured.
    func start(
        session: BookSession, bookId: UUID?,
        place: @escaping () -> Double,
        chapters: @escaping () -> [(title: String, startPercent: Double)],
        chapterTitle: @escaping (Position) -> String?,
        pageBefore: @escaping (Position) -> Position?,
        redraw: @escaping () -> Void
    ) {
        self.session = session
        self.place = place
        self.chapters = chapters
        self.chapterTitle = chapterTitle
        self.pageBefore = pageBefore
        self.redraw = redraw
        feed.start(bookId: bookId, reached: { [weak self] in self?.reached }, onChange: { [weak self] in
            self?.redraw()
            self?.findPlaces()
        })
    }

    /// Whether the panel and the comment button are there.
    var isOn: Bool { api != nil && !clubs.isEmpty }

    // MARK: - Where the reader is

    func pageChanged(_ page: Page) {
        self.page = page
        guard session != nil else { return }
        feed.moved()
        findPlaces()
    }

    /// The app came back.
    func resume() {
        feed.refresh()
    }

    func prefsChanged() {
        let now = ClubMarkPrefs.load()
        guard now != prefs else { return }
        prefs = now
        redraw()
    }

    /// How far the end of the page on screen is; nil while only looking around.
    private var reached: Double? {
        guard let page, !page.isBrowsing else { return nil }
        return percent(page.chapter, page.text.upperBound)
    }

    /// A place in the text as a percent, never rounded down.
    private func percent(_ chapter: Int, _ offset: Int) -> Double? {
        guard let progress = session?.progress, progress.total > 0 else { return nil }
        let characters = progress.characters(at: Position(index: chapter, offset: offset))
        return Passages.up(Double(characters) / Double(progress.total) * 100)
    }

    // MARK: - Finding the words in this copy

    private func findPlaces() {
        guard !placing, let session, let progress = session.progress, progress.total > 0, let page else { return }
        let showing = (
            from: progress.percent(at: Position(index: page.chapter, offset: page.text.lowerBound)),
            to: progress.percent(at: Position(index: page.chapter, offset: page.text.upperBound))
        )
        let wanted = feed.marks.compactMap { mark -> (id: UUID, quote: String, near: Double)? in
            guard let quote = mark.passage.quote, places[mark.passage.id] == nil,
                  Self.isNear(mark.passage.anchorPercent, showing: showing) else { return nil }
            return (mark.passage.id, quote, mark.passage.anchorPercent)
        }
        guard !wanted.isEmpty else { return }
        let total = Double(progress.total)
        let lengths = progress.chapterLengths
        let near = lengths.indices.compactMap { index -> (index: Int, from: Double, to: Double)? in
            let from = Double(progress.chapterStart(index)) / total * 100
            let to = from + Double(lengths[index]) / total * 100
            let isNear = wanted.contains { from <= $0.near + PassageFinder.reach && to >= $0.near - PassageFinder.reach }
            return isNear && lengths[index] > 0 ? (index, from, to) : nil
        }
        let document = session.document
        placing = true
        Task {
            let found = await Task.detached(priority: .utility) { () -> [UUID: PassagePlace] in
                var chapters: [PassageChapter] = []
                for chapter in near {
                    guard let words = ReadAlongBook.words(of: document, in: chapter.index) else { continue }
                    chapters.append(PassageChapter(index: chapter.index, words: words, length: lengths[chapter.index], from: chapter.from, to: chapter.to))
                }
                return Dictionary(uniqueKeysWithValues: wanted.compactMap { passage in
                    PassageFinder.find(quote: passage.quote, near: passage.near, in: chapters).map { (passage.id, $0) }
                })
            }.value
            for passage in wanted { places.updateValue(found[passage.id], forKey: passage.id) }
            placing = false
            redraw()
            // The page may have moved on meanwhile.
            findPlaces()
        }
    }

    // MARK: - On the page

    /// The marks in a chapter, for its pages to draw.
    func spans(inChapter chapter: Int) -> [ClubMarkSpan] {
        guard let progress = session?.progress, progress.total > 0 else { return [] }
        let starts = chapters().map(\.startPercent)
        let read = max(place(), reached ?? 0)
        // One just saved is in both for a moment.
        let unsaved = pending.filter { new in !feed.marks.contains { $0.club.id == new.club.id && $0.passage.quote == new.passage.quote } }
        return (feed.marks + unsaved).compactMap { mark in
            let passage = mark.passage
            let end = starts.first { $0 >= passage.anchorPercent - Self.step } ?? 100
            guard prefs.marks(passage, chapterEnd: end - Self.step, reached: read),
                  let chip = ClubMarkChip(passage, showsReactions: prefs.reactions) else { return nil }
            if passage.quote != nil {
                // Not looked for yet: it comes with the next redraw.
                guard let looked = places[passage.id] else { return nil }
                if let place = looked {
                    guard place.chapter == chapter else { return nil }
                    return ClubMarkSpan(id: passage.id, range: NSRange(location: place.offset, length: place.length), chip: chip)
                }
            }
            // Beside the last line it's about.
            let at = progress.position(atPercent: max(passage.fromPercent, passage.anchorPercent - Self.step))
            guard at.index == chapter else { return nil }
            return ClubMarkSpan(id: passage.id, range: NSRange(location: max(0, at.offset - 1), length: 0), chip: chip)
        }
    }

    func open(_ id: UUID) {
        // One still being saved has nothing to open yet.
        guard let mark = feed.marks.first(where: { $0.id == id }) else { return }
        Haptics.tap()
        opened = OpenedMark(passage: mark.passage, club: mark.club, reached: reached)
    }

    // MARK: - Leaving one

    /// Leaves an emoji on selected words, for the club last written to.
    func react(_ kind: String, to selected: SelectedText) {
        guard let api, let club = ClubMarkPrefs.pick(clubs, last: UserDefaults.standard.string(forKey: ClubMarkPrefs.clubKey)),
              let spot = spot(for: selected) else { return }
        Haptics.tap()
        let shown = ClubFeed.Mark(
            passage: Passage(id: UUID(), kind: spot.kind.rawValue, quote: spot.quote, label: spot.label, fromPercent: spot.from,
                             anchorPercent: spot.to, createdAt: "", commentCount: 0,
                             reactions: [Passage.Tally(kind: kind, count: 1, mine: true)]),
            club: club
        )
        // On the same words as a clubmate's mark it joins that one, so there is nothing new to show.
        if !feed.marks.contains(where: { $0.club.id == club.id && $0.passage.quote != nil && $0.passage.quote == spot.quote }) {
            places[shown.passage.id] = .some(PassagePlace(chapter: selected.chapter, offset: selected.offset, length: selected.length))
            pending.append(shown)
            redraw()
        }
        Task {
            do {
                let id = try await api.markPassage(clubBookId: club.id, spot: spot, reaction: kind)
                // The words are known here already: no need to look for them.
                if places[id] == nil { places[id] = places[shown.passage.id] }
                await feed.refreshed()
                if clubs.count > 1 { show("Shared with \(club.club.name)") }
            } catch {
                show((error as? SocialError)?.errorDescription ?? "Couldn't save your reaction. Try again when you're online.")
            }
            pending.removeAll { $0.passage.id == shown.passage.id }
            redraw()
        }
    }

    /// Opens the sheet for a comment on selected words, or on the page they're on.
    func comment(on selected: SelectedText) {
        guard let spot = spot(for: selected) else { return }
        let words = spot.kind == .text
            ? PassageDraft.Scope(label: "This sentence", spot: spot)
            : PassageDraft.Scope(label: "This passage", detail: placeText(spot), spot: spot)
        draft = PassageDraft(title: "Comment", scopes: [words] + pageScopes(short: true))
    }

    /// What the comment button offers: the page, the last two, the chapter.
    var choices: [PassageDraft.Scope] {
        pageScopes(short: false) + [chapterScope].compactMap { $0 }
    }

    func comment(on picked: PassageDraft.Scope) {
        let all = choices
        draft = PassageDraft(title: "Comment", scopes: all, picked: all.firstIndex(of: picked) ?? 0)
    }

    func posted(to club: BookClubRead) {
        show("Posted to \(club.club.name)")
        feed.refresh()
    }

    private func show(_ text: String) {
        notice = text
        Task {
            try? await Task.sleep(for: .seconds(3))
            if notice == text { notice = nil }
        }
    }

    // MARK: - Spots

    private func spot(for selected: SelectedText) -> PassageSpot? {
        guard selected.length > 0,
              let from = percent(selected.chapter, selected.offset),
              let to = percent(selected.chapter, selected.offset + selected.length) else { return nil }
        let words = QuoteCopy.clean(selected.text)
        let label = chapterTitle(Position(index: selected.chapter, offset: selected.offset))
        // More than the club keeps of a book's words: the place without them.
        guard words.unicodeScalars.count <= Passages.maxQuote else { return PassageSpot(kind: .pages, from: from, to: to, label: label) }
        return PassageSpot(kind: .text, from: from, to: to, label: label, quote: words)
    }

    private func pageScopes(short: Bool) -> [PassageDraft.Scope] {
        guard let page, let from = percent(page.chapter, page.text.lowerBound), let to = percent(page.chapter, page.text.upperBound) else { return [] }
        let start = Position(index: page.chapter, offset: page.text.lowerBound)
        let label = chapterTitle(Position(index: page.chapter, offset: max(page.text.lowerBound, page.text.upperBound - 1)))
        func scope(_ title: String, from: Double, pages: Int) -> PassageDraft.Scope {
            PassageDraft.Scope(label: title, detail: pagesText(last: page.pages, count: pages),
                               spot: PassageSpot(kind: .pages, from: from, to: to, label: label))
        }
        if page.pages > 1 { return [scope("These 2 pages", from: from, pages: 2)] }
        var scopes = [scope("This page", from: from, pages: 1)]
        if let before = pageBefore(start), let from = percent(before.index, before.offset) {
            scopes.append(scope(short ? "2 pages" : "Last 2 pages", from: from, pages: 2))
        }
        return scopes
    }

    /// The chapter the page is in, to its end: clubmates see it once they finish it.
    private var chapterScope: PassageDraft.Scope? {
        guard let page, let progress = session?.progress, progress.total > 0 else { return nil }
        let here = Double(progress.characters(at: Position(index: page.chapter, offset: page.text.lowerBound))) / Double(progress.total) * 100
        let entries = chapters()
        guard let i = entries.lastIndex(where: { $0.startPercent <= here + 0.000_1 }) else { return nil }
        let from = entries[i].startPercent
        let to = entries.first { $0.startPercent > here + 0.000_1 }?.startPercent ?? 100
        let title = entries[i].title
        return PassageDraft.Scope(label: "This chapter", detail: title,
                                  spot: PassageSpot(kind: .chapter, from: Passages.up(from), to: Passages.up(to), label: title))
    }

    /// "Page 3", "Pages 2 to 3", by this copy's own pages.
    private func pagesText(last shown: Int, count: Int) -> String? {
        guard let number = page?.number else { return nil }
        let last = number + shown - 1
        let first = max(1, last - count + 1)
        return first == last ? "Page \(last)" : "Pages \(first) to \(last)"
    }

    private func placeText(_ spot: PassageSpot) -> String {
        Passages.pagesText(from: spot.from, to: spot.to, totalPages: page?.count)
    }

    var pageCount: Int? { page?.count }
}

// MARK: - In the reader

/// The sheets and the notice club marks bring up, hung off the reader's background like
/// `ReaderQuoteSheets`.
struct ClubMarkSheets: ViewModifier {
    @Bindable var marks: ClubMarks
    @AppStorage(ClubMarkPrefs.showKey) private var show = true
    @AppStorage(ClubMarkPrefs.reactionsKey) private var reactions = true
    @AppStorage(ClubMarkPrefs.waitKey) private var waits = false

    func body(content: Content) -> some View {
        content
            .modifier(PassageSheets(feed: marks.feed, totalPages: marks.pageCount, draft: $marks.draft, opened: $marks.opened,
                                    onPosted: marks.posted))
            .sheet(isPresented: $marks.showsSettings) { ClubMarksSheet() }
            .onChange(of: [show, reactions, waits]) { marks.prefsChanged() }
    }
}

/// "Posted to Thursday Night Readers", over the page for a moment.
struct ClubMarkNotice: View {
    let marks: ClubMarks

    var body: some View {
        ZStack {
            if let notice = marks.notice {
                Label(notice, systemImage: "bubble.left")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(3)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .readerGlass(in: Capsule())
                    .transition(.opacity)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .settles(on: marks.notice)
        .allowsHitTesting(false)
    }
}

/// The comment button beside the bookmark, for whole pages: what to comment on, and how
/// clubmates' marks show.
struct ClubCommentButton: View {
    let marks: ClubMarks
    var size: CGFloat = 44
    @State private var picking = false
    /// Picked in the menu, opened once the menu is gone: a sheet can't come up over it.
    @State private var picked: Picked?

    private enum Picked {
        case scope(PassageDraft.Scope)
        case settings
    }

    var body: some View {
        ReaderBarButton(systemImage: "bubble.left", label: "Comment to your club", isOn: picking, fillsWhenOn: true, size: size) {
            picking = true
        }
        .popover(isPresented: $picking) {
            menu
                .presentationCompactAdaptation(.popover)
                .onDisappear(perform: go)
        }
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Comment on")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.inkMuted)
                .padding(.vertical, 8)
                .accessibilityAddTraits(.isHeader)
            ForEach(marks.choices) { choice in
                row(choice.label, detail: choice.detail, bold: true) { picked = .scope(choice) }
            }
            Divider().overlay(Theme.line).padding(.vertical, 4)
            row("Club marks", detail: nil, bold: false) { picked = .settings }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(minWidth: 268, maxWidth: 340)
        .fixedSize(horizontal: true, vertical: true)
        .foregroundStyle(Theme.ink)
    }

    private func row(_ title: String, detail: String?, bold: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            picking = false
        } label: {
            HStack(spacing: 16) {
                Text(title).font(bold ? .body.weight(.semibold) : .subheadline)
                Spacer(minLength: 0)
                if let detail {
                    Text(detail).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(1)
                } else if !bold {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                }
            }
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(bold ? "Opens a comment" : "How clubmates' marks show")
    }

    private func go() {
        defer { picked = nil }
        switch picked {
        case .scope(let scope): marks.comment(on: scope)
        case .settings: marks.showsSettings = true
        case nil: break
        }
    }
}

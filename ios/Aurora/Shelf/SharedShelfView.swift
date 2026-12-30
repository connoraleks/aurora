import SwiftUI
import UIKit

// Shelves worth sharing, as they show: a shelf's own page for its owner, for the people who can
// see the owner's library and for someone who only has its link, and the row a shared shelf gets
// in Friends' Activity. Same as src/app/(app)/shelves/[id]/page.tsx, src/components/
// shared-shelf.tsx and shelf-feed-row.tsx on the website, in one column.

/// What you just did to a shelf on its page (a cheer, a reply), so its row in Activity agrees at
/// once instead of after its next load.
@MainActor
@Observable
final class ShelfNews {
    static let shared = ShelfNews()

    private var latest: [UUID: Kept] = [:]

    private struct Kept {
        let shelf: SharedShelf
        let at: Date
    }

    func note(_ shelf: SharedShelf) {
        latest[shelf.id] = Kept(shelf: shelf, at: Date())
    }

    /// The shelf to show: its own covers, with the cheers and replies noted here when those
    /// are newer than what the screen loaded.
    func current(_ shelf: SharedShelf, loadedAt: Date?) -> SharedShelf {
        guard let kept = latest[shelf.id], kept.at > (loadedAt ?? .distantPast) else { return shelf }
        var next = shelf
        next.cheers = kept.shelf.cheers
        next.replyCount = kept.shelf.replyCount
        next.lastReply = kept.shelf.lastReply
        return next
    }
}

// MARK: - The page

/// One shelf on its own page, for whoever may open it: its owner (who sets who can see it,
/// numbers it, writes a note on each book and shares it), the people who can see the owner's
/// library (who cheer, answer, add its books, save a copy and suggest one), and someone signed
/// in who only has its link.
struct SharedShelfView: View {
    let api: AuroraAPI
    let route: ShelfRoute

    @State private var shelf: SharedShelf?
    @State private var me: UUID?
    @State private var filterProfanity = true
    /// Who can see your library (Settings > Privacy), which a shelf follows until it says otherwise.
    @State private var librarySetting: String?
    @State private var loaded = false
    /// The last load failed (no connection), as against a shelf that is gone.
    @State private var failed = false
    @State private var jumped = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let shelf {
                        if shelf.viewer == .owner {
                            OwnShelfCards(api: api, shelf: bound(shelf), me: me, filterProfanity: filterProfanity,
                                          librarySetting: librarySetting) { await load() }
                        } else {
                            TheirShelfCards(api: api, shelf: bound(shelf), me: me, filterProfanity: filterProfanity,
                                            reload: { await load() }, toReplies: { jump(proxy) })
                        }
                    } else if !loaded {
                        LoadingPanels(heights: [220, 160, 320])
                    } else if failed {
                        TryAgainView(message: "Couldn't load this shelf. Check your connection and try again.") { await load() }
                            .frame(maxWidth: .infinity)
                    } else {
                        EmptyNote("That shelf isn't there anymore", detail: "It was deleted, or its owner changed who can see it.")
                            .glassPanel()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: loaded) { _, now in
                // A reply's notification and Activity's reply button open the page at the replies.
                guard now, route.replies, !jumped else { return }
                jumped = true
                jump(proxy)
            }
        }
        .coverBackdrop(shelf?.books.first?.book.coverURL)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .usageScreen("Shelf")
        .refreshable { await load() }
        .task(id: route.id) { await load() }
    }

    /// The loaded shelf as something a card can change before the server answers.
    private func bound(_ current: SharedShelf) -> Binding<SharedShelf> {
        Binding(get: { shelf ?? current }, set: { shelf = $0 })
    }

    private func jump(_ proxy: ScrollViewProxy) {
        Task {
            // Once the cards are laid out.
            try? await Task.sleep(for: .milliseconds(200))
            Motion.run { proxy.scrollTo(ShelfRepliesCard.anchor, anchor: .top) }
        }
    }

    private func load() async {
        async let fresh = api.shelfPage(route.id)
        async let profile = api.editableProfile()
        async let choice = api.publicPageChoice()
        me = try? await api.currentUserId()
        do {
            let answer = try await fresh
            shelf = answer
            failed = false
            if let answer, answer.viewer != .owner { ShelfNews.shared.note(answer) }
        } catch {
            // A failed reload keeps the shelf already showing, rather than reading as gone.
            failed = shelf == nil
        }
        if let p = try? await profile { filterProfanity = p.filterProfanity }
        if let c = try? await choice { librarySetting = c.shelfVisibility }
        loaded = true
    }
}

// MARK: - Pieces both kinds of page share

/// One book on a shelf's page, wherever the shelf shows: its number on a numbered shelf, the
/// cover, title, author, the owner's note and who suggested it. `trailing` is what stands at
/// its right edge (your mark, Add, the owner's handle); `under` goes below the note (the
/// owner's Edit). Same as ShelfBookRow on the website.
struct ShelfBookRow<Under: View, Trailing: View>: View {
    let entry: SharedShelf.Book
    /// Its place, on a numbered shelf.
    var number: Int? = nil
    var filterProfanity = true
    @ViewBuilder var under: () -> Under
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let number {
                Text("\(number)")
                    .font(Theme.display(20))
                    .monospacedDigit()
                    .foregroundStyle(Theme.accent)
                    .frame(minWidth: 24)
                    .accessibilityLabel("Number \(number)")
            }
            BookCoverLink(bookId: entry.book.id, book: entry.book, width: 40)
            VStack(alignment: .leading, spacing: 3) {
                BookPageLink(bookId: entry.book.id) {
                    Text(entry.book.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !entry.book.authors.isEmpty {
                    Text(entry.book.authors.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(Theme.inkFaint)
                        .lineLimit(1)
                }
                if let note = entry.note, !note.isEmpty {
                    Text(DiscussionCopy.display(note, filter: filterProfanity))
                        .font(.footnote)
                        .foregroundStyle(Theme.inkMuted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let who = entry.suggestedBy {
                    Text("Suggested by \(Words.firstName(who.displayName))")
                        .font(.caption)
                        .foregroundStyle(Theme.inkFaint)
                }
                under()
            }
            trailing()
        }
        .padding(.vertical, 10)
    }
}

/// Where a book of somebody else's shelf stands in your own library: "Read", "Reading, 41%",
/// "On your list".
struct ShelfMark: View {
    let mine: SharedShelf.Book.Mine

    var body: some View {
        let read = mine.status == "finished"
        let reading = mine.status == "reading"
        HStack(spacing: 3) {
            if read {
                Image(systemName: "checkmark").font(.caption2.weight(.bold)).accessibilityHidden(true)
            }
            Text(ShelfWords.mark(mine) ?? "")
        }
        .font(read || reading ? .caption.weight(.semibold) : .caption)
        .foregroundStyle(read ? Theme.accent : reading ? Theme.inkMuted : Theme.inkFaint)
        .padding(.top, 2)
    }
}

/// Your mark beside a book of somebody else's shelf, or "Add" for one you don't have: it goes
/// on your Want to read.
private struct ShelfMarkOrAdd: View {
    let api: AuroraAPI
    let entry: SharedShelf.Book
    let added: () async -> Void

    @Environment(ShelfModel.self) private var library
    @State private var adding = false
    @State private var done = false
    @State private var error: String?

    var body: some View {
        Group {
            if let mine = entry.mine {
                ShelfMark(mine: mine)
            } else if done {
                ShelfMark(mine: SharedShelf.Book.Mine(status: "want_to_read"))
            } else {
                Button(adding ? "Adding\u{2026}" : "+ Add") { add() }
                    .buttonStyle(.smallPill)
                    .fixedSize()
                    .disabled(adding)
                    .accessibilityLabel("Add \(entry.book.title) to Want to read")
            }
        }
        .errorAlert($error)
    }

    private func add() {
        adding = true
        Task {
            let ok = await performed($error) { _ = try await api.shelve(bookId: entry.book.id, status: "want_to_read", via: .other) }
            adding = false
            guard ok else { return }
            done = true
            Haptics.success()
            await library.refresh()
            await added()
        }
    }
}

/// Where a copy came from, with a way back to it while it can still be opened.
private struct ShelfCopiedFrom: View {
    let from: SharedShelf.CopiedFrom

    var body: some View {
        let words = Text(ShelfWords.copiedFromText(from)).font(.footnote)
        if let source = from.shelf {
            NavigationLink(value: ShelfRoute(id: source.id)) {
                words
                    .underline()
                    .foregroundStyle(Theme.inkMuted)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                    .padding(.vertical, -8)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens that shelf")
        } else {
            words.foregroundStyle(Theme.inkMuted)
        }
    }
}

/// The thread under a shelf, always open on its page. Friends and clubmates write; anyone who
/// can see the shelf's cheers reads. The thread itself is the one under a review (ReplyThread).
private struct ShelfRepliesCard: View {
    /// What the page scrolls to when it is opened at the replies.
    static let anchor = "replies"

    let api: AuroraAPI
    let shelf: SharedShelf
    let me: UUID?
    let filterProfanity: Bool
    let reload: () async -> Void

    var body: some View {
        BookPageCard(title: "Replies", aside: {
            if !shelf.replies.isEmpty {
                Text("\(shelf.replies.count)").font(.footnote.monospacedDigit()).foregroundStyle(Theme.inkFaint)
            }
        }) {
            ReplyThread(
                api: api, replies: shelf.replies, owner: shelf.owner, ownerBadge: "Shelf owner", reportSubject: .shelfReply,
                me: me, filterProfanity: filterProfanity, canWrite: shelf.canAnswer, limit: ShelfWords.replyMax,
                empty: ShelfWords.emptyReplies(mine: shelf.viewer == .owner, canAnswer: shelf.canAnswer,
                                               ownerFirstName: Words.firstName(shelf.owner.displayName)),
                post: { words in try await api.postShelfReply(shelfId: shelf.id, body: words) },
                remove: { id in try await api.deleteShelfReply(id) },
                reload: reload
            )
        }
    }
}

// MARK: - Somebody else's shelf

/// A friend's shelf (or one you only have the link to): what it is and how much of it you've
/// read, the cheers, what you can do with it, the replies, and the books with your own marks.
private struct TheirShelfCards: View {
    let api: AuroraAPI
    @Binding var shelf: SharedShelf
    let me: UUID?
    let filterProfanity: Bool
    let reload: () async -> Void
    let toReplies: () -> Void

    @Environment(ShelfModel.self) private var library
    @Environment(BookActions.self) private var notes: BookActions?
    @State private var busy = false
    @State private var said: String?
    @State private var error: String?
    @State private var suggesting = false
    @State private var reporting = false
    @State private var showAll = false
    @State private var opened: ShelfRoute?

    private var first: String { Words.firstName(shelf.owner.displayName) }
    /// Somebody who only has the link reads the shelf; the cheers and the thread are for the owner's people.
    private var social: Bool { shelf.viewer == .friend }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header.boxed()
            if social {
                ShelfRepliesCard(api: api, shelf: shelf, me: me, filterProfanity: filterProfanity, reload: reload)
                    .id(ShelfRepliesCard.anchor)
                    .boxed()
            }
            books.boxed()
        }
        .sheet(isPresented: $suggesting) {
            SuggestBookSheet(api: api, shelf: shelf) {
                said = "Sent. \(first) decides whether it goes on."
                Task { await reload() }
            }
        }
        .sheet(isPresented: $reporting) {
            ReportSheet(api: api, subject: .shelf, subjectId: shelf.id, title: "Report shelf")
        }
        .opensPage($opened)
        .errorAlert($error)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(shelf.name)
                    .font(Theme.display(28))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                RowAction(title: "Report") { reporting = true }
                    .accessibilityLabel("Report this shelf")
            }
            ownerLine
            if let about = shelf.description, !about.isEmpty {
                Text(DiscussionCopy.display(about, filter: filterProfanity))
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let from = shelf.copiedFrom { ShelfCopiedFrom(from: from) }
            if let progress = ShelfWords.progressText(count: shelf.count, myRead: shelf.myRead) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(progress).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    AuroraProgressBar(fraction: shelf.count > 0 ? Double(shelf.myRead ?? 0) / Double(shelf.count) : 0, height: 6)
                        .accessibilityHidden(true)
                }
            }
            if social { cheersAndReplies }
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private var ownerLine: some View {
        HStack(spacing: 8) {
            PersonLink(username: shelf.owner.username, reach: 10) {
                HStack(spacing: 8) {
                    SmallAvatar(url: shelf.owner.avatarUrl, name: shelf.owner.displayName, size: 24)
                    Text(first).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                }
            }
            Text("· \(ShelfWords.facts(count: shelf.count, numbered: shelf.numbered))")
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)
                .lineLimit(1)
        }
    }

    /// Side by side when both fit, else the replies under the cheers.
    private var cheersAndReplies: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                cheers
                repliesButton
            }
            VStack(alignment: .leading, spacing: 8) {
                cheers
                repliesButton
            }
        }
    }

    private var cheers: some View {
        CheerBar(counts: CheerCount.tally(shelf.cheers, viewer: me)) { cheer, give in
            toggleCheer(cheer, give: give)
        }
    }

    private var repliesButton: some View {
        Button(action: toReplies) { ReplyCountLabel(count: shelf.replyCount) }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the replies")
    }

    /// "Add 4 to Want to read", "Save a copy", "Suggest a book", and the suggestions of yours still waiting.
    private var actions: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 8) {
                if let add = ShelfWords.addMissingLabel(shelf.missing) {
                    Button(add) { addMissing() }.buttonStyle(.smallPill(selected: true))
                }
                Button("Save a copy") { saveCopy() }.buttonStyle(.smallPill)
                if shelf.canAnswer {
                    Button("Suggest a book") { suggesting = true }.buttonStyle(.smallPill)
                }
            }
            .disabled(busy)
            if busy {
                status("Working\u{2026}")
            } else if let said {
                status(said)
            }
            ForEach(shelf.suggestions) { waiting($0) }
        }
    }

    private func status(_ words: String) -> some View {
        Text(words)
            .font(.footnote)
            .foregroundStyle(Theme.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A book you suggested that the owner hasn't answered.
    private func waiting(_ suggestion: SharedShelf.Suggestion) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            (Text("You suggested ")
                + Text(suggestion.book.title).fontWeight(.medium).foregroundColor(Theme.ink)
                + Text(". \(first) hasn't answered yet."))
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            RowAction(title: "Take back") { takeBack(suggestion) }
                .disabled(busy)
        }
    }

    // MARK: The books

    private var books: some View {
        BookPageCard(title: "The books", aside: {
            Text("\(Words.possessive(first)) order").font(.caption).foregroundStyle(Theme.inkFaint)
        }) {
            if shelf.books.isEmpty {
                status("No books on this shelf yet.")
            } else {
                let shown = showAll ? shelf.books : Array(shelf.books.prefix(ShelfWords.booksShown))
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, entry in
                        ShelfBookRow(entry: entry, number: shelf.numbered ? index + 1 : nil, filterProfanity: filterProfanity,
                                     under: { EmptyView() },
                                     trailing: { ShelfMarkOrAdd(api: api, entry: entry, added: reload) })
                        if index < shown.count - 1 { RowDivider() }
                    }
                }
                if shelf.books.count > ShelfWords.booksShown {
                    RowDivider()
                    CardAction(showAll ? "Show fewer" : "Show all \(shelf.books.count)") {
                        Motion.run { showAll.toggle() }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
            }
        }
    }

    // MARK: Doing

    /// One thing at a time, with what it did said under the buttons.
    private func run(_ work: @escaping () async throws -> String?) {
        busy = true
        Task {
            do {
                let words = try await work()
                AchievementCenter.shared.somethingSaved()
                said = words
                await reload()
            } catch {
                self.error = ErrorText.reason(error, unknown: "That didn't work. Try again.")
            }
            busy = false
        }
    }

    private func addMissing() {
        let id = shelf.id
        run {
            let added = try await api.addShelfToList(id)
            await library.refresh()
            Haptics.success()
            return ShelfWords.addedMissingText(added)
        }
    }

    private func saveCopy() {
        let id = shelf.id
        run {
            let copy = try await api.saveShelfCopy(id)
            await library.reloadCollections()
            Haptics.success()
            notes?.show("Saved to your shelves. This copy is yours to change.")
            opened = ShelfRoute(id: copy)
            return nil
        }
    }

    private func takeBack(_ suggestion: SharedShelf.Suggestion) {
        run {
            try await api.withdrawShelfSuggestion(suggestion.id)
            return "Taken back."
        }
    }

    /// Shows the cheer at once, then saves; loads again only if saving fails.
    private func toggleCheer(_ cheer: Cheer, give: Bool) {
        guard let me else { return }
        let was = shelf
        let next = was.cheered(cheer, by: me, given: give)
        shelf = next
        ShelfNews.shared.note(next)
        Task {
            do {
                try await api.setShelfCheer(cheer, on: was.id, given: give)
                AchievementCenter.shared.somethingSaved()
            } catch {
                self.error = "Couldn't send that cheer."
                // Back to what the server has, here and in Activity.
                shelf = was
                ShelfNews.shared.note(was)
                await reload()
            }
        }
    }
}

/// "Suggest a book": find one, say why it belongs if you like, and send it to the shelf's owner.
struct SuggestBookSheet: View {
    let api: AuroraAPI
    let shelf: SharedShelf
    /// The suggestion went through.
    let sent: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var found: [BookCandidate] = []
    @State private var state = SearchState.idle
    @State private var book: BookCandidate?
    @State private var note = ""
    @State private var sending = false
    @State private var error: String?
    @FocusState private var searching: Bool
    @FocusState private var writing: Bool

    private enum SearchState { case idle, loading, done, failed }
    private static let resultsShown = 8

    private var owner: String { Words.firstName(shelf.owner.displayName) }
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var typed: Bool { trimmed.count >= SearchMatch.minQuery }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    (Text("For \(owner)'s shelf, ")
                        + Text(shelf.name).fontWeight(.medium).foregroundColor(Theme.ink)
                        + Text(". \(owner) decides whether it goes on."))
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    if let book {
                        picked(book)
                    } else {
                        searchField
                        results
                    }
                }
                .padding(20)
                .readableColumn(720)
            }
            .ambientBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Suggest a book")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .task(id: trimmed) { await search() }
            .onAppear { searching = true }
            .usageScreen("Find a book")
        }
        .sheetClose("Cancel", unsaved: TypedText.changed(note))
        .errorAlert($error)
    }

    // MARK: Pieces

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint).accessibilityHidden(true)
            TextField("Title, author or ISBN", text: $query)
                .focused($searching)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityLabel("Search for a book to suggest")
            ClearSearchButton(text: $query)
        }
        .glassField()
    }

    @ViewBuilder private var results: some View {
        let shown = Array(found.prefix(Self.resultsShown))
        if typed, !shown.isEmpty {
            BookPageCard(title: "Books") {
                DividedRows(shown) { candidate in
                    HStack(spacing: 12) {
                        bookLine(candidate, detail: candidate.publishedYear.map(String.init))
                        Button("Pick") { pick(candidate) }
                            .buttonStyle(.smallPill)
                            .fixedSize()
                            .accessibilityLabel("Pick \(candidate.title)")
                    }
                    .padding(.vertical, 8)
                }
                GoogleBooksCredit(books: shown)
            }
        }
        if !typed {
            hint("Search for the book you have in mind.")
        } else {
            switch state {
            case .idle, .loading: if shown.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12) }
            case .failed: hint("Book search isn't responding. Try again in a moment.")
            case .done: if shown.isEmpty { hint("No books match. Try fewer words.") }
            }
        }
    }

    private func bookLine(_ candidate: BookCandidate, detail: String?) -> some View {
        HStack(spacing: 12) {
            BookCoverView(title: candidate.title, author: candidate.authors.first, url: candidate.coverUrl.flatMap(URL.init(string:)), width: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                let facts = [candidate.authors.joined(separator: ", "), detail].compactMap { $0 }.filter { !$0.isEmpty }
                if !facts.isEmpty {
                    Text(facts.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    /// The book chosen, why it belongs, and Send.
    private func picked(_ candidate: BookCandidate) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                bookLine(candidate, detail: nil)
                RowAction(title: "Change") {
                    Motion.run { book = nil }
                    searching = true
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surfaceSunken))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
            VStack(alignment: .leading, spacing: 6) {
                (Text("Why it belongs ").fontWeight(.medium).foregroundColor(Theme.ink)
                    + Text("(optional)").foregroundColor(Theme.inkFaint))
                    .font(.subheadline)
                TextField("A line or two", text: $note, axis: .vertical)
                    .lineLimit(2 ... 5)
                    .focused($writing)
                    .glassField()
                    .accessibilityLabel("Why it belongs")
                    .onChange(of: note) { _, new in
                        if new.count > ShelfWords.noteMax { note = String(new.prefix(ShelfWords.noteMax)) }
                    }
            }
            HStack {
                Spacer()
                Button(sending ? "Sending\u{2026}" : "Send to \(owner)") { send() }
                    .buttonStyle(.pill)
                    .disabled(sending)
            }
        }
        .staysAboveKeyboard(while: writing)
    }

    // MARK: Doing

    private func pick(_ candidate: BookCandidate) {
        Motion.run { book = candidate }
        writing = true
    }

    private func send() {
        guard let book, !sending else { return }
        sending = true
        Task {
            let ok = await performed($error) {
                try await api.suggestShelfBook(shelfId: shelf.id, candidate: book, note: note, ownerName: shelf.owner.displayName)
            }
            sending = false
            guard ok else { return }
            Haptics.success()
            sent()
            dismiss()
        }
    }

    private func search() async {
        let q = trimmed
        guard typed else {
            found = []
            state = .idle
            return
        }
        state = .loading
        try? await Task.sleep(for: .milliseconds(300))
        if Task.isCancelled { return }
        // The quick half of the results first, as in Add a book.
        if let quick = try? await api.searchBooks(q, suggest: true), !Task.isCancelled, !quick.isEmpty { found = quick }
        if Task.isCancelled { return }
        do {
            let all = try await api.searchBooks(q)
            if Task.isCancelled { return }
            found = all
            state = .done
        } catch {
            if !Task.isCancelled { state = .failed }
        }
    }
}

// MARK: - Your own shelf

/// Your shelf's page: its name, the Sharing card, what friends suggested, their cheers and
/// replies once it is shared, and the books with your notes in your order.
private struct OwnShelfCards: View {
    let api: AuroraAPI
    @Binding var shelf: SharedShelf
    let me: UUID?
    let filterProfanity: Bool
    let librarySetting: String?
    let reload: () async -> Void

    @Environment(ShelfModel.self) private var library
    @State private var renaming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header.boxed()
            ShelfSharingCard(api: api, shelf: $shelf, librarySetting: librarySetting, reload: reload).boxed()
            if !shelf.suggestions.isEmpty {
                ShelfSuggestionsCard(api: api, shelf: shelf, filterProfanity: filterProfanity, reload: reload).boxed()
            }
            if shelf.sharedAt != nil || shelf.replyCount > 0 || !shelf.cheers.isEmpty {
                if !shelf.cheers.isEmpty { cheers.boxed() }
                ShelfRepliesCard(api: api, shelf: shelf, me: me, filterProfanity: filterProfanity, reload: reload)
                    .id(ShelfRepliesCard.anchor)
                    .boxed()
            }
            OwnShelfBooksCard(api: api, shelf: $shelf, filterProfanity: filterProfanity, reload: reload).boxed()
        }
        .sheet(isPresented: $renaming) {
            // The same sheet as the Library's "Rename this shelf".
            ShelfNameSheet(
                title: "Rename shelf",
                initialName: shelf.name,
                initialDescription: shelf.description ?? "",
                showsDescription: true,
                existing: library.collections.filter { $0.id != shelf.id }.map(\.name)
            ) { name, description in
                try await api.updateCollection(shelf.id, name: name, description: description)
                await library.reloadCollections()
                await reload()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(shelf.name)
                .font(Theme.display(28))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Your shelf · \(Words.counted(shelf.count, "book")) ·")
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                CardAction("Rename") { renaming = true }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                    .padding(.vertical, -12)
                    .accessibilityLabel("Rename this shelf")
            }
            if let about = shelf.description, !about.isEmpty {
                // Your own words, as you wrote them.
                Text(about)
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let from = shelf.copiedFrom { ShelfCopiedFrom(from: from) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    /// Counts: you don't cheer yourself.
    private var cheers: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                cheersTitle
                CheerCounts(counts: CheerCount.tally(shelf.cheers, viewer: me))
            }
            VStack(alignment: .leading, spacing: 8) {
                cheersTitle
                CheerCounts(counts: CheerCount.tally(shelf.cheers, viewer: me))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private var cheersTitle: some View {
        Text("Cheers from friends").font(.subheadline).foregroundStyle(Theme.inkMuted)
    }
}

/// The owner's Sharing card: who can see the shelf, whether its books are numbered, and the
/// three ways to send it. Nothing is posted until "Share with friends", and that posts once.
private struct ShelfSharingCard: View {
    let api: AuroraAPI
    @Binding var shelf: SharedShelf
    let librarySetting: String?
    let reload: () async -> Void

    @State private var saving = false
    @State private var error: String?
    @State private var asking = false
    @State private var sending = false
    @State private var copied = false
    @State private var chat: ChatRoute?

    private var closed: Bool { ShelfWords.closed(shelf.visibility, librarySetting: librarySetting) }
    /// The pill: who that is, for "the same as my library".
    private var pill: String {
        shelf.visibility == .library ? ShelfWords.libraryAudience(librarySetting) : ShelfWords.visibilityLabel(shelf.visibility).label
    }

    var body: some View {
        BookPageCard(title: "Sharing") {
            whoCanSee
            Toggle(isOn: Binding(get: { shelf.numbered }, set: { setNumbered($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Number the books").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("1, 2, 3 in the order you put them.").font(.caption).foregroundStyle(Theme.inkFaint)
                }
            }
            .tint(Theme.accent)
            .frame(minHeight: 44)
            if closed {
                note(ShelfWords.closedNote(shelf.visibility))
            } else {
                ways
                if let status = ShelfWords.sharedStatusText(day: ShelfWords.day(shelf.sharedAt), cheers: shelf.cheers.count,
                                                            replies: shelf.replyCount, copies: shelf.copies) {
                    Text(status).font(.caption).foregroundStyle(Theme.inkFaint).fixedSize(horizontal: false, vertical: true)
                }
            }
            if saving { note("Saving\u{2026}") }
        }
        // On the card, so the question points at what it is about.
        .confirmationDialog("Share this shelf with friends?", isPresented: $asking, titleVisibility: .visible) {
            Button("Share") { share() }
        } message: {
            Text("It shows once in their Activity, with your notes. Books you keep private stay out of it.")
        }
        .sheet(isPresented: $sending) {
            SendShelfSheet(api: api, shelf: shelf) { conversation in chat = .conversation(conversation) }
        }
        .opensPage($chat)
        .errorAlert($error)
    }

    private func note(_ words: String) -> some View {
        Text(words).font(.footnote).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    private var whoCanSee: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Who can see it").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(ShelfWords.visibilityLine(shelf.visibility))
                    .font(.caption)
                    .foregroundStyle(Theme.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                ForEach(SharedShelf.Visibility.allCases) { choice in
                    Button {
                        choose(choice)
                    } label: {
                        Text(title(choice))
                        Text(ShelfWords.visibilityLabel(choice).hint)
                        if choice == shelf.visibility { Image(systemName: "checkmark") }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(pill)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                        .accessibilityHidden(true)
                }
                .modifier(SmallPillLook())
            }
            .menuOrder(.fixed)
            .accessibilityLabel("Who can see it: \(pill). Choose another")
        }
    }

    private func title(_ choice: SharedShelf.Visibility) -> String {
        choice == .library
            ? "Same as my library (\(ShelfWords.libraryAudience(librarySetting).lowercased()))"
            : ShelfWords.visibilityLabel(choice).label
    }

    /// "Share with friends", "Send to one friend", "Copy link".
    private var ways: some View {
        FlowLayout(spacing: 8) {
            Button(shelf.sharedAt != nil ? "Shared with friends" : "Share with friends") { asking = true }
                .buttonStyle(.smallPill(selected: true))
                .disabled(shelf.sharedAt != nil || saving)
            Button("Send to one friend") { sending = true }
                .buttonStyle(.smallPill)
            Button {
                copyLink()
            } label: {
                Label(copied ? "Link copied" : "Copy link", systemImage: "link").labelStyle(.titleAndIcon)
            }
            .buttonStyle(.smallPill)
        }
    }

    // MARK: Doing

    private func choose(_ choice: SharedShelf.Visibility) {
        let was = shelf.visibility
        guard choice != was else { return }
        let id = shelf.id
        shelf.visibility = choice
        save({ try await api.setShelfVisibility(id, to: choice) }, undo: { shelf.visibility = was })
    }

    private func setNumbered(_ on: Bool) {
        let was = shelf.numbered
        guard on != was else { return }
        let id = shelf.id
        Motion.run { shelf.numbered = on }
        save({ try await api.setShelfNumbered(id, to: on) }, undo: { shelf.numbered = was })
    }

    /// Shows the choice at once, then saves; takes it back when saving fails.
    private func save(_ work: @escaping () async throws -> Void, undo: @escaping () -> Void) {
        saving = true
        Task {
            let ok = await performed($error, work)
            if !ok { undo() }
            saving = false
            await reload()
        }
    }

    private func share() {
        let id = shelf.id
        saving = true
        Task {
            let ok = await performed($error) { try await api.shareShelf(id) }
            saving = false
            if ok { Haptics.success() }
            await reload()
        }
    }

    private func copyLink() {
        UIPasteboard.general.url = ShelfWords.url(shelf.id)
        Haptics.success()
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

/// "Send to one friend": pick a friend, and the shelf's link goes to your conversation with them.
struct SendShelfSheet: View {
    let api: AuroraAPI
    let shelf: SharedShelf
    /// "Open chat" after it went: the sheet closes and the conversation opens.
    let openChat: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var friends: [FriendLink] = []
    @State private var loaded = false
    @State private var query = ""
    /// Who it went to, with the conversation it went into.
    @State private var sent: [UUID: UUID] = [:]
    @State private var busy: UUID?
    @State private var error: String?

    private var shown: [FriendLink] {
        query.trimmingCharacters(in: .whitespaces).count >= 2 ? FriendStatus.match(friends, query: query) : friends
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !loaded {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
                    } else if friends.isEmpty {
                        EmptyNote("You have no friends here yet", detail: "Find people in Friends, then send them this shelf.")
                            .glassPanel()
                    } else {
                        searchField
                        list
                    }
                }
                .padding(20)
                .readableColumn(720)
            }
            .ambientBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Send to a friend")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .task { await load() }
        }
        .sheetClose("Close")
        .errorAlert($error)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint).accessibilityHidden(true)
            TextField("Search your friends", text: $query)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityLabel("Search your friends")
            ClearSearchButton(text: $query)
        }
        .glassField()
    }

    @ViewBuilder private var list: some View {
        let shown = self.shown
        if shown.isEmpty {
            Text("None of your friends match that.").font(.subheadline).foregroundStyle(Theme.inkMuted)
        } else {
            DividedRows(shown) { friend in row(friend.person) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassPanel()
        }
    }

    private func row(_ person: Person) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                SmallAvatar(url: person.avatarUrl, name: person.displayName, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(person.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text("@\(person.username)").font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            if let conversation = sent[person.id] {
                CardAction("Sent. Open chat") {
                    dismiss()
                    openChat(conversation)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            } else {
                Button(busy == person.id ? "Sending\u{2026}" : "Send") { send(person) }
                    .buttonStyle(.smallPill)
                    .fixedSize()
                    .disabled(busy != nil)
                    .accessibilityLabel("Send to \(person.displayName)")
            }
        }
        .padding(.vertical, 8)
    }

    private func load() async {
        if let overview = try? await api.friendsOverview() { friends = overview.friends }
        loaded = true
    }

    private func send(_ person: Person) {
        busy = person.id
        Task {
            do {
                let conversation = try await api.sendShelf(shelf, toFriend: person.username)
                AchievementCenter.shared.somethingSaved()
                Haptics.success()
                sent[person.id] = conversation
            } catch {
                self.error = ErrorText.reason(error, unknown: "Couldn't send it. Try again.")
            }
            busy = nil
        }
    }
}

/// Books friends think belong on your shelf: "Add to shelf" or "Not this one". A no tells nobody.
private struct ShelfSuggestionsCard: View {
    let api: AuroraAPI
    let shelf: SharedShelf
    let filterProfanity: Bool
    let reload: () async -> Void

    @Environment(ShelfModel.self) private var library
    @Environment(BookActions.self) private var notes: BookActions?
    @State private var busy: UUID?
    /// Answered here, while the page loads again.
    @State private var gone: Set<UUID> = []
    @State private var error: String?

    var body: some View {
        let waiting = shelf.suggestions.filter { !gone.contains($0.id) }
        BookPageCard(title: "Suggested by friends", aside: {
            Text("\(waiting.count)").font(.footnote.monospacedDigit()).foregroundStyle(Theme.inkFaint)
        }) {
            DividedRows(waiting) { row($0) }
        }
        .errorAlert($error)
    }

    private func row(_ suggestion: SharedShelf.Suggestion) -> some View {
        let who = suggestion.from.map { Words.firstName($0.displayName) } ?? "A friend"
        return HStack(alignment: .top, spacing: 12) {
            BookCoverLink(bookId: suggestion.book.id, book: suggestion.book, width: 40)
            VStack(alignment: .leading, spacing: 8) {
                BookPageLink(bookId: suggestion.book.id) {
                    (Text(who).fontWeight(.semibold).foregroundColor(Theme.ink)
                        + Text(" thinks ")
                        + Text(suggestion.book.title).fontWeight(.semibold).foregroundColor(Theme.ink)
                        + Text(" belongs here"))
                        .font(.footnote)
                        .foregroundStyle(Theme.inkMuted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let note = suggestion.note, !note.isEmpty {
                    Text("\u{201C}\(DiscussionCopy.display(note, filter: filterProfanity))\u{201D}")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Button(busy == suggestion.id ? "Saving\u{2026}" : "Add to shelf") { decide(suggestion, add: true) }
                        .buttonStyle(.smallPill(selected: true))
                    Button("Not this one") { decide(suggestion, add: false) }
                        .buttonStyle(.smallPill)
                }
                .disabled(busy != nil)
            }
        }
        .padding(.vertical, 10)
    }

    private func decide(_ suggestion: SharedShelf.Suggestion, add: Bool) {
        busy = suggestion.id
        Task {
            let ok = await performed($error) { try await api.decideShelfSuggestion(suggestion.id, add: add) }
            busy = nil
            guard ok else { return }
            Motion.run { _ = gone.insert(suggestion.id) }
            if add {
                Haptics.success()
                notes?.show("\(suggestion.book.title) is on the shelf.")
                // A book new to your library came with it.
                await library.refresh()
            }
            await reload()
        }
    }
}

/// Your shelf's books in your order, each with its note. A book's handle drags it to another
/// place; a tap on it offers up, down, the top and the end, and takes the book off. The numbers
/// follow the order.
private struct OwnShelfBooksCard: View {
    let api: AuroraAPI
    @Binding var shelf: SharedShelf
    let filterProfanity: Bool
    let reload: () async -> Void

    @Environment(ShelfModel.self) private var library
    /// The book whose note is being typed.
    @State private var editing: UUID?
    /// The book whose handle was tapped.
    @State private var choosing: UUID?
    @State private var adding: ShelfCollection?
    @State private var error: String?

    var body: some View {
        BookPageCard(title: "Books") {
            if shelf.books.isEmpty {
                Text("No books on this shelf yet.").font(.footnote).foregroundStyle(Theme.inkMuted)
            } else {
                HandledRows(items: shelf.books, title: { $0.book.title }, onMove: { move($0, to: $1) }, onTap: { choosing = $0.id }) { entry, index, handle in
                    row(entry, at: index, handle: handle)
                }
            }
            RowDivider()
            CardAction("Add books") { addBooks() }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .sheet(item: $adding, onDismiss: { Task { await reload() } }) { collection in
            // The Library's own "Add books".
            AddToShelfSheet(api: api, collection: collection)
        }
        .errorAlert($error)
    }

    private func row(_ entry: SharedShelf.Book, at index: Int, handle: RowHandle) -> some View {
        ShelfBookRow(entry: entry, number: shelf.numbered ? index + 1 : nil, filterProfanity: filterProfanity, under: {
            if editing == entry.id, let entryId = entry.entryId {
                ShelfNoteEditor(api: api, shelfId: shelf.id, entryId: entryId, title: entry.book.title, note: entry.note ?? "") { saved in
                    Motion.run { editing = nil }
                    if saved { Task { await reload() } }
                }
            } else if entry.entryId != nil {
                CardAction(entry.note?.isEmpty == false ? "Edit" : "Add a note") {
                    Motion.run { editing = entry.id }
                }
                // Looks one line tall, but taps land in the gaps above and below it too.
                .padding(.vertical, 12)
                .contentShape(Rectangle())
                .padding(.vertical, -9)
                .accessibilityLabel(entry.note?.isEmpty == false ? "Edit the note on \(entry.book.title)" : "Add a note on \(entry.book.title)")
            }
        }, trailing: {
            handle
                .confirmationDialog(
                    entry.book.title,
                    isPresented: Binding(get: { choosing == entry.id }, set: { if !$0, choosing == entry.id { choosing = nil } }),
                    titleVisibility: .visible
                ) { choices(entry, at: index) }
        })
    }

    /// The other ways to move a book, and off the shelf: what a tap on its handle asks.
    @ViewBuilder private func choices(_ entry: SharedShelf.Book, at index: Int) -> some View {
        let can = ShelfWords.moves(from: index, count: shelf.books.count)
        let last = shelf.books.count - 1
        if can.up { Button("Move up") { move(index, to: index - 1) } }
        if can.down { Button("Move down") { move(index, to: index + 1) } }
        if can.up { Button("Move to the top") { move(index, to: 0) } }
        if can.down { Button("Move to the end") { move(index, to: last) } }
        Button("Take off this shelf", role: .destructive) { takeOff(entry) }
    }

    // MARK: Doing

    private func addBooks() {
        let id = shelf.id
        Task {
            if !library.collections.contains(where: { $0.id == id }) { await library.reloadCollections() }
            adding = library.collections.first { $0.id == id }
                ?? ShelfCollection(id: id, name: shelf.name, description: shelf.description, entryIds: shelf.books.compactMap(\.entryId))
        }
    }

    /// Shows the new order at once, then saves; back to the old one when saving fails.
    private func move(_ from: Int, to: Int) {
        let was = shelf.books
        let next = ShelfWords.moved(was, from: from, to: to)
        let ids = next.compactMap(\.entryId)
        guard ids.count == next.count, ids != was.compactMap(\.entryId) else { return }
        let id = shelf.id
        Haptics.tap()
        Motion.run { shelf.books = next }
        Task {
            let ok = await performed($error) { try await api.reorderCollectionBooks(id, entryIds: ids) }
            if !ok { shelf.books = was }
            await library.reloadCollections()
        }
    }

    private func takeOff(_ entry: SharedShelf.Book) {
        guard let entryId = entry.entryId else { return }
        let was = shelf.books
        let id = shelf.id
        Motion.run { shelf.books = was.filter { $0.id != entry.id } }
        Task {
            var place: [AuroraAPI.ShelfPlace] = []
            let ok = await performed($error) { place = try await api.takeOff(id, entryId: entryId) }
            if ok {
                let had = place
                ShelfUndo.shared.show("\(entry.book.title) is off this shelf. It stays in your library.") {
                    try await api.putBack(had, on: id)
                    await library.reloadCollections()
                    await reload()
                }
            } else {
                shelf.books = was
            }
            await library.reloadCollections()
            await reload()
        }
    }
}

/// Your note on one book: a line or two on why it's here. Saving it empty takes it off.
private struct ShelfNoteEditor: View {
    let api: AuroraAPI
    let shelfId: UUID
    let entryId: UUID
    let title: String
    /// Closed: saved, or left as it was.
    let done: (_ saved: Bool) -> Void

    @State private var note: String
    @State private var saving = false
    @State private var error: String?
    @FocusState private var writing: Bool

    init(api: AuroraAPI, shelfId: UUID, entryId: UUID, title: String, note: String, done: @escaping (_ saved: Bool) -> Void) {
        self.api = api
        self.shelfId = shelfId
        self.entryId = entryId
        self.title = title
        self.done = done
        _note = State(initialValue: note)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Why it's on this shelf", text: $note, axis: .vertical)
                .lineLimit(2 ... 5)
                .focused($writing)
                .glassField()
                .accessibilityLabel("Note on \(title)")
                .onChange(of: note) { _, new in
                    if new.count > ShelfWords.noteMax { note = String(new.prefix(ShelfWords.noteMax)) }
                }
            HStack(spacing: 8) {
                Button(saving ? "Saving\u{2026}" : "Save") { save() }
                    .buttonStyle(.smallPill(selected: true))
                    .disabled(saving)
                Button("Cancel") { done(false) }
                    .buttonStyle(.smallPill)
                Spacer(minLength: 0)
                // Only once the end is near, as on the website.
                if note.count > ShelfWords.noteMax - 60 {
                    Text("\(note.count)/\(ShelfWords.noteMax)").font(.caption.monospacedDigit()).foregroundStyle(Theme.inkFaint)
                }
            }
        }
        .padding(.top, 4)
        .onAppear { writing = true }
        .staysAboveKeyboard(while: writing)
        .errorAlert($error)
    }

    private func save() {
        saving = true
        Task {
            let ok = await performed($error) { try await api.setShelfNote(shelfId: shelfId, entryId: entryId, note: note) }
            saving = false
            if ok {
                writing = false
                Haptics.success()
                done(true)
            }
        }
    }
}

// MARK: - In Friends' Activity

/// A shelf a friend shared, as one row of Friends' Activity: who, the shelf's name over its
/// first covers, how many of them you've read, the three cheers, and the newest reply. The card
/// and the replies open the shelf's own page. Same as ShelfFeedRow on the website.
struct ShelfActivityRow: View {
    let shelf: SharedShelf
    let me: UUID?
    var filterProfanity = true
    var onCheer: (Cheer, Bool) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var page: ShelfRoute { ShelfRoute(id: shelf.id) }
    private var replies: ShelfRoute { ShelfRoute(id: shelf.id, replies: true) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PersonLink(username: shelf.owner.username) {
                SmallAvatar(url: shelf.owner.avatarUrl, name: shelf.owner.displayName, size: 34)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                headline
                // At accessibility sizes the time goes under the words instead of taking a column.
                if typeSize.isAccessibilitySize { time }
                card
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        cheers
                        replyButton
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        cheers
                        replyButton
                    }
                }
                if let last = shelf.lastReply, shelf.replyCount > 0 {
                    NavigationLink(value: replies) { LastReplyLine(last: last, filterProfanity: filterProfanity) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows the replies")
                }
            }
            if !typeSize.isAccessibilitySize { time }
        }
        .padding(.vertical, 12)
    }

    /// The name opens their profile, as on every row of Activity.
    private var headline: some View {
        VStack(alignment: .leading, spacing: 1) {
            PersonLink(username: shelf.owner.username) {
                Text(shelf.owner.displayName).fontWeight(.semibold).foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    // Room to tap that reaches into the gap above the row, 44 pt with the name.
                    .padding(.top, 24)
                    .padding(.bottom, 2)
                    .padding(.trailing, 24)
            }
            .padding(.top, -24)
            Text("shared a shelf").foregroundStyle(Theme.inkMuted)
        }
        .font(.subheadline)
    }

    @ViewBuilder private var time: some View {
        if let at = shelf.sharedAt {
            Text(Timestamp.short(at)).font(.caption).foregroundStyle(Theme.inkFaint)
        }
    }

    /// The shelf's name over its first covers: opens the shelf.
    private var card: some View {
        NavigationLink(value: page) {
            VStack(alignment: .leading, spacing: 8) {
                Text(shelf.name)
                    .font(Theme.display(20))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !shelf.books.isEmpty { covers }
                Text(ShelfWords.feedFacts(count: shelf.count, myRead: shelf.myRead))
                    .font(.caption)
                    .foregroundStyle(Theme.inkMuted)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surfaceSunken))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the shelf")
    }

    private var covers: some View {
        let shown = Array(shelf.books.prefix(ShelfWords.feedCovers))
        return HStack(spacing: 6) {
            ForEach(shown) { entry in
                BookCoverView(title: entry.book.title, author: entry.book.authors.first, url: entry.book.coverURL, width: 36)
            }
            if let more = ShelfWords.moreCovers(count: shelf.count, shown: shown.count) {
                Text(more)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.inkFaint)
                    .frame(width: 36, height: 54)
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Theme.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            }
        }
        .accessibilityHidden(true)
    }

    private var cheers: some View {
        CheerBar(counts: CheerCount.tally(shelf.cheers, viewer: me), onToggle: onCheer)
    }

    /// "Reply" until somebody has, then how many did: opens the shelf at its replies.
    private var replyButton: some View {
        NavigationLink(value: replies) { ReplyCountLabel(count: shelf.replyCount) }
            .buttonStyle(.plain)
    }
}

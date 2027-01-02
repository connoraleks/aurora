import SwiftUI

/// Books the club read before Book Worms, or outside it, for its admins to put on the shelf: find
/// one and pick it, as often as the club has books to remember. Each waits with the year the club
/// read it, and one button adds them all. Below are books several members have read, one tap each.
/// The website's page is src/app/(app)/clubs/[clubId]/books/past.
struct PastBooksSheet: View {
    let api: AuroraAPI
    let clubId: UUID
    let onAdded: () async -> Void
    let current: SpaceBook?
    let finished: [SpaceBook]
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var finder = BookFinder()
    @State private var picked: [Picked] = []
    @State private var ideas: [ClubRoom.Shared] = []
    @State private var saving = false
    @State private var error: FormError?
    private let today = FinishDateSheet.localDay.string(from: .now)

    init(api: AuroraAPI, club: AuroraAPI.ClubDetail, finished: [ClubBook], onAdded: @escaping () async -> Void) {
        self.api = api
        clubId = club.id
        current = club.current.map { SpaceBook($0.book) }
        self.finished = finished.map { SpaceBook($0.book) }
        self.onAdded = onAdded
    }

    private struct Picked: Identifiable {
        let book: BookCandidate
        var when = ClubPastBooks.When()
        /// Any edition of a book is the same one here.
        var id: String { ClubPastBooks.key(book.title, book.authors) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(ClubPastBooks.intro).font(.subheadline).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    SearchField(prompt: "Title, author or ISBN", text: $query)
                    if BookFinder.isTyped(query) { results }
                    if !picked.isEmpty { waiting }
                    if !BookFinder.isTyped(query), !left.isEmpty { suggestions }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .showsFormError(error)
            .ambientBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(ClubPastBooks.title)
            .navigationBarTitleDisplayMode(.inline)
            .usageScreen("Find a book")
            .usageNoResults(.book, when: finder.state == .done && finder.books.isEmpty)
            .sheetCloseToolbarItem(.trailing)
            .task(id: query) { await finder.look(for: query, ask: api.searchBooks) }
            .task {
                guard ideas.isEmpty, let shared = await api.clubRoom(clubId)?.shared else { return }
                Motion.run { ideas = ClubPastBooks.ideas(shared, has: finished + [current].compactMap { $0 }) }
            }
        }
        .sheetClose("Cancel", unsaved: !picked.isEmpty, question: UnsavedQuestion(
            title: "Leave without adding \(picked.count == 1 ? "this book" : "these books")?", discard: "Leave", keep: "Keep picking"
        ))
    }

    // MARK: Finding

    private var results: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !finder.books.isEmpty {
                DividedRows(finder.books) { row($0) }.glassPanel(padding: 14)
                GoogleBooksCredit(books: finder.books)
            }
            FinderSays(state: finder.state, found: finder.books.count)
        }
    }

    @ViewBuilder private func row(_ book: BookCandidate) -> some View {
        if let there = place(of: book) {
            PickRow(title: book.title, authors: book.authors, coverURL: book.coverUrl, detail: book.publishedYear.map(String.init), action: there)
        } else if isPicked(book) {
            PickRow(book, action: ClubPastBooks.taken, label: "\(ClubPastBooks.unpick) \(book.title)", on: true) { leaveOut(book) }
        } else {
            PickRow(book, action: ClubPastBooks.pick) {
                // Ready for the next one.
                if pick(book) { query = "" }
            }
        }
    }

    /// Where the club has a book already, in any edition.
    private func place(of book: BookCandidate) -> String? {
        let key = Picked(book: book).id
        if let current, ClubPastBooks.key(current.title, current.authors) == key { return ClubPastBooks.reading }
        return finished.contains { ClubPastBooks.key($0.title, $0.authors) == key } ? ClubPastBooks.onShelf : nil
    }

    private func isPicked(_ book: BookCandidate) -> Bool { picked.contains { $0.id == Picked(book: book).id } }

    @discardableResult private func pick(_ book: BookCandidate) -> Bool {
        guard !isPicked(book) else { return true }
        guard picked.count < ClubPastBooks.atOnce else {
            error = FormError(ClubPastBooks.tooMany)
            return false
        }
        error = nil
        Haptics.tap()
        Motion.run { picked.append(Picked(book: book)) }
        return true
    }

    private func leaveOut(_ book: BookCandidate) {
        error = nil
        Motion.run { picked.removeAll { $0.id == Picked(book: book).id } }
    }

    // MARK: Picked

    private var waiting: some View {
        SectionCard(title: ClubPastBooks.picked) {
            VStack(alignment: .leading, spacing: 14) {
                Text(ClubPastBooks.pickedHint).font(.subheadline).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach($picked) { $one in
                    VStack(alignment: .leading, spacing: 4) {
                        PickRow(title: one.book.title, authors: one.book.authors, coverURL: one.book.coverUrl, action: ClubPastBooks.unpick) {
                            leaveOut(one.book)
                        }
                        ReadWhenMenus(title: one.book.title, when: $one.when, today: today)
                            // In line with the title.
                            .padding(.leading, PickRow.cover + ResultRow.gap)
                    }
                    if one.id != picked.last?.id { RowDivider() }
                }
                FormErrorText(error)
                Button(ClubPastBooks.add(picked.count), action: add)
                    .buttonStyle(.pillWide)
            }
            .disabled(saving)
        }
    }

    private func add() {
        saving = true
        error = nil
        Task {
            do {
                try await api.addPastClubBooks(clubId: clubId, books: picked.map { ($0.book, $0.when) })
                Haptics.success()
                await onAdded()
                dismiss()
            } catch {
                self.error = FormError(ErrorText.reason(error, unknown: ClubPastBooks.notAdded))
            }
            saving = false
        }
    }

    // MARK: Ideas

    private var left: [ClubRoom.Shared] { ideas.filter { !isPicked(BookCandidate($0.book)) } }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(ClubPastBooks.ideasTitle).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            DividedRows(left) { idea in
                PickRow(title: idea.book.title, authors: idea.book.authors, coverURL: idea.book.coverUrl,
                        note: ClubPastBooks.readBy(idea.readers.count), action: ClubPastBooks.pick) { pick(BookCandidate(idea.book)) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(padding: 14)
    }
}

private extension BookCandidate {
    /// A book that's in Book Worms already.
    init(_ book: SpaceBook) {
        self.init(title: book.title, subtitle: nil, authors: book.authors, coverUrl: book.coverUrl, publishedYear: nil, pageCount: nil,
                  isbn13: nil, openLibraryId: nil, googleBooksId: nil, bookId: book.id)
    }
}

/// The year a club read a book, then the month for someone who remembers it.
struct ReadWhenPickers: View {
    @Binding var when: ClubPastBooks.When
    let today: String

    var body: some View {
        Picker(ClubPastBooks.year, selection: year) {
            Text(ClubPastBooks.noYear).tag(Int?.none)
            ForEach(ClubPastBooks.years(today: today), id: \.self) { Text(String($0)).tag(Int?.some($0)) }
        }
        if let year = when.year {
            Picker(ClubPastBooks.month, selection: $when.month) {
                Text(ClubPastBooks.noMonth).tag(Int?.none)
                ForEach(ClubPastBooks.months(of: year, today: today), id: \.self) { Text(ClubPastBooks.months[$0 - 1]).tag(Int?.some($0)) }
            }
        }
    }

    private var year: Binding<Int?> {
        Binding(get: { when.year }, set: { year in
            // A month that hasn't come yet this year goes with it.
            let month = when.month.flatMap { month in year.flatMap { ClubPastBooks.months(of: $0, today: today).contains(month) ? month : nil } }
            Motion.run { when = ClubPastBooks.When(year: year, month: month) }
        })
    }
}

/// The same two beside each other, outside a form.
private struct ReadWhenMenus: View {
    let title: String
    @Binding var when: ClubPastBooks.When
    let today: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        layout { ReadWhenPickers(when: $when, today: today) }
            .pickerStyle(.menu)
            .tint(Theme.ink)
            // The menu's own margin: its words stand in line with the title.
            .padding(.leading, -12)
            .frame(minHeight: 44)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(ClubPastBooks.when), \(title)")
    }
}

/// One book on the club's shelf, for its admins: when the club read it, whether it's the club's
/// favorite, and a way to take it off.
struct ClubBookDetailsSheet: View {
    let api: AuroraAPI
    let clubId: UUID
    let book: ClubBook
    let onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var when: ClubPastBooks.When
    @State private var favorite: Bool
    @State private var asking = false
    @State private var saving = false
    @State private var error: FormError?
    private let today = FinishDateSheet.localDay.string(from: .now)

    init(api: AuroraAPI, clubId: UUID, book: ClubBook, onSaved: @escaping () async -> Void) {
        self.api = api
        self.clubId = clubId
        self.book = book
        self.onSaved = onSaved
        _when = State(initialValue: book.when)
        _favorite = State(initialValue: book.isFavorite == true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ReadWhenPickers(when: $when, today: today)
                } header: {
                    Text(ClubPastBooks.when)
                }
                Section {
                    Toggle(ClubPastBooks.favorite, isOn: $favorite)
                } footer: {
                    Text(ClubPastBooks.favoriteHint)
                }
                Section {
                    DestructiveButton(ClubPastBooks.remove) { asking = true }
                }
                FormErrorSection(error)
            }
            .themedForm()
            .showsFormError(error)
            .disabled(saving)
            .navigationTitle(book.book.title)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton(ClubPastBooks.save) {
                        change { try await api.setClubBookDetails(clubId: clubId, book: book, when: when, favorite: favorite) }
                    }
                    .disabled(saving)
                }
            }
            .asksFirst(ClubPastBooks.removeAsk(book.book.title), isPresented: $asking, confirm: ClubPastBooks.remove, message: ClubPastBooks.removeDetail) {
                change { try await api.setClubBookStatus(clubId: clubId, clubBookId: book.id, status: "remove") }
            }
        }
        .sheetClose("Cancel")
        .presentationDetents([.medium, .large])
    }

    private func change(_ work: @escaping () async throws -> Void) {
        saving = true
        error = nil
        Task {
            do {
                try await work()
                Haptics.success()
                await onSaved()
                dismiss()
            } catch {
                self.error = FormError(ErrorText.reason(error, unknown: "Couldn't save that. Check your connection and try again."))
            }
            saving = false
        }
    }
}

/// "★ Club favorite · Mar 2024" under a book the club finished. Nothing when neither is known.
struct ClubBookWhen: View {
    let book: ClubBook

    var body: some View {
        let favorite = book.isFavorite == true
        let when = book.when.text()
        if favorite || when != nil {
            HStack(spacing: 4) {
                if favorite { Image(systemName: "star.fill").foregroundStyle(Theme.accent).accessibilityHidden(true) }
                Text(ResultRow.says(favorite ? ClubPastBooks.favorite : nil, when)).foregroundStyle(Theme.inkMuted)
            }
            .font(.caption)
        }
    }
}

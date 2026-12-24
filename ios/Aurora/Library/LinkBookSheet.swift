import SwiftUI

/// Connects an imported file to a book on the reader's Aurora shelf, so reading here
/// moves their progress (and spoiler gate) in their clubs.
///
/// Only books that look like the file are suggested; anything else is a search away.
/// A comic is looked up in the comic database (Metron), so it's tracked as that issue or
/// volume rather than as a book named after the file.
struct LinkBookSheet: View {
    let book: LocalBook
    let api: AuroraAPI
    let library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var shelf: [ShelfEntry] = []
    @State private var isLoading = true
    @State private var isWorking = false
    @State private var error: String?
    @State private var libraryQuery = ""

    // Comics: the comic database's matches.
    @State private var comicQuery = ""
    @State private var comicSeries: [ComicSeries] = []
    @State private var comicIssues: [ComicIssue] = []
    @State private var openSeries: ComicSeries?
    @State private var seriesIssues: [ComicIssue] = []
    @State private var isSearchingComics = false
    @State private var comicError: String?

    private var comicName: ComicName? {
        book.comic.map { $0.name(fallbackTitle: book.title) }
    }

    /// What "Add to my library" calls it: the file's title, which for a comic is already its
    /// tidy name ("… Vol. 2: The Agency"). The stored series/volume don't keep the subtitle.
    private var addTitle: String { book.title }

    private var suggested: [ShelfEntry] {
        if let comicName {
            // A comic: library books of the same series.
            let series = TitleMatch.normalize(comicName.series)
            guard !series.isEmpty else { return [] }
            return shelf.filter { entry in
                let title = TitleMatch.normalize(entry.book.title)
                let ownSeries = TitleMatch.normalize(entry.seriesName ?? entry.book.seriesName ?? "")
                return title.contains(series) || ownSeries == series
            }
        }
        return shelf.filter { entry in
            if let isbn = book.isbn13, entry.book.isbn13 == isbn { return true }
            return TitleMatch.matches(entry.book.title, book.title)
        }
    }

    /// Library books matching what the reader typed (never the whole library).
    private var searched: [ShelfEntry] {
        let words = libraryQuery.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(separator: " ").map(String.init)
        guard libraryQuery.trimmingCharacters(in: .whitespaces).count >= 2 else { return [] }
        let suggestedIds = Set(suggested.map(\.id))
        return shelf.filter { entry in
            guard !suggestedIds.contains(entry.id) else { return false }
            let haystack = ([entry.book.title] + entry.book.authors).joined(separator: " ")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return words.allSatisfy { haystack.contains($0) }
        }
        .prefix(20)
        .map { $0 }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("\(book.isAudio ? "Listening" : "Reading") here will update your progress on Book Worms, so your club discussions unlock as you go. Only your position is shared, never the \(book.isComic || book.isAudio ? "file" : "book file").")
                        .font(.callout)
                        .foregroundStyle(Theme.inkMuted)
                }

                if comicName != nil { comicSections }

                if isLoading {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                } else {
                    if !suggested.isEmpty {
                        Section(book.isComic ? "In your library" : "Looks like this one") {
                            ForEach(suggested) { row($0) }
                        }
                    }
                    Section {
                        Button {
                            addAsNew()
                        } label: {
                            Label("Add \u{201C}\(addTitle)\u{201D} to my library", systemImage: "plus.circle")
                        }
                        .disabled(isWorking)
                    } footer: {
                        Text(book.isComic
                            ? "Adds it as a comic under this name, without the comic database's details."
                            : book.isAudio
                            ? "Uses the title and author from the file. If the book is already in your library, link it to that one above instead, so reading and listening share one place."
                            : "Uses the title, authors and ISBN from the file. If someone already added this book, it links to theirs.")
                    }
                    Section {
                        TextField("Search your library", text: $libraryQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        ForEach(searched) { row($0) }
                        if libraryQuery.trimmingCharacters(in: .whitespaces).count >= 2, searched.isEmpty {
                            Text("No books in your library match.").font(.footnote).foregroundStyle(Theme.inkMuted)
                        }
                    } header: {
                        Text("Already in your library?")
                    }
                }

                if let error {
                    Section { Text(error).foregroundStyle(Theme.danger) }
                }
            }
            .themedForm()
            .navigationTitle("Link to Book Worms")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .task { await loadShelf() }
            .task {
                guard let comicName else { return }
                comicQuery = comicName.searchQuery
                await searchComics()
            }
        }
        .sheetClose("Not now")
    }

    // MARK: - Comics

    @ViewBuilder
    private var comicSections: some View {
        Section {
            HStack {
                TextField("Series and issue, like Saga 12", text: $comicQuery)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { Task { await searchComics() } }
                if isSearchingComics { ProgressView() }
            }
            if let comicError {
                Text(comicError).font(.footnote).foregroundStyle(Theme.danger)
            }
            if let openSeries {
                Button {
                    self.openSeries = nil
                    seriesIssues = []
                } label: {
                    Label("All results", systemImage: "chevron.left").font(.subheadline)
                }
                Text(openSeries.name).font(.headline).foregroundStyle(Theme.ink)
                ForEach(seriesIssues) { issueRow($0) }
                if seriesIssues.isEmpty, !isSearchingComics {
                    Text("No issues listed yet.").font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            } else {
                ForEach(comicIssues) { issueRow($0) }
                ForEach(comicSeries.prefix(8)) { series in
                    Button {
                        Task { await open(series) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(series.name).foregroundStyle(Theme.ink)
                                Text(series.facts).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.inkFaint)
                        }
                    }
                    .disabled(isWorking)
                }
                if !isSearchingComics, comicError == nil, comicIssues.isEmpty, comicSeries.isEmpty {
                    Text("No matches. Try the series name and issue number.").font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            }
        } header: {
            Text("Find it in the comic database")
        } footer: {
            Text("Comic details from Metron, the open comic database.")
        }
    }

    private func issueRow(_ issue: ComicIssue) -> some View {
        Button {
            link(issue)
        } label: {
            HStack(spacing: 12) {
                BookCoverView(title: issue.title, author: nil, url: issue.coverUrl.flatMap(URL.init(string:)), width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(issue.title).foregroundStyle(Theme.ink).lineLimit(2)
                    let facts = [issue.kind.label, issue.storeDate ?? issue.publishedYear.map(String.init)].compactMap { $0 }
                    Text(facts.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkMuted)
                }
            }
        }
        .disabled(isWorking)
    }

    private func searchComics() async {
        let query = comicQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else { return }
        isSearchingComics = true
        defer { isSearchingComics = false }
        openSeries = nil
        do {
            let found = try await api.searchComics(query)
            comicSeries = found.series
            comicIssues = found.issues
            comicError = nil
        } catch {
            comicError = (error as? SocialError)?.errorDescription ?? "Comic search isn't responding. You can still add it below."
        }
    }

    private func open(_ series: ComicSeries) async {
        openSeries = series
        seriesIssues = []
        isSearchingComics = true
        defer { isSearchingComics = false }
        do {
            seriesIssues = try await api.comicSeriesIssues(series, page: 1).issues
        } catch {
            comicError = (error as? SocialError)?.errorDescription ?? "Couldn't load this series."
        }
    }

    /// Adds the issue from the comic database (or finds it), shelves it and links the file.
    private func link(_ issue: ComicIssue) {
        isWorking = true
        error = nil
        Task {
            do {
                let added = try await api.addComic(issue)
                let entry = try await api.ensureShelfEntry(bookId: added.bookId)
                library.update(book.id) { $0.title = issue.title }
                link(to: entry)
            } catch {
                self.error = "Couldn't add it. \(error.localizedDescription)"
            }
            isWorking = false
        }
    }

    // MARK: - Library

    private func row(_ entry: ShelfEntry) -> some View {
        Button {
            link(to: entry)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.book.title).foregroundStyle(Theme.ink)
                Text(entry.book.authors.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(Theme.inkMuted)
            }
        }
        .disabled(isWorking)
    }

    private func loadShelf() async {
        do {
            shelf = try await api.shelf()
        } catch {
            self.error = "Couldn't load your library. \(error.localizedDescription)"
        }
        isLoading = false
    }

    private func link(to entry: ShelfEntry) {
        library.update(book.id) {
            $0.shelfEntryId = entry.id
            $0.auroraBookId = entry.bookId
            // Start from the server's position so the first sync isn't a step backwards by accident.
            $0.lastSyncedPercent = entry.progressPercent
            $0.lastSyncedAt = Date()
        }
        if let audio = book.audio {
            // The copy's length, so "3h 12m of 11h" shows on the book and listening time counts.
            if entry.totalSeconds == nil {
                let seconds = Int(audio.totalSeconds.rounded())
                Task { try? await api.setListeningLength(entryId: entry.id, seconds: seconds) }
            }
            AudiobookPlayer.shared.linkChanged()
        }
        dismiss()
    }

    private func addAsNew() {
        isWorking = true
        error = nil
        Task {
            do {
                let bookId = try await api.upsertBook(title: addTitle, authors: book.authors, isbn13: book.isbn13)
                let entry = try await api.ensureShelfEntry(bookId: bookId)
                // A comic file adds a comic: an issue, a collection or manga.
                if let kind = book.comic?.suggestedKind {
                    try? await api.setComicKind(bookId: bookId, kind: kind)
                }
                link(to: entry)
            } catch {
                self.error = "Couldn't add it. \(error.localizedDescription)"
            }
            isWorking = false
        }
    }
}

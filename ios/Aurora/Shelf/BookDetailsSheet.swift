import SwiftUI

/// Everything you can change about your copy of a book, in one sheet with one Save: its cover
/// art, series, genre, format and kind of comic. Matches the website's Edit details page
/// (src/app/(app)/books/[bookId]/details).
struct BookDetailsSheet<CoverPicker: View>: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    let comic: BookComic?
    let canSetComicKind: Bool
    let deviceCover: UIImage?
    @ViewBuilder let coverPicker: () -> CoverPicker
    /// Whether the kind of comic changed, which the page loads on its own.
    let onSaved: (_ kindChanged: Bool) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var number = ""
    /// A slug of Genres, or nil for the book's own genre.
    @State private var genre: String?
    /// Nil: not set.
    @State private var format: ReadingFormat?
    /// Nil: not a comic.
    @State private var kind: ComicKind?
    @State private var loaded = false
    @State private var choosingCover = false
    @State private var error: FormError?
    @State private var saving = false

    private var series: SeriesPlacement? { SeriesShelf.placement(entry.bookcaseSeries) }
    private var bookSeries: SeriesPlacement? { SeriesShelf.bookPlacement(entry.bookcaseSeries) }
    private var savedFormat: ReadingFormat? { entry.format.flatMap(ReadingFormat.init) }
    private var savedGenre: String? { entry.genre.flatMap { Genres.known($0) ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                coverSection
                seriesSection
                genreSection
                formatSection
                if canSetComicKind { kindSection }
                FormErrorSection(error)
            }
            .themedForm()
            .showsFormError(error)
            .navigationTitle("Edit details")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { ConfirmButton("Save", action: save).disabled(saving) }
            }
            .onAppear(perform: load)
            // The page may still be loading what kind of comic it is.
            .onChange(of: comic?.kind) { _, now in if kind == nil { kind = now } }
        }
        .sheetClose("Cancel", disabled: saving)
        .sheet(isPresented: $choosingCover) { coverPicker() }
    }

    private var coverSection: some View {
        Section {
            Button { choosingCover = true } label: {
                HStack(spacing: 14) {
                    BookCoverView(title: entry.book.title, author: entry.book.authors.first, image: deviceCover,
                                  url: entry.bookcaseCoverURL, width: 44)
                        .accessibilityHidden(true)
                    Text("Choose cover art").foregroundStyle(Theme.ink)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.inkFaint)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var seriesSection: some View {
        Section {
            LabeledContent("Series") {
                TextField("Not in a series", text: $name)
                    .textInputAutocapitalization(.words)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("Series")
            }
            LabeledContent("Number") {
                TextField("3", text: $number)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("Number in the series")
            }
            // These only fill in the fields; Save keeps them.
            if !(name.isEmpty && number.isEmpty) {
                AccentButton("Not in a series") { fill(nil) }
            }
            if let bookSeries, !shows(bookSeries) {
                AccentButton("Use the book’s series") { fill(bookSeries) }
            }
        } footer: {
            if let series, !series.confirmed, shows(series) { Text("Guessed from the title.") }
        }
    }

    private var genreSection: some View {
        Section {
            Picker("Genre", selection: $genre) {
                Text("The book’s own genre").tag(String?.none)
                ForEach(Genres.all, id: \.slug) { Text($0.label).tag(String?.some($0.slug)) }
            }
        } footer: {
            Text("Which shelf it sits on when you group your Library by genre.")
        }
    }

    private var formatSection: some View {
        Section {
            Picker("Format", selection: $format) {
                Text("Not set").tag(ReadingFormat?.none)
                ForEach(ReadingFormat.allCases) { Text($0.label).tag(ReadingFormat?.some($0)) }
            }
        } footer: {
            Text("How you read it. Your reader portrait counts it.")
        }
    }

    private var kindSection: some View {
        Section {
            Picker("Kind of comic", selection: $kind) {
                if comic == nil { Text("Not a comic").tag(ComicKind?.none) }
                ForEach(ComicKind.allCases) { Text($0.label).tag(ComicKind?.some($0)) }
            }
        } footer: {
            Text("Changes the book for everyone who has it.")
        }
    }

    private func shows(_ p: SeriesPlacement) -> Bool {
        name == p.name && number == (p.position.map(seriesNumber) ?? "")
    }

    private func fill(_ p: SeriesPlacement?) {
        name = p?.name ?? ""
        number = p?.position.map(seriesNumber) ?? ""
    }

    /// Once: coming back from the cover picker must not undo what was typed.
    private func load() {
        guard !loaded else { return }
        loaded = true
        fill(series)
        genre = savedGenre
        format = savedFormat
        kind = comic?.kind
    }

    /// Writes only what changed.
    private func save() {
        let edit = SeriesShelf.edit(entry.bookcaseSeries, name: name, number: number)
        if case .problem(let message) = edit { error = FormError(message); return }
        saving = true
        error = nil
        let newKind = canSetComicKind && kind != comic?.kind ? kind : nil
        Task {
            do {
                if let newKind { try await api.setComicKind(bookId: entry.bookId, kind: newKind) }
                if case .save(let name, let position) = edit {
                    try await api.setSeries(shelfEntryId: entry.id, name: name, position: position)
                }
                if genre != savedGenre { try await api.setGenre(shelfEntryId: entry.id, genre: genre) }
                if format != savedFormat { try await api.setFormat(format, for: [entry.id]) }
                dismiss()
                await onSaved(newKind != nil)
            } catch {
                self.error = FormError((error as? SocialError)?.errorDescription ?? "Couldn't save that. \(ErrorText.reason(error))")
                saving = false
            }
        }
    }
}

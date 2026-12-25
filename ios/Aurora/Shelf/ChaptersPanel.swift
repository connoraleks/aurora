import SwiftUI

/// The book's chapter lists: the shared map that lines up listeners and readers. Anyone
/// reading the book can fill them in, from Audible or by hand. Titles can give things
/// away, so the lists themselves sit behind a button. Matches the website's Chapters card.
struct ChaptersPanel: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    @State private var lists = Chapters.Lists()
    @State private var textSource: String?
    @State private var audioSource: String?
    @State private var audibleAsin: String?
    @State private var searching = false
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Chapters").font(Theme.display(20)).foregroundStyle(Theme.ink)
            Text("Chapters line up everyone's progress, whatever they're reading on: a listener on \u{201C}Chapter 12, 14:03\u{201D} lands on the same spot as a reader on page 210.")
                .font(.footnote).foregroundStyle(Theme.inkMuted)
            VStack(alignment: .leading, spacing: 4) {
                line("Book", lists.text.isEmpty
                    ? "no chapter list yet. Open the book in the reader to add one."
                    : "\(Competition.plural(lists.text.count, "chapter")), \(Self.sourceLabel(textSource))")
                line("Audiobook", lists.audio.isEmpty
                    ? "no chapter times yet."
                    : "\(Competition.plural(lists.audio.count, "chapter")), \(LogProgressSheet.hmWords(lists.audioSeconds ?? 0)), \(Self.sourceLabel(audioSource))\(audibleAsin.map { " (\($0))" } ?? "")")
            }
            FlowLayout(spacing: 8) {
                Button { searching = true } label: {
                    Label(lists.audio.isEmpty ? "Find audiobook chapter times" : "Use a different audiobook edition", systemImage: "headphones")
                }
                .buttonStyle(.smallPill)
                Button { editing = true } label: { Label("See or edit the lists", systemImage: "list.bullet") }
                    .buttonStyle(.smallPill)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .task { await load() }
        .sheet(isPresented: $searching) {
            AudibleSearchSheet(api: api, bookId: entry.bookId, initialQuery: [entry.book.title, entry.book.authors.first].compactMap { $0 }.joined(separator: " ")) {
                await load()
            }
        }
        .sheet(isPresented: $editing) {
            ChapterListEditor(api: api, bookId: entry.bookId, lists: lists, totalPages: entry.totalPages) { await load() }
        }
    }

    private func line(_ label: String, _ text: String) -> some View {
        (Text("\(label): ").fontWeight(.semibold).foregroundColor(Theme.ink) + Text(text).foregroundColor(Theme.inkMuted))
            .font(.footnote)
    }

    private func load() async {
        guard let loaded = try? await api.chapterLists(bookId: entry.bookId) else { return }
        lists = loaded.lists
        textSource = loaded.textSource
        audioSource = loaded.audioSource
        audibleAsin = loaded.audibleAsin
    }

    static func sourceLabel(_ source: String?) -> String {
        switch source {
        case "epub": "measured by the Book Worms reader"
        case "audnexus": "from Audible"
        default: "typed in by a reader"
        }
    }
}

/// Shown in Log progress's Chapter tab when the book has no chapter list yet: looks the book
/// up on Audible straight away, so one tap on the right edition fills the chapters in for
/// everyone reading it. Audible chapters work for paper and ebook logs too (they map to percents).
struct ChapterFinderSection: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    let onSaved: () async -> Void
    @State private var results: [AudibleEdition]?
    @State private var busy = false
    @State private var error: String?
    @State private var searching = false
    @State private var editing = false

    private var query: String {
        [entry.book.title, entry.book.authors.first].compactMap { $0 }.joined(separator: " ")
    }

    var body: some View {
        Section {
            if results == nil, error == nil {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Looking for this book on Audible…").foregroundStyle(Theme.inkMuted)
                }
            }
            if let results {
                ForEach(results.prefix(4)) { r in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                            Text(AudibleSearchSheet.details(r)).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Button("Use this") { pick(r.asin) }
                            .buttonStyle(.smallPill)
                            .disabled(busy)
                    }
                }
            }
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
            AccentButton("Search Audible differently", systemImage: "magnifyingglass") { searching = true }
            AccentButton("Type the chapters in", systemImage: "list.bullet") { editing = true }
        } header: {
            Text("No chapter list yet")
        } footer: {
            Text("Pick your audiobook's edition to add its chapters for everyone reading this book. Only chapter names and times are saved.")
        }
        .task { await search() }
        .sheet(isPresented: $searching) {
            AudibleSearchSheet(api: api, bookId: entry.bookId, initialQuery: query) { await onSaved() }
        }
        .sheet(isPresented: $editing) {
            ChapterListEditor(api: api, bookId: entry.bookId, lists: Chapters.Lists(), totalPages: entry.totalPages) { await onSaved() }
        }
    }

    private func search() async {
        guard results == nil else { return }
        do {
            let found = try await api.searchAudible(bookId: entry.bookId, query: query)
            results = found
            if found.isEmpty { error = "Audible has no match by that title. Search differently, or type the chapters in." }
        } catch {
            self.error = "Audible search isn't responding. Try again in a moment."
        }
    }

    private func pick(_ asin: String) {
        busy = true
        error = nil
        Task {
            do {
                try await api.useAudibleEdition(bookId: entry.bookId, asin: asin)
                await onSaved()
            } catch {
                self.error = "Audible has no chapter times for that edition. Try another, or type them in."
            }
            busy = false
        }
    }
}

/// Search Audible (or paste a link) and save that edition's chapter times on the book.
struct AudibleSearchSheet: View {
    let api: AuroraAPI
    let bookId: UUID
    let onSaved: () async -> Void
    @State private var query: String
    @State private var results: [AudibleEdition]?
    @State private var busy = false
    @State private var error: FormError?
    @Environment(\.dismiss) private var dismiss

    init(api: AuroraAPI, bookId: UUID, initialQuery: String, onSaved: @escaping () async -> Void) {
        self.api = api
        self.bookId = bookId
        self.onSaved = onSaved
        _query = State(initialValue: initialQuery)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Search Audible or paste a link", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit(search)
                    AccentButton(busy && results == nil ? "Looking…" : "Search", action: search).disabled(busy)
                } footer: {
                    Text("No Amazon sign-in needed; only chapter names and times are saved.")
                }
                if let results, !results.isEmpty {
                    Section("Editions") {
                        ForEach(results) { r in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                                    Text(Self.details(r)).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(2)
                                }
                                Spacer(minLength: 0)
                                Button("Use this") { pick(r.asin) }
                                    .buttonStyle(.smallPill)
                                    .disabled(busy)
                            }
                        }
                    }
                }
                FormErrorSection(error)
            }
            .themedForm()
            .showsFormError(error)
            .navigationTitle("Audiobook chapters")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
        }
        .sheetClose("Cancel")
    }

    static func details(_ r: AudibleEdition) -> String {
        [
            r.authors.isEmpty ? nil : r.authors.joined(separator: ", "),
            r.narrators.isEmpty ? nil : "read by " + r.narrators.joined(separator: ", "),
            r.runtimeSeconds.map(LogProgressSheet.hmWords),
        ].compactMap { $0 }.joined(separator: " · ")
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        busy = true
        error = nil
        Task {
            do {
                let found = try await api.searchAudible(bookId: bookId, query: q)
                results = found
                if found.isEmpty { error = FormError("No matches. Try the title alone, or paste the Audible link.") }
            } catch {
                self.error = FormError("Audible search isn't responding. Try again.")
            }
            busy = false
        }
    }

    private func pick(_ asin: String) {
        busy = true
        error = nil
        Task {
            do {
                try await api.useAudibleEdition(bookId: bookId, asin: asin)
                await onSaved()
                dismiss()
            } catch {
                self.error = FormError("Couldn't find chapter times for that edition. You can type them in instead.")
            }
            busy = false
        }
    }
}

/// Type in or fix the book's chapter lists, one chapter per line, like the website's editor.
struct ChapterListEditor: View {
    let api: AuroraAPI
    let bookId: UUID
    let onSaved: () async -> Void
    @State private var kind = "text"
    @State private var textLines: String
    @State private var audioLines: String
    @State private var pagesText: String
    @State private var lengthText: String
    @State private var saving = false
    @State private var message: String?
    @State private var error: FormError?
    @Environment(\.dismiss) private var dismiss

    init(api: AuroraAPI, bookId: UUID, lists: Chapters.Lists, totalPages: Int?, onSaved: @escaping () async -> Void) {
        self.api = api
        self.bookId = bookId
        self.onSaved = onSaved
        _textLines = State(initialValue: lists.text.map { "\($0.title) | \(Self.percentText($0.startPercent))%" }.joined(separator: "\n"))
        _audioLines = State(initialValue: lists.audio.map { "\($0.title) | \(Self.clock($0.startSeconds))" }.joined(separator: "\n"))
        _pagesText = State(initialValue: totalPages.map(String.init) ?? "")
        _lengthText = State(initialValue: lists.audioSeconds.map(LogProgressSheet.hm) ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("List", selection: $kind) {
                        Text("Book").tag("text")
                        Text("Audiobook").tag("audio")
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text("Chapter titles may contain spoilers.")
                }
                Section {
                    TextEditor(text: kind == "text" ? $textLines : $audioLines)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 220)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } footer: {
                    Text(kind == "text"
                        ? "One per line. Add where it starts if you know it: Chapter 3 | p. 40, or Chapter 3 | 12%. Chapters without one are spread evenly."
                        : "One per line with its start time: Chapter 3 | 1:02:03.")
                }
                Section {
                    if kind == "text" {
                        LabeledContent("Pages in your copy") {
                            TextField("for p. numbers", text: $pagesText).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                        }
                    } else {
                        LabeledContent("Audiobook length") {
                            TextField("16:10", text: $lengthText).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                        }
                    }
                }
                if let message { Section { Text(message).foregroundStyle(Theme.inkMuted) } }
                FormErrorSection(error)
            }
            .themedForm()
            .showsFormError(error)
            .navigationTitle("Chapter lists")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { ConfirmButton(saving ? "Saving…" : "Save", action: save).disabled(saving) }
            }
        }
        .sheetClose("Done")
    }

    private func save() {
        saving = true
        error = nil
        message = nil
        let pages = Int(pagesText.trimmingCharacters(in: .whitespaces))
        Task {
            do {
                let n = try await api.saveChapterList(
                    bookId: bookId, kind: kind, lines: kind == "text" ? textLines : audioLines,
                    totalPages: kind == "text" ? pages : nil, audioLength: kind == "audio" ? lengthText : nil
                )
                message = n > 0 ? "Saved \(Competition.plural(n, "chapter"))." : "Cleared."
                await onSaved()
            } catch {
                self.error = FormError((error as? SocialError)?.errorDescription ?? "Couldn't save the chapters. Try again.")
            }
            saving = false
        }
    }

    static func percentText(_ p: Double) -> String {
        let r = (p * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(r)
    }

    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return "\(s / 3600):" + String(format: "%02d:%02d", (s % 3600) / 60, s % 60)
    }
}

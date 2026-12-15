import SwiftUI

// Saved quotes as the book page and the profile show them, and the sheet that adds or
// changes one. Matches src/components/quotes.tsx on the website.

/// One quote: the passage, the reader's note, where it's from, and what you can do with it.
/// A quote from a book the person looking hasn't started stays covered until they tap it.
struct QuoteRowView: View {
    /// Under the passage: who saved it (a book's page) or which book it's from (a profile).
    enum Byline {
        case person(name: String, username: String?, avatarUrl: String?)
        case book(title: String, bookId: UUID)
    }

    let quote: SavedQuote
    var byline: Byline?
    /// The passage with its author and title, for the share sheet.
    let shareText: String
    /// What a covered quote says instead of its text.
    var coveredText = ""
    var filterProfanity = true
    var onEdit: (() -> Void)?
    var onPin: (() -> Void)?
    var onDelete: (() -> Void)?
    var onReport: (() -> Void)?
    /// Opens the share card for this quote ("Share as picture").
    var onShareCard: (() -> Void)?
    /// The reader's clubs that have the book, and what posting this quote to one does.
    var clubs: [BookClubContext] = []
    var onPostToClub: ((BookClubContext) -> Void)?
    @State private var revealed = false
    @State private var confirmDelete = false

    var body: some View {
        if quote.covered, !revealed {
            covered
        } else {
            shown
        }
    }

    private var covered: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 6) {
                bylineView
                Text(coveredText).font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            Button("Tap to reveal") { withAnimation(.easeInOut(duration: 0.2)) { revealed = true } }
                .buttonStyle(.smallPill)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        )
    }

    private var passage: String {
        quote.mine ? quote.body : DiscussionCopy.display(quote.body, filter: filterProfanity)
    }

    private var noteText: String? {
        guard let note = quote.note, !note.isEmpty else { return nil }
        return quote.mine ? note : DiscussionCopy.display(note, filter: filterProfanity)
    }

    private var shown: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 1)
                .fill(Theme.accent)
                .frame(width: 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text("\u{201C}\(passage)\u{201D}")
                    .font(Theme.display(17, weight: .regular))
                    .lineSpacing(4)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if let noteText {
                    Text(noteText)
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                FlowLayout(spacing: 8) {
                    bylineView
                    if let place = QuoteCopy.placeText(percent: quote.percent, label: quote.placeLabel) {
                        Text(place).font(.caption).foregroundStyle(Theme.inkFaint)
                    }
                    if quote.pinned { TagBadge(text: "Pinned", accent: true) }
                    if quote.isPrivate { TagBadge(text: "Only me") }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
        .confirmationDialog("Delete this quote?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { onDelete?() }
        }
    }

    @ViewBuilder
    private var bylineView: some View {
        switch byline {
        case .person(let name, let username, let avatarUrl):
            let label = HStack(spacing: 6) {
                SmallAvatar(url: avatarUrl, name: name, size: 20)
                Text(name).font(.caption.weight(.semibold)).foregroundStyle(Theme.inkMuted)
            }
            if let username {
                NavigationLink(value: PersonRoute(username: username)) { label }.buttonStyle(.plain)
            } else {
                label
            }
        case .book(let title, let bookId):
            NavigationLink(value: BookRoute(bookId: bookId)) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkMuted)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
        case nil:
            EmptyView()
        }
    }

    /// Share, and what else this reader may do: change, pin or delete their own, report someone else's.
    private var actions: some View {
        Menu {
            ShareLink(item: shareText) { Label("Share", systemImage: "square.and.arrow.up") }
            if let onShareCard { Button("Share as picture", systemImage: "photo", action: onShareCard) }
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = shareText }
            if quote.mine {
                if let onPostToClub, quote.percent != nil {
                    if clubs.count == 1, let club = clubs.first {
                        Button("Post to \(club.clubName)", systemImage: "bubble.left") { onPostToClub(club) }
                    } else if clubs.count > 1 {
                        Menu("Post to club", systemImage: "bubble.left") {
                            ForEach(clubs) { club in Button(club.clubName) { onPostToClub(club) } }
                        }
                    }
                }
                if let onEdit { Button("Edit", systemImage: "pencil", action: onEdit) }
                if let onPin, !quote.isPrivate {
                    Button(quote.pinned ? "Unpin" : "Pin to profile", systemImage: quote.pinned ? "pin.slash" : "pin", action: onPin)
                }
                if onDelete != nil {
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            } else if let onReport {
                Button("Report", systemImage: "flag", action: onReport)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.inkMuted)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Quote options")
        // A 44 pt tap area that takes up the room of the 36 pt mark it is drawn as.
        .padding(-4)
    }
}

// MARK: - Add or edit

/// Add or change a quote: the passage, where it is in the book, a note, and Only me. The
/// place starts where the reader is; changing the chapter, the page or the percent keeps the
/// other two in step.
struct QuoteEditorSheet: View {
    let api: AuroraAPI
    let draft: QuoteDraft
    var onSaved: (SavedQuote) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var note: String
    @State private var onlyMe: Bool
    @State private var percentText: String
    @State private var pageText: String
    /// Only a page the reader typed names the place ("p. 214"); one worked out from the percent doesn't.
    @State private var typedPage: Bool
    @State private var chapterIndex: Int?
    @State private var chapters: [Chapters.Chapter] = []
    /// The place as it came (from the reader, or a saved quote) is kept until something here changes it.
    @State private var placeTouched = false
    @State private var isSaving = false
    @State private var error: String?

    init(api: AuroraAPI, draft: QuoteDraft, onSaved: @escaping (SavedQuote) -> Void = { _ in }) {
        self.api = api
        self.draft = draft
        self.onSaved = onSaved
        let labelPage = QuoteCopy.page(inLabel: draft.placeLabel)
        _text = State(initialValue: draft.body)
        _note = State(initialValue: draft.note)
        _onlyMe = State(initialValue: draft.onlyMe)
        _percentText = State(initialValue: draft.percent.map(Self.trim) ?? "")
        _typedPage = State(initialValue: labelPage != nil)
        if let labelPage {
            _pageText = State(initialValue: String(labelPage))
        } else if let percent = draft.percent, let total = draft.totalPages, total > 0 {
            _pageText = State(initialValue: String(QuoteCopy.page(at: percent, totalPages: total)))
        } else {
            _pageText = State(initialValue: "")
        }
    }

    private static func trim(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }

    private static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    private var cleaned: String { QuoteCopy.clean(text) }
    private var length: Int { QuoteCopy.length(cleaned) }
    private var isOver: Bool { length > QuoteCopy.maxLength }
    private var hasPages: Bool { (draft.totalPages ?? 0) > 0 }
    private var isNew: Bool { draft.quoteId == nil }

    /// The place to save: as it came when nothing here changed it, else from the fields.
    private var place: QuoteCopy.Place {
        if !placeTouched, !isNew || draft.source == "reader" {
            return QuoteCopy.Place(percent: draft.percent, label: draft.placeLabel)
        }
        return QuoteCopy.resolvePlace(
            percent: typedPage ? nil : Self.number(percentText),
            page: typedPage ? Int(pageText.trimmingCharacters(in: .whitespaces)) : nil,
            totalPages: draft.totalPages,
            chapter: chapterIndex.flatMap { index in chapters.first { $0.index == index } }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Type or paste the passage", text: $text, axis: .vertical)
                        .lineLimit(4 ... 14)
                        .font(Theme.display(17, weight: .regular))
                        .accessibilityLabel("The passage")
                } header: {
                    Text(draft.bookTitle).textCase(nil)
                } footer: {
                    HStack(alignment: .firstTextBaseline) {
                        if isNew, draft.source == "manual", text.isEmpty {
                            Text("Reading on paper? Tap the box, then Scan Text, to capture a passage with the camera.")
                        }
                        Spacer(minLength: 8)
                        Text("\(length.formatted()) / \(QuoteCopy.maxLength.formatted())")
                            .monospacedDigit()
                            .foregroundStyle(isOver ? Theme.danger : Color.secondary)
                    }
                }

                Section {
                    if !chapters.isEmpty {
                        Picker("Chapter", selection: chapterBinding) {
                            Text("No chapter").tag(Int?.none)
                            ForEach(chapters) { Text($0.title).tag(Int?.some($0.index)) }
                        }
                    }
                    if hasPages {
                        LabeledContent("Page") {
                            TextField("Page", text: pageBinding)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    LabeledContent("Percent") {
                        HStack(spacing: 2) {
                            TextField("0", text: percentBinding)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel("Percent of the way through")
                            Text("%").foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Where in the book")
                } footer: {
                    Text("Friends who haven't read that far won't be shown it.")
                }

                Section {
                    TextField("Add a note (optional)", text: $note, axis: .vertical)
                        .lineLimit(1 ... 5)
                        .accessibilityLabel("Your note")
                }

                Section {
                    Toggle("Only me", isOn: $onlyMe)
                } footer: {
                    Text(onlyMe ? "Nobody else sees this quote." : "People who can see your library see it.")
                }

                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .readableColumn()
            .background(Color(.systemGroupedBackground))
            .navigationTitle(isNew ? "Save a quote" : "Edit quote")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save", action: save).disabled(isSaving || isOver || cleaned.isEmpty)
                }
            }
            .task { await loadChapters() }
        }
        .presentationDetents([.large])
        .tallSheetOnPad()
    }

    // MARK: Place

    private var chapterBinding: Binding<Int?> {
        Binding(get: { chapterIndex }, set: { changeChapter($0) })
    }

    private var pageBinding: Binding<String> {
        Binding(get: { pageText }, set: { changePage(String($0.filter(\.isNumber).prefix(6))) })
    }

    private var percentBinding: Binding<String> {
        Binding(get: { percentText }, set: { changePercent(String($0.prefix(6))) })
    }

    private func pageString(at percent: Double) -> String {
        guard let total = draft.totalPages, total > 0 else { return "" }
        return String(QuoteCopy.page(at: percent, totalPages: total))
    }

    private func changePercent(_ value: String) {
        guard value != percentText else { return }
        percentText = value
        typedPage = false
        placeTouched = true
        guard let n = Self.number(value) else { return }
        pageText = pageString(at: n)
        if !chapters.isEmpty { chapterIndex = Chapters.chapter(at: n, in: chapters)?.index }
    }

    private func changePage(_ value: String) {
        guard value != pageText else { return }
        pageText = value
        typedPage = !value.isEmpty
        placeTouched = true
        guard let n = Int(value), let total = draft.totalPages, total > 0 else { return }
        let percent = min(100, Double(n) / Double(total) * 100)
        percentText = Self.trim(percent)
        if !chapters.isEmpty { chapterIndex = Chapters.chapter(at: percent, in: chapters)?.index }
    }

    private func changeChapter(_ index: Int?) {
        guard index != chapterIndex else { return }
        chapterIndex = index
        placeTouched = true
        guard let picked = chapters.first(where: { $0.index == index }) else { return }
        // Already inside that chapter: keep the exact place. Otherwise go to the chapter's end,
        // so nobody still reading the chapter is shown the quote early.
        if let n = Self.number(percentText), n >= picked.startPercent, n <= picked.endPercent { return }
        let end = min(100, picked.endPercent.rounded(.up))
        percentText = Self.trim(end)
        pageText = pageString(at: end)
        typedPage = false
    }

    private func loadChapters() async {
        guard chapters.isEmpty, let loaded = try? await api.chapterLists(bookId: draft.bookId) else { return }
        let merged = Chapters.merge(loaded.lists)
        chapters = merged
        guard !placeTouched else { return }
        if let named = merged.first(where: { $0.title == draft.placeLabel }) {
            chapterIndex = named.index
        } else if !typedPage, let percent = draft.percent {
            chapterIndex = Chapters.chapter(at: percent, in: merged)?.index
        }
    }

    private func save() {
        let place = self.place
        if let problem = QuoteCopy.problem(body: cleaned, percent: place.percent, onlyMe: onlyMe) {
            error = problem
            return
        }
        var changed = draft
        changed.body = cleaned
        changed.note = note
        changed.onlyMe = onlyMe
        changed.percent = place.percent
        changed.placeLabel = place.label
        isSaving = true
        error = nil
        Task {
            defer { isSaving = false }
            do {
                let saved = try await api.saveQuote(changed)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onSaved(saved)
                dismiss()
            } catch {
                self.error = (error as? SocialError)?.errorDescription ?? "Couldn't save the quote. Check your connection and try again."
            }
        }
    }
}

// MARK: - Book page

/// The Quotes row of a book's "More" card. Closed, it says how many you've saved; open:
/// yours first with "Add a quote", then your friends' and clubmates'. Quotes from further
/// on than you have read are counted, never shown.
struct BookQuotesRow: View {
    let api: AuroraAPI
    let bookId: UUID
    let title: String
    let authors: [String]
    /// Pages in the reader's own copy, else the catalog's count.
    var totalPages: Int?
    /// Where the reader is now, for a new quote's starting place.
    var startPercent: Double?
    var filterProfanity = true
    /// Changes when the quotes may have (the reader was open): loads them again.
    var version = 0
    @State private var data: BookQuotes?
    /// The book's cover, for the share card.
    var coverUrl: String?
    /// The reader's clubs that have this book: their own quotes can be posted to those discussions.
    var clubs: [BookClubContext] = []
    @State private var draft: QuoteDraft?
    @State private var card: QuoteCard.Request?
    @State private var reporting: ReportTarget?
    @State private var posting: PostTarget?
    /// "Posted to The Night Owls." after a quote went to a club.
    @State private var postedNotice: String?
    @State private var error: String?

    private struct ReportTarget: Identifiable {
        let id: UUID
    }

    /// A quote on its way to a club's discussion, waiting for the reader's OK.
    private struct PostTarget {
        let quote: SavedQuote
        let club: BookClubContext
    }

    private struct LoadKey: Hashable {
        let bookId: UUID
        let version: Int
    }

    var body: some View {
        let split = QuoteCopy.split(data?.quotes ?? [])
        let locked = QuoteCopy.lockedMessage(count: data?.lockedCount ?? 0, next: data?.nextLockedPercent)
        let postable = QuoteCopy.postableClubs(clubs)
        // "2 saved", "3 from friends", or the nudge to save one.
        let value = !split.mine.isEmpty
            ? "\(split.mine.count) saved"
            : (!split.others.isEmpty ? "\(split.others.count) from friends" : "Save a line you love")
        // The first row of "More": no line above it.
        BookMoreRow(icon: "quote.opening", label: "Quotes", value: data == nil ? nil : value, divider: false) {
            if data != nil, split.mine.isEmpty {
                Text("Keep the lines you love, from any copy. Type, paste or scan one here, or select text while reading in the app.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(split.mine) { quote in
                QuoteRowView(
                    quote: quote,
                    shareText: QuoteCopy.shareText(quote.body, title: title, authors: authors),
                    onEdit: { draft = QuoteDraft.editing(quote, title: title, totalPages: totalPages) },
                    onPin: { change { try await api.pinQuote(id: quote.id, pinned: !quote.pinned) } },
                    onDelete: { change { try await api.deleteQuote(id: quote.id) } },
                    onShareCard: { card = cardRequest(quote) },
                    clubs: postable,
                    onPostToClub: { club in posting = PostTarget(quote: quote, club: club) }
                )
            }
            if let postedNotice {
                Label(postedNotice, systemImage: "checkmark.circle")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
            }
            Button("Add a quote", systemImage: "plus") {
                draft = QuoteDraft.new(bookId: bookId, title: title, startPercent: startPercent, totalPages: totalPages)
            }
            .buttonStyle(.smallPill)
            if !split.others.isEmpty || locked != nil {
                RowDivider()
                Text("FROM YOUR FRIENDS AND CLUBS")
                    .font(.caption2.weight(.medium))
                    .tracking(0.6)
                    .foregroundStyle(Theme.inkFaint)
                ForEach(split.others) { quote in
                    QuoteRowView(
                        quote: quote,
                        byline: .person(name: quote.displayName ?? "A reader", username: quote.username, avatarUrl: quote.avatarUrl),
                        shareText: QuoteCopy.shareText(quote.body, title: title, authors: authors),
                        coveredText: QuoteCopy.coveredOnBook,
                        filterProfanity: filterProfanity,
                        onReport: { reporting = ReportTarget(id: quote.id) },
                        onShareCard: { card = cardRequest(quote) }
                    )
                }
                if let locked {
                    Text(locked).font(.footnote).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .task(id: LoadKey(bookId: bookId, version: version)) { await load() }
        .sheet(item: $draft) { draft in
            QuoteEditorSheet(api: api, draft: draft) { _ in Task { await load() } }
        }
        .sheet(item: $reporting) { target in
            ReportSheet(api: api, subject: .quote, subjectId: target.id, title: "Report quote")
        }
        .sheet(item: $card) { QuoteCardSheet(api: api, request: $0) }
        .confirmationDialog(
            posting.map { "Post this quote to \($0.club.clubName)?" } ?? "",
            isPresented: Binding(get: { posting != nil }, set: { if !$0 { posting = nil } }),
            titleVisibility: .visible,
            presenting: posting
        ) { target in
            Button("Post") { post(target) }
        } message: { target in
            Text(postMessage(target.quote))
        }
        .errorAlert($error)
    }

    private func cardRequest(_ quote: SavedQuote) -> QuoteCard.Request {
        QuoteCard.Request(body: quote.body, title: title, author: authors.first, coverUrl: coverUrl)
    }

    private func postMessage(_ quote: SavedQuote) -> String {
        let place = QuoteCopy.placeText(percent: quote.percent, label: quote.placeLabel).map { " at \($0)" } ?? ""
        return "It goes in the club's discussion\(place), with your note. Members who haven't read that far won't see it."
    }

    private func post(_ target: PostTarget) {
        guard let percent = target.quote.percent else { return }
        Task {
            postedNotice = nil
            do {
                try await api.postComment(
                    clubBookId: target.club.clubBookId, parentId: nil,
                    body: QuoteCopy.commentBody(target.quote.body, note: target.quote.note),
                    anchorPercent: percent, anchorLabel: target.quote.placeLabel
                )
                postedNotice = "Posted to \(target.club.clubName)."
            } catch {
                self.error = (error as? SocialError)?.errorDescription ?? "Couldn't post that. Try again."
            }
        }
    }

    private func load() async {
        if let fresh = try? await api.bookQuotes(bookId: bookId) { data = fresh }
    }

    private func change(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

// MARK: - Profile

/// A reader's saved quotes under their bookcase: up to three pinned favourites first, then
/// the newest. Covered when the person looking hasn't started the book; left out (and only
/// counted) when they're reading it and haven't got that far.
struct ProfileQuotesSection: View {
    let api: AuroraAPI
    let userId: UUID
    let firstName: String
    let isMe: Bool
    @Environment(ShelfModel.self) private var shelf: ShelfModel?
    @State private var data: ReaderQuotes?
    @State private var filterProfanity = true
    @State private var draft: QuoteDraft?
    @State private var card: QuoteCard.Request?
    @State private var reporting: ReportTarget?
    @State private var error: String?

    private struct ReportTarget: Identifiable {
        let id: UUID
    }

    var body: some View {
        let quotes = data?.quotes ?? []
        let locked = QuoteCopy.lockedProfileMessage(count: data?.lockedCount ?? 0)
        Group {
            // Someone else's profile with nothing to show has no section at all.
            if let data, isMe || !quotes.isEmpty || locked != nil {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(isMe ? "Your quotes" : "\(firstName)'s quotes").font(Theme.display(26)).foregroundStyle(Theme.ink)
                        Spacer()
                        if data.total > 0 { Text("\(data.total)").font(.footnote).foregroundStyle(Theme.inkFaint) }
                    }
                    if quotes.isEmpty, isMe {
                        Text("Lines you save from your books show here. Add one from any book's page, or select text while reading in the app. Pin up to three favorites to the top.")
                            .font(.footnote)
                            .foregroundStyle(Theme.inkMuted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassPanel()
                    }
                    if !quotes.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 16, alignment: .top)], spacing: 16) {
                            ForEach(quotes) { quote in row(quote).glassPanel() }
                        }
                    }
                    if let line = footnote(data, locked: locked) {
                        Text(line).font(.footnote).foregroundStyle(Theme.inkMuted)
                    }
                }
            }
        }
        .task(id: userId) { await load() }
        .sheet(item: $draft) { draft in
            QuoteEditorSheet(api: api, draft: draft) { _ in Task { await load() } }
        }
        .sheet(item: $reporting) { target in
            ReportSheet(api: api, subject: .quote, subjectId: target.id, title: "Report quote")
        }
        .sheet(item: $card) { QuoteCardSheet(api: api, request: $0) }
        .errorAlert($error)
    }

    private func row(_ quote: SavedQuote) -> some View {
        let title = quote.bookTitle ?? "A book"
        return QuoteRowView(
            quote: quote,
            byline: .book(title: title, bookId: quote.bookId),
            shareText: QuoteCopy.shareText(quote.body, title: quote.bookTitle ?? "", authors: quote.bookAuthors ?? []),
            coveredText: QuoteCopy.coveredOnProfile,
            filterProfanity: filterProfanity,
            onEdit: { draft = QuoteDraft.editing(quote, title: title, totalPages: shelf?.entry(bookId: quote.bookId)?.totalPages) },
            onPin: { change { try await api.pinQuote(id: quote.id, pinned: !quote.pinned) } },
            onDelete: { change { try await api.deleteQuote(id: quote.id) } },
            onReport: { reporting = ReportTarget(id: quote.id) },
            onShareCard: {
                card = QuoteCard.Request(body: quote.body, title: quote.bookTitle ?? "", author: quote.bookAuthors?.first, coverUrl: quote.bookCoverUrl)
            }
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func footnote(_ data: ReaderQuotes, locked: String?) -> String? {
        let more = data.total - data.quotes.count
        let parts = [more > 0 ? "\(more) more on \(isMe ? "your" : "their") books' pages." : nil, locked].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private func load() async {
        async let quotes = api.readerQuotes(userId: userId)
        async let settings = api.editableProfile()
        if let fresh = try? await quotes { data = fresh }
        if let mine = try? await settings { filterProfanity = mine.filterProfanity }
    }

    private func change(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

// MARK: - Share card

/// A quote as a picture to share: square or tall, Night or Paper. The website draws it, so
/// it is the same card from the app and the site; this shows it and hands it to the share sheet.
struct QuoteCardSheet: View {
    let api: AuroraAPI
    let request: QuoteCard.Request
    @Environment(\.dismiss) private var dismiss
    @AppStorage("quoteCard.shape") private var shapeName = QuoteCard.Shape.square.rawValue
    @AppStorage("quoteCard.look") private var lookName = QuoteCard.Look.night.rawValue
    @State private var image: UIImage?
    @State private var file: URL?
    @State private var isDrawing = false
    @State private var error: String?

    private var shape: QuoteCard.Shape { QuoteCard.Shape(rawValue: shapeName) ?? .square }
    private var look: QuoteCard.Look { QuoteCard.Look(rawValue: lookName) ?? .night }

    private struct Choice: Hashable {
        let shape: String
        let look: String
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    preview
                    Picker("Shape", selection: $shapeName) {
                        ForEach(QuoteCard.Shape.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Look", selection: $lookName) {
                        ForEach(QuoteCard.Look.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    if let file {
                        ShareLink(item: file) {
                            Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.pillWide)
                    }
                    Text("The card names the book and its author, not you.")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkFaint)
                }
                .padding(20)
                .readableColumn(520)
            }
            .ambientBackground()
            .navigationTitle("Share as picture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: Choice(shape: shapeName, look: lookName)) { await draw() }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder
    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surfaceSunken)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .opacity(isDrawing ? 0.5 : 1)
                    .accessibilityLabel("The quote on a card")
            }
            if isDrawing { ProgressView() }
            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .multilineTextAlignment(.center)
                    .padding(20)
            }
        }
        .aspectRatio(shape.aspect, contentMode: .fit)
        .frame(maxHeight: 440)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.line))
    }

    private func draw() async {
        error = nil
        file = nil
        if let problem = QuoteCard.problem(body: QuoteCopy.clean(request.body), shape: shape) {
            image = nil
            error = problem
            return
        }
        isDrawing = true
        do {
            let data = try await api.quoteCard(request, shape: shape, look: look)
            try Task.checkCancellation()
            guard let drawn = UIImage(data: data) else { throw SocialError.message("The card couldn't be drawn. Try again.") }
            // The share sheet is given a file, so apps receive a PNG with a sensible name.
            let folder = FileManager.default.temporaryDirectory.appending(path: "quote-cards", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: QuoteCard.fileName(title: request.title))
            try data.write(to: url, options: .atomic)
            image = drawn
            file = url
            isDrawing = false
        } catch is CancellationError {
            // The shape or look changed while this one was being drawn: the next draw owns the spinner.
        } catch {
            guard !Task.isCancelled else { return }
            isDrawing = false
            image = nil
            self.error = (error as? SocialError)?.errorDescription ?? "The card couldn't be drawn. Check your connection and try again."
        }
    }
}

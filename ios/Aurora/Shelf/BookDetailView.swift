import SwiftUI

/// A book on the reader's shelf: progress, time left, their rating and review, and
/// what friends thought. Matches the website's book page.
struct BookDetailView: View {
    let api: AuroraAPI
    let entryId: UUID
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    @Environment(SessionLog.self) private var sessions
    @State private var reviews: [FriendReview] = []
    @State private var showsReview = false
    @State private var showsLog = false
    @State private var showsFinishDate = false
    @State private var showsCoverPicker = false
    @State private var openBook: LocalBook?
    @State private var backdrop: UIImage?
    @State private var events: [ProgressEvent] = []
    @State private var newShelf = false
    @State private var confirmRemove = false
    @State private var showsSeries = false
    @State private var error: String?
    @State private var comic: BookComic?
    @Environment(\.dismiss) private var dismiss

    private var entry: ShelfEntry? { shelf.entry(id: entryId) }
    private var local: LocalBook? { library.books.first { $0.shelfEntryId == entryId } }

    var body: some View {
        ScrollView {
            if let entry {
                VStack(alignment: .leading, spacing: 20) {
                    hero(entry)
                    if entry.status == "reading" { progress(entry) }
                    ComicPanel(api: api, bookId: entry.bookId, comic: comic) {
                        await shelf.refresh()
                        comic = try? await api.comicDetails(bookId: entry.bookId)
                    }
                    yourReview(entry)
                    shelves(entry)
                    friendsReviews
                    WhatReadersSayView(api: api, bookId: entry.bookId)
                    history(entry)
                    spoilerShield(entry)
                    ChaptersPanel(api: api, entry: entry)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
        }
        .ambientBackground(cover: backdrop)
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let entry {
                    Menu {
                        statusButtons(entry)
                        Divider()
                        Button("Series…", systemImage: "books.vertical") { showsSeries = true }
                        Link("Open on the web", destination: AppConfig.webURL.appending(path: "books/\(entry.bookId.uuidString.lowercased())"))
                        Button("Remove from library", systemImage: "trash", role: .destructive) { confirmRemove = true }
                    } label: {
                        Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink)
                    }
                }
            }
        }
        .task {
            guard let entry else { return }
            reviews = (try? await api.friendsReviews(bookId: entry.bookId)) ?? []
            comic = try? await api.comicDetails(bookId: entry.bookId)
            if entry.ownCoverUrl == nil, let local, let image = library.coverImage(for: local) {
                backdrop = image
            } else if let url = entry.coverUrl.flatMap(URL.init) {
                backdrop = await CoverLoader.image(for: url)
            }
        }
        .sheet(isPresented: $showsReview) {
            if let entry {
                ReviewSheet(
                    api: api,
                    entry: entry,
                    onSaved: { await shelf.refresh() },
                    // "Never read it?" only makes sense for a book marked read.
                    onRemoveBook: entry.status == "finished" ? { confirmRemove = true } : nil
                )
            }
        }
        .sheet(isPresented: $showsLog) {
            if let entry { LogProgressSheet(api: api, entry: entry) { await shelf.refresh() } }
        }
        .sheet(isPresented: $showsSeries) {
            if let entry { SeriesFixSheet(api: api, entry: entry) { await shelf.refresh() } }
        }
        .sheet(isPresented: $showsFinishDate) {
            if let entry { FinishDateSheet(api: api, entry: entry) { await shelf.refresh() } }
        }
        .sheet(isPresented: $showsCoverPicker) {
            if let entry {
                CoverPickerSheet(api: api, bookId: entry.bookId, title: entry.book.title,
                                 onPicked: { shelf.setOwnCover(bookId: entry.bookId, url: $0) },
                                 epubCover: local.flatMap(library.coverImage)) {
                    await shelf.refresh()
                    if let url = shelf.entry(id: entry.id)?.coverUrl.flatMap(URL.init) {
                        backdrop = await CoverLoader.image(for: url)
                    }
                }
            }
        }
        .fullScreenCover(item: $openBook) { book in
            OpenBookView(book: book, library: library, sessions: sessions, api: api)
                .onDisappear { Task { await shelf.refresh() } }
        }
        // History reloads whenever the shelf does (after logging, finishing, undoing).
        .task(id: shelf.version) {
            events = (try? await api.progressEvents(shelfEntryId: entryId)) ?? events
        }
        .sheet(isPresented: $newShelf) {
            ShelfNameSheet(title: "New shelf", existing: shelf.collections.map(\.name)) { name, _ in
                try await api.createCollection(name: name, entryId: entryId)
                await shelf.reloadCollections()
            }
        }
        .confirmationDialog("Remove this book from your library?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { remove() }
        } message: {
            Text("Its progress history, rating and review go too. Books on this \(DeviceName.casual) stay in the reader.")
        }
        .errorAlert($error)
    }

    // MARK: Shelves, history, spoiler shield

    private func shelves(_ entry: ShelfEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Shelves").font(Theme.display(20)).foregroundStyle(Theme.ink)
            if shelf.collections.isEmpty {
                Text("Group books your way, like Favorites or Cozy fantasy. Friends see them on your profile.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            FlowLayout(spacing: 8) {
                ForEach(shelf.collections) { c in
                    let on = c.entryIds.contains(entry.id)
                    Button {
                        toggle(c, on: !on)
                    } label: {
                        Label(c.name, systemImage: on ? "checkmark" : "plus")
                    }
                    .buttonStyle(.smallPill(selected: on))
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityHint(on ? "Takes the book off this shelf" : "Puts the book on this shelf")
                }
                Button { newShelf = true } label: { Label("New shelf", systemImage: "rectangle.stack.badge.plus") }
                    .buttonStyle(.smallPill)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    @ViewBuilder
    private func history(_ entry: ShelfEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("History").font(Theme.display(20)).foregroundStyle(Theme.ink)
            if events.isEmpty {
                Text("Your log entries will show up here.").font(.footnote).foregroundStyle(Theme.inkMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(events) { event in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 4) {
                                    Text(event.summary).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                    if event.page != nil || event.positionSeconds != nil {
                                        Text("· \(Int(event.percent.rounded(.down)))%").font(.subheadline).foregroundStyle(Theme.inkFaint)
                                    }
                                }
                                if let chapter = event.chapterLabel {
                                    Text(chapter).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(1)
                                }
                                if let note = event.note, !note.isEmpty {
                                    Text(note).font(.footnote).foregroundStyle(Theme.inkMuted)
                                }
                            }
                            Spacer(minLength: 0)
                            Text(Timestamp.short(event.createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
                            Button("Undo") { undo(event) }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .accessibilityLabel("Delete this entry")
                        }
                        .padding(.vertical, 9)
                        if event.id != events.last?.id { RowDivider() }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private func spoilerShield(_ entry: ShelfEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { entry.spoilerShield }, set: { on in
                Task {
                    await perform($error) { try await api.setSpoilerShield(shelfEntryId: entry.id, on: on) }
                    await shelf.refresh()
                }
            })) {
                Text("Spoiler shield").font(Theme.display(20)).foregroundStyle(Theme.ink)
            }
            .tint(Theme.accent)
            Text(entry.spoilerShield
                ? "On. Club discussion past your position stays hidden until you catch up."
                : "Off. You'll see all club discussion for this book, including what's ahead of you.")
                .font(.footnote).foregroundStyle(Theme.inkMuted)
        }
        .glassPanel()
    }

    private func toggle(_ collection: ShelfCollection, on: Bool) {
        Task {
            await perform($error) { try await api.setOnCollection(collection.id, entryId: entryId, on: on) }
            await shelf.reloadCollections()
        }
    }

    private func undo(_ event: ProgressEvent) {
        Task {
            await perform($error) { try await api.deleteProgressEvent(event.id) }
            events.removeAll { $0.id == event.id }
            await shelf.refresh()
        }
    }

    private func remove() {
        Task {
            await perform($error) { try await api.removeFromShelf(entryId) }
            if error == nil {
                // Keep the EPUB on this phone, but stop syncing it to an entry that's gone.
                if let local { library.update(local.id) { $0.shelfEntryId = nil; $0.auroraBookId = nil } }
                dismiss()
                await shelf.refresh()
            }
        }
    }

    private func hero(_ entry: ShelfEntry) -> some View {
        VStack(spacing: 16) {
            BookCoverView(
                title: entry.book.title,
                author: entry.book.authors.first,
                // Cover art the reader chose beats the EPUB's own cover.
                image: entry.ownCoverUrl == nil ? local.flatMap(library.coverImage) : nil,
                url: entry.coverUrl.flatMap(URL.init),
                width: 150
            )
            Button("Choose cover art") { showsCoverPicker = true }
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.inkMuted)
            VStack(spacing: 6) {
                if let comic { Chip(text: comic.kind.label) }
                Text(entry.book.title)
                    .font(Theme.display(26))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.ink)
                Text(entry.book.authors.joined(separator: ", "))
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                SeriesLineView(api: api, bookId: entry.bookId)
                if let rating = entry.rating {
                    Stars(rating: rating, size: 15)
                }
            }
            HStack(spacing: 10) {
                if let local {
                    Button { openBook = local } label: {
                        Label(entry.progressPercent > 0 ? "Continue · \(Int(entry.progressPercent.rounded()))%" : "Start reading", systemImage: "play.fill")
                    }
                    .buttonStyle(.pill)
                }
                // Every book gets the same logging, however it's read: in the app, an
                // audiobook, or a paper copy. Reading in the app only adds Continue.
                if entry.status != "finished" {
                    Button("Log progress") { showsLog = true }
                        .buttonStyle(PillButtonStyle(kind: local == nil ? .primary : .secondary))
                    // Most issues are read in one sitting: one tap, as well as the usual logging.
                    if comic?.kind == .issue {
                        Button("Read it") {
                            Task {
                                try? await api.finishToday(entry)
                                await shelf.refresh()
                            }
                        }
                        .buttonStyle(.pillSecondary)
                    }
                }
                // Room for "Read it" on the folded Duo: the status is on the ellipsis menu instead.
                if !(comic?.kind == .issue && entry.status != "finished" && local != nil) {
                    // The status is also where you change it: finished, want to read, didn't finish.
                    Menu {
                        statusButtons(entry)
                    } label: {
                        HStack(spacing: 4) {
                            Text(statusLabel(entry.status))
                            Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Theme.surface))
                        .overlay(Capsule().stroke(Theme.line))
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .padding(.vertical, -6)
                    }
                    .accessibilityLabel("Status: \(statusLabel(entry.status))")
                    .accessibilityHint("Changes the status")
                }
            }
            if entry.status == "finished" {
                Text(FinishDateSheet.describe(entry.finishedOn))
                    .font(.caption).foregroundStyle(Theme.inkFaint)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    private func progress(_ entry: ShelfEntry) -> some View {
        let estimate = shelf.stats?.estimate(for: entry.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(Int(entry.progressPercent.rounded()))%").font(Theme.display(28)).monospacedDigit().foregroundStyle(Theme.ink)
                Spacer()
                if let estimate {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(estimate.remaining).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                        if let finish = shelf.stats.flatMap({ estimate.finishText(today: $0.today) }) {
                            Text(finish).font(.caption).foregroundStyle(Theme.inkMuted)
                        }
                    }
                }
            }
            AuroraProgressBar(fraction: entry.progressPercent / 100, height: 6)
            Text(local == nil
                ? "Log pages, percent, audiobook time or a chapter."
                : "Reading in the app logs itself. Listening or reading a paper copy too? Log it here, and the book opens at the furthest spot.")
                .font(.caption).foregroundStyle(Theme.inkFaint)
            Button("I finished it", systemImage: "checkmark") {
                Task {
                    await perform($error) { try await api.finishToday(entry) }
                    await shelf.refresh()
                }
            }
            .buttonStyle(.smallPill)
        }
        .glassPanel()
    }

    private func yourReview(_ entry: ShelfEntry) -> some View {
        let done = entry.status == "finished" || entry.status == "did_not_finish"
        let hasReview = entry.rating != nil || entry.review != nil || !entry.moods.isEmpty || entry.pace != nil
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(done ? "Your review" : "Rate it so far").font(Theme.display(20)).foregroundStyle(Theme.ink)
                Spacer()
                Button(hasReview ? "Edit" : "Add") { showsReview = true }
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
            }
            if hasReview {
                if let rating = entry.rating {
                    HStack(spacing: 8) {
                        Stars(rating: rating)
                        Text(Review.formatStars(rating)).font(.caption).foregroundStyle(Theme.inkMuted)
                    }
                }
                let tags = entry.moods + [entry.pace.map { "\($0) pace" }].compactMap { $0 }
                if !tags.isEmpty {
                    Text(tags.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkFaint)
                }
                if let text = entry.review {
                    Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
            } else {
                Text(done ? "How was it? A half-star rating, a few moods, or a proper review." : "You can rate and review once you finish, or now if you'd like.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
        }
        .glassPanel()
    }

    @ViewBuilder
    private var friendsReviews: some View {
        if !reviews.isEmpty {
            let avg = Review.averageStars(reviews.map(\.rating))
            let rated = reviews.filter { $0.rating != nil }.count
            let moods = Review.topMoods(reviews.map(\.moods))
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("What friends thought").font(Theme.display(20)).foregroundStyle(Theme.ink)
                    Spacer()
                    if let avg {
                        HStack(spacing: 6) {
                            Stars(rating: Int((avg * 2).rounded()), size: 12)
                            Text("\(avg, specifier: "%.1f") · \(rated)").font(.caption).foregroundStyle(Theme.inkMuted)
                        }
                    }
                }
                if !moods.isEmpty {
                    Text("Mostly \(moods.joined(separator: ", "))").font(.footnote).foregroundStyle(Theme.inkMuted)
                }
                ForEach(reviews) { review in
                    FriendReviewRow(review: review)
                }
            }
            .glassPanel()
        }
    }

    @ViewBuilder
    private func statusButtons(_ entry: ShelfEntry) -> some View {
        if entry.status == "finished" {
            Button("Change finish date…") { showsFinishDate = true }
        } else {
            Button(comic?.kind == .issue ? "Read it today" : "Finished it today") {
                Task {
                    try? await api.finishToday(entry)
                    await shelf.refresh()
                }
            }
            Button("Read it before…") { showsFinishDate = true }
        }
        ForEach(["want_to_read", "reading", "did_not_finish"], id: \.self) { status in
            if status != entry.status {
                Button(statusLabel(status)) {
                    Task {
                        try? await api.setStatus(shelfEntryId: entry.id, status: status)
                        await shelf.refresh()
                    }
                }
            }
        }
    }

    private func statusLabel(_ status: String) -> String {
        switch status {
        case "want_to_read": return "Want to read"
        case "reading": return "Reading"
        case "finished": return "Finished"
        case "did_not_finish": return "Didn't finish"
        default: return status
        }
    }
}

struct FriendReviewRow: View {
    let review: FriendReview
    @State private var revealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(review.profile.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Spacer()
                if let rating = review.rating { Stars(rating: rating, size: 11) }
            }
            let tags = review.moods + [review.pace.map { "\($0) pace" }].compactMap { $0 }
            if !tags.isEmpty {
                Text(tags.joined(separator: " · ")).font(.caption2).foregroundStyle(Theme.inkFaint)
            }
            if let text = review.review {
                if review.reviewHasSpoilers, !revealed {
                    Button("Contains spoilers. Show review") { revealed = true }
                        .font(.caption).foregroundStyle(Theme.inkFaint)
                } else {
                    Text(text).font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            }
        }
        .padding(.top, 8)
        .overlay(alignment: .top) { Divider().overlay(Theme.line) }
    }
}

/// Rate, pick moods and pace, and write a review.
struct ReviewSheet: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    var onSaved: () async -> Void
    /// Asks the book page to remove the whole book, after this sheet closes.
    var onRemoveBook: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false
    @State private var rating: Int
    @State private var review: String
    @State private var spoilers: Bool
    @State private var moods: Set<String>
    @State private var pace: String
    @State private var isSaving = false
    @State private var error: String?

    init(api: AuroraAPI, entry: ShelfEntry, onSaved: @escaping () async -> Void, onRemoveBook: (() -> Void)? = nil) {
        self.api = api
        self.entry = entry
        self.onSaved = onSaved
        self.onRemoveBook = onRemoveBook
        _rating = State(initialValue: entry.rating ?? 0)
        _review = State(initialValue: entry.review ?? "")
        _spoilers = State(initialValue: entry.reviewHasSpoilers)
        _moods = State(initialValue: Set(entry.moods))
        _pace = State(initialValue: entry.pace ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Rating") {
                    HStack {
                        StarPicker(rating: $rating)
                        Spacer()
                        Text(rating > 0 ? Review.formatStars(rating) : "Not rated").font(.caption).foregroundStyle(Theme.inkMuted)
                    }
                }
                Section {
                    FlowLayout(spacing: 8) {
                        ForEach(Review.moods, id: \.self) { mood in
                            let on = moods.contains(mood)
                            Button {
                                if on { moods.remove(mood) } else if moods.count < Review.maxMoods { moods.insert(mood) }
                            } label: {
                                Text(mood)
                                    .font(.footnote.weight(.medium))
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(Capsule().fill(on ? Theme.primary : Theme.surfaceSunken))
                                    .foregroundStyle(on ? Theme.primaryInk : Theme.ink)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Moods")
                } footer: {
                    Text("Up to \(Review.maxMoods).")
                }
                Section("Pace") {
                    Picker("Pace", selection: $pace) {
                        Text("Not set").tag("")
                        ForEach(Review.paces, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Review") {
                    TextEditor(text: $review).frame(minHeight: 120)
                    Toggle("Contains spoilers", isOn: $spoilers)
                }
                if hasSaved {
                    Section {
                        Button("Remove rating and review", role: .destructive) { confirmClear = true }
                            .disabled(isSaving)
                    }
                }
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .confirmationDialog("Remove your rating and review?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Remove rating and review", role: .destructive, action: clear)
                if let onRemoveBook {
                    Button("Never read it? Remove the book", role: .destructive) {
                        dismiss()
                        // Let the sheet finish closing before the page asks.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { onRemoveBook() }
                    }
                }
            } message: {
                Text("Your rating, moods, pace and review go. The book stays in your library unless you remove it too.")
            }
            .navigationTitle(entry.book.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(isSaving) }
            }
        }
    }

    private var hasSaved: Bool {
        entry.rating != nil || entry.review != nil || !entry.moods.isEmpty || entry.pace != nil
    }

    private func clear() {
        isSaving = true
        error = nil
        Task {
            do {
                try await api.saveReview(shelfEntryId: entry.id, .cleared)
                dismiss()
                await onSaved()
            } catch {
                self.error = "Couldn't remove your review. \(error.localizedDescription)"
            }
            isSaving = false
        }
    }

    private func save() {
        isSaving = true
        error = nil
        let text = String(review.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Review.maxReviewLength))
        let input = ReviewInput(
            rating: rating > 0 ? rating : nil,
            review: text.isEmpty ? nil : text,
            review_has_spoilers: text.isEmpty ? false : spoilers,
            moods: Review.moods.filter { moods.contains($0) },
            pace: pace.isEmpty ? nil : pace
        )
        Task {
            do {
                try await api.saveReview(shelfEntryId: entry.id, input)
                dismiss()
                await onSaved()
            } catch {
                self.error = "Couldn't save your review. \(error.localizedDescription)"
            }
            isSaving = false
        }
    }
}

/// Tap or drag across five stars for a half-star rating (1–10).
struct StarPicker: View {
    @Binding var rating: Int
    private let size: CGFloat = 30

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1 ... 5, id: \.self) { star in
                let filled = rating >= star * 2
                let half = !filled && rating == star * 2 - 1
                Image(systemName: filled ? "star.fill" : half ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(filled || half ? Theme.accent : Theme.inkFaint)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0).onChanged { value in
                let step = (size + 4)
                let raw = Int((value.location.x / step * 2).rounded(.up))
                rating = min(10, max(1, raw))
            }
        )
        .accessibilityElement()
        .accessibilityLabel("Rating")
        .accessibilityValue(rating > 0 ? Review.formatStars(rating) : "Not rated")
        .accessibilityAdjustableAction { direction in
            rating = min(10, max(0, rating + (direction == .increment ? 1 : -1)))
        }
    }
}

/// Wraps its children onto new lines, for mood chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width == .infinity ? x : width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

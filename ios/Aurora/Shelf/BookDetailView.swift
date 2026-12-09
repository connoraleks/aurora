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
    @State private var openBook: LocalBook?
    @State private var backdrop: UIImage?

    private var entry: ShelfEntry? { shelf.entry(id: entryId) }
    private var local: LocalBook? { library.books.first { $0.shelfEntryId == entryId } }

    var body: some View {
        ScrollView {
            if let entry {
                VStack(alignment: .leading, spacing: 20) {
                    hero(entry)
                    if entry.status == "reading" { progress(entry) }
                    yourReview(entry)
                    friendsReviews
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
        }
        .background(AmbientBackground(cover: backdrop))
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let entry {
                    Menu {
                        statusButtons(entry)
                        Divider()
                        Link("Open on the web", destination: AppConfig.webURL.appending(path: "books/\(entry.bookId.uuidString.lowercased())"))
                    } label: {
                        Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink)
                    }
                }
            }
        }
        .task {
            guard let entry else { return }
            reviews = (try? await api.friendsReviews(bookId: entry.bookId)) ?? []
            if let local, let image = library.coverImage(for: local) {
                backdrop = image
            } else if let url = entry.book.coverUrl.flatMap(URL.init) {
                backdrop = await CoverLoader.image(for: url)
            }
        }
        .sheet(isPresented: $showsReview) {
            if let entry { ReviewSheet(api: api, entry: entry) { await shelf.refresh() } }
        }
        .sheet(isPresented: $showsLog) {
            if let entry { LogProgressSheet(api: api, entry: entry) { await shelf.refresh() } }
        }
        .fullScreenCover(item: $openBook) { book in
            ReaderView(book: book, library: library, sessions: sessions, api: api)
                .onDisappear { Task { await shelf.refresh() } }
        }
    }

    private func hero(_ entry: ShelfEntry) -> some View {
        VStack(spacing: 16) {
            BookCoverView(
                title: entry.book.title,
                author: entry.book.authors.first,
                image: local.flatMap(library.coverImage),
                url: entry.book.coverUrl.flatMap(URL.init),
                width: 150
            )
            VStack(spacing: 6) {
                Text(entry.book.title)
                    .font(Theme.display(26))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.ink)
                Text(entry.book.authors.joined(separator: ", "))
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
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
                } else if entry.status != "finished" {
                    Button("Log progress") { showsLog = true }.buttonStyle(.pill)
                }
                Chip(text: statusLabel(entry.status))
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
            if local == nil {
                Text("Reading this somewhere else? Log pages, percent or audiobook time.")
                    .font(.caption).foregroundStyle(Theme.inkFaint)
            }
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
        ForEach(["want_to_read", "reading", "finished", "did_not_finish"], id: \.self) { status in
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
    @Environment(\.dismiss) private var dismiss
    @State private var rating: Int
    @State private var review: String
    @State private var spoilers: Bool
    @State private var moods: Set<String>
    @State private var pace: String
    @State private var isSaving = false
    @State private var error: String?

    init(api: AuroraAPI, entry: ShelfEntry, onSaved: @escaping () async -> Void) {
        self.api = api
        self.entry = entry
        self.onSaved = onSaved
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
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle(entry.book.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(isSaving) }
            }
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
                await onSaved()
                dismiss()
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

/// Log progress by percent or page for a book read outside the app.
struct LogProgressSheet: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    var onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var percent: Double
    @State private var isSaving = false
    @State private var error: String?

    init(api: AuroraAPI, entry: ShelfEntry, onSaved: @escaping () async -> Void) {
        self.api = api
        self.entry = entry
        self.onSaved = onSaved
        _percent = State(initialValue: entry.progressPercent)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("\(Int(percent.rounded()))%").font(Theme.display(28)).monospacedDigit()
                        Slider(value: $percent, in: 0 ... 100, step: 1)
                    }
                } footer: {
                    Text("Your clubs see discussion up to this point. For pages or audiobook time, use the website.")
                }
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle("Log progress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        isSaving = true
                        Task {
                            do {
                                try await api.logProgress(shelfEntryId: entry.id, percent: percent, chapter: nil, format: entry.format ?? "physical", source: "manual")
                                await onSaved()
                                dismiss()
                            } catch {
                                self.error = error.localizedDescription
                            }
                            isSaving = false
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
        .presentationDetents([.medium])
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

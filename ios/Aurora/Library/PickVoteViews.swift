import SwiftUI

/// "Help me pick": put books up for a vote, send the link, see how it's going. The website's
/// /shelf/discover/ask. Friends vote on the website, with or without an account.
struct PickVoteSheet: View {
    let api: AuroraAPI
    /// A book in the vote was tapped: the page this sheet is over opens it, so Back leads here.
    let openBook: (UUID) -> Void
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.dismiss) private var dismiss
    @State private var vote: PickVote?
    @State private var phase = Phase.loading
    @State private var picked: [SpaceBook] = []
    @State private var hours = PickVote.defaultHours
    @State private var picking = false
    @State private var starting = false
    @State private var copied = false
    @State private var confirmEnd = false
    @State private var confirmDelete = false
    @State private var picture: ShareCard.Request?
    @State private var error: String?

    private enum Phase { case loading, ready, failed }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch phase {
                    case .loading:
                        // The vote that is running, or the form that asks for one.
                        LoadingPanels(heights: [220, 110])
                    case .failed:
                        EmptyNote("Votes aren't available right now", detail: "Check your connection, or try again in a few minutes.").glassPanel()
                    case .ready:
                        if let vote { standing(vote) }
                        if vote?.closed != false {
                            if vote != nil {
                                Text("Ask again").font(Theme.display(22)).foregroundStyle(Theme.ink)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            asking
                        }
                    }
                }
                // The loading cards fade into the page; they don't cut to it.
                .settles(on: phase)
                .padding(20)
                .readableColumn(560)
            }
            .ambientBackground()
            .navigationTitle(PickVote.title)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .refreshable { await load() }
        }
        .sheetClose("Done")
        .usageScreen("Help me pick")
        .task { await load() }
        .sheet(isPresented: $picking) {
            LibraryBookPicker(
                books: PickVote.pickable(shelf.entries, privateCopies: shelf.privateCopies),
                exclude: Set(picked.map(\.id)),
                title: "Pick a book"
            ) { book in
                if picked.count < PickVote.sizes.upperBound { picked.append(book) }
            }
        }
        .sheet(item: $picture) { ShareCardSheet(api: api, request: $0) }
        .errorAlert($error)
    }

    // MARK: Asking

    private var asking: some View {
        VStack(alignment: .leading, spacing: 18) {
            if vote == nil {
                Text(PickVote.invite).font(.subheadline).foregroundStyle(Theme.inkMuted)
            }
            HStack(alignment: .top, spacing: 12) {
                ForEach(0 ..< PickVote.sizes.upperBound, id: \.self) { i in
                    slot(i).frame(maxWidth: .infinity)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("How long friends have").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Picker("How long friends have", selection: $hours) {
                    ForEach(PickVote.lengths) { Text($0.label).tag($0.hours) }
                }
                .pickerStyle(.segmented)
            }
            Button(action: start) {
                Text(picked.count < PickVote.sizes.lowerBound ? "Pick at least \(PickVote.sizes.lowerBound) books" : "Get the link")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.pillWide)
            .disabled(starting || picked.count < PickVote.sizes.lowerBound)
            Text(PickVote.note).font(.footnote).foregroundStyle(Theme.inkMuted)
        }
        .glassPanel()
    }

    /// One of the four places: a book you picked (tap to take it out), the next one to fill, or a
    /// place still to come.
    @ViewBuilder private func slot(_ i: Int) -> some View {
        if i < picked.count {
            let book = picked[i]
            Button { picked.removeAll { $0.id == book.id } } label: {
                VStack(spacing: 6) {
                    BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init(string:)))
                    Text("Remove").font(.caption.weight(.medium)).foregroundStyle(Theme.inkMuted).lineLimit(1).minimumScaleFactor(0.4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(book.title)")
        } else if i == picked.count {
            Button { picking = true } label: {
                VStack(spacing: 6) {
                    emptyPlace.overlay {
                        Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                    Text("Add").font(.caption.weight(.medium)).foregroundStyle(Theme.accent).lineLimit(1).minimumScaleFactor(0.4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add a book")
        } else {
            emptyPlace.opacity(i < PickVote.sizes.lowerBound ? 1 : 0.5).accessibilityHidden(true)
        }
    }

    private var emptyPlace: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(Theme.lineStrong, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
    }

    // MARK: How it's going

    private func standing(_ vote: PickVote) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(vote.closed ? "Your last vote" : "Your vote is open").font(Theme.display(22)).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(vote.timeLeft()).font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            Text(vote.result).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
            ForEach(vote.books) { row($0, total: vote.total) }
            if !vote.closed {
                Text("Send friends the link: \(vote.address)")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .textSelection(.enabled)
                ShareLink(item: vote.link, message: Text(vote.heading)) {
                    Label("Share the link", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(.pillWide)
            }
            FlowLayout(spacing: 10) {
                if !vote.closed {
                    Button(copied ? "Copied" : "Copy link") {
                        UIPasteboard.general.url = vote.link
                        copied = true
                        UIAccessibility.post(notification: .announcement, argument: "Copied")
                    }
                    .buttonStyle(.smallPill)
                }
                if vote.hasPicture {
                    Button("Share as picture") { picture = ShareCard.Request(.pickVote(code: vote.code)) }
                        .buttonStyle(.smallPill)
                }
                if !vote.closed {
                    Button("End it now") { confirmEnd = true }
                        .buttonStyle(.smallPill)
                        .confirmationDialog("End the vote now?", isPresented: $confirmEnd, titleVisibility: .visible) {
                            Button("End the vote") { change { try await api.closePickVote(code: vote.code) } }
                        } message: {
                            Text("Nobody can vote after that. The link shows how it went.")
                        }
                }
                Button("Delete") { confirmDelete = true }
                    .buttonStyle(.smallPill(destructive: true))
                    .accessibilityLabel("Delete this vote")
                    .confirmationDialog("Delete this vote?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { change { try await api.deletePickVote(code: vote.code) } }
                    } message: {
                        Text("Its votes go with it and the link stops working.")
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    /// A book and its share of the votes. Tapping opens the book.
    private func row(_ item: PickVote.Book, total: Int) -> some View {
        let votes = item.votes ?? 0
        return Button {
            dismiss()
            openBook(item.id)
        } label: {
            HStack(spacing: 14) {
                BookCoverView(title: item.book.title, author: item.book.authors.first, url: item.book.coverUrl.flatMap(URL.init(string:)), width: 48)
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.book.title).font(Theme.display(17)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                    Text(PickVote.votesLabel(votes)).font(.footnote).monospacedDigit().foregroundStyle(Theme.inkMuted)
                    AuroraProgressBar(fraction: total > 0 ? Double(votes) / Double(total) : 0, height: 6)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.book.title), \(PickVote.votesLabel(votes)) of \(total)")
        .accessibilityHint("Opens the book")
    }

    // MARK: Doing

    private func load() async {
        do {
            vote = try await api.myPickVote()
            phase = .ready
        } catch {
            // Pulling to refresh offline keeps what's on screen.
            if phase != .ready { phase = .failed }
        }
    }

    private func start() {
        starting = true
        Task {
            await perform($error) {
                vote = try await api.startPickVote(books: picked.map(\.id), hours: hours)
                picked = []
                copied = false
            }
            starting = false
        }
    }

    private func change(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

/// On Discover: ask friends which book to read next, or how the vote you have open is going.
/// Nothing at all until it's known that votes work (the website's PickVoteCallout).
struct PickVoteCallout: View {
    let api: AuroraAPI
    let openBook: (UUID) -> Void
    @State private var ready = false
    @State private var open: PickVote?
    @State private var asking = false

    var body: some View {
        // A stack, so the task runs while there's nothing to show.
        VStack(spacing: 0) {
            if ready {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(open == nil ? PickVote.title : "Your vote is open")
                            .font(Theme.display(20)).foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text(open.map { "\(PickVote.votesLabel($0.total)) so far. \($0.timeLeft())." } ?? PickVote.invite)
                            .font(.subheadline).foregroundStyle(Theme.inkMuted)
                    }
                    Button(open == nil ? "Ask friends" : "See the vote") { asking = true }
                        .buttonStyle(.smallPill(selected: true))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassPanel()
                .padding(.top, 20)
            }
        }
        .task { await load() }
        .sheet(isPresented: $asking, onDismiss: { Task { await load() } }) { PickVoteSheet(api: api, openBook: openBook) }
    }

    private func load() async {
        do {
            let vote = try await api.myPickVote()
            open = vote?.closed == false ? vote : nil
            ready = true
        } catch {
            // Offline, or votes aren't live yet: whatever was shown stays, which may be nothing.
        }
    }
}

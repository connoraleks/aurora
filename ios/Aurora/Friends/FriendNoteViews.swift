import SwiftUI

// Friends and books: recommending a book, notes that wait at a spot, and buddy reads.
// The same pieces as src/components/friend-notes.tsx and friend-notes-sections.tsx.

// MARK: - Rows

/// One buddy read as a row: the book, who it's with, and Join / Open.
struct BuddyReadRowView: View {
    let read: BuddyRead
    let me: UUID?
    var showBook = true
    /// Among other things in "For you", says what this row is.
    var labelled = false
    let answer: (_ join: Bool) -> Void

    var body: some View {
        let mine = read.members.first { $0.id == me }
        let place = read.joined ? mine?.percent.map { " · you're at \(Int($0.rounded()))%" } ?? "" : ""
        HStack(spacing: 12) {
            NavigationLink(value: BuddyReadRoute(id: read.id)) {
                HStack(spacing: 12) {
                    if showBook {
                        BookCoverView(title: read.book.title, author: read.book.authors.first, url: read.book.coverUrl.flatMap(URL.init(string:)), width: 36)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(showBook ? read.book.title : "Buddy read")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            .lineLimit(2)
                        Text((labelled ? "Buddy read · " : "") + FriendNoteCopy.buddySummary(read, viewerId: me) + place)
                            .font(.caption).foregroundStyle(Theme.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if read.joined {
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !read.joined {
                Button("Join") { answer(true) }.buttonStyle(.smallPill(selected: true))
                Button("Decline") { answer(false) }.buttonStyle(.smallPill)
            }
        }
        .padding(.vertical, 10)
    }
}

/// A note further on: who left it and where it opens, never its words.
struct WaitingNoteRowView: View {
    let note: WaitingNote
    var showBook = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.fill")
                .font(.footnote)
                .foregroundStyle(PageAccentStyle())
                .frame(width: 32, height: 32)
                .background(Circle().fill(Theme.surfaceSunken))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(showBook ? "\(note.author.displayName) left you a note in \(note.book.title)" : "\(note.author.displayName) left you a note")
                    .font(.subheadline).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(FriendNoteCopy.waitingLine(note.percent)).")
                    .font(.caption).foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

/// A recommendation or a note at a spot that the viewer may read: one they sent, or one
/// they were sent and have reached.
struct FriendNoteRowView: View {
    let note: FriendNote
    let me: UUID?
    var filterProfanity = true
    var showBook = false
    let remove: () -> Void
    let report: () -> Void

    var body: some View {
        let mine = note.author?.id == me
        let other = mine ? note.recipient : note.author
        let name = other?.displayName ?? "Someone"
        HStack(alignment: .top, spacing: 12) {
            if let other {
                NavigationLink(value: PersonRoute(username: other.username)) {
                    AvatarImage(url: other.avatarUrl, name: name).frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
            } else {
                AvatarImage(url: nil, name: name).frame(width: 32, height: 32)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(headline(mine: mine, name: name))
                    .font(.subheadline).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if let body = note.body {
                    Text(DiscussionCopy.display(body, filter: filterProfanity))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(mine
                    ? "\(FriendNoteCopy.sentStatus(note, firstName: FriendNoteCopy.firstName(name))) · \(ProfileSpaceRules.noteTime(note.createdAt))"
                    : ProfileSpaceRules.noteTime(note.createdAt))
                    .font(.caption).foregroundStyle(Theme.inkFaint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                Button(mine ? "Take back" : "Remove", systemImage: "trash", role: .destructive, action: remove)
                if !mine, note.body != nil {
                    Button("Report", systemImage: "flag", action: report)
                }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44)
            }
            .accessibilityLabel("More")
        }
        .padding(.vertical, 8)
    }

    private func headline(mine: Bool, name: String) -> String {
        let book = showBook ? note.book.map { " in \($0.title)" } ?? "" : ""
        switch (note.kind, mine) {
        case (.recommend, true): return showBook ? "You recommended \(note.book?.title ?? "this") to \(name)" : "You recommended this to \(name)"
        case (.recommend, false): return showBook ? "\(name) thinks you'd like \(note.book?.title ?? "this")" : "\(name) thinks you'd like this"
        case (.spot, true): return "You left a note at \(FriendNoteCopy.spotLabel(note.percent ?? 0)) for \(name)\(book)"
        case (.spot, false): return "\(name) left you a note at \(FriendNoteCopy.spotLabel(note.percent ?? 0))\(book)"
        }
    }
}

/// A book a friend recommended, on the Friends tab: add it in one tap, or pass.
struct RecommendationRowView: View {
    let note: FriendNote
    var filterProfanity = true
    let want: () -> Void
    let dismiss: () -> Void
    let report: () -> Void

    var body: some View {
        if let book = note.book {
            HStack(alignment: .top, spacing: 12) {
                NavigationLink(value: BookRoute(bookId: book.id)) {
                    BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init(string:)), width: 48)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(book.title)
                VStack(alignment: .leading, spacing: 4) {
                    Text(book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(note.author?.displayName ?? "A friend") thinks you'd like it")
                        .font(.caption).foregroundStyle(Theme.inkMuted)
                    if let body = note.body {
                        Text("\u{201C}\(DiscussionCopy.display(body, filter: filterProfanity))\u{201D}")
                            .font(.subheadline).foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    FlowLayout(spacing: 8) {
                        Button("Want to read", action: want).buttonStyle(.smallPill(selected: true))
                        Button("Not for me", action: dismiss).buttonStyle(.smallPill)
                        if note.body != nil {
                            Button("Report", action: report).buttonStyle(.smallPill)
                        }
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 10)
        }
    }
}

/// Everyone in a buddy read and how far they are, furthest first.
struct BuddyStandingsView: View {
    let read: BuddyRead
    let me: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(FriendNoteCopy.standings(read)) { member in
                HStack(spacing: 12) {
                    AvatarImage(url: member.avatarUrl, name: member.displayName).frame(width: 32, height: 32)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(member.id == me ? "You" : member.displayName)
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(trailing(member))
                                .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.inkMuted)
                        }
                        if member.joined, let percent = member.percent {
                            ProgressView(value: min(100, max(0, percent)), total: 100).tint(PageAccentStyle())
                                .accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func trailing(_ member: BuddyMember) -> String {
        if !member.joined { return "Invited" }
        return member.percent.map { "\(Int($0.rounded()))%" } ?? "Not started"
    }
}

/// Friends as rows to tick, for a note, a recommendation or an invitation.
struct FriendPickerView: View {
    let friends: [Person]
    @Binding var chosen: Set<UUID>
    /// The most that can be picked (a buddy read's room); nil for no limit.
    var max: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(friends) { friend in
                let on = chosen.contains(friend.id)
                let full = !on && max.map { chosen.count >= $0 } ?? false
                Button {
                    if on { chosen.remove(friend.id) } else { chosen.insert(friend.id) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(on ? AnyShapeStyle(PageAccentStyle()) : AnyShapeStyle(Theme.inkFaint))
                        AvatarImage(url: friend.avatarUrl, name: friend.displayName).frame(width: 32, height: 32)
                        Text(friend.displayName).font(.subheadline).foregroundStyle(Theme.ink)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(full)
                .opacity(full ? 0.5 : 1)
                .accessibilityLabel(friend.displayName)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

// MARK: - Share with friends

/// Recommend a book to friends, leave them a note at a spot, or start a buddy read.
struct ShareWithFriendsSheet: View {
    enum Mode: String, CaseIterable, Identifiable {
        case recommend, spot, buddy
        var id: String { rawValue }

        var label: String {
            switch self {
            case .recommend: "Recommend"
            case .spot: "Note at a spot"
            case .buddy: "Buddy read"
            }
        }

        var hint: String {
            switch self {
            case .recommend: "Your friend gets the book with your note, and can add it to Want to read in one tap."
            case .spot: "Your friend is told a note is waiting, but can only read it once their own reading gets there. No spoilers."
            case .buddy: "Read it together. Everyone who joins sees each other's progress in this book and can leave notes along the way."
            }
        }

        var action: String {
            switch self {
            case .recommend: "Recommend"
            case .spot: "Leave the note"
            case .buddy: "Start the buddy read"
            }
        }
    }

    let api: AuroraAPI
    let bookId: UUID
    let title: String
    /// Where the viewer is in the book, to start the spot at.
    var startPercent: Double?
    var initialMode: Mode = .recommend
    /// In a buddy read: only "leave a note at a spot", to these buddies.
    var buddies: [Person]?
    /// Called after anything was sent, so the page behind can reload.
    var onSent: () async -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .recommend
    @State private var friends: [Person]?
    @State private var chosen: Set<UUID> = []
    @State private var note = ""
    @State private var percent = 0.0
    @State private var sending = false
    @State private var message: String?
    @State private var error: String?

    private var onlySpot: Bool { buddies != nil }
    private var trimmed: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool { !chosen.isEmpty && (mode != .spot || !trimmed.isEmpty) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let friends {
                        if friends.isEmpty {
                            Text("Add a friend first, then you can recommend books, leave each other notes and read together. Find friends in Social.")
                                .font(.subheadline).foregroundStyle(Theme.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            form(friends)
                        }
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(20)
            }
            .ambientBackground()
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(onlySpot ? "Leave a note" : "Share with friends")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .task { await load() }
            .errorAlert($error)
        }
        .sheetClose()
        .presentationDetents([.large])
    }

    @ViewBuilder
    private func form(_ friends: [Person]) -> some View {
        Text(title).font(Theme.display(22)).foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
        if !onlySpot {
            Picker("What to do", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        Text(mode.hint).font(.subheadline).foregroundStyle(Theme.inkMuted)
            .fixedSize(horizontal: false, vertical: true)

        VStack(alignment: .leading, spacing: 6) {
            Text("To").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            FriendPickerView(friends: friends, chosen: $chosen, max: mode == .buddy ? FriendNoteRules.buddyReadMax - 1 : nil)
        }

        if mode == .spot {
            VStack(alignment: .leading, spacing: 6) {
                Text("Where in the book").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                HStack(spacing: 12) {
                    Slider(value: $percent, in: 0 ... 100, step: 1)
                        .tint(PageAccentStyle())
                        .accessibilityLabel("Where in the book")
                        .accessibilityValue("\(Int(percent)) percent")
                    Text("\(Int(percent))%").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.ink)
                        .frame(minWidth: 44, alignment: .trailing)
                }
                Text(startPercent.map { "It starts where you are now (\(Int($0.rounded()))%)." }
                    ?? "Use the percent from your e-reader, or your page divided by the page count.")
                    .font(.caption).foregroundStyle(Theme.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        if mode != .buddy {
            VStack(alignment: .leading, spacing: 6) {
                Text(mode == .spot ? "Your note" : "Why they'd like it (optional)")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                TextField(mode == .spot ? "Text me the SECOND you read this chapter." : "This is so you. Trust me.", text: $note, axis: .vertical)
                    .lineLimit(3 ... 6)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surfaceSunken))
                    .onChange(of: note) { _, new in
                        if new.count > FriendNoteRules.noteMax { note = String(new.prefix(FriendNoteRules.noteMax)) }
                    }
                Text("\(note.count)/\(FriendNoteRules.noteMax)").font(.caption.monospacedDigit()).foregroundStyle(Theme.inkFaint)
            }
        }

        if let message {
            Label(message, systemImage: "checkmark.circle").font(.footnote).foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        Button(sending ? "Sending\u{2026}" : mode.action) { send() }
            .buttonStyle(.pillWide)
            .disabled(sending || !ready)
    }

    private func load() async {
        mode = onlySpot ? .spot : initialMode
        percent = min(100, max(0, (startPercent ?? 0).rounded()))
        if let buddies {
            friends = buddies
        } else {
            friends = ((try? await api.friendsOverview())?.friends.map(\.person)) ?? []
        }
    }

    private func send() {
        sending = true
        message = nil
        let ids = (friends ?? []).map(\.id).filter(chosen.contains)
        Task {
            await perform($error) {
                if mode == .buddy {
                    _ = try await api.startBuddyRead(bookId: bookId, friends: ids)
                    await onSent()
                    dismiss()
                } else {
                    let kind: FriendNote.Kind = mode == .spot ? .spot : .recommend
                    let result = try await api.sendFriendNotes(bookId: bookId, to: ids, kind: kind, percent: percent, body: note)
                    message = FriendNoteCopy.sentMessage(kind: kind, count: result.sent)
                    if let problem = result.problem { error = "Some didn't go through: \(problem)" }
                    note = ""
                    await onSent()
                }
            }
            sending = false
        }
    }
}

// MARK: - On a book

/// A book's "Friends" row in More: buddy reads of it, what friends sent you about it (notes
/// past your place stay locked), and what you sent. Always offers "Share with friends".
/// Matches BookFriendsRow on the website.
struct BookFriendsRow: View {
    let api: AuroraAPI
    let bookId: UUID
    let title: String
    /// Where the reader is now, for a new note's starting spot.
    var startPercent: Double?
    var filterProfanity = true
    /// Changes when the notes may have (progress was logged): loads them again.
    var version = 0
    @State private var notes: BookFriendNotes?
    @State private var me: UUID?
    @State private var sharing = false
    @State private var reporting: FriendNote?
    @State private var error: String?

    private struct LoadKey: Hashable {
        let bookId: UUID
        let version: Int
    }

    var body: some View {
        BookMoreRow(icon: "person.2", label: "Friends", value: notes.map(FriendNoteCopy.rowValue)) {
            if let notes {
                if notes.isEmpty {
                    Text("Recommend this to a friend, leave them a note that waits at a spot in the book, or read it together.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(notes.buddyReads) { read in
                    BuddyReadRowView(read: read, me: me, showBook: false) { join in
                        change { try await api.answerBuddyRead(id: read.id, join: join) }
                    }
                }
                ForEach(notes.waiting) { WaitingNoteRowView(note: $0) }
                ForEach(notes.received + notes.sent) { note in
                    FriendNoteRowView(note: note, me: me, filterProfanity: filterProfanity,
                                      remove: { change { try await api.deleteFriendNote(note.id) } },
                                      report: { reporting = note })
                }
            }
            Button("Share with friends", systemImage: "paperplane") { sharing = true }
                .buttonStyle(.smallPill)
        }
        .id("friends")
        .task(id: LoadKey(bookId: bookId, version: version)) { await load() }
        .sheet(isPresented: $sharing) {
            ShareWithFriendsSheet(api: api, bookId: bookId, title: title, startPercent: startPercent) { await load() }
        }
        .sheet(item: $reporting) { note in
            ReportSheet(api: api, subject: .friendNote, subjectId: note.id, title: "Report note")
        }
        .errorAlert($error)
    }

    private func load() async {
        async let fresh = api.bookFriendNotes(bookId: bookId)
        me = try? await api.currentUserId()
        notes = await fresh
    }

    private func change(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

// MARK: - On the Friends tab

/// Everything that waits on you, in one card on Friends: friend requests, buddy reads, books
/// friends recommended, and notes waiting or just reached. Nothing shows while there's
/// nothing to answer. The website's "For you" card.
struct ForYouCard: View {
    let api: AuroraAPI
    let requests: [FriendLink]
    let inbox: FriendInbox
    let me: UUID?
    var filterProfanity = true
    /// Accept or decline a friend request.
    let answerRequest: (FriendLink, _ accept: Bool) -> Void
    let reload: () async -> Void
    @Environment(ShelfModel.self) private var shelf
    @State private var reporting: FriendNote?
    @State private var error: String?

    private enum Row: Identifiable {
        case request(FriendLink)
        case buddyRead(BuddyRead)
        case recommendation(FriendNote)
        case reached(FriendNote)
        case waiting(WaitingNote)

        var id: String {
            switch self {
            case .request(let link): "f\(link.id)"
            case .buddyRead(let read): "b\(read.id)"
            case .recommendation(let note): "r\(note.id)"
            case .reached(let note): "n\(note.id)"
            case .waiting(let note): "w\(note.id)"
            }
        }
    }

    private var rows: [Row] {
        requests.map(Row.request) + inbox.buddyReads.map(Row.buddyRead) + inbox.recommendations.map(Row.recommendation)
            + inbox.reached.map(Row.reached) + inbox.waiting.map(Row.waiting)
    }

    var body: some View {
        let rows = rows
        Group {
            if !rows.isEmpty {
                BookPageCard(title: "For you") {
                    Text("\(rows.count)").font(.subheadline).monospacedDigit().foregroundStyle(Theme.inkFaint)
                        .accessibilityLabel("\(rows.count) waiting")
                } content: {
                    VStack(spacing: 0) {
                        ForEach(rows) { row in
                            view(row)
                            if row.id != rows.last?.id { RowDivider() }
                        }
                    }
                }
            }
        }
        .sheet(item: $reporting) { note in
            ReportSheet(api: api, subject: .friendNote, subjectId: note.id, title: "Report note")
        }
        .errorAlert($error)
    }

    @ViewBuilder private func view(_ row: Row) -> some View {
        switch row {
        case .request(let link):
            PersonRowView(person: link.person, note: "Friend request") {
                Button("Accept") { answerRequest(link, true) }.buttonStyle(.smallPill(selected: true))
                Button("Decline") { answerRequest(link, false) }.buttonStyle(.smallPill)
            }
        case .buddyRead(let read):
            BuddyReadRowView(read: read, me: me, labelled: true) { join in
                change { try await api.answerBuddyRead(id: read.id, join: join) }
            }
        case .recommendation(let note):
            RecommendationRowView(
                note: note, filterProfanity: filterProfanity,
                want: { want(note) },
                dismiss: { change { try await api.dismissRecommendation(note.id) } },
                report: { reporting = note }
            )
        case .reached(let note):
            FriendNoteRowView(note: note, me: me, filterProfanity: filterProfanity, showBook: true,
                              remove: { change { try await api.deleteFriendNote(note.id) } },
                              report: { reporting = note })
        case .waiting(let note):
            NavigationLink(value: BookRoute(bookId: note.book.id)) {
                WaitingNoteRowView(note: note, showBook: true)
            }
            .buttonStyle(.plain)
        }
    }

    /// Adds the book to Want to read; the database then marks the recommendation answered
    /// and tells the friend.
    private func want(_ note: FriendNote) {
        guard let book = note.book else { return }
        change {
            _ = try await api.shelve(bookId: book.id, status: "want_to_read", via: .other)
            await shelf.refresh()
        }
    }

    private func change(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await reload()
        }
    }
}

// MARK: - A buddy read

/// One book, up to six friends, everyone's place in it side by side, and the notes they
/// leave each other along the way (each opens when its reader gets there). The website's
/// /buddy-reads/[id].
struct BuddyReadView: View {
    let api: AuroraAPI
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var read: BuddyRead?
    @State private var notes = BookFriendNotes()
    @State private var friends: [Person] = []
    @State private var me: UUID?
    @State private var filterProfanity = true
    @State private var loaded = false
    @State private var writing = false
    @State private var inviting = false
    @State private var invitees: Set<UUID> = []
    @State private var confirmLeave = false
    @State private var reporting: FriendNote?
    @State private var error: String?

    var body: some View {
        ScrollView {
            if let read {
                VStack(alignment: .leading, spacing: 16) {
                    header(read)
                    if !read.joined { invitation(read) }
                    BookPageCard(title: "Where everyone is") {
                        BuddyStandingsView(read: read, me: me)
                        if read.joined, read.members.first(where: { $0.id == me })?.percent == nil {
                            Text("Add the book to your library and log your reading to show up here.")
                                .font(.caption).foregroundStyle(Theme.inkFaint)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if read.joined {
                        notesCard(read)
                        inviteCard(read)
                        Button("Leave this buddy read") { confirmLeave = true }
                            .buttonStyle(.smallPill)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            } else if loaded {
                ContentUnavailableView("This buddy read isn't open to you", systemImage: "person.2.slash").padding(.top, 60)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .coverBackdrop(read?.book.coverUrl.flatMap(URL.init(string:)))
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .usageScreen("Buddy read")
        .refreshable { await load() }
        .task(id: id) { await load() }
        .sheet(isPresented: $writing) {
            if let read {
                ShareWithFriendsSheet(
                    api: api, bookId: read.book.id, title: read.book.title,
                    startPercent: read.members.first { $0.id == me }?.percent,
                    buddies: read.members.filter { $0.id != me && $0.joined }.map(\.person)
                ) { await load() }
            }
        }
        .sheet(item: $reporting) { note in
            ReportSheet(api: api, subject: .friendNote, subjectId: note.id, title: "Report note")
        }
        .confirmationDialog("Leave this buddy read?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave", role: .destructive) {
                Task {
                    await perform($error) { try await api.leaveBuddyRead(id: id) }
                    if error == nil { dismiss() }
                }
            }
        } message: {
            Text("Your buddies stop seeing your progress in this book here.")
        }
        .errorAlert($error)
    }

    private func header(_ read: BuddyRead) -> some View {
        HStack(spacing: 16) {
            NavigationLink(value: BookRoute(bookId: read.book.id)) {
                BookCoverView(title: read.book.title, author: read.book.authors.first, url: read.book.coverUrl.flatMap(URL.init(string:)), width: 76)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 4) {
                Text("BUDDY READ").font(.caption.weight(.semibold)).kerning(2).foregroundStyle(Theme.inkFaint)
                Text(read.book.title).font(Theme.display(24)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(FriendNoteCopy.buddySummary(read, viewerId: me)).font(.subheadline).foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func invitation(_ read: BuddyRead) -> some View {
        BookPageCard(title: "You're invited") {
            Text("Join to read \(read.book.title) together. Everyone who joins sees each other's progress in this one book, whatever their privacy setting, and can leave each other notes that open when you get there.")
                .font(.subheadline).foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Join") { change { try await api.answerBuddyRead(id: id, join: true) } }
                    .buttonStyle(.pill)
                Button("Decline") {
                    Task {
                        await perform($error) { try await api.answerBuddyRead(id: id, join: false) }
                        if error == nil { dismiss() }
                    }
                }
                .buttonStyle(.pillSecondary)
            }
        }
    }

    /// Notes between the people in this read, about this book.
    private func notesCard(_ read: BuddyRead) -> some View {
        let ids = Set(read.members.map(\.id))
        let received = notes.received.filter { $0.kind == .spot && ($0.author.map { ids.contains($0.id) } ?? false) }
        let sent = notes.sent.filter { $0.kind == .spot && ($0.recipient.map { ids.contains($0.id) } ?? false) }
        let waiting = notes.waiting.filter { ids.contains($0.author.id) }
        let buddies = read.members.filter { $0.id != me && $0.joined }
        return BookPageCard(title: "Notes along the way") {
            if received.isEmpty, sent.isEmpty, waiting.isEmpty {
                Text("Leave your buddies a note at the spot you're at. Each of them sees it when their own reading gets there.")
                    .font(.subheadline).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ForEach(waiting) { WaitingNoteRowView(note: $0) }
                ForEach(received + sent) { note in
                    FriendNoteRowView(note: note, me: me, filterProfanity: filterProfanity,
                                      remove: { change { try await api.deleteFriendNote(note.id) } },
                                      report: { reporting = note })
                }
            }
            if !buddies.isEmpty {
                Button("Leave a note", systemImage: "square.and.pencil") { writing = true }
                    .buttonStyle(.smallPill)
            }
        }
    }

    @ViewBuilder
    private func inviteCard(_ read: BuddyRead) -> some View {
        let ids = Set(read.members.map(\.id))
        let invitable = friends.filter { !ids.contains($0.id) }
        let room = FriendNoteRules.buddyReadMax - read.members.count
        BookPageCard(title: "Invite more friends") {
            if room <= 0 {
                Text("This buddy read is full (\(FriendNoteRules.buddyReadMax) readers).")
                    .font(.subheadline).foregroundStyle(Theme.inkMuted)
            } else if invitable.isEmpty {
                Text("All your friends are already here.").font(.subheadline).foregroundStyle(Theme.inkMuted)
            } else if inviting {
                FriendPickerView(friends: invitable, chosen: $invitees, max: room)
                Button("Send invitations") {
                    let chosen = invitable.map(\.id).filter(invitees.contains)
                    change {
                        try await api.inviteToBuddyRead(id: id, friends: chosen)
                        invitees = []
                        inviting = false
                    }
                }
                .buttonStyle(.pill)
                .disabled(invitees.isEmpty)
            } else {
                Button("Invite friends", systemImage: "person.badge.plus") { inviting = true }
                    .buttonStyle(.smallPill)
            }
        }
    }

    private func load() async {
        async let readTask = api.buddyRead(id: id)
        async let profile = api.editableProfile()
        me = try? await api.currentUserId()
        if let p = try? await profile { filterProfanity = p.filterProfanity }
        let fresh = await readTask
        read = fresh
        loaded = true
        guard let fresh else { return }
        async let notesTask = api.bookFriendNotes(bookId: fresh.book.id)
        if fresh.joined { friends = ((try? await api.friendsOverview())?.friends.map(\.person)) ?? [] }
        notes = await notesTask
    }

    private func change(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

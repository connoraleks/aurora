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
        let place = read.joined ? mine?.percent.map { " · you're at \(Percent.whole($0))%" } ?? "" : ""
        let week = read.joined ? FriendNoteCopy.weekLine(read, today: BuddySchedule.localToday()).map { " · \($0)" } ?? "" : ""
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
                        Text((labelled ? "Buddy read · " : "") + FriendNoteCopy.buddySummary(read, viewerId: me) + place + week)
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
    @State private var confirmingRemove = false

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
            if mine || note.body == nil {
                RowAction(title: mine ? "Take back" : "Remove") { confirmingRemove = true }
            } else {
                Menu {
                    Button("Remove", systemImage: "trash", role: .destructive) { confirmingRemove = true }
                    Button("Report", systemImage: "flag", action: report)
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44)
                }
                .accessibilityLabel("More")
            }
        }
        .padding(.vertical, 8)
        // Where a note has a ⋯, holding it opens the same menu.
        .heldMenu(when: !(mine || note.body == nil)) {
            Button("Remove", systemImage: "trash", role: .destructive) { confirmingRemove = true }
            Button("Report", systemImage: "flag", action: report)
        }
        .confirmationDialog(mine ? "Take this back?" : "Remove this?", isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button(mine ? "Take back" : "Remove", role: .destructive, action: remove)
        } message: {
            Text(mine ? "It's deleted, and \(FriendNoteCopy.firstName(name)) won't see it anymore." : "It's deleted for both of you.")
        }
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
                .zoomsFromCover(of: book.id)
                .bookMenu(bookId: book.id, title: book.title, author: book.authors.first, coverURL: book.coverUrl.flatMap(URL.init(string:)))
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

/// Everyone in a buddy read and how far they are, furthest first. A finished buddy's rating
/// shows once you've finished too. Hosts get a ••• menu on each reader: make or unmake a
/// co-host, take them out.
struct BuddyStandingsView: View {
    let read: BuddyRead
    let me: UUID?
    var setCohost: ((BuddyMember, Bool) -> Void)?
    var remove: ((BuddyMember) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(FriendNoteCopy.standings(read)) { member in
                HStack(spacing: 12) {
                    PersonLink(username: member.username, reach: 6) {
                        HStack(spacing: 12) {
                            AvatarImage(url: member.avatarUrl, name: member.displayName).frame(width: 32, height: 32)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(member.id == me ? "You" : member.displayName)
                                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                        .lineLimit(1)
                                    if member.joined, let role = FriendNoteCopy.roleLabel(member.role) {
                                        Text(role).font(.caption).foregroundStyle(Theme.inkFaint)
                                    }
                                    Spacer(minLength: 8)
                                    Text(FriendNoteCopy.standing(member))
                                        .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.inkMuted)
                                }
                                if member.joined, let percent = member.percent {
                                    ProgressView(value: min(100, max(0, percent)), total: 100).tint(PageAccentStyle())
                                        .accessibilityHidden(true)
                                }
                                if member.rated, member.rating == nil {
                                    Text("Their rating shows when you finish.")
                                        .font(.caption).foregroundStyle(Theme.inkFaint)
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if read.isHost, member.id != me, member.role != "host", let setCohost, let remove {
                        Menu {
                            if member.joined {
                                Button(member.role == "cohost" ? "Remove as co-host" : "Make co-host", systemImage: "person.badge.key") {
                                    setCohost(member, member.role != "cohost")
                                }
                            }
                            Button(member.joined ? "Take out of this buddy read" : "Cancel invitation", systemImage: "person.badge.minus", role: .destructive) {
                                remove(member)
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.body.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("More for \(member.displayName)")
                    } else if read.isHost, setCohost != nil {
                        // Keeps every row's percent and bar lined up with the rows that have a menu.
                        Color.clear.frame(width: 44, height: 1).accessibilityHidden(true)
                    }
                }
            }
        }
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
            case .buddy: "Read it together, up to \(FriendNoteRules.buddyReadMax) of you. Everyone who joins sees each other's progress in this book and can leave notes along the way. Add dates now or later, and split it into weeks on the buddy read."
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
    /// A buddy read was started: the sheet has closed, open it.
    var onStarted: (UUID) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .recommend
    @State private var friends: [Person]?
    @State private var findingFriends = false
    @State private var chosen: Set<UUID> = []
    @State private var note = ""
    @State private var percent = 0.0
    @State private var withDates = false
    @State private var startsOn = Date()
    @State private var endsOn = Calendar.current.date(byAdding: .day, value: 27, to: Date()) ?? Date()
    @State private var sending = false
    @State private var message: String?
    @State private var error: String?

    private var onlySpot: Bool { buddies != nil }
    private var trimmed: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var datesOk: Bool { !withDates || BuddySchedule.localToday(endsOn) >= BuddySchedule.localToday(startsOn) }
    private var ready: Bool { !chosen.isEmpty && (mode != .spot || !trimmed.isEmpty) && (mode != .buddy || datesOk) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let friends {
                        if friends.isEmpty {
                            Text("Add a friend first, then you can recommend books, leave each other notes and read together.")
                                .font(.subheadline).foregroundStyle(Theme.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                            // Over this sheet: closing it comes back here, with whoever you added.
                            Button("Find friends") { findingFriends = true }
                                .buttonStyle(.pill)
                        } else {
                            form(friends)
                        }
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
        .sheetClose(unsaved: TypedText.changed(note))
        .sheet(isPresented: $findingFriends, onDismiss: { Task { await loadFriends() } }) { FindFriendsSheet(api: api) }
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
            if mode == .buddy, chosen.count >= FriendNoteRules.buddyReadMax - 1 {
                Text("That's a full buddy read. For a bigger group, start a club in Social.")
                    .font(.caption).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        if mode == .buddy {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Add dates", isOn: $withDates.animation())
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    .tint(PageAccentStyle())
                if withDates {
                    DatePicker("Start", selection: $startsOn, displayedComponents: .date)
                        .font(.subheadline).foregroundStyle(Theme.ink)
                    DatePicker("Finish by", selection: $endsOn, in: startsOn..., displayedComponents: .date)
                        .font(.subheadline).foregroundStyle(Theme.ink)
                }
            }
        }

        if mode == .spot {
            VStack(alignment: .leading, spacing: 6) {
                Text("Where in the book").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                HStack(spacing: 12) {
                    Slider(value: $percent, in: 0 ... 100, step: 1)
                        .tint(PageAccentStyle())
                        .accessibilityLabel("Where in the book")
                        .accessibilityValue("\(Percent.whole(percent)) percent")
                    Text(Percent.text(percent)).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.ink)
                        .frame(minWidth: 44, alignment: .trailing)
                }
                Text(startPercent.map { "It starts where you are now (\(Percent.text($0)))." }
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
        percent = Double(Percent.whole(startPercent ?? 0))
        await loadFriends()
    }

    private func loadFriends() async {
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
                    let id = try await api.startBuddyRead(
                        bookId: bookId, friends: ids,
                        startsOn: withDates ? BuddySchedule.localToday(startsOn) : nil,
                        endsOn: withDates ? BuddySchedule.localToday(endsOn) : nil
                    )
                    await onSent()
                    dismiss()
                    onStarted(id)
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
    /// The share sheet: opened here, or by "Recommend to a friend" at the top of the page.
    @Binding var sharing: Bool
    @State private var notes: BookFriendNotes?
    @State private var me: UUID?
    /// The buddy read just started from here.
    @State private var started: BuddyReadRoute?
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
            ShareWithFriendsSheet(api: api, bookId: bookId, title: title, startPercent: startPercent) {
                await load()
            } onStarted: { started = BuddyReadRoute(id: $0) }
        }
        .navigationDestination(item: $started) { BuddyReadView(api: api, id: $0.id) }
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

/// Everything that waits on you, in one card on Friends: friend requests, friends asking for a
/// book of yours or one you should give back, buddy reads, books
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
        case loan(LoanInboxItem)
        case buddyRead(BuddyRead)
        case recommendation(FriendNote)
        case reached(FriendNote)
        case waiting(WaitingNote)

        var id: String {
            switch self {
            case .request(let link): "f\(link.id)"
            case .loan(let item): "l\(item.id)"
            case .buddyRead(let read): "b\(read.id)"
            case .recommendation(let note): "r\(note.id)"
            case .reached(let note): "n\(note.id)"
            case .waiting(let note): "w\(note.id)"
            }
        }
    }

    private var rows: [Row] {
        // Requests for your books, and friends' books that should go back soon.
        let loans = Lending.inbox(lending: shelf.lending, borrowing: shelf.borrowing, today: Lending.today()).map(Row.loan)
        return requests.map(Row.request) + loans + inbox.buddyReads.map(Row.buddyRead)
            + inbox.recommendations.map(Row.recommendation) + inbox.reached.map(Row.reached) + inbox.waiting.map(Row.waiting)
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
        case .loan(let item):
            LoanInboxRow(api: api, item: item) { change($0) }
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

/// One book, up to 20 friends, its dates and weekly schedule, everyone's place in it side by
/// side, and the notes they leave each other along the way (each opens when its reader gets
/// there). The website's /buddy-reads/[id].
struct BuddyReadView: View {
    let api: AuroraAPI
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @Environment(ShelfModel.self) private var shelf
    @State private var read: BuddyRead?
    @State private var logging: ShelfEntry?
    @State private var notes = BookFriendNotes()
    @State private var friends: [Person] = []
    @State private var me: UUID?
    @State private var filterProfanity = true
    @State private var loaded = false
    @State private var writing = false
    @State private var inviting = false
    @State private var invitees: Set<UUID> = []
    @State private var confirmLeave = false
    @State private var editingSchedule = false
    @State private var removing: BuddyMember?
    @State private var reporting: FriendNote?
    @State private var error: String?

    var body: some View {
        ScrollView {
            if let read {
                VStack(alignment: .leading, spacing: 16) {
                    header(read)
                    if !read.joined { invitation(read) }
                    if read.joined, read.isHost || read.startsOn != nil || read.endsOn != nil || !read.weeks.isEmpty {
                        scheduleCard(read)
                    }
                    BookPageCard(title: "Where everyone is") {
                        BuddyStandingsView(
                            read: read, me: me,
                            setCohost: { member, on in change { try await api.setBuddyCohost(id: id, userId: member.id, cohost: on) } },
                            remove: { removing = $0 }
                        )
                        if read.joined { logRow(read) }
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
        .sheet(item: $logging) { entry in
            LogProgressSheet(api: api, entry: entry, via: .other) {
                await shelf.refresh()
                await load()
            }
        }
        .sheet(isPresented: $editingSchedule) {
            if let read {
                BuddyScheduleSheet(api: api, read: read) { await load() }
            }
        }
        .confirmationDialog(
            removing.map { $0.joined ? "Take \($0.displayName) out of this buddy read?" : "Cancel \($0.displayName)'s invitation?" } ?? "",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { member in
            Button(member.joined ? "Take out" : "Cancel invitation", role: .destructive) {
                change { try await api.removeFromBuddyRead(id: id, userId: member.id) }
            }
        } message: { _ in
            Text("They can't be invited back to this one.")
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

    /// Log from here, or put the book in your library first.
    @ViewBuilder
    private func logRow(_ read: BuddyRead) -> some View {
        if let mine = shelf.entry(bookId: read.book.id) {
            Button("Log progress") { logging = mine }.buttonStyle(.smallPill)
        } else {
            Text("Add the book to your library and log your reading to show up here.")
                .font(.caption).foregroundStyle(Theme.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
            Button("Start reading") {
                change {
                    _ = try await api.shelve(bookId: read.book.id, via: .other)
                    await shelf.refresh()
                }
            }
            .buttonStyle(.smallPill)
        }
    }

    private func header(_ read: BuddyRead) -> some View {
        HStack(spacing: 16) {
            BookPageLink(bookId: read.book.id, fromCover: true) {
                BookCoverView(title: read.book.title, author: read.book.authors.first, url: read.book.coverUrl.flatMap(URL.init(string:)), width: 76)
            }
            .bookMenu(bookId: read.book.id, title: read.book.title, author: read.book.authors.first, coverURL: read.book.coverUrl.flatMap(URL.init(string:)))
            // The title beside it says the book and opens the same page.
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("BUDDY READ").font(.caption.weight(.semibold)).kerning(2).foregroundStyle(Theme.inkFaint)
                BookTitleLink(bookId: read.book.id, title: read.book.title, size: 24)
                Text(FriendNoteCopy.buddySummary(read, viewerId: me)).font(.subheadline).foregroundStyle(Theme.inkMuted)
                if let dates = BuddySchedule.datesLine(startsOn: read.startsOn, endsOn: read.endsOn) {
                    Text(dates).font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func invitation(_ read: BuddyRead) -> some View {
        BookPageCard(title: "You're invited") {
            Text("Join to read \(read.book.title) together. Everyone who joins sees each other's progress in this one book, whatever their privacy setting, and once you both finish, each other's rating. You can leave each other notes that open when you get there.")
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

    /// The dates and the weeks, each with where the viewer stands. Hosts change them in a sheet.
    private func scheduleCard(_ read: BuddyRead) -> some View {
        let today = BuddySchedule.localToday()
        let current = BuddySchedule.currentWeek(read.weeks, today: today)
        let mine = read.members.first { $0.id == me }?.percent
        let dates = BuddySchedule.datesLine(startsOn: read.startsOn, endsOn: read.endsOn)
        return BookPageCard(title: "Schedule") {
            if read.weeks.isEmpty {
                Text(read.isHost
                    ? "Pick dates and split the book into weeks. Everyone gets a reminder the morning each week starts."
                    : dates != nil ? "No weekly schedule yet. The hosts can add one." : "No dates yet. The hosts can add them.")
                    .font(.subheadline).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(read.weeks.enumerated()), id: \.offset) { i, week in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Week \(i + 1) · \(DateFormatting.monthDay(week.startsOn) ?? week.startsOn) – \(DateFormatting.monthDay(week.endsOn) ?? week.endsOn)")
                                    .font(.caption).foregroundStyle(Theme.inkFaint)
                                Text(week.label)
                                    .font(i == current ? .subheadline.weight(.semibold) : .subheadline)
                                    .foregroundStyle(Theme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            switch BuddySchedule.standing(week, myPercent: mine, today: today) {
                            case .done: Text("Done").font(.caption).foregroundStyle(Theme.inkMuted)
                            case .now: Text("This week").font(.caption.weight(.semibold)).foregroundStyle(PageAccentStyle())
                            case .behind: Text("Catch up").font(.caption.weight(.semibold)).foregroundStyle(PageAccentStyle())
                            case .later: EmptyView()
                            }
                        }
                        .padding(.vertical, 8)
                        .accessibilityElement(children: .combine)
                        if i < read.weeks.count - 1 { Divider() }
                    }
                }
            }
            if read.isHost {
                Button(read.weeks.isEmpty && dates == nil ? "Add a schedule" : "Change the schedule", systemImage: "calendar") {
                    editingSchedule = true
                }
                .buttonStyle(.smallPill)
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
                Text("This buddy read is full (\(FriendNoteRules.buddyReadMax) readers). For a bigger group, start a club in Social.")
                    .font(.subheadline).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else if invitable.isEmpty {
                Text("All your friends are already here.").font(.subheadline).foregroundStyle(Theme.inkMuted)
            } else if inviting {
                FriendPickerView(friends: invitable, chosen: $invitees, max: room)
                AccentButton("Send invitations") {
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

// MARK: - Schedule

/// Hosts pick a buddy read's dates and "Split it into weeks" (by chapter, page or percent),
/// rename a week if they like, and save. The website's BuddySchedule editor.
struct BuddyScheduleSheet: View {
    let api: AuroraAPI
    let read: BuddyRead
    var onSaved: () async -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var startsOn = Date()
    @State private var endsOn = Date()
    @State private var weeks: [BuddySchedule.Week] = []
    @State private var source: (chapters: [BuddySchedule.Chapter], pageCount: Int?) = ([], nil)
    @State private var saving = false
    @State private var confirmClear = false
    @State private var error: String?

    private var start: String { BuddySchedule.localToday(startsOn) }
    private var end: String { BuddySchedule.localToday(endsOn) }
    private var count: Int { BuddySchedule.weekCount(startsOn: start, endsOn: end) }
    private var fits: Bool { weeks.isEmpty || (weeks.first?.startsOn == start && weeks.last?.endsOn == end) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        DatePicker("Start", selection: $startsOn, displayedComponents: .date)
                        DatePicker("Finish by", selection: $endsOn, in: startsOn..., displayedComponents: .date)
                    } footer: {
                        Text(splitHint)
                    }
                    Section {
                        AccentButton(weeks.isEmpty ? "Split it into weeks" : "Split it again", systemImage: "calendar.badge.plus") {
                            weeks = BuddySchedule.split(startsOn: start, endsOn: end, chapters: source.chapters, pageCount: source.pageCount)
                        }
                        .disabled(count == 0)
                        if !fits {
                            Text("The dates changed. Split it again to fit them, or save the dates without weeks.")
                                .font(.footnote).foregroundStyle(Theme.inkMuted)
                        }
                    }
                    if fits, !weeks.isEmpty {
                        Section("Weeks") {
                            ForEach(weeks.indices, id: \.self) { i in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Week \(i + 1) · \(DateFormatting.monthDay(weeks[i].startsOn) ?? "") – \(DateFormatting.monthDay(weeks[i].endsOn) ?? "")")
                                        .font(.caption).foregroundStyle(Theme.inkFaint)
                                    TextField("What week \(i + 1) covers", text: $weeks[i].label)
                                        .onChange(of: weeks[i].label) { _, new in
                                            if new.count > BuddySchedule.labelMax { weeks[i].label = String(new.prefix(BuddySchedule.labelMax)) }
                                        }
                                }
                            }
                        }
                    }
                    if read.startsOn != nil || read.endsOn != nil || !read.weeks.isEmpty {
                        Section {
                            DestructiveButton("Clear the schedule") { confirmClear = true }
                        }
                    }
                }
                .themedRows()
            }
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .navigationTitle("Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton(saving ? "Saving\u{2026}" : "Save") { save(clear: false) }
                        .disabled(saving || weeks.contains { $0.label.trimmingCharacters(in: .whitespaces).isEmpty })
                }
            }
            .sheetCloseToolbarItem()
            .task { await prepare() }
            .confirmationDialog("Clear the schedule?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear", role: .destructive) { save(clear: true) }
            } message: {
                Text("The dates and weeks go, and so do the reminders.")
            }
            .errorAlert($error)
        }
        .sheetClose("Cancel")
        .presentationDetents([.large])
    }

    private var splitHint: String {
        guard count > 0 else { return "Pick a finish date after the start." }
        let how = source.chapters.count >= count ? "split by chapter." : source.pageCount != nil ? "split by page." : "split by percent (this book has no chapter list yet)."
        let weeksText = count == BuddySchedule.maxWeeks ? "\(count) weeks at most, " : "\(count) \(count == 1 ? "week" : "weeks"), "
        return weeksText + how + " Everyone gets a reminder the morning each week starts."
    }

    private func prepare() async {
        let today = Date()
        startsOn = read.startsOn.flatMap(Self.localDate) ?? today
        endsOn = read.endsOn.flatMap(Self.localDate) ?? Calendar.current.date(byAdding: .day, value: 27, to: startsOn) ?? today
        weeks = read.weeks
        source = await api.buddyScheduleSource(bookId: read.book.id)
    }

    /// A YYYY-MM-DD day as noon on that day in the phone's zone, for the date pickers.
    private static func localDate(_ day: String) -> Date? {
        let parts = day.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    private func save(clear: Bool) {
        saving = true
        Task {
            await perform($error) {
                if clear {
                    try await api.setBuddySchedule(id: read.id, startsOn: nil, endsOn: nil, weeks: [])
                } else {
                    try await api.setBuddySchedule(id: read.id, startsOn: start, endsOn: end, weeks: fits ? weeks : [])
                }
                await onSaved()
                dismiss()
            }
            saving = false
        }
    }
}

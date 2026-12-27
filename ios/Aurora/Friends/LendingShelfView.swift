import SwiftUI

/// The way in from Social's Friends half: how many of friends' books you could ask for now.
struct LendingRowLink: View {
    let copies: [FriendCopy]

    var body: some View {
        let text = Lending.friendsRow(copies)
        SocialRowLink(route: LendingRoute(), symbol: LendingSymbol.name, title: text.title, detail: text.detail)
    }
}

/// What your friends would lend you: their paper books and comics on one bookcase, what's free
/// to ask for first, then what's out. Under it, books out of copyright to send to anyone. The
/// website's /friends/lending.
struct LendingShelfView: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @Environment(DeepLinks.self) private var links
    @Environment(NotificationsModel.self) private var notificationsModel: NotificationsModel?
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(ShelfLook.storageKey) private var shelfLookStored = ""
    @State private var copies: [FriendCopy] = []
    @State private var free: [FreeBook] = []
    @State private var loaded = false
    /// One friend's copies only.
    @State private var friend: UUID?
    @State private var sending: FreeBook?

    var body: some View {
        let friends = Lending.friends(copies)
        let shown = friends.contains { $0.person.id == friend } ? copies.filter { $0.owner.id == friend } : copies
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if friends.count > 1 { friendMenu(friends).boxed() }
                if loaded {
                    if copies.isEmpty { empty.boxed() }
                    shelves(Lending.shelves(shown)).boxed()
                    if !shelf.lending.isEmpty { yours }
                    if !free.isEmpty { freeCard.boxed() }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 32)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .coverBackdrop(copies.first?.book.coverURL, shelf: copies.compactMap(\.book.coverURL))
        .scrollContentBackground(.hidden)
        .navigationTitle("Friends' lending shelf")
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .usageScreen("Lending shelf")
        // Each time it comes back too: a copy may have been asked for on the page over it.
        .task { await load() }
        .task { notificationsModel?.seen(friends: true) }
        .refreshable { await Task { await load() }.value }
        .sheet(item: $sending) { item in
            ShareWithFriendsSheet(api: api, bookId: item.book.id, title: item.book.title)
        }
    }

    private func load() async {
        async let copies = api.friendsLending()
        async let free = api.freeToShare()
        async let mine: Void = shelf.reloadLoans()
        // Your shelf style, for a reader who opens this before their Library on this phone.
        async let look = try? api.myShelfLook()
        self.copies = await copies
        self.free = await free
        await mine
        if let look = await look { shelfLookStored = look.stored }
        loaded = true
    }

    // MARK: Whose

    /// All friends, or one of them, once more than one lends.
    private func friendMenu(_ friends: [Lending.Lender]) -> some View {
        let open = friends.first { $0.person.id == friend }
        let name = open?.person.displayName ?? "All friends", count = open?.count ?? copies.count
        return Menu {
            Picker("Friend", selection: $friend) {
                Text("All friends (\(copies.count))").tag(UUID?.none)
                ForEach(friends) { Text("\($0.person.displayName) (\($0.count))").tag(UUID?.some($0.person.id)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            PickOneLabel(symbol: "person.2", name: name, count: count)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityLabel("Friend")
        .accessibilityValue("\(name), \(Bookcase.countLabel(count))")
    }

    // MARK: The shelves

    private func shelves(_ shelves: [Lending.FriendShelf]) -> some View {
        let look = ShelfLook(stored: shelfLookStored), today = Lending.today()
        return VStack(alignment: .leading, spacing: 26) {
            ForEach(shelves) { FriendShelfSection(shelf: $0, look: look, today: today) }
        }
        .shelfBack(look)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            EmptyNote(Lending.emptyTitle, detail: Lending.empty)
            Button("Open your Library") { links.pending = .shelf }.buttonStyle(.pillSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private var yours: some View {
        Button { links.pending = .lendingShelf } label: {
            HStack(spacing: 8) {
                Image(systemName: LendingSymbol.name).accessibilityHidden(true)
                Text("\(Bookcase.countLabel(shelf.lending.count)) of yours on your own lending shelf")
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.inkMuted)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Free to share

    private var freeCard: some View {
        BookPageCard(title: "Free to share") {
            Text(Lending.free).font(.subheadline).foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 28, alignment: .top)], alignment: .leading, spacing: 0) {
                ForEach(free) { item in
                    // The largest text needs the whole width for the title.
                    let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
                    row {
                        BookPageLink(bookId: item.book.id, fromCover: true) {
                            HStack(spacing: 12) {
                                BookCoverView(title: item.book.title, author: item.book.authors.first, url: item.book.coverURL, width: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                                    if let author = item.book.authors.first { Text(author).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(typeSize.isAccessibilitySize ? nil : 1) }
                                    Text(item.formats).font(.caption).foregroundStyle(Theme.inkFaint)
                                }
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        Button("Send") { sending = item }
                            .buttonStyle(.smallPill)
                            .accessibilityLabel("Send \(item.book.title) to a friend")
                    }
                    .padding(.vertical, 8)
                }
            }
        }
    }
}

/// "Ask to borrow" or "Lent out": friends' copies standing on boards in your own shelf style.
private struct FriendShelfSection: View {
    let shelf: Lending.FriendShelf
    let look: ShelfLook
    let today: String
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderRow {
                    Text(shelf.title).font(Theme.display(22)).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                } trailing: {
                    Text(Bookcase.countLabel(shelf.copies.count)).font(.footnote).foregroundStyle(Theme.inkFaint)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                RowDivider()
            }
            // The Library's own cover sizes (BookcaseSectionsView).
            CoverGrid(minimum: sizeClass == .regular ? 124 : 92, maximum: sizeClass == .regular ? 180 : 150, eager: true, shelf: look.shelf, edge: look.edge) {
                ForEach(shelf.copies) { copy in
                    FriendCopyTile(copy: copy, today: today).shelfTile()
                }
            }
        }
    }
}

/// A friend's copy standing on the shelf. One that's out stands back a little; the one with
/// you doesn't, and opens its own page.
private struct FriendCopyTile: View {
    let copy: FriendCopy
    let today: String
    @Environment(\.shelfFace) private var face
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if copy.withMe {
            BookPageLink(bookId: copy.book.id, fromCover: true) { tile }
        } else {
            NavigationLink(value: BorrowRoute(copyId: copy.userBookId)) { tile.contentShape(Rectangle()) }
                .buttonStyle(.plain)
        }
    }

    private var tile: some View {
        let label = Lending.label(copy, today: today), book = copy.book
        let picture = CoverPicture(title: book.title, image: nil, url: book.coverURL)
        return VStack(alignment: .leading, spacing: face?.edge == .labels ? 0 : 8) {
            BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, lit: true)
                .opacity(copy.isAway ? Theme.fadedOpacity(scheme) : 1)
                .stands(on: face, mirroring: picture)
            if let face, face.edge == .labels {
                ShelfEdgeLabel(label: label, face: face)
                    .mirrors(picture, in: face)
            } else {
                Text(label.words).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    .dynamicTypeSize(...ShelfFace.largestType)
            }
        }
        .hoverEffect(.lift)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([book.title, "\(Lending.firstName(copy.owner))'s copy", label.words].joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - One friend's copy

/// One friend's copy: who has it, who waits, and asking for it. The website's
/// /friends/lending/[copyId].
struct BorrowCopyView: View {
    let api: AuroraAPI
    let copyId: UUID
    @Environment(ShelfModel.self) private var shelf
    @State private var copy: FriendCopy?
    @State private var loaded = false
    @State private var message = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            if let copy {
                VStack(alignment: .leading, spacing: 18) {
                    header(copy)
                    waitlist(copy)
                    ask(copy).disabled(busy)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            } else if loaded {
                ContentUnavailableView("This copy isn't on the lending shelf now", systemImage: "book.closed").padding(.top, 60)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .coverBackdrop(copy?.book.coverURL)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .usageScreen("Lending shelf")
        .task(id: copyId) { await load() }
        .refreshable { await Task { await load() }.value }
        .errorAlert($error)
    }

    private func load() async {
        copy = await api.friendsLending().first { $0.userBookId == copyId }
        loaded = true
    }

    private func header(_ copy: FriendCopy) -> some View {
        BookPageLink(bookId: copy.book.id, fromCover: true) {
            HStack(spacing: 16) {
                BookCoverView(title: copy.book.title, author: copy.book.authors.first, url: copy.book.coverURL, width: 80)
                VStack(alignment: .leading, spacing: 4) {
                    Text(Lending.offer(copy, today: Lending.today()).title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.inkMuted)
                    Text(copy.book.title).font(Theme.display(26)).foregroundStyle(Theme.ink)
                    Text([copy.book.authors.first, Lending.time(copy.remindDays)].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Who has it now, then everyone waiting, in order.
    @ViewBuilder private func waitlist(_ copy: FriendCopy) -> some View {
        let today = Lending.today(), now = Lending.now(copy, today: today)
        if now != nil || !copy.waiting.isEmpty {
            BookPageCard(title: "Waitlist") {
                VStack(alignment: .leading, spacing: 0) {
                    if let now {
                        LoanPersonRow(person: copy.withMe ? me : now.person, title: copy.withMe ? "You have it now" : now.title, detail: now.detail)
                    }
                    ForEach(Array(copy.waiting.enumerated()), id: \.offset) { index, waiting in
                        if index > 0 || now != nil { RowDivider() }
                        LoanPersonRow(
                            number: index + 1, person: waiting.me ? me : waiting.person,
                            title: waiting.me ? "You" : waiting.person?.displayName ?? "A friend of \(Lending.firstName(copy.owner))",
                            detail: Lending.asked(waiting.askedAt, today: today)
                        )
                    }
                }
                .padding(.vertical, -10)
            }
        }
    }

    /// You, for your own photo in the list.
    private var me: Person? {
        shelf.username.map { Person(id: copyId, username: $0, displayName: shelf.displayName ?? "You", avatarUrl: shelf.avatarUrl) }
    }

    @ViewBuilder private func ask(_ copy: FriendCopy) -> some View {
        let name = Lending.firstName(copy.owner), today = Lending.today()
        let queue = Lending.now(copy, today: today) != nil || !copy.waiting.isEmpty
        if copy.withMe {
            NavigationLink("Open the book", value: BookRoute(bookId: copy.book.id)).buttonStyle(.pill)
        } else if let request = copy.myRequest {
            VStack(alignment: .leading, spacing: 12) {
                words("\(Lending.offer(copy, today: today).detail). You get a notification when \(name) says yes.")
                Button(copy.waiting.count > 1 || copy.state != .home ? "Leave the waitlist" : "Take back your request") {
                    change { try await api.cancelLoanRequest(request) }
                }
                .buttonStyle(.pillSecondary)
            }
        } else if copy.notNow {
            words("\(name) said not right now. You can ask again in a couple of weeks.")
        } else {
            VStack(alignment: .leading, spacing: 14) {
                LoanTextField(
                    label: "Add a message", placeholder: "No rush, any time after the holidays",
                    hint: queue ? "\(name) sees this. You can leave the waitlist at any time." : "\(name) sees this, and says yes when they're ready to hand it over.",
                    max: LendingRules.messageMax, text: $message, lines: 2 ... 5
                )
                Button(queue ? "Join the waitlist" : "Ask to borrow") {
                    change { try await api.askToBorrow(copyId: copy.userBookId, message: message) }
                }
                .buttonStyle(.pillWide)
            }
        }
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func change(_ work: @escaping () async throws -> Void) {
        busy = true
        Task {
            if await performed($error, work) { Haptics.success() }
            await load()
            await shelf.reloadLoans()
            busy = false
        }
    }
}

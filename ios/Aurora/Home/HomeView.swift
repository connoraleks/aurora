import SwiftUI

struct HomeView: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    @Environment(SessionLog.self) private var sessions
    @State private var backdrop: UIImage?
    @State private var openBook: LocalBook?
    @State private var path = NavigationPath()
    @State private var readingNow: [ReadingNow] = []
    @State private var cheers: [CheerReceived] = []
    @Environment(DeepLinks.self) private var links

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    brandBar
                    header
                    ReadingNowStrip(rows: readingNow)
                    if let current = shelf.reading.first {
                        ContinueReadingCard(
                            entry: current,
                            local: localBook(for: current),
                            estimate: shelf.stats?.estimate(for: current.id),
                            today: shelf.stats?.today
                        ) { local in
                            openBook = local
                        }
                    } else if !shelf.isLoading {
                        emptyHero
                    }
                    if let stats = shelf.stats { ThisWeekCard(stats: stats) }
                    if shelf.reading.count > 1 { alsoReading }
                    if !shelf.upNext.isEmpty { upNext }
                    if let error = shelf.error {
                        Text(error).font(.callout).foregroundStyle(Theme.danger)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .background(AmbientBackground(cover: backdrop))
            .scrollContentBackground(.hidden)
            // The brand row lives in the content, not the toolbar: on iOS 26 a custom view in a
            // toolbar item is clipped into a small glass circle, which showed only "B".
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ShelfEntry.self) { entry in
                BookDetailView(api: api, entryId: entry.id)
            }
            .socialDestinations(api: api)
            .refreshable {
                await shelf.refresh()
                await loadSocial()
            }
            .task { await shelf.load() }
            .task { await loadSocial() }
            .task(id: shelf.reading.first?.id) { await loadBackdrop() }
            // A widget tap (aurora://book/<id>) lands here, possibly before the shelf has loaded.
            .onChange(of: links.pending, initial: true) { openLinkedBook() }
            .onChange(of: shelf.version) { openLinkedBook() }
            .fullScreenCover(item: $openBook) { book in
                ReaderView(book: book, library: library, sessions: sessions, api: api)
                    .onDisappear { Task { await shelf.refresh() } }
            }
        }
    }

    /// Friends reading right now, and cheers on your progress.
    private func loadSocial() async {
        async let r = api.readingNow()
        async let c = api.cheersForMe()
        readingNow = (try? await r) ?? []
        cheers = (try? await c) ?? []
    }

    private var cheersList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(cheers.prefix(3)) { c in
                if let from = c.from, let cheer = c.cheer {
                    NavigationLink(value: PersonRoute(username: from.username)) {
                        (Text("\(cheer.emoji) ")
                            + Text(from.displayName.split(separator: " ").first.map(String.init) ?? from.displayName).fontWeight(.semibold).foregroundColor(Theme.ink)
                            + Text(" cheered ").foregroundColor(Theme.inkMuted)
                            + Text(cheerSubject(c)).foregroundColor(Theme.inkMuted))
                            .font(.subheadline)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func cheerSubject(_ c: CheerReceived) -> String {
        guard let event = c.event, let book = event.book else { return "your reading" }
        return event.percent >= 100 ? "your finish of \(book.title)" : "your progress in \(book.title)"
    }

    private var brandBar: some View {
        HStack(spacing: 8) {
            Circle().fill(Theme.aurora).frame(width: 18, height: 18)
            Text("Book Worms").font(Theme.display(20)).lineLimit(1)
            Spacer()
            AccountMenu().font(.title3)
        }
        .foregroundStyle(Theme.ink)
        .padding(.top, 4)
    }

    private var header: some View {
        let when = Greeting.parts()
        return VStack(alignment: .leading, spacing: 10) {
            Overline(when.overline)
            (Text("\(when.greeting), ") + Text("\(shelf.firstName).").italic().fontWeight(.regular))
                .font(Theme.display(40))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if let stats = shelf.stats {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if let rings = stats.rings, let today = rings.first {
                            HStack(spacing: 6) {
                                RingStackView(rings: rings, size: 22, lineWidth: 3)
                                Chip(text: "\(today.caption) today")
                            }
                        }
                        Chip(text: stats.streaks.current > 0 ? "🔥 \(stats.streaks.current)-day streak" : "Start a streak today")
                        if let goal = stats.goal {
                            Chip(text: "\(goal.finished) of \(goal.target) books in \(stats.year.year) · \(goal.description.split(separator: ".").first.map(String.init) ?? "")")
                        }
                        if stats.thisWeek.activeDays > 0 {
                            Chip(text: "\(DateFormatting.amount(pages: stats.thisWeek.pages, seconds: stats.thisWeek.seconds)) this week")
                        }
                    }
                }
            }
            if !cheers.isEmpty { cheersList }
        }
        .padding(.top, 12)
    }

    private var emptyHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            Overline("Nothing on the go")
            Text("Add a book from the Library tab, or shelve one on the website.")
                .foregroundStyle(Theme.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private var alsoReading: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Also reading").font(Theme.display(22)).foregroundStyle(Theme.ink)
            VStack(spacing: 0) {
                ForEach(Array(shelf.reading.dropFirst())) { entry in
                    NavigationLink(value: entry) {
                        ShelfRow(entry: entry, local: localBook(for: entry), estimate: shelf.stats?.estimate(for: entry.id), today: shelf.stats?.today)
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Theme.line)
                }
            }
        }
        .glassPanel()
    }

    private var upNext: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Up next").font(Theme.display(22)).foregroundStyle(Theme.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(shelf.upNext.prefix(10)) { entry in
                        NavigationLink(value: entry) {
                            VStack(alignment: .leading, spacing: 8) {
                                BookCoverView(
                                    title: entry.book.title,
                                    author: entry.book.authors.first,
                                    image: localBook(for: entry).flatMap(library.coverImage),
                                    url: entry.coverUrl.flatMap(URL.init),
                                    width: 110
                                )
                                Text(entry.book.title)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.inkMuted)
                                    .lineLimit(2)
                                    .frame(width: 110, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 12)
            }
        }
    }

    /// Opens the book a widget linked to: straight into the reader when the file is on this
    /// device, else its book page.
    private func openLinkedBook() {
        guard case .book(let bookId) = links.pending else { return }
        guard let entry = shelf.entry(bookId: bookId) else {
            // Loaded and not on the shelf any more: drop the link.
            if shelf.loadedAt != nil { links.pending = nil }
            return
        }
        links.pending = nil
        if let local = localBook(for: entry) {
            path = NavigationPath()
            openBook = local
        } else {
            path = NavigationPath([entry])
        }
    }

    private func localBook(for entry: ShelfEntry) -> LocalBook? {
        library.books.first { $0.shelfEntryId == entry.id }
    }

    private func loadBackdrop() async {
        guard let current = shelf.reading.first else {
            backdrop = nil
            return
        }
        if let local = localBook(for: current), let image = library.coverImage(for: local) {
            withAnimation { backdrop = image }
        } else if let url = current.coverUrl.flatMap(URL.init) {
            let image = await CoverLoader.image(for: url)
            withAnimation { backdrop = image }
        } else {
            backdrop = nil
        }
    }
}

/// Home's hero: the current book, big, with a way back in.
struct ContinueReadingCard: View {
    let entry: ShelfEntry
    let local: LocalBook?
    let estimate: ReadingStats.FinishEstimate?
    let today: String?
    var onRead: (LocalBook) -> Void
    @Environment(LibraryStore.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 18) {
                BookCoverView(
                    title: entry.book.title,
                    author: entry.book.authors.first,
                    image: local.flatMap(library.coverImage),
                    url: entry.coverUrl.flatMap(URL.init),
                    width: 96
                )
                VStack(alignment: .leading, spacing: 6) {
                    Overline("Continue reading", color: Theme.accent)
                    Text(entry.book.title)
                        .font(Theme.display(24))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(3)
                    if let chapter = local?.chapter {
                        Text(chapter).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    } else {
                        Text(entry.book.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    }
                }
            }
            VStack(spacing: 8) {
                HStack {
                    Text("\(Int(entry.progressPercent.rounded()))%").monospacedDigit()
                    Spacer()
                    if let estimate {
                        Text([estimate.remaining, today.flatMap(estimate.finishText)].compactMap { $0 }.joined(separator: " · "))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                AuroraProgressBar(fraction: entry.progressPercent / 100)
            }
            HStack(spacing: 10) {
                if let local {
                    Button { onRead(local) } label: {
                        Label("Continue · \(Int(entry.progressPercent.rounded()))%", systemImage: "play.fill")
                    }
                    .buttonStyle(.pill)
                }
                NavigationLink(value: entry) {
                    Text(local == nil ? "Log progress" : "Details")
                }
                .buttonStyle(.pillSecondary)
            }
        }
        .glassPanel(padding: 22)
    }
}

/// A shelf entry as a compact row.
struct ShelfRow: View {
    let entry: ShelfEntry
    var local: LocalBook?
    var estimate: ReadingStats.FinishEstimate?
    var today: String?
    @Environment(LibraryStore.self) private var library

    var body: some View {
        HStack(spacing: 14) {
            BookCoverView(
                title: entry.book.title,
                author: entry.book.authors.first,
                image: local.flatMap(library.coverImage),
                url: entry.coverUrl.flatMap(URL.init),
                width: 44
            )
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.book.title).font(Theme.display(17)).foregroundStyle(Theme.ink).lineLimit(2)
                Text(entry.book.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                if entry.status == "reading" {
                    HStack(spacing: 8) {
                        AuroraProgressBar(fraction: entry.progressPercent / 100)
                        Text("\(Int(entry.progressPercent.rounded()))%").font(.caption.monospacedDigit()).foregroundStyle(Theme.inkMuted)
                    }
                    if let estimate, let text = today.flatMap(estimate.finishText) ?? Optional(estimate.remaining) {
                        Text(text).font(.caption2).foregroundStyle(Theme.inkFaint)
                    }
                } else if let rating = entry.rating {
                    Stars(rating: rating, size: 11)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkFaint)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// This week's bars plus the yearly goal, like the website's Home card.
struct ThisWeekCard: View {
    let stats: ReadingStats

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("This week").font(Theme.display(22)).foregroundStyle(Theme.ink)
                Spacer()
                Text(DateFormatting.amount(pages: stats.thisWeek.pages, seconds: stats.thisWeek.seconds))
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            Text(StatsCopy.streak(stats.streaks)).font(.footnote).foregroundStyle(Theme.inkMuted)
            WeekBars(days: stats.lastSevenDays, today: stats.today)
            if let goal = stats.goal {
                Divider().overlay(Theme.line)
                GoalSummary(goal: goal, year: stats.year.year)
            }
        }
        .glassPanel()
    }
}

/// The account button (your photo, top of Home and Shelf). Tapping it opens a small sheet
/// with account actions, like most apps' profile button: your profile, settings, password
/// and sign out. Your bookcase still has its own Shelf tab.
struct AccountMenu: View {
    @Environment(ShelfModel.self) private var shelf: ShelfModel?
    @State private var showsSheet = false

    var body: some View {
        Button { showsSheet = true } label: {
            AccountAvatar(url: shelf?.avatarUrl, name: shelf?.displayName ?? "", size: 30)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Account")
        .sheet(isPresented: $showsSheet) { AccountSheet() }
    }
}

/// Small round photo, or the first letter of your name, for the account button.
struct AccountAvatar: View {
    let url: String?
    let name: String
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            Circle().fill(Theme.accentSoft)
            if let initial = name.first {
                Text(String(initial).uppercased())
                    .font(Theme.display(size * 0.48))
                    .foregroundStyle(Theme.accent)
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.45))
                    .foregroundStyle(Theme.accent)
            }
            if let url, let parsed = URL(string: url) {
                AsyncImage(url: parsed) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Theme.line, lineWidth: 1))
    }
}

/// Account actions in a half-height sheet: profile, settings, password, web, sign out.
struct AccountSheet: View {
    @Environment(AuthModel.self) private var auth
    @Environment(\.auroraAPI) private var api
    @Environment(ShelfModel.self) private var shelf: ShelfModel?
    @Environment(\.dismiss) private var dismiss
    @State private var showsProfile = false
    @State private var showsSettings = false
    @State private var showsPassword = false
    @State private var confirmSignOut = false

    private var email: String? {
        if case .signedIn(_, let email) = auth.state { return email }
        return nil
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        AccountAvatar(url: shelf?.avatarUrl, name: shelf?.displayName ?? "", size: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(shelf?.displayName ?? "Your account")
                                .font(Theme.display(20))
                                .foregroundStyle(Theme.ink)
                            if let username = shelf?.username {
                                Text("@\(username)").font(.subheadline).foregroundStyle(Theme.inkMuted)
                            }
                            if let email {
                                Text(email).font(.footnote).foregroundStyle(Theme.inkFaint)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    if api != nil, shelf?.username != nil {
                        row("View profile", systemImage: "person.crop.circle") { showsProfile = true }
                    }
                    if api != nil {
                        row("Settings", systemImage: "gearshape") { showsSettings = true }
                    }
                    row(auth.hasPassword ? "Change password" : "Set a password", systemImage: "key") { showsPassword = true }
                    Link(destination: AppConfig.webURL) {
                        Label("Open Book Worms on the web", systemImage: "safari").foregroundStyle(Theme.ink)
                    }
                }
                Section {
                    Button(role: .destructive) { confirmSignOut = true } label: {
                        Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Sign out of Book Worms?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) {
                    dismiss()
                    Task { await auth.signOut() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showsProfile) {
            if let api, let username = shelf?.username {
                NavigationStack {
                    PersonView(api: api, username: username)
                        .socialDestinations(api: api)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) { Button("Done") { showsProfile = false } }
                        }
                }
            }
        }
        .sheet(isPresented: $showsSettings, onDismiss: {
            // A new photo or name shows on the account button straight away.
            Task { await shelf?.load(force: true) }
        }) {
            if let api { SettingsView(api: api) }
        }
        .sheet(isPresented: $showsPassword) { SetPasswordView() }
    }

    private func row(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage).foregroundStyle(Theme.ink)
        }
    }
}

import SwiftUI

/// Someone's profile: bio, shared clubs, friend actions, their goal and what they're
/// reading (when their privacy settings allow), plus block and report.
struct PersonView: View {
    let api: AuroraAPI
    let username: String
    /// Where to land once the page has loaded (Home's "Almost there" goes to the achievements).
    var opensAt: PersonRoute.Section? = nil
    /// Debug layout harness only: show this page instead of loading one.
    var preview: PersonPage? = nil
    /// Debug layout harness only: the status, theme and showcase that go with `preview`.
    var previewSpace: ProfileSpace? = nil
    /// Off on the You tab, whose gear opens Settings (profile included).
    var showsEditButton = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Your own library, so the books on your own profile move and drag as they do there.
    @Environment(ShelfModel.self) private var shelf: ShelfModel?
    @State private var page: PersonPage?
    /// What the quotes and guestbook sections show; loaded here (see `loadSections`).
    @State private var quotesData: ReaderQuotes?
    @State private var guestbookNotes: [GuestbookNote]?
    /// The few lines of their books in numbers, for the Reading panel: yours, or those of
    /// somebody whose library you can see.
    @State private var numbersTeaser: NumbersTeaser?
    /// Both of them have been asked for once, so nothing above the guestbook is still to come.
    @State private var sectionsLoaded = false
    @State private var sectionsOwner: UUID?
    @State private var loaded = false
    @State private var error: String?
    /// Friend taps the server hasn't answered yet, so the buttons change at once.
    @State private var taps = FriendTaps()
    @State private var reporting = false
    @State private var confirmBlock = false
    @State private var confirmUnfriend = false
    @State private var editingProfile = false
    /// Settings opened from "Change who can see it": start at Privacy.
    @State private var settingsAtPrivacy = false
    /// Follows a username change made in Settings, so the page still loads.
    @State private var currentUsername: String?
    @State private var selectedShelf: UUID?
    /// The open shelf's own page, from the shelf menu.
    @State private var shelfPage: ShelfRoute?
    @State private var sort: BookcaseSort = .recent
    @State private var layout: BookcaseLayout = .covers
    /// Only books or only comics (nil = both).
    @State private var kind: BookcaseKind?
    /// The bookcase's options, as in the Library.
    @State private var showsOptions = false
    /// Profile sections folded shut on this phone, for every profile (keys carry the owner's
    /// short id; see Bookcase.profileFoldPrefix). Kept apart from the Library's "library.collapsed".
    @AppStorage("profile.collapsed") private var profileCollapsed = "[]"
    /// Trophy case; empty when their privacy settings hide their reading.
    @State private var achievements: [AchievementBoardEntry] = []
    @State private var challenging = false
    /// How well your ratings match theirs, as a picture (a friend's page).
    @State private var showsMatch = false
    /// "How others see your bookcase" (your own profile).
    @State private var arranging = false
    /// Status line, theme, theme book and Top 8 (profile_space()).
    @State private var space = ProfileSpace.empty
    /// False until this page's theme is known (kept from a visit before, or fetched). Until then
    /// the screen keeps your app's own backdrop and colors rather than the default theme.
    @State private var spaceKnown = false
    @State private var filterProfanity = true
    /// Customize your page, open on its list or on the step a panel's Change is about.
    @State private var customizing: CustomizePageSheet.Opening?
    /// What a keepsake's menu just did ("Cat moved to Reading now").
    @State private var keepsakeNote: BookActions.Toast?
    /// The reader portrait as a picture to share.
    @State private var picture: ShareCard.Request?
    /// Your library card (your own profile).
    @State private var showsLibraryCard = false
    /// What anyone may see of someone whose library isn't shared with you; nil when they keep
    /// their page closed.
    @State private var publicPage: PublicPage?
    /// Links to shops may show only on the US App Store, so "Give to …" does too.
    @State private var canBuyGifts = false
    /// Bumped by a featured shelf's "See all": scrolls to the bookcase, which then shows that shelf.
    @State private var scrollToBookcase = 0
    private static let bookcaseAnchor = "profile-bookcase"
    private static let achievementsAnchor = "profile-achievements"
    private static let guestbookAnchor = "profile-guestbook"
    /// `opensAt` has been followed; a reload doesn't jump there again.
    @State private var landed = false

    /// Where `opensAt` lands, once that part of the page is there to land on.
    private var landing: String? {
        guard page != nil else { return nil }
        switch opensAt {
        case .achievements: return achievements.isEmpty ? nil : Self.achievementsAnchor
        case .guestbook: return sectionsLoaded ? Self.guestbookAnchor : nil
        case nil: return nil
        }
    }

    var body: some View {
        screenBody
            .task { canBuyGifts = await CopyStorefront.allowsPurchaseLinks() }
            .usageScreen("Profile")
    }

    /// Your own page while your theme colors the whole app: the app already shows this page's
    /// backdrop and accent, so the page doesn't draw them again (website: people/[username]).
    private var appShowsMyTheme: Bool {
        page?.isMe == true && preview == nil && (AppThemeStore.shared.wash != nil || AppThemeStore.shared.glowsWithCovers)
    }

    @ViewBuilder private var screenBody: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let page {
                    content(page)
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 32)
                        .frame(maxWidth: 900)
                        .frame(maxWidth: .infinity)
                        // On the You tab, where this is the first screen.
                        .toTopOnTabTap()
                } else if loaded {
                    ContentUnavailableView("Profile not found", systemImage: "person.slash", description: Text("They may have changed their username.").foregroundStyle(Theme.secondaryText))
                        .padding(.top, 60)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                }
            }
            .task(id: landing) {
                guard let landing, !landed else { return }
                // Let the page lay out first, or the section isn't there to scroll to yet.
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                landed = true
                Motion.run { proxy.scrollTo(landing, anchor: .top) }
            }
            .onChange(of: scrollToBookcase) {
                Motion.run { proxy.scrollTo(Self.bookcaseAnchor, anchor: .top) }
            }
        }
        .overlay(alignment: .bottom) {
            if let note = keepsakeNote {
                UndoToast(toast: note) { keepsakeNote = nil }
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: note.id) {
                        try? await Task.sleep(for: .seconds(2.5))
                        guard !Task.isCancelled else { return }
                        Motion.run { keepsakeNote = nil }
                    }
            }
        }
        .pageThemed(space, shown: spaceKnown && !appShowsMyTheme)
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .toolbar {
            // The group is always there and fills in once the page loads: a group added
            // after the push never showed up inside the account sheet on iPad-size screens.
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let page { actions(page) }
            }
        }
        .task { await load() }
        // You just earned a stamp: your trophy case has it when its card closes.
        .onChange(of: AchievementCenter.shared.version) {
            guard let page, page.isMe else { return }
            Task { await loadAchievements(page.person.id) }
        }
        // Your own profile arranged by genre: books the catalog was never asked about get
        // looked up (as in your Library), then the shelves redraw.
        .task(id: page?.isMe == true && page?.bookcase.arrangeBy == .genre) { await findGenres() }
        // Spines view: the website's colors for their covers.
        .task(id: layout == .spines ? page?.person.id : nil) {
            guard layout == .spines, let page else { return }
            await SpineColors.shared.load(api: api, user: page.isMe ? nil : page.person.id)
        }
        // In a task of its own, so a redraw while it runs can't call the pull's load off.
        .refreshable {
            await Task {
                await load()
                if let page { await loadSections(page) }
            }.value
        }
        // A stack's page reads the profile from the cache: it opens on the bookcase as it is here,
        // also right after you changed how others see it.
        .onChange(of: page?.bookcase) {
            if let page { PersonPageCache.keep(page) }
        }
        // A book moved, shelved or removed from its menu or by a drag on your own profile:
        // the bookcase here is a copy of your library, so fetch it again. Not when the mark
        // first appears, which is the page arriving, already fresh.
        .onChange(of: ownLibraryMark) { before, after in
            guard Freshness.markChanged(from: before, to: after) else { return }
            Task { await load() }
        }
        // Settings saved a change to your profile: show it now, not when Settings closes.
        .onReceive(NotificationCenter.default.publisher(for: .auroraProfileChanged)) { _ in
            guard page?.isMe == true, preview == nil else { return }
            Task {
                if let mine = try? await api.myProfile() { currentUsername = mine.username }
                await load()
            }
        }
        .sheet(isPresented: $editingProfile, onDismiss: {
            Task {
                if let mine = try? await api.myProfile() { currentUsername = mine.username }
                await load()
            }
        }) {
            SettingsView(api: api, startsAtPrivacy: settingsAtPrivacy)
        }
        .sheet(isPresented: $challenging) {
            if let page { ChallengeSheet(api: api, friends: [page.person.summary], preselected: page.person.id) }
        }
        .sheet(isPresented: $showsMatch) {
            if let page { ReadingMatchSheet(api: api, friendId: page.person.id) }
        }
        .sheet(isPresented: $showsOptions) {
            let offersKinds = page.map { Bookcase.offersKindFilter($0.shelf, kind: kind) } ?? false
            LibraryOptionsSheet(
                filter: offersKinds ? LibraryFilterOptions(kind: $kind) : nil,
                // One shelf on its own can be sorted; the whole bookcase is grouped by its owner.
                view: LibraryViewOptions(layout: $layout, sort: selectedShelf == nil ? nil : $sort,
                                         note: selectedShelf == nil ? page.map { "Grouped by \($0.bookcase.arrangeBy.label.lowercased())" } : nil)
            )
        }
        .sheet(isPresented: $arranging) {
            if let page {
                ProfileBookcaseSheet(
                    api: api, initial: page.bookcase,
                    choices: { choice in
                        var draft = page
                        draft.bookcase = choice
                        return Bookcase.pinChoices(wholeBookcase(draft), pinned: choice.pinned)
                    },
                    onSaved: { self.page?.bookcase = $0 }
                )
            }
        }
        .sheet(item: $customizing) { opening in
            // Your page takes its new theme the moment you save (your app already has), then
            // reloads for the rest (the save's auroraProfileChanged does that).
            CustomizePageSheet(api: api, onSaved: { saved in space.theme = saved.theme }, startStep: opening.step, startsAtThemeBook: opening == .themeBook)
        }
        .sheet(item: $picture) { ShareCardSheet(api: api, request: $0) }
        .sheet(isPresented: $showsLibraryCard) {
            if let page { LibraryCardSheet(api: api, username: page.person.username) }
        }
        .sheet(isPresented: $reporting) {
            if let page { ReportSheet(api: api, subject: .user, subjectId: page.person.id, title: "Report \(page.person.displayName)") }
        }
        .screenConfirmation("Unfriend \(page?.person.displayName ?? "")?", isPresented: $confirmUnfriend) {
            Button("Unfriend", role: .destructive) {
                if let f = page?.friendship { act { try await api.removeFriendship(f.id) } }
            }
        } message: {
            Text("They aren't told, and you can add them again later.")
        }
        .screenConfirmation("Block \(page?.person.displayName ?? "")?", isPresented: $confirmBlock) {
            Button("Block", role: .destructive) { block() }
        } message: {
            Text("You won't see each other anywhere in Book Worms, and any friendship ends. They aren't told.")
        }
        .errorAlert($error)
    }

    /// Edit (your own page, opened from somewhere other than You) or unfriend/report/block
    /// (someone else's). What you do often sits in the header card (ProfileHeaderActions, friendActions)
    /// and the bookcase's view options on the bookcase, with their names, not here as icons.
    @ViewBuilder
    private func actions(_ page: PersonPage) -> some View {
        if page.isMe {
            if showsEditButton {
                Button { settingsAtPrivacy = false; editingProfile = true } label: {
                    Image(systemName: "pencil").foregroundStyle(Theme.ink).toolbarGlyph()
                }
                .accessibilityLabel("Edit profile")
                .columnToolbarMeasured("person-edit")
            }
        } else {
            Menu {
                Group {
                    if page.friendship?.status == "accepted" {
                        Section {
                            Button("Unfriend", systemImage: "person.badge.minus") { confirmUnfriend = true }
                        }
                    }
                    Button("Report", systemImage: "flag") { reporting = true }
                    Button("Block", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                }
                .columnMenuItems()
            } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink).toolbarGlyph()
            }
            .accessibilityLabel("More")
            .columnToolbarMeasured("person-more")
        }
    }

    private func content(_ page: PersonPage) -> some View {
        let firstName = Words.firstName(page.person.displayName)
        // One column when flat, in the owner's order. Half open like a book: who they are and
        // the panels up to the first long one (bookcase, quotes, guestbook) on the left of the
        // crease, the rest on the right.
        let columns = ProfileShowcaseRules.columns(space.panels.visible)
        let favorites = favoriteBooks(page)
        return PageColumns(flat: .stacked(spacing: 20)) {
            VStack(alignment: .leading, spacing: 20) {
                header(page, favorites).boxed()
                if !page.sharedClubs.isEmpty {
                    PageRow {
                        HStack(spacing: 8) {
                            ForEach(page.sharedClubs) { club in
                                NavigationLink(value: ClubRoute.club(club.id)) { Chip(text: club.name) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }

                ForEach(columns.leading) { panelView($0, page, favorites, firstName: firstName) }
            }
        } trailing: {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(columns.trailing) { panelView($0, page, favorites, firstName: firstName) }
            }
        }
        // Asked for here, not by the two sections: each draws nothing until it has something
        // to show, and a view that isn't on the page never runs its own load. Again when the
        // notes open up to you (a friend request accepted on this page).
        .task(id: "\(page.person.id) \(mayReadNotes(page)) \(page.canSeeShelf)") { await loadSections(page) }
    }

    /// The books behind the favorites and the banner. A panel the owner hid adds nothing to either.
    private func favoriteBooks(_ page: PersonPage) -> FavoriteBooks {
        let shows = space.panels.visible
        return FavoriteBooks(topBooks: shows.contains(.topBooks) ? space.topBooks : [],
                             favorites: shows.contains(.favorites) ? space.favorites : Favorites(authors: [], series: []),
                             shelf: page.shelf)
    }

    /// The card at the top: picture, name, status, bio, how much they've read, and what you can
    /// do. With enough covers, a band of them runs behind its top and the picture hangs into it.
    private func header(_ page: PersonPage, _ favorites: FavoriteBooks) -> some View {
        let overBanner = !favorites.banner.isEmpty
        let inset: CGFloat = 18
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                // Under a banner and at accessibility sizes the picture sits above the name, so
                // the name and username get the full width instead of breaking mid-word.
                let row = overBanner || typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
                row {
                    HeaderPicture(page: page, theme: space.theme, overBanner: overBanner)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(page.person.displayName).font(space.theme.font.font(30)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.7)
                        Text("@\(page.person.username)").font(.subheadline).foregroundStyle(Theme.inkFaint)
                    }
                }
                if let status = space.status {
                    StatusLineView(status: status, theme: space.theme, filterProfanity: filterProfanity)
                }
                if let bio = page.person.bio, !bio.isEmpty {
                    Text(bio).foregroundStyle(Theme.inkMuted)
                }
                BigNumbers(numbers: BigNumber.header(summary: page.summary, statuses: page.shelf.map(\.status), trophies: achievements.filter(\.earned).count,
                                                     datesShown: page.isMe || page.bookcase.showDates),
                           links: BigNumberLinks(username: page.person.username, reader: numbersReader(page)))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, HeaderPictureFrame.top(overBanner: overBanner, inset: inset))
            .padding(inset)
            if page.isMe {
                ProfileHeaderActions(
                    onCustomize: { customizing = .list },
                    onLibraryCard: { showsLibraryCard = true }
                )
            } else {
                ProfileActionRow(actions: friendActions(page))
            }
        }
        .background(ThemedHeaderBackground(tint: space.theme.tint, banner: favorites.banner))
        .onCard()
    }

    /// Whose books in numbers this page leads to: nil for your own.
    private func numbersReader(_ page: PersonPage) -> NumbersRoute.Reader? {
        page.isMe ? nil : NumbersRoute.Reader(id: page.person.id, firstName: Words.firstName(page.person.displayName))
    }

    /// Who the guestbook shows for: you, anyone who may see their shelf, and their friends.
    private func mayReadNotes(_ page: PersonPage) -> Bool {
        page.isMe || page.canSeeShelf || page.friendship?.status == "accepted"
    }

    /// Their quotes and guestbook notes, for `ProfileQuotesSection` and `GuestbookSection`.
    private func loadSections(_ page: PersonPage) async {
        guard preview == nil else { return }
        let id = page.person.id
        if sectionsOwner != id {
            quotesData = nil
            guestbookNotes = nil
            publicPage = nil
            numbersTeaser = nil
            sectionsOwner = id
        }
        async let quotes = api.readerQuotes(userId: id)
        async let numbers = Self.numbersCard(api, reader: page.isMe ? nil : id, asks: page.isMe || page.canSeeShelf)
        if !page.canSeeShelf {
            publicPage = try? await api.publicPage(username: page.person.username)
        }
        if mayReadNotes(page) {
            // A failed reload keeps the notes already showing, rather than reading as none.
            guestbookNotes = (try? await api.guestbook(profileId: id)) ?? guestbookNotes ?? []
        }
        if let fresh = try? await quotes { quotesData = fresh }
        // A failed reload keeps the lines already showing.
        if let card = await numbers { numbersTeaser = card.teaser }
        if !Task.isCancelled { sectionsLoaded = true }
    }

    /// The few lines of their books in numbers: yours, or those of somebody whose library you can see.
    /// Nothing is asked for a library you can't see.
    private static func numbersCard(_ api: AuroraAPI, reader: UUID?, asks: Bool) async -> NumbersCard? {
        guard asks else { return nil }
        return try? await api.numbersCard(reader: reader)
    }

    /// One panel of the page. The owner's order and hidden list (space.panels) decide which
    /// are drawn and where; a panel with nothing to show draws nothing.
    @ViewBuilder
    private func panelView(_ panel: ProfilePanel, _ page: PersonPage, _ favorites: FavoriteBooks, firstName: String) -> some View {
        let editable = page.isMe && preview == nil
        switch panel {
        case .themeBook:
            if let themeBook = space.themeBook {
                ThemeBookView(themeBook: themeBook, isMe: page.isMe, theme: space.theme, filterProfanity: filterProfanity) { customizing = .themeBook }
            }
        case .topBooks:
            if space.showsBooks || page.isMe {
                TopEightView(books: space.topBooks, isMe: editable, firstName: firstName, theme: space.theme) { customizing = .step(.topEight) }
            }
        case .favorites:
            let opensSeries = page.canSeeShelf && space.panels.visible.contains(.bookcase)
            FavoritesPanelView(api: api, favorites: space.favorites, books: favorites, genres: page.person.favoriteGenres, isMe: editable,
                               theme: space.theme, filterProfanity: filterProfanity,
                               seriesPage: opensSeries ? { stackRoute(.series($0), page, kind: nil) } : nil) { customizing = .step(.favorites) }
        case .prompts:
            PromptsPanelView(prompts: space.prompts, theme: space.theme, filterProfanity: filterProfanity)
        case .reading:
            if page.summary != nil || page.goal != nil || numbersTeaser != nil { readingPanel(page) }
        case .portrait:
            if let portrait = page.portrait {
                ReaderPortraitView(portrait: portrait, isMe: page.isMe, theme: space.theme) { picture = ShareCard.Request(.portrait) }
            }
        case .achievements:
            if !achievements.isEmpty {
                TrophyCaseView(api: api, entries: achievements, isMe: page.isMe, firstName: firstName) {
                    await loadAchievements(page.person.id)
                }
                .id(Self.achievementsAnchor)
            }
        case .review:
            if let review = space.featuredReview {
                FeaturedReviewView(review: review, isMe: editable, theme: space.theme, filterProfanity: filterProfanity,
                                   showsReport: !page.isMe, onEdit: { customizing = .step(.featured) }, onReport: { reporting = true })
            }
        case .shelf:
            if let shelf = space.featuredShelf {
                // "See all" opens that shelf in the bookcase below, when the bookcase is on the page.
                let opens = page.canSeeShelf && space.panels.visible.contains(.bookcase) && page.collections.contains { $0.id == shelf.id }
                FeaturedShelfView(shelf: shelf, isMe: editable, theme: space.theme, filterProfanity: filterProfanity,
                                  onSeeAll: opens ? { selectedShelf = shelf.id; scrollToBookcase += 1 } : nil,
                                  onEdit: { customizing = .step(.featured) })
            }
        case .bookcase:
            if !page.canSeeShelf, let publicPage {
                PublicPageBooks(page: publicPage, firstName: firstName, theme: space.theme).id(Self.bookcaseAnchor)
            } else {
                bookcase(page).id(Self.bookcaseAnchor)
            }
        case .quotes:
            // Their saved quotes; the database only sends the ones this viewer may see.
            if preview == nil {
                ProfileQuotesSection(api: api, userId: page.person.id, firstName: firstName, isMe: page.isMe, data: $quotesData)
            }
        case .guestbook:
            if preview == nil, mayReadNotes(page) {
                GuestbookSection(
                    api: api, ownerId: page.person.id, firstName: firstName, isMe: page.isMe,
                    canSign: !page.isMe && page.friendship?.status == "accepted", theme: space.theme,
                    notes: $guestbookNotes
                )
                .id(Self.guestbookAnchor)
            }
        }
    }

    /// Goal ring plus streak and this week (how many books, this year and in all, is up in the
    /// header). Friends see it when they can see the library; your own adds links to your goals
    /// and the full stats page.
    private func readingPanel(_ page: PersonPage) -> some View {
        let firstName = Words.firstName(page.person.displayName)
        return VStack(alignment: .leading, spacing: 14) {
            SectionHeaderRow {
                Text("Reading").pageHeading(22).foregroundStyle(Theme.ink)
            } trailing: {
                if page.isMe {
                    HStack(spacing: 16) {
                        NavigationLink(value: ReadingRoute.goals) { MoreLabel("Goals", color: .pageAccent) }
                        NavigationLink(value: ReadingRoute.stats) { MoreLabel("All stats", color: .pageAccent) }
                    }
                }
            }
            if let goal = page.goal {
                let goalRow = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(spacing: 14))
                goalRow {
                    // A count of books fits the ring; pages and hours show how far along they are.
                    GoalRing(fraction: goal.fraction, text: goal.ringText, size: 52, font: .subheadline,
                             style: space.theme.recolors ? AnyShapeStyle(space.theme.tint) : AnyShapeStyle(Theme.brandAurora))
                    Text("\(goal.countText) toward \(page.isMe ? "your" : "their") \(String(goal.year)) goal")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                }
            }
            if let s = page.summary {
                HStack(alignment: .top) {
                    fact("\(s.streak)", "day streak")
                    fact("\(s.daysThisWeek)", "days this week")
                }
            }
            if let teaser = numbersTeaser {
                // What they read most, leading to their books in numbers.
                let words = NumbersWords(name: page.isMe ? nil : firstName)
                VStack(alignment: .leading, spacing: 0) {
                    if page.summary != nil || page.goal != nil { RowDivider() }
                    NumbersTeaserRows(teaser: teaser, words: words)
                    NavigationLink(value: NumbersRoute(reader: numbersReader(page))) {
                        MoreLabel(words.title, color: .pageAccent)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private func fact(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).pageHeading(22).monospacedDigit().foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(Theme.inkMuted)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 2, reservesSpace: !typeSize.isAccessibilitySize)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func bookcase(_ page: PersonPage) -> some View {
        let first = Words.firstName(page.person.displayName)
        VStack(alignment: .leading, spacing: 14) {
            PageSectionTitle(text: page.isMe ? "Your bookcase" : "\(first)'s bookcase", theme: space.theme)
            if page.isMe {
                // Same note as the website, whose "Change who can see it" opens privacy settings.
                VStack(alignment: .leading, spacing: 4) {
                    Text("This is what people who can see your library see\(page.bookcase.showDates ? "" : ", without when you read each book").")
                        .foregroundStyle(Theme.inkMuted)
                    Button("Change who can see it") { settingsAtPrivacy = true; editingProfile = true }
                        .fontWeight(.semibold)
                        .foregroundStyle(.pageAccent)
                }
                .font(.footnote)
                if preview == nil {
                    Button { arranging = true } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.grid.2x2")
                            Text("How others see it: \(page.bookcase.arrangement.summary)")
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        }
                    }
                    .buttonStyle(.smallPill)
                    .accessibilityLabel("How others see your bookcase")
                    .accessibilityValue(page.bookcase.arrangement.summary)
                }
            }
            if !page.canSeeShelf {
                Text("\(page.person.displayName)'s library isn't shared with you.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPanel()
            } else if page.shelf.isEmpty {
                Text("Nothing in the library yet.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPanel()
            } else {
                let shown = page.shownShelf(kind: kind)
                // The Library's own row: the open shelf's name over the others, and the options.
                HStack(spacing: 8) {
                    ShelfNameMenu(allLabel: kind == .comics ? "All comics" : "All books", total: shown.count, collections: page.collections,
                                  present: Set(shown.map(\.id)), selected: $selectedShelf,
                                  openPage: { shelfPage = ShelfRoute(id: $0.id) })
                        .opensPage($shelfPage)
                    Spacer(minLength: 4)
                    OptionsButton(filter: LibraryOptions.filterName(kind: kind), filters: Bookcase.offersKindFilter(page.shelf, kind: kind),
                                  value: layout.label) { showsOptions = true }
                }
                if let kind {
                    let onShelf = selectedShelf.flatMap { id in page.collections.first { $0.id == id } }.map { Set($0.entryIds) }
                    FilterNote(text: LibraryOptions.note(filter: LibraryOptions.filterName(kind: kind),
                                                         shown: shown.filter { onShelf?.contains($0.id) ?? true }.count)) { self.kind = nil }
                }
                let chosen = selectedShelf.flatMap { id in page.collections.first { $0.id == id } }
                if let d = chosen?.description, !d.isEmpty {
                    Text(d).font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
                let shelves = sections(page, shelf: chosen)
                let own = page.isMe && preview == nil
                BookcaseSectionsView(sections: shelves, layout: layout, route: { BookRoute(bookId: $0.book.id) }, library: page.shelf, eager: true,
                                     // Your own books: held, they can be dragged to another section, as in your Library.
                                     ownEntry: { own ? shelf?.entry(bookId: $0.book.id) : nil },
                                     giveTo: canBuyGifts ? page.giftFriend : nil,
                                     stackLayout: chosen == nil ? stackLayout(page, shelves) : nil,
                                     profileStack: { stackRoute($0, page, kind: kind) },
                                     sectionDrops: own,
                                     folded: foldedSections(page, shelf: chosen),
                                     shelfLook: page.bookcase.look,
                                     // Keepsakes stand in the whole bookcase, not in one shelf or one kind.
                                     keepsakes: chosen == nil && kind == nil,
                                     // Your own: a keepsake can be dragged, and its menu moves it or puts it away.
                                     keepsakeActions: page.isMe && preview == nil ? KeepsakeActions(api: api) { update in
                                         if let look = self.page?.bookcase.look { self.page?.bookcase.look = update(look) }
                                     } said: { note in
                                         Motion.run { keepsakeNote = BookActions.Toast(text: note) }
                                     } : nil)
            }
        }
    }

    /// The page a stack of theirs opens, or a favorite series: its books on the same shelves.
    /// `kind` keeps a stack to the books or comics the bookcase is showing.
    private func stackRoute(_ ref: Bookcase.StackRef, _ page: PersonPage, kind: BookcaseKind?) -> ProfileStackRoute {
        ProfileStackRoute(username: page.person.username, stack: ref, kind: kind, layout: layout)
    }

    /// Folding applies to the whole bookcase; one custom shelf shows every book.
    private func foldedSections(_ page: PersonPage, shelf: ShelfCollection?) -> Binding<[String]>? {
        guard Bookcase.sectionsFold(shelf: shelf != nil, stack: false, searching: false) else { return nil }
        let prefix = Bookcase.profileFoldPrefix(page.person.id)
        return Binding(get: { Bookcase.profileFolds(Bookcase.parseCollapsed(profileCollapsed), ownerId: page.person.id) },
                       set: { folds in
                           let others = Bookcase.parseCollapsed(profileCollapsed).filter { !$0.hasPrefix(prefix) }
                           profileCollapsed = Bookcase.serializeCollapsed(others + folds.map { prefix + $0 })
                       })
    }

    /// The whole bookcase as its owner arranged it, pinned groups first.
    private func wholeBookcase(_ page: PersonPage) -> [Bookcase.Section<FriendShelfEntry>] {
        let shelves = page.collections.map { (id: $0.id, name: $0.name, entryIds: $0.entryIds) }
        return Bookcase.pinSections(Bookcase.arrangedSections(page.shownShelf(kind: kind), page.bookcase.arrangement, shelves: shelves),
                                    pinned: page.bookcase.pinned)
    }

    /// The whole bookcase's tiles with the owner's stacks folded in (theirs to look at), and
    /// with Stack series every series as one stack. Their own stacks show on everything or
    /// nothing, like in the Library: only books or only comics shows them apart.
    private func stackLayout(_ page: PersonPage, _ sections: [Bookcase.Section<FriendShelfEntry>]) -> [String: Bookcase.SectionLayout<FriendShelfEntry>]? {
        let names = kind == nil ? page.stacks : [:]
        guard page.bookcase.stackSeries || !names.isEmpty else { return nil }
        let stackOf = Dictionary(page.shelf.compactMap { e in e.stackId.map { (e.id, $0) } }, uniquingKeysWith: { first, _ in first })
        let positions = Dictionary(page.shelf.compactMap { e in e.stackPosition.map { (e.id, $0) } }, uniquingKeysWith: { first, _ in first })
        return Bookcase.libraryLayout(sections, stackOf: stackOf, names: names, stackOrder: positions, stackSeries: page.bookcase.stackSeries)
    }

    private func sections(_ page: PersonPage, shelf chosen: ShelfCollection?) -> [Bookcase.Section<FriendShelfEntry>] {
        guard let chosen else { return wholeBookcase(page) }
        let shown = page.shownShelf(kind: kind)
        let byId = Dictionary(uniqueKeysWithValues: shown.map { ($0.id, $0) })
        let entries = Bookcase.sort(chosen.entryIds.compactMap { byId[$0] }, by: sort)
        return entries.isEmpty ? [] : [Bookcase.Section(id: chosen.id.uuidString, title: chosen.name, entries: entries)]
    }

    /// The row along the bottom of someone else's header card. None when you aren't friends and
    /// they don't take requests.
    private func friendActions(_ page: PersonPage) -> [ProfileAction] {
        // What a tap asked for shows at once; the server's answer follows (see `FriendTaps`).
        guard let f = taps.shown(page.friendship, of: page.person.id) else {
            guard page.acceptsFriendRequests else { return [] }
            return [ProfileAction("Add friend", symbol: "person.badge.plus") {
                act(showing: .request(page.person.id)) { try await api.addFriend(page.person.id) }
            }]
        }
        // Unfriend is in the ••• menu, as on the website, and asks first.
        if f.status == "accepted" {
            var actions = [
                ProfileAction("Message", symbol: "bubble.left", opens: .friend(page.person.username)),
                ProfileAction("Duel", symbol: "flag.checkered", spoken: "Challenge to a duel") { challenging = true },
            ]
            if page.canSeeShelf {
                actions.append(ProfileAction(ReadingMatch.label, symbol: "star.leadinghalf.filled") { showsMatch = true })
            }
            return actions
        }
        var actions: [ProfileAction] = []
        if f.status == "pending" && f.incoming {
            actions.append(ProfileAction("Accept request", symbol: "checkmark") {
                act(showing: .accept(f.id)) { try await api.acceptFriend(friendshipId: f.id) }
            })
        }
        // A request still on its way has no friendship to cancel yet.
        actions.append(ProfileAction(f.incoming ? "Decline" : "Cancel request", symbol: "xmark", enabled: f.id != FriendTaps.unsent) {
            act(showing: .remove(f.id)) { try await api.removeFriendship(f.id) }
        })
        return actions
    }

    /// Changes when a book of yours changes status, finish date, shelf or stack (nil on anyone
    /// else's profile, which your library doesn't touch).
    private var ownLibraryMark: Int? {
        guard page?.isMe == true, preview == nil, let shelf else { return nil }
        return shelf.profileMark
    }

    private func load() async {
        if let preview {
            try? await Task.sleep(for: .milliseconds(400))
            page = preview
            if let previewSpace { space = previewSpace }
            spaceKnown = true
            loaded = true
            return
        }
        let name = currentUsername ?? username
        let firstLoad = !loaded
        // A profile seen before (your own is fetched ahead) shows at once; the fresh copy
        // replaces it when it comes.
        if page == nil, let kept = PersonPageCache.cached(name) {
            page = kept
            loaded = true
        }
        if !spaceKnown, let kept = PersonPageCache.cachedSpace(name) {
            space = kept
            spaceKnown = true
        }
        seedTheme()
        // The first load joins a fetch already under way (the photo button starts one); reloads
        // after a change (friend request, Settings) fetch afresh.
        if let fresh = await PersonPageCache.load(name, api: api, joinRunning: firstLoad) {
            page = fresh
        }
        seedTheme()
        loaded = true
        guard let id = page?.person.id else { return }
        async let fresh = api.profileSpace(userId: id)
        async let mine = api.editableProfile()
        await loadAchievements(id)
        // A failed or cancelled fetch (switching tabs mid-load cancels it) keeps the theme
        // already showing; resetting to an empty space flashed the default theme.
        if let fresh = try? await fresh {
            space = fresh
            spaceKnown = true
            PersonPageCache.keep(fresh, for: name)
        }
        if let mine = try? await mine { filterProfanity = mine.filterProfanity }
    }

    /// Before this page's theme has loaded (first visit since the app opened), its header,
    /// panels and accents would draw in the default theme. Your own page starts in the theme
    /// you saved on this phone; a friend's in your app's look until theirs arrives.
    private func seedTheme() {
        guard !spaceKnown, let page else { return }
        if page.isMe, let saved = AppThemeStore.shared.savedTheme {
            space.theme = saved
            // "Book cover" glows with your Top 8, which comes with the rest of the page.
            if saved.backdrop != .cover { spaceKnown = true }
        } else if let mine = AppThemeStore.shared.theme {
            space.theme = mine
        }
    }

    private func findGenres() async {
        guard let page, page.isMe, preview == nil, page.bookcase.arrangeBy == .genre,
              page.shelf.contains(where: { $0.bookcaseGenre == nil }) else { return }
        var found = false
        for _ in 0 ..< 20 {
            guard let result = try? await api.fillLibraryGenres(), !Task.isCancelled, result.checked > 0 else { break }
            found = true
            if result.remaining == 0 { break }
        }
        if found { await load() }
    }

    private func loadAchievements(_ userId: UUID) async {
        achievements = (try? await Perf.time("profile.achievements") { try await api.achievementBoard(userId: userId) }) ?? achievements
    }

    /// Runs a friend action. With `tap`, the buttons show it at once: a failure takes it
    /// straight back, and a success keeps it until the fresh page is in.
    private func act(showing tap: FriendTaps.Tap? = nil, _ work: @escaping () async throws -> Void) {
        let key = tap.map { tap in Motion.run { taps.begin(tap) } }
        Task {
            let ok = await performed($error, work)
            if !ok, let key { Motion.run { taps.end(key) } }
            await load()
            if ok, let key { Motion.run { taps.end(key) } }
        }
    }

    private func block() {
        guard let id = page?.person.id else { return }
        Task {
            await perform($error) { try await api.block(id) }
            // Their profile is now hidden from the reader too.
            if error == nil { dismiss() }
        }
    }
}

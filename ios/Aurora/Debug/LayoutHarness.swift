#if DEBUG
import Supabase
import SwiftUI

/// Debug-only screens for checking sheet layouts on the simulator without signing in.
/// Launch with `-layoutHarness <mode>`; it opens the account sheet and then the profile
/// by itself, so `xcrun simctl io booted screenshot` can capture the result.
///   current: the profile as its own sheet over the account sheet (PRs 80-82)
///   push:    the profile pushed inside the account sheet (the fix)
///   theme:   a sheet over a sheet, Night at launch, switched to Paper after 3s; each layer
///            logs its colour scheme ("[theme] ..."). Add -noSheetTheme for the old behaviour.
///   account: the photo button's sheet today: your profile at the root, gear menu top right
///   week:    Home's This week card at the Duo's card widths, with a week like Connor's
///            (one big day, two small ones, nothing today, behind on a yearly goal)
///   comic:   opens a comic and steps through it by itself (ComicHarness.swift)
///   audiobook: imports an audio file and shows the player, the bar above the tabs or the
///            chapter list (AudiobookHarness.swift)
///   bookcover: the reader's folded cover screen (book mode) with its Close; add
///            -bookCoverClosed for the "folded mid-read" version
///   sheetclose: a long settings-like sheet with `sheetClose("Done")`, scrolled down after 2s,
///            to check where its ✕ sits (top of the side column on a folded Duo, top bar elsewhere);
///            tapping Done closes it. bookcover shows "CLOSE tapped" / "READ HERE tapped".
///   welcome: "Set up your profile" as a new account sees it, with the "How did you hear about
///            Book Worms?" choices, keyboard put away (nothing is saved: the client points at
///            an .invalid host); add `-showcaseScript welcome-friend` to pick "A friend"
///   picture: "Profile picture" as someone with a ready-made picture and a bookplate sees it
///   profile: a profile with every showcase panel filled in (favorites, questions, featured
///            review and shelf), in an order its owner chose; add `-profileOrder usual` for
///            the order a page starts with
///   customize: Customize your page with fictional settings (the list of steps); add
///            `-customizeScrollTo favorites` (or status, bookplate, theme, shelf-look, top8,
///            questions, featured, arrange) to open that step, and `-showcaseAppTheme custom`
///            (or a preset) for your own theme on it
///   showcase-<screen>: the whole app with fictional data, for the website (ShowcaseHarness.swift)
enum LayoutHarness {
    static var mode: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-layoutHarness"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// `-customizeScroll 1200`: the step scrolled down that many points.
    static let customizeScroll: Double? = {
        let args = ProcessInfo.processInfo.arguments
        return args.firstIndex(of: "-customizeScroll").flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil }
    }()

    /// `-customizeThemeBook`: the Theme step scrolled down to its theme book.
    static let atThemeBook = ProcessInfo.processInfo.arguments.contains("-customizeThemeBook")

    static let api = AuroraAPI(client: SupabaseClient(supabaseURL: URL(string: "https://example.invalid")!, supabaseKey: "harness"))

    static let picture = ProfilePicture(drawing: .fox, tint: .teal)

    static let page = PersonPage(
        person: .init(id: UUID(), username: "connoraleks", displayName: "Connor Aleks", avatarUrl: nil,
                      bio: "Reading my way through Dungeon Crawler Carl.", favoriteGenres: ["Fantasy", "Sci-fi"]),
        isMe: true, canSeeShelf: true, acceptsFriendRequests: true, friendship: nil,
        sharedClubs: [], shelf: [], collections: [],
        goal: YearGoalProgress(year: 2026, unit: .books, target: 30, done: 12),
        summary: ReaderSummary(booksThisYear: 12, booksAllTime: 140, streak: 5, daysThisWeek: 4),
        portrait: portrait,
        bookplate: bookplate
    )

    /// The harness reader's bookplate: the bookworm on a forest seal.
    static let bookplate = Bookplate(frame: .seal, ink: .forest, motif: .worm, initials: "CA")

    /// A well-read night owl, the same numbers the tests read.
    static var portrait: ReaderPortrait {
        var p = ReaderPortrait()
        p.books = 133
        p.genres = [.init(slug: "fantasy", books: 48), .init(slug: "mystery", books: 21), .init(slug: "romance", books: 12)]
        p.genreBooks = 120
        p.formats = [.physical: 71, .ebook: 19, .audiobook: 39]
        p.length = .init(medianPages: 352, books: 118)
        p.series = .init(started: 14, continued: 9, completed: 4, books: 61)
        p.pace = .init(medianDays: 9, datedBooks: 80, lastYear: 27)
        p.hours = .init(morning: 12, afternoon: 20, evening: 60, night: 140, days: 190, weekendDays: 70)
        return p
    }

    private static func book(_ title: String, _ author: String) -> SpaceBook {
        SpaceBook(id: UUID(), title: title, authors: [author], coverUrl: nil)
    }

    static let shelfBooks = [
        book("Legends & Lattes", "Travis Baldree"), book("The House in the Cerulean Sea", "TJ Klune"),
        book("Howl's Moving Castle", "Diana Wynne Jones"), book("A Psalm for the Wild-Built", "Becky Chambers"),
        book("The Goblin Emperor", "Katherine Addison"), book("Emily Wilde's Encyclopaedia of Faeries", "Heather Fawcett"),
        book("The Very Secret Society of Irregular Witches", "Sangu Mandanna"), book("Bookshops & Bonedust", "Travis Baldree"),
    ]

    /// A page with every showcase panel filled in, favorites and answers leading.
    static var showcaseSpace: ProfileSpace {
        let usual = ProcessInfo.processInfo.arguments.contains("usual")
        return ProfileSpace(
            status: nil,
            theme: PageTheme(backdrop: .night, accent: .lilac, font: .serif),
            showsBooks: true,
            topBooks: Array(shelfBooks.prefix(4)),
            themeBook: nil,
            panels: usual
                ? PagePanels()
                : ProfileShowcaseRules.resolvePanels(order: ["favorites", "prompts", "review", "shelf", "top_books", "reading"], hidden: ["guestbook"]),
            favorites: Favorites(authors: ["Brandon Sanderson", "Ursula K. Le Guin", "Matt Dinniman"], series: ["The Stormlight Archive", "Dungeon Crawler Carl"]),
            prompts: [
                PromptAnswer(key: .comfortRead, answer: "The Hobbit, every winter, with tea."),
                PromptAnswer(key: .hotTake, answer: "Audiobooks count. They always counted."),
                PromptAnswer(key: .gift, answer: "Piranesi. Go in knowing nothing."),
            ],
            featuredReview: FeaturedReview(
                book: book("Piranesi", "Susanna Clarke"), rating: 10,
                review: "The Beauty of the House is immeasurable; its Kindness infinite. I read this in two sittings and then sat very still for a while. It is a puzzle box and a prayer at once, and the less you know going in, the better.",
                hasSpoilers: false
            ),
            featuredShelf: FeaturedShelf(id: UUID(), name: "Cozy winter", description: "For snow days and a blanket.", count: 14, books: shelfBooks)
        )
    }

    static var customizePreview: CustomizePageSheet.Preview {
        let args = ProcessInfo.processInfo.arguments
        var settings = MyPageSettings()
        if atThemeBook { settings.themeBook = shelfBooks.first }
        settings.showcaseReady = true
        settings.cardsReady = true
        settings.look = AppearancePrefs.deviceLook
        settings.theme = Showcase.appTheme ?? PageTheme(backdrop: .night, accent: .lilac, font: .serif)
        settings.panels = showcaseSpace.panels
        settings.favoriteAuthors = showcaseSpace.favorites.authors
        settings.favoriteSeries = showcaseSpace.favorites.series
        settings.favoriteGenres = ["Fantasy", "Science fiction"]
        settings.topBooks = Array(shelfBooks.prefix(3))
        settings.bookplateReady = true
        // "-noBookplate" shows the section before you've made one.
        settings.bookplate = args.contains("-noBookplate") ? nil : bookplate
        settings.displayName = page.person.displayName
        // Oak boards with four keepsakes out, and two more earned but put away.
        settings.shelfLookReady = true
        settings.shelfBackReady = true
        settings.shelfEdgeReady = true
        settings.shelfLook = ShelfLook(shelf: .oak, keepsakes: [.plant, .bookend_left, .bookends, .cat])
        settings.keepsakesEarned = [.bookend_left, .bookends, .plant, .mug, .cat, .tome]
        settings.prompts = Array(showcaseSpace.prompts.prefix(2))
        let review = ReviewChoice(id: UUID(), book: book("Piranesi", "Susanna Clarke"), rating: 10, review: showcaseSpace.featuredReview?.review ?? "")
        let shelf = ShelfChoice(id: UUID(), name: "Cozy winter", count: 14)
        settings.featuredReviewId = review.id
        settings.featuredShelfId = shelf.id
        return CustomizePageSheet.Preview(
            settings: settings, reviews: [review], shelves: [shelf, ShelfChoice(id: UUID(), name: "Book club picks", count: 9)],
            authorNames: ["N. K. Jemisin", "N. K. Jemisin", "Becky Chambers", "Travis Baldree"],
            seriesNames: ["The Broken Earth", "Wayfarers", "The Broken Earth"],
            scrollTo: args.firstIndex(of: "-customizeScrollTo").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        )
    }
}

struct LayoutHarnessView: View {
    let mode: String
    @State private var showsAccount = false
    @State private var tapped: String?

    var body: some View {
        if let screen = Showcase.screen(from: mode) {
            ShowcaseScreens(first: screen)
        } else if mode == "profile" {
            NavigationStack {
                PersonView(api: LayoutHarness.api, username: "connoraleks", preview: LayoutHarness.page, previewSpace: LayoutHarness.showcaseSpace)
            }
        } else if mode == "customize" {
            Color.black.ignoresSafeArea()
                .task {
                    Showcase.applyAppTheme()
                    try? await Task.sleep(for: .milliseconds(600))
                    showsAccount = true
                    if let points = LayoutHarness.customizeScroll {
                        // In steps: a form only knows its full height once its rows have been on screen.
                        let steps = Int((points / 500).rounded(.up))
                        await ShowcaseDriver.run([.wait(2.5)] + (0 ..< steps).flatMap { _ in [ShowcaseDriver.Step.scroll(points / Double(steps), 0.15), .wait(0.25)] })
                    }
                }
                .sheet(isPresented: $showsAccount) {
                    if LayoutHarness.atThemeBook {
                        CustomizePageSheet(api: LayoutHarness.api, preview: LayoutHarness.customizePreview, startStep: .theme, startsAtThemeBook: true)
                    } else {
                        CustomizePageSheet(api: LayoutHarness.api, preview: LayoutHarness.customizePreview)
                    }
                }
        } else if mode == "theme" {
            ThemeHarness()
        } else if mode == "week" {
            WeekHarness()
        } else if mode == "comic" {
            ComicHarnessView()
        } else if mode == "audiobook" {
            AudiobookHarnessView()
        } else if mode == "welcome" {
            WelcomeView(api: LayoutHarness.api, onDone: {}, sampleStarter: LayoutHarness.picture)
                .environment(AuthModel(client: LayoutHarness.api.client))
                // The invite card and Paste row read DeepLinks (RootView passes it in the app).
                .environment(DeepLinks())
                .task {
                    // Puts the keyboard away so the choices show, then plays any script
                    // (`-showcaseScript welcome-friend` picks "A friend").
                    try? await Task.sleep(for: .seconds(1.2))
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    guard let name = ShowcaseDriver.scriptName else { return }
                    ShowcaseDriver.enableAccessibility()
                    await ShowcaseDriver.run(ShowcaseDriver.steps(named: name))
                }
        } else if mode == "picture" {
            Color.black.ignoresSafeArea()
                .task {
                    try? await Task.sleep(for: .milliseconds(600))
                    showsAccount = true
                }
                .sheet(isPresented: $showsAccount) {
                    ProfilePictureSheet(api: LayoutHarness.api, name: "Connor Aleks",
                                        url: "https://example.invalid/avatars/me/\(LayoutHarness.picture.fileName(now: 1))",
                                        plate: LayoutHarness.bookplate) { _ in }
                        .followsAppTheme()
                }
        } else if mode == "bookcover" {
            BookCoverScreen(
                title: "The Name of the Wind", author: "Patrick Rothfuss", cover: nil,
                place: "Chapter 14 · page 212 of 662 · 32%", percent: 32,
                sittingText: ProcessInfo.processInfo.arguments.contains("-bookCoverClosed") ? "Saved · 18 pages in 25 min" : nil,
                onReadHere: { tapped = "READ HERE tapped" },
                onClose: { tapped = "CLOSE tapped" }
            )
            // What was tapped, on screen, so a screenshot shows the buttons work.
            .overlay(alignment: .center) {
                if let tapped {
                    Text(tapped).font(.largeTitle.bold()).padding().background(.red)
                }
            }
        } else if mode == "sheetclose" {
            Color.black.ignoresSafeArea()
                .task {
                    try? await Task.sleep(for: .milliseconds(600))
                    showsAccount = true
                }
                .sheet(isPresented: $showsAccount) { SheetCloseHarness() }
        } else {
            sheetHarness
        }
    }

    private var sheetHarness: some View {
        Color.black.ignoresSafeArea()
            .task {
                try? await Task.sleep(for: .milliseconds(600))
                showsAccount = true
            }
            .sheet(isPresented: $showsAccount) {
                if mode == "account" { HarnessProfileSheet() } else { HarnessAccountSheet(mode: mode) }
            }
    }
}

/// A settings-like sheet on `sheetClose`, scrolled to its foot after 2s.
private struct SheetCloseHarness: View {
    @State private var on = true

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    ForEach(0..<8) { section in
                        Section("Section \(section + 1)") {
                            Toggle("A setting", isOn: $on)
                            Text("Another row")
                            Text("And one more")
                        }
                        .id(section)
                    }
                }
                .task {
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation { proxy.scrollTo(7, anchor: .bottom) }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
        }
        // Closes the sheet: a screenshot after tapping the ✕ shows a black screen.
        .sheetClose("Done")
    }
}

/// The This week card at the Duo's card widths: folded (466 minus the 84pt status column
/// and margins), unfolded upright (669) and unfolded sideways (951 minus the column).
private struct WeekHarness: View {
    static let stats: ReadingStats? = {
        let json = """
        {"timeZone":"UTC","today":"2026-12-12","streaks":{"current":0,"longest":9,"atRisk":false},
         "thisWeek":{"pages":477,"seconds":0,"activeDays":3},
         "lastSevenDays":[
           {"date":"2026-12-06","pages":0,"seconds":0,"percent":0},
           {"date":"2026-12-07","pages":0,"seconds":0,"percent":0},
           {"date":"2026-12-08","pages":412,"seconds":0,"percent":40},
           {"date":"2026-12-09","pages":34,"seconds":0,"percent":3},
           {"date":"2026-12-10","pages":31,"seconds":0,"percent":3},
           {"date":"2026-12-11","pages":0,"seconds":0,"percent":0},
           {"date":"2026-12-12","pages":0,"seconds":0,"percent":0}],
         "year":{"year":2026,"pages":4000,"seconds":0,"activeDays":150,"booksFinished":6,"finishedPages":2000,
                 "finishedSeconds":0,"finishedByMonth":[1,0,1,0,1,0,1,0,1,0,1,0],"didNotFinish":0},
         "heatmap":[],"allTime":{"pages":9000,"seconds":0,"activeDays":300,"booksFinished":40},
         "hasActivity":true,
         "goal":{"target":30,"finished":6,"percent":20,"delta":-22,"status":"behind","perMonthNeeded":39.2,"daysLeft":19},
         "estimates":{},"dailyGoal":20,"weekDaysGoal":5}
        """
        return try? JSONDecoder().decode(ReadingStats.self, from: Data(json.utf8))
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let stats = Self.stats {
                    ForEach([("Folded", 350.0), ("Unfolded upright", 637.0), ("Unfolded sideways", 835.0)], id: \.0) { label, width in
                        Text("\(label) · \(Int(width))pt card").font(.caption).foregroundStyle(.secondary)
                        ThisWeekCard(stats: stats, showsLink: true).frame(width: width)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

/// Checks that open sheets follow a theme change (Connor, 2026-12-13: Settings stayed dark
/// after picking Paper).
private struct ThemeHarness: View {
    @State private var showsA = false
    @State private var showsB = false

    var body: some View {
        SchemeProbe(name: "root")
            .task {
                UserDefaults.standard.set("night", forKey: AppearancePrefs.themeKey)
                try? await Task.sleep(for: .milliseconds(600))
                showsA = true
                try? await Task.sleep(for: .milliseconds(900))
                showsB = true
                try? await Task.sleep(for: .seconds(3))
                print("[theme] switching to paper")
                UserDefaults.standard.set("paper", forKey: AppearancePrefs.themeKey)
            }
            .sheet(isPresented: $showsA) {
                NavigationStack { SchemeProbe(name: "sheet A (profile)") }
                    .followsAppTheme()
                    .sheet(isPresented: $showsB) {
                        NavigationStack { SchemeProbe(name: "sheet B (settings)") }
                            .followsAppTheme()
                    }
            }
    }
}

private struct SchemeProbe: View {
    let name: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        List {
            Text(name).font(.headline)
            Text("Scheme: \(scheme == .dark ? "dark" : "light")").foregroundStyle(Theme.ink)
        }
        .onAppear { print("[theme] \(name) appeared: \(scheme == .dark ? "dark" : "light")") }
        .onChange(of: scheme) { _, new in print("[theme] \(name) changed: \(new == .dark ? "dark" : "light")") }
    }
}

/// Mirrors the You tab (YouView): the profile is the root, account actions in a gear menu.
private struct HarnessProfileSheet: View {
    var body: some View {
        NavigationStack {
            PersonView(api: LayoutHarness.api, username: "connoraleks", preview: LayoutHarness.page, showsEditButton: false)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Done") {} }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("Settings", systemImage: "gearshape") {}
                            Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {}
                        } label: { Image(systemName: "gearshape").foregroundStyle(Theme.ink) }
                    }
                }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

private struct HarnessAccountSheet: View {
    let mode: String
    @State private var showsProfile = false
    @State private var detent: PresentationDetent = .medium

    var body: some View {
        NavigationStack {
            List {
                Button("Connor Aleks · View profile") { showsProfile = true }
                Text("Settings")
                Text("Sign out")
            }
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") {} } }
            .navigationDestination(isPresented: mode == "push" ? $showsProfile : .constant(false)) {
                PersonView(api: LayoutHarness.api, username: "connoraleks", preview: LayoutHarness.page)
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .onChange(of: showsProfile) { _, open in if open { detent = .large } }
        .task {
            try? await Task.sleep(for: .milliseconds(1200))
            showsProfile = true
        }
        .sheet(isPresented: mode == "current" ? $showsProfile : .constant(false)) {
            NavigationStack {
                PersonView(api: LayoutHarness.api, username: "connoraleks", preview: LayoutHarness.page)
            }
        }
    }
}
#endif

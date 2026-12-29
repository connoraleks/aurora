#if DEBUG
import Foundation
import Supabase
import SwiftUI

/// Debug-only: runs the real app, signed in as a fictional reader, against fixture data
/// served in-process, for the website's showcase screenshots and clips. Launch with
/// `-layoutHarness showcase-<screen>` (home, log, discussion, discussion-finished, club, stats, history, goals, profile, library, social, friends, messages, chat, chat-friend, you, search, author, reader, book, book-finished, book-new, book-want,
/// friend, league, lending, borrow, club-books, club-people, club-polls, club-goal, club-wishlists, club-library)
/// and `-showcaseScript <name>` to play a scripted interaction (ShowcaseDriver).
/// and optionally `-showcaseTheme paper` (Night is the default) and `-showcaseReader sepia`
/// (the reader's own settings, see `applyReaderOptions`).
///
/// It doubles as the timing harness: `-showcaseLatency 90,1000` makes every answer wait like
/// a network would (database ms, website ms), `-showcaseBooks 250` fills the Library, and the
/// `perf-log` / `perf-library` scripts write what happened when to showcase-requests.log.
///
/// Nothing leaves the simulator: `ShowcaseURLProtocol` answers every http(s) request the
/// app makes, the Supabase client points at an `.invalid` host, and the session is a fake
/// token kept in memory. Release builds don't contain any of this.
enum Showcase {
    static func screen(from mode: String) -> String? {
        mode.hasPrefix("showcase-") ? String(mode.dropFirst("showcase-".count)) : nil
    }

    static func argument(_ name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// `-showcaseLatency <database ms>,<website ms>`: how long each answer waits, standing in
    /// for the network when timing interactions (requests straight to the database are much
    /// quicker than the ones that go through the website). Off by default.
    static let latency: (database: Double, website: Double) = {
        let parts = (argument("-showcaseLatency") ?? "").split(separator: ",").compactMap { Double($0) }
        return (parts.first ?? 0, parts.count > 1 ? parts[1] : parts.first ?? 0)
    }()

    /// `-showcaseNext book,club,stats`: the screens that follow, one for each signal (ShowcaseScreens).
    static let next = (argument("-showcaseNext") ?? "").split(separator: ",").map(String.init)
    static let nextSignal = Notification.Name("com.connoraleks.aurora.showcase.next")
    /// Signals between apps arrive in a C callback, so it passes them on inside the app.
    static let listensForNext: Bool = {
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), nil,
            { _, _, _, _, _ in DispatchQueue.main.async { NotificationCenter.default.post(name: Showcase.nextSignal, object: nil) } },
            nextSignal.rawValue as CFString, nil, .deliverImmediately
        )
        return true
    }()

    static func delay(for request: URLRequest) -> TimeInterval {
        (request.url?.host == "showcase.invalid" ? latency.database : latency.website) / 1000
    }

    /// `-showcaseHome nostats,noclubs,noalmost,onebook,longtitle,invite,suggestions`: Home's edge cases, for layout
    /// checks. Each drops that part of the fixtures (onebook keeps one of the books you're
    /// reading); longtitle gives the current book a long title and a chapter line; invite shows
    /// the invite card; suggestions fills Library > Discover.
    static let homeState = Set((argument("-showcaseHome") ?? "").split { $0 == "," || $0 == "+" }.map(String.init))

    /// `-showcaseDay <days from today>` (`-3`, `-40`): the day `showcase-history` opens on. Today without it.
    static let historyDay = argument("-showcaseDay").flatMap { Int($0) }

    /// `-showcaseAvatar`: Sam has a profile photo (a made-up picture), for the You tab's photo.
    static let avatar = ProcessInfo.processInfo.arguments.contains("-showcaseAvatar")

    /// `-showcaseCovers`: every book has made-up cover art (ShowcaseFixtures.coverArt), so the
    /// backdrop has covers to glow with ("Full" vs "Calm" in Customize your page > Theme > Cover glow).
    static let covers = ProcessInfo.processInfo.arguments.contains("-showcaseCovers")
    /// `-showcaseThemeBook`: Sam and Leo have a theme book (Rivers' blue cover, not the book Sam is
    /// reading) and the theme in `-showcaseAppTheme`, to see which cover a "Book cover" page shows.
    static let themeBook = ProcessInfo.processInfo.arguments.contains("-showcaseThemeBook")
    /// `-showcaseSpines`: well-known books with real covers and their spine colors (spineSample in ShowcaseFixtures).
    static let spines = ProcessInfo.processInfo.arguments.contains("-showcaseSpines")

    /// `-showcaseListening`: as if another app were playing audio, for Home's "Listening to …?"
    /// card. Add `-home.listeningNudge.enabled NO` to see Home after "Don't show again".
    static let listening = ProcessInfo.processInfo.arguments.contains("-showcaseListening")

    /// `-showcaseShelf "oak|plant,bookends,cat"`: every bookcase (your Library and each profile)
    /// stands on those boards with those keepsakes out (ShelfLook.stored). Plain without it.
    static let shelfLook = argument("-showcaseShelf").map(ShelfLook.init(stored:))
    /// `-showcaseStacks`: every profile's bookcase shows each series as one stack.
    static let stacks = ProcessInfo.processInfo.arguments.contains("-showcaseStacks")
    /// `-showcaseKeepsake trophy`: that keepsake's sheet opens on its own once the bookcase
    /// shows it (KeepsakeSheet), for screenshots of the sheet.
    static let openKeepsake = argument("-showcaseKeepsake").flatMap(Keepsake.init(rawValue:))
    /// `-showcaseGoal pages` (or `hours`): the year's goal counts that instead of books, on
    /// Home, Goals and your profile.
    static let goalUnit = argument("-showcaseGoal").flatMap(GoalUnit.init(rawValue:)) ?? .books

    /// `-showcaseStranger`: nobody's library is shared with you, so their pages show what anyone
    /// may see (public_page).
    static let stranger = ProcessInfo.processInfo.arguments.contains("-showcaseStranger")
    /// `-showcasePictures <folder>`: share pictures come from `<kind>-<theme>-<shape>.png` there
    /// (drawn by the website beforehand, as in docs/reading-pictures); without it a share sheet has nothing to show.
    static let pictures = argument("-showcasePictures").map { URL(fileURLWithPath: $0, isDirectory: true) }

    /// `-showcaseCloud ask|on`: an ordinary folder stands in for iCloud (FolderWatch.startSample).
    /// `-showcaseServer on|away`: a pretend home server is connected (SampleHomeServer).
    /// `-showcaseDropbox on|none`: the same for Dropbox, or offered (SampleDropbox).
    /// `-showcaseLending on|sharing|allowed|borrowed|lentout|off`: what you lend and what the club
    /// does (SampleShares).
    /// `-showcaseSearch <words>`: what the Search tab searches for on `showcase-search`
    /// ("none" leaves the box empty, for the screen before typing).
    static let searchWords: String = {
        let words = argument("-showcaseSearch") ?? "ma"
        return words == "none" ? "" : words
    }()

    /// `-showcaseAuthor <name>`: whose page `showcase-author` opens.
    static let authorName = argument("-showcaseAuthor") ?? "Ines Calder"

    /// `-showcaseBooks <n>`: that many more finished books in the Library, to time a big shelf.
    static let extraBooks = Int(argument("-showcaseBooks") ?? "") ?? 0

    static var theme: String {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-showcaseTheme"), i + 1 < args.count else { return "night" }
        return args[i + 1]
    }

    /// `-showcaseReader sepia,slide,single`: the reader's page colour (paper, sepia, night;
    /// otherwise it follows the theme), a sliding turn, and one page even on a wide screen.
    /// `-showcaseAppTheme <preset id | custom>`: your theme across the app, for screenshots
    /// (custom = a teal backdrop and a gold accent in the rounded font, or the two hex colors in
    /// `-showcaseColors f5e6c8,f7d9e3`). With
    /// `-showcaseCards <match|plain|accent|custom>`, its cards (custom = AppTheme.defaultCustomCard).
    static func applyAppTheme() {
        // Without one, the app's own look: this phone may remember a theme from the last launch.
        let appTheme = Showcase.appTheme ?? PageTheme()
        var picks = MyPageSettings()
        picks.theme = appTheme
        if themeBook {
            picks.themeBook = ShowcaseFixtures.spaceBook(ShowcaseFixtures.rivers)
            picks.topBooks = [ShowcaseFixtures.rivers, ShowcaseFixtures.tide].map(ShowcaseFixtures.spaceBook)
        }
        AppThemeStore.shared.update(theme: appTheme, appWide: true, books: ProfileSpaceRules.backdropBooks(picks))
    }

    static var appTheme: PageTheme? {
        guard let name = argument("-showcaseAppTheme") else { return nil }
        let cards = argument("-showcaseCards").flatMap(PageCards.init(rawValue:)) ?? .match
        let cardColor = cards == .custom ? AppTheme.defaultCustomCard : nil
        if name == "custom" {
            let colors = (argument("-showcaseColors") ?? "4f787c,e8b86b").split(separator: ",").map { "#" + $0 }
            return PageTheme(backdrop: .custom, accent: .custom, font: .rounded, accentColor: colors.last, backdropColor: colors.first, cards: cards, cardColor: cardColor)
        }
        return AppTheme.presets.first { $0.id == name }.map { PageTheme(backdrop: $0.backdrop, accent: $0.accent, font: $0.font, cards: cards, cardColor: cardColor) }
    }

    static func applyReaderOptions() {
        let options = Set((argument("-showcaseReader") ?? "").split(separator: ",").map(String.init))
        var prefs = ReaderPreferences()
        prefs.appearance = options.compactMap { ReaderPreferences.Appearance(rawValue: $0) }.first ?? .system
        prefs.pageTurn = options.contains("slide") ? .slide : .curl
        prefs.spreads = !options.contains("single")
        prefs.save()
    }

    @MainActor
    static func makeClient() -> SupabaseClient {
        URLProtocol.registerClass(ShowcaseURLProtocol.self)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ShowcaseURLProtocol.self]
        return SupabaseClient(
            supabaseURL: URL(string: "https://showcase.invalid")!,
            supabaseKey: "showcase",
            options: SupabaseClientOptions(
                auth: .init(storage: MemoryAuthStorage(), emitLocalSessionAsInitialSession: true),
                global: .init(session: URLSession(configuration: config))
            )
        )
    }

    /// An unsigned token the client only reads the expiry from.
    static var accessToken: String {
        func b64(_ s: String) -> String {
            Data(s.utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }
        let exp = Int(Date().timeIntervalSince1970) + 7 * 86_400
        return b64(#"{"alg":"HS256","typ":"JWT"}"#) + "." +
            b64(#"{"sub":"\#(ShowcaseFixtures.me.uuidString.lowercased())","exp":\#(exp),"role":"authenticated"}"#) + ".showcase"
    }
}

private final class MemoryAuthStorage: AuthLocalStorage, @unchecked Sendable {
    private var values: [String: Data] = [:]
    private let lock = NSLock()
    func store(key: String, value: Data) throws { lock.withLock { values[key] = value } }
    func retrieve(key: String) throws -> Data? { lock.withLock { values[key] } }
    func remove(key: String) throws { _ = lock.withLock { values.removeValue(forKey: key) } }
}

/// The screen the app was launched on, then the ones in `-showcaseNext <screens, with commas>`: each
/// `showcase.next` signal from a UI test signs in afresh and opens the next, which is far quicker
/// than launching the app again for each (AuroraUITests/SampleScreens.swift).
struct ShowcaseScreens: View {
    let first: String
    @State private var visit = 0

    var body: some View {
        ShowcaseRoot(screen: visit == 0 ? first : Showcase.next[visit - 1])
            .id(visit)
            .onReceive(NotificationCenter.default.publisher(for: Showcase.nextSignal)) { _ in
                if visit < Showcase.next.count { visit += 1 }
            }
            .onAppear { _ = Showcase.listensForNext }
    }
}

/// Signs in with the fake session, then shows the app's real root and opens the screen.
struct ShowcaseRoot: View {
    let screen: String
    @State private var client = Showcase.makeClient()
    @State private var auth: AuthModel?
    @State private var library = LibraryStore()
    @State private var sessions = SessionLog()
    @State private var links = DeepLinks()
    @State private var logEntry: ShelfEntry?
    @State private var showsSheet = false
    @State private var listening: LocalBook?

    var body: some View {
        Group {
            if let auth {
                RootView(api: AuroraAPI(client: client))
                    .environment(auth)
                    .environment(library)
                    .environment(sessions)
                    .environment(links)
            } else {
                Theme.bg.ignoresSafeArea()
            }
        }
        // The log sheet on the audiobook, as Home's "Log progress" opens it.
        .sheet(item: $logEntry) { entry in
            LogProgressSheet(api: AuroraAPI(client: client), entry: entry, via: .other) {}
        }
        .sheet(item: $listening) { book in
            AudiobookPlayerView(book: book, api: AuroraAPI(client: client)).environment(library).environment(sessions)
        }
        // `-showcaseSheet <name>` (ShowcaseSheets).
        .sheet(isPresented: $showsSheet) {
            if let auth, let name = ShowcaseSheets.name { ShowcaseSheets.sheet(name, api: AuroraAPI(client: client)).environment(auth).environment(library).environment(sessions).environment(links) }
        }
        .task {
            // Timing marks from the app (Perf.mark) go to the log beside the requests.
            Perf.sink = { ShowcaseRouter.log("PERF \($0)") }
            CurlTiming.sink = { ShowcaseRouter.log("CURL \($0)") }
            Showcase.applyReaderOptions()
            if ShowcaseDriver.scriptName != nil { ShowcaseDriver.enableAccessibility() }
            let defaults = UserDefaults.standard
            defaults.set(Showcase.theme, forKey: AppearancePrefs.themeKey)
            defaults.set(true, forKey: "onboarded.\(ShowcaseFixtures.me.uuidString)")
            // `-pushAsk first|last`: the card that asks for notifications, the first or the last time.
            var ask = PushAsk.over
            if let which = Showcase.argument("-pushAsk") {
                ask = PushAsk()
                if which == "last" { ask.notNow(at: .distantPast) }
            }
            PushRegistration.shared.start(with: ask)
            // Make it yours has been had, so it doesn't open over the screen that was asked for.
            // `-makeItYoursDue`: it hasn't (the sample account always says so).
            let due = ProcessInfo.processInfo.arguments.contains("-makeItYoursDue")
            for account in [ShowcaseFixtures.me.uuidString, ShowcaseFixtures.me.uuidString.lowercased()] {
                defaults.set(due ? nil : "account", forKey: MakeItYoursOnce.noteKey(account))
            }
            defaults.set(true, forKey: "home.gettingStarted.dismissed")
            ShowcaseBook.install(in: library, entryId: ShowcaseFixtures.eLantern, bookId: ShowcaseFixtures.lantern, percent: 42)
            // `-showcaseFile none|loose|incoming|launch`: no file for the book, one not linked to
            // it, or none until it's opened from another app: a few seconds in, or as what
            // started the app.
            let file = ShowcaseBook.fileState
            if file != nil { ShowcaseBook.unlink(in: library, keeping: file == "loose") }
            if file == "launch", let url = try? ShowcaseBook.download() { IncomingFiles.shared.arrived(url) }
            _ = try? await client.auth.setSession(accessToken: Showcase.accessToken, refreshToken: "showcase")
            auth = AuthModel(client: client)
            try? await Task.sleep(for: .milliseconds(900))
            // As signing in does: a book opened from one of the places goes into this library.
            BookPlaces.shared.connect(library: library, reader: ShowcaseFixtures.me, api: AuroraAPI(client: client))
            if let cloud = Showcase.argument("-showcaseCloud") { FolderWatch.startSample(cloud, library: library) }
            Showcase.applyAppTheme()
            if let route = ShowcaseFixtures.route(for: screen) { links.pending = route }
            if screen == "log" {
                try? await Task.sleep(for: .milliseconds(600))
                // The ebook, so the sheet doesn't open on another company's audiobook app.
                logEntry = ShowcaseFixtures.shelfEntry(ShowcaseFixtures.eLantern)
            }
            if ShowcaseSheets.startsTimer, let entry = ShowcaseFixtures.shelfEntry(ShowcaseFixtures.eLantern) { await ReadingTimerStore.shared.start(entry) }
            // `-audioFile <path>`: that audiobook loaded and paused, so its bar shows above the tabs.
            // `-audioClub <percent>` makes it Sam's copy of The Lantern Keeper and opens the player
            // there, with what the club said.
            if let audio = try? AudiobookHarness.file() {
                let player = AudiobookPlayer.shared
                player.connect(library: library, sessions: sessions, api: AuroraAPI(client: client))
                switch try? await BookImporter.importBook(from: audio, into: library) {
                case .added(let book), .alreadyInLibrary(let book):
                    let percent = AudiobookHarness.argument("-audioClub").flatMap(Double.init)
                    if let percent {
                        let seconds = library.book(id: book.id)?.audio?.totalSeconds ?? 0
                        library.update(book.id) {
                            $0.auroraBookId = ShowcaseFixtures.lantern
                            $0.shelfEntryId = ShowcaseFixtures.eLantern
                            $0.percent = percent
                            $0.lastSyncedPercent = percent
                            $0.lastNotedShelfPercent = percent
                            $0.audio?.position = seconds * percent / 100
                        }
                    }
                    player.open(library.book(id: book.id) ?? book, play: false)
                    if percent != nil { listening = library.book(id: book.id) }
                case nil: AudiobookHarness.log("FAIL import: \(audio.path)")
                }
            }
            if ShowcaseSheets.name != nil {
                try? await Task.sleep(for: .milliseconds(600))
                showsSheet = true
            }
            if file == "incoming" {
                try? await Task.sleep(for: .seconds(3))
                if let url = try? ShowcaseBook.download() { IncomingFiles.shared.arrived(url) }
            }
            if let name = ShowcaseDriver.scriptName { await ShowcaseDriver.run(ShowcaseDriver.steps(named: name)) }
        }
    }
}

/// Answers every request from the fixtures: a small PostgREST (eq / neq / in / is filters,
/// order, limit, single-object reads), RPCs, the website's /api/v1 and Supabase auth.
final class ShowcaseURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        guard let scheme = request.url?.scheme else { return false }
        return scheme == "http" || scheme == "https"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private var stopped = false

    override func startLoading() {
        let delay = Showcase.delay(for: request)
        guard delay > 0 else { return deliver() }
        ShowcaseRouter.log("START \(request.httpMethod ?? "GET") \(request.url?.path ?? "")")
        // Answer later on this same thread's run loop, as URLProtocol expects, without
        // holding the thread: requests made together still wait together, as on a network.
        let runLoop = CFRunLoopGetCurrent()
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [weak self] in
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) { self?.deliver() }
            CFRunLoopWakeUp(runLoop)
        }
    }

    private func deliver() {
        guard !stopped else { return }
        let (status, body, headers) = ShowcaseRouter.respond(to: request)
        var allHeaders = ["Content-Type": "application/json"]
        allHeaders.merge(headers) { _, new in new }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: allHeaders)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() { stopped = true }
}

enum ShowcaseRouter {
    private static let lock = NSLock()
    private static var store = ShowcaseFixtures.tables()
    /// Pictures saved while it runs, by their public address's path.
    private static var pictures: [String: Data] = [:]

    static func picture(at url: URL) -> UIImage? {
        guard url.host == "showcase.invalid", url.path.hasPrefix("/storage/v1/object/") else { return nil }
        let file = String(url.path.dropFirst("/storage/v1/object/".count))
        return lock.withLock { pictures[file] }.flatMap(UIImage.init(data:))
    }

    private static let startedAt = ProcessInfo.processInfo.systemUptime

    /// Each line starts with the milliseconds since the first one, for timing.
    static func log(_ text: String) {
        let line = String(format: "%7.0f ", (ProcessInfo.processInfo.systemUptime - startedAt) * 1000) + text
        NSLog("[showcase] %@", line)
        let url = FileManager.default.temporaryDirectory.appending(path: "showcase-requests.log")
        let data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    static func respond(to request: URLRequest) -> (Int, Data, [String: String]) {
        guard let url = request.url else { return (400, Data(), [:]) }
        let method = request.httpMethod ?? "GET"
        let path = url.path
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let body = request.httpBody ?? request.httpBodyStream.map(readStream)
        let wantsObject = request.value(forHTTPHeaderField: "Accept")?.contains("vnd.pgrst.object") == true

        if path.hasPrefix("/showcase-covers/") {
            let id = url.deletingPathExtension().lastPathComponent
            guard let art = ShowcaseFixtures.coverArt[id] else { return (404, Data(), [:]) }
            return (200, art, ["Content-Type": "image/jpeg"])
        }
        if path.hasPrefix("/auth/v1/user") {
            return (200, json(ShowcaseFixtures.authUser()), [:])
        }
        if path.hasPrefix("/auth/v1/") {
            log("AUTH \(method) \(path)")
            return (200, json([String: Any]()), [:])
        }
        if Showcase.homeState.contains("nostats"), path == "/api/v1/stats" { return (500, json(["error": "showcase: no stats"]), [:]) }
        if path.hasPrefix("/rest/v1/rpc/") {
            let name = String(path.dropFirst("/rest/v1/rpc/".count))
            if Showcase.homeState.contains("noclubs"), name == "club_cards" { return (200, json([Any]()), [:]) }
            if Showcase.homeState.contains("noalmost"), name == "achievement_board" { return (200, json([Any]()), [:]) }
            let params = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            // A profile's bookcase: that reader's rows of the user_books table, as the table
            // read would give them, so the profile shows the same shelf as the Library.
            if name == "profile_shelf", let user = params["p_user"] as? String {
                let rows = query(table: "user_books", items: items + [URLQueryItem(name: "user_id", value: "eq.\(user)")])
                log("RPC \(name) -> \(rows.count)")
                return (200, json(rows), [:])
            }
            // Your tags by copy, from the book_tags rows (so a tag added on a book's page stays).
            if name == "my_book_tags" {
                var byEntry: [String: [String]] = [:]
                for row in lock.withLock({ store["book_tags"] ?? [] }) {
                    if let entry = row["user_book_id"] as? String, let tag = row["tag"] as? String { byEntry[entry.lowercased(), default: []].append(tag) }
                }
                log("RPC \(name) -> \(byEntry.count)")
                return (200, json(byEntry), [:])
            }
            // `-showcaseUnlockAfterCheer`: giving a cheer earns Cheerleader (the cheer-unlock script).
            if name == "sync_achievements", ProcessInfo.processInfo.arguments.contains("-showcaseUnlockAfterCheer") {
                let given = lock.withLock { !(store["cheers_given"] ?? []).isEmpty }
                log("RPC \(name) -> \(given ? "cheerleader" : "nothing new")")
                return (200, json(given ? [["key": "cheerleader", "level": 1, "backfilled": false]] : [[String: Any]]()), [:])
            }
            // The club's titles, following the switch on the club's row.
            if name == "club_superlatives" {
                let on = lock.withLock { (store["clubs"]?.first?["superlatives"] as? Bool) ?? false }
                log("RPC \(name) -> \(on ? "on" : "off")")
                return (200, json(ShowcaseFixtures.superlatives(on: on)), [:])
            }
            // Opening or adding a book from Search: the catalog keeps it, so its page finds it again.
            if name == "upsert_book", let title = params["p_title"] as? String {
                let id = lock.withLock { ShowcaseFixtures.upsertBook(title, authors: params["p_authors"] as? [String] ?? [], store: &store) }
                log("RPC \(name) -> \(id)")
                return (200, json(id), [:])
            }
            // The reading timer: started, paused and resumed for real, so its bar stays up.
            if name.hasSuffix("_reading_timer") {
                lock.withLock { ShowcaseFixtures.timer(name, params: params, store: &store) }
                log("RPC \(name) ok")
                return (200, Data("null".utf8), [:])
            }
            if name == "stack_books" {
                let stack = lock.withLock { ShowcaseFixtures.stackBooks(params, store: &store) }
                log("RPC \(name) -> \(stack)")
                return (200, json(stack), [:])
            }
            // Your own order, kept as you drag.
            if lock.withLock({ ShowcaseFixtures.reorder(name, params: params, store: &store) }) {
                log("RPC \(name) ok")
                return (200, Data("null".utf8), [:])
            }
            // Nothing is locked once Sam's spoiler shield is off.
            if name == "discussion_summary", lock.withLock({ (store["user_books"] ?? []).contains { $0["spoiler_shield"] as? Bool == false } }) {
                log("RPC \(name) -> all of it")
                return (200, json([["visible_count": 9, "locked_count": 0, "viewer_percent": 100, "next_locked_percent": NSNull()]]), [:])
            }
            // Undo after a book moved.
            if name == "shelf_undo_point" || name == "undo_shelf_move" {
                let point = lock.withLock { ShowcaseFixtures.shelfUndo(name, params: params, store: &store) }
                log("RPC \(name) ok")
                return (200, point.map { json($0) } ?? Data("null".utf8), [:])
            }
            // Several books moved at once, and that taken back.
            if name == "move_books" {
                let moves = lock.withLock { ShowcaseFixtures.moveBooks(params, store: &store) }
                log("RPC \(name) -> \(moves.count)")
                return (200, json(moves), [:])
            }
            if name == "undo_move_books" {
                lock.withLock { ShowcaseFixtures.undoMoves(params, store: &store) }
                log("RPC \(name) ok")
                return (200, Data("null".utf8), [:])
            }
            // Answers that can be taken back: a club invite and a friend asking for a book.
            if let value = lock.withLock({ ShowcaseFixtures.answer(name, params: params, store: &store) }) {
                log("RPC \(name) ok")
                return (200, value is NSNull ? Data("null".utf8) : json(value), [:])
            }
            // Your lending shelf, kept as you change it.
            if name == "my_lending" || name == "set_lending" {
                let rows = lock.withLock { ShowcaseFixtures.lending(name, params: params, store: &store) }
                log("RPC \(name) -> \(rows.count)")
                return (200, json(rows), [:])
            }
            // Comments and emoji on the book's own words, kept as they're left.
            if let value = lock.withLock({ ShowcasePassages.rpc(name, params: params, store: &store) }) {
                log("RPC \(name) ok")
                return (200, value is NSNull ? Data("null".utf8) : json(value), [:])
            }
            // Books the club lends (SampleShares).
            if let value = SampleShares.rpc(name, params: params) {
                log("RPC \(name) ok")
                return (200, value is NSNull ? Data("null".utf8) : json(value), [:])
            }
            if let value = ShowcaseChats.rpc(name, params: params) ?? ShowcaseFixtures.rpc(name, params: params) {
                log("RPC \(name) ok")
                return (200, json(value), [:])
            }
            log("RPC \(name) MISSING params=\(params)")
            return (200, Data("null".utf8), [:])
        }
        if path.hasPrefix("/rest/v1/") {
            let table = String(path.dropFirst("/rest/v1/".count))
            let select = items.first { $0.name == "select" }?.value ?? ""
            if method != "GET" && method != "HEAD" {
                return write(table: table, method: method, items: items, body: body, wantsObject: wantsObject)
            }
            var rows = query(table: table, items: items)
            if table == "book_rounds", select.contains("ballots:") { rows = lock.withLock { rows.map { ShowcaseFixtures.withMyPart($0, store: store) } } }
            if table == "book_rounds", select.contains("round_nominations(id)") { rows = lock.withLock { rows.map { ShowcaseFixtures.withNominations($0, store: store) } } }
            if table == "comments" { rows = lock.withLock { ShowcasePassages.readable(rows, store: store) } }
            if Showcase.homeState.contains("noclubs"), table == "club_memberships" { rows = [] }
            if Showcase.homeState.contains("onebook"), table == "user_books" {
                var keptReading = false
                rows = rows.filter { row in
                    guard (row["status"] as? String) == "reading" else { return true }
                    defer { keptReading = true }
                    return !keptReading
                }
            }
            if method == "HEAD", let count = ShowcaseFixtures.headCount(table: table, items: items) {
                return (200, Data(), ["Content-Range": "*/\(count)"])
            }
            log("GET \(table) -> \(rows.count) select=\(select) filters=\(filters(items))")
            // The count is of every row that matches, not only the ones `limit` let through.
            let unlimited = items.filter { $0.name != "limit" }
            let total = unlimited.count == items.count ? rows.count : max(rows.count, query(table: table, items: unlimited).count)
            let headers = ["Content-Range": rows.isEmpty ? "*/\(total)" : "0-\(rows.count - 1)/\(total)"]
            if wantsObject {
                guard let first = rows.first else { return (406, json(["message": "no rows", "code": "PGRST116"]), headers) }
                return (200, json(first), headers)
            }
            return (200, json(rows), headers)
        }
        // Your picture: kept while the app runs, and given back at the address it was saved under.
        if path.hasPrefix("/storage/v1/object/") {
            let file = String(path.dropFirst("/storage/v1/object/".count))
            log("STORAGE \(method) \(file)")
            if method == "GET" {
                guard let png = lock.withLock({ pictures[file] }) else { return (404, Data(), [:]) }
                return (200, png, ["Content-Type": "image/png"])
            }
            if file.hasPrefix("list/") || method == "DELETE" { return (200, json([Any]()), [:]) }
            // The image is one part of a form: it starts at the PNG's own first bytes.
            if let start = body?.range(of: Data([0x89, 0x50, 0x4E, 0x47])), let body {
                lock.withLock { pictures["public/" + file] = body.suffix(from: start.lowerBound) }
            }
            return (200, json(["Key": file, "Id": UUID().uuidString.lowercased()]), [:])
        }
        // The button only: a card needs Apple's signature, so tapping it says it couldn't be made.
        if path == "/api/v1/wallet-card", method == "HEAD" { return (204, Data(), [:]) }
        if path == "/api/v1/share-card", let folder = Showcase.pictures,
           let asked = body.flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) {
            let name = ["kind", "theme", "shape"].compactMap { asked[$0] as? String }
            // The bookmark has one shape, so its files don't name it.
            let files = [name, name.dropLast()].map { folder.appending(path: $0.joined(separator: "-") + ".png") }
            guard let png = files.lazy.compactMap({ try? Data(contentsOf: $0) }).first else { return (404, json(["message": "No \(name.joined(separator: "-")).png"]), [:]) }
            return (200, png, ["Content-Type": "image/png"])
        }
        if let value = ShowcaseFixtures.web(path: path, items: items, method: method) {
            log("WEB \(method) \(path) ok")
            return (200, json(value), [:])
        }
        log("UNHANDLED \(method) \(url.absoluteString)")
        return (404, json(["error": "not in the showcase fixtures"]), [:])
    }

    private static func filters(_ items: [URLQueryItem]) -> String {
        items.filter { !["select", "order", "limit", "offset"].contains($0.name) }.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
    }

    static func query(table: String, items: [URLQueryItem]) -> [[String: Any]] {
        var rows = lock.withLock { store[table] ?? [] }
        for item in items {
            guard let value = item.value, !["select", "order", "limit", "offset", "or", "and"].contains(item.name), !item.name.contains(".") else { continue }
            rows = rows.filter { row in
                guard let field = row[item.name] else { return true }
                return matches(field, value)
            }
        }
        // `or=(username.ilike."an%",display_name.ilike."%an%")`, the people search.
        if let or = items.first(where: { $0.name == "or" })?.value, or.contains(".ilike.") {
            let clauses = or.trimmingCharacters(in: CharacterSet(charactersIn: "()")).split(separator: ",").compactMap { clause -> (String, String)? in
                let parts = clause.components(separatedBy: ".ilike.")
                guard parts.count == 2 else { return nil }
                return (parts[0], parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")))
            }
            rows = rows.filter { row in clauses.contains { key, pattern in ilike(string(row[key]), pattern) } }
        }
        if let order = items.first(where: { $0.name == "order" })?.value {
            let parts = order.split(separator: ",").first.map { $0.split(separator: ".").map(String.init) } ?? []
            if let key = parts.first, !key.contains("(") {
                let descending = parts.contains("desc")
                rows.sort { a, b in
                    let x = string(a[key]), y = string(b[key])
                    return descending ? x > y : x < y
                }
            }
        }
        if let limit = items.first(where: { $0.name == "limit" })?.value.flatMap(Int.init) { rows = Array(rows.prefix(limit)) }
        return rows
    }

    /// PostgREST `ilike`: `%` is any run of characters, `_` any one character, case ignored.
    private static func ilike(_ value: String, _ pattern: String) -> Bool {
        let regex = "^" + NSRegularExpression.escapedPattern(for: pattern)
            .replacingOccurrences(of: "%", with: ".*")
            .replacingOccurrences(of: "_", with: ".") + "$"
        return value.range(of: regex, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func matches(_ field: Any, _ filter: String) -> Bool {
        var f = filter
        var negate = false
        if f.hasPrefix("not.") { negate = true; f.removeFirst(4) }
        let result: Bool
        if f.hasPrefix("eq.") {
            result = string(field).lowercased() == String(f.dropFirst(3)).lowercased()
        } else if f.hasPrefix("neq.") {
            result = string(field).lowercased() != String(f.dropFirst(4)).lowercased()
        } else if f.hasPrefix("in.(") {
            let list = f.dropFirst(4).dropLast().split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")).lowercased() }
            result = list.contains(string(field).lowercased())
        } else if f == "is.null" {
            result = field is NSNull
        } else {
            result = true
        }
        return negate ? !result : result
    }

    private static func string(_ value: Any?) -> String {
        switch value {
        case let s as String: s
        case let n as NSNumber: n.stringValue
        case let u as UUID: u.uuidString
        default: ""
        }
    }

    /// Inserts and updates change the fixtures, so a logged page shows up when the screen reloads.
    private static func write(table: String, method: String, items: [URLQueryItem], body: Data?, wantsObject: Bool) -> (Int, Data, [String: String]) {
        let object = body.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        log("WRITE \(method) \(table) \(filters(items)) body=\(body.flatMap { String(data: $0, encoding: .utf8) } ?? "")")
        let result: [[String: Any]] = lock.withLock {
            ShowcaseFixtures.apply(method: method, table: table, filters: items, body: object, store: &store)
        }
        if wantsObject { return (result.isEmpty ? 201 : 200, json(result.first ?? [:]), [:]) }
        return (201, json(result), [:])
    }

    private static func readStream(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }

    static func json(_ value: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])) ?? Data("null".utf8)
    }
}
#endif

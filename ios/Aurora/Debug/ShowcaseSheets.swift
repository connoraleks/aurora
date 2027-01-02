#if DEBUG
import ReaderKit
import SwiftUI

/// Debug-only: `-showcaseSheet <name>` opens one of the app's sheets over the showcase screen, and
/// `-showcaseTimer` starts the reading timer, so their colors can be looked at without tapping.
enum ShowcaseSheets {
    static let name: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-showcaseSheet"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }()

    static let startsTimer = ProcessInfo.processInfo.arguments.contains("-showcaseTimer")

    /// Two saved words to list, once.
    @MainActor
    private static func saveWords() {
        let store = AnnotationStore.open(bookKey: "showcase-words")
        guard store.words.isEmpty else { return }
        let words = [("paraffin", "At the top the lamp room smelled of brass polish and paraffin."), ("rounded", "Wren held her breath until it rounded the point.")]
        for (i, word) in words.enumerated() {
            store.add(Annotation(
                id: UUID(), kind: .word, position: Position(index: 0, offset: i * 100), length: word.0.count, colour: nil,
                excerpt: word.0, note: nil, chapterTitle: "The Light at Gull Point", createdAt: Date(), updatedAt: Date(),
                context: word.1, bookTitle: ShowcaseFixtures.lanternTitle
            ))
        }
    }

    /// 1.3's What's new.
    private static var personalizationUpdate: WhatsNewUpdate {
        let first = WhatsNewItem(
            title: "The personalization update",
            how: "Every color choice is in one place now, and there are more shelves, keepsakes, app icons and widgets to choose from.",
            icon: "sparkles", action: .init(label: "Make it yours", to: "make-it-yours"), headline: true
        )
        let rest = WhatsNewItem(title: "Message your friends", how: "Social has a third tab, Messages. Pick a friend and write.", icon: "people",
                                action: .init(label: "Open Messages", to: "messages"))
        return WhatsNewUpdate([WhatsNewRelease(id: "2026-12-25c", liveAt: .now, items: [first, rest])])!
    }

    @MainActor @ViewBuilder
    private static func place(_ kind: PlaceKind) -> some View {
        if let place = BookPlaces.shared.all.first(where: { $0.key.kind == kind }) {
            NavigationStack { PlaceView(key: place.key).sheetCloseToolbarItem() }.sheetClose("Done")
        } else {
            Text("No \(kind.rawValue) connected")
        }
    }

    @MainActor
    private static func sharedScreenshot(_ name: String) -> some View {
        func place(_ percent: Double, _ chapter: String) -> AudibleLog.Place {
            .init(percent: percent, positionSeconds: nil, totalSeconds: nil, chapter: chapter, byChapter: false)
        }
        func cover(_ id: UUID) -> UIImage? { ShowcaseFixtures.coverArt[ShowcaseFixtures.s(id)].flatMap(UIImage.init(data:)) }
        let lantern = ShowcaseFixtures.lanternTitle
        let books: [(UUID, Double)] = [(ShowcaseFixtures.lantern, 15.7), (ShowcaseFixtures.rivers, 31.2), (ShowcaseFixtures.pines, 48)]
        let screen: AudibleShareView.Screen = switch name {
        case "share-which":
            .which(books.map { id, percent in
                .init(choice: .init(id: id, place: place(percent, "Chapter 2")), title: ShowcaseFixtures.books.first { $0.0 == id }!.1, cover: cover(id))
            })
        case "share-earlier": .earlier(title: lantern, place: place(15.7, "Chapter 2"), percent: 33.4)
        default: .result(AudibleShare.saved(place(15.7, "Chapter 2"), title: lantern, entryId: UUID(), waiting: false), canUndo: true)
        }
        return AudibleShareView(screen: screen, cover: cover(ShowcaseFixtures.lantern)) { _ in }
    }

    @MainActor @ViewBuilder
    static func sheet(_ name: String, api: AuroraAPI) -> some View {
        let entry = ShowcaseFixtures.shelfEntry(ShowcaseFixtures.eLantern)!
        let title = entry.book.title
        switch name {
        // Book Worms in the Share sheet, after an Audible screenshot (AudibleShareView).
        case "share-saved", "share-which", "share-earlier": sharedScreenshot(name)
        case "finish": FinishDateSheet(api: api, entry: entry) {}
        case "already": AlreadyReadSheet(api: api, bookId: entry.bookId, title: title) {}
        case "review": ReviewSheet(api: api, entry: entry) {}
        // Every mood it takes is picked, so the rest are off.
        case "review-moods":
            ReviewSheet(api: api, entry: ShowcaseFixtures.shelfEntry(ShowcaseFixtures.eLantern, moods: Array(Review.moods.prefix(Review.maxMoods)))!) {}
        case "details":
            BookDetailsSheet(api: api, entry: entry, comic: nil, canSetComicKind: true, deviceCover: nil) { EmptyView() } onSaved: { _ in }
        case "quote": QuoteEditorSheet(api: api, draft: .new(bookId: entry.bookId, title: title, startPercent: 42, totalPages: 320))
        case "note": MarkNoteSheet(excerpt: "The light went out at the stroke of nine.", colour: .yellow, note: nil) { _ in }
        case "shelf": ShelfNameSheet(title: "New shelf", showsDescription: true, existing: []) { _, _ in }
        case "arrange": ArrangeHomeSheet(api: api, current: .usual) { _ in }
        case "clubgoal": ClubGoalEditor(api: api, clubId: UUID(), year: 2026, members: 5, current: nil) {}
        case "taste": TastePickerView(api: api, initial: ReaderTaste()) { _ in }
        case "audible": AudibleSearchSheet(api: api, bookId: entry.bookId, initialQuery: title) {}
        case "chapters": ChapterListEditor(api: api, bookId: entry.bookId, lists: Chapters.Lists(), totalPages: 320) {}
        case "wrap": MonthWrapSheet(api: api)
        case "bookmark": ShareCardSheet(api: api, request: ShareCard.Request(.reading(.bookmark)))
        case "stack": ShareCardSheet(api: api, request: ShareCard.Request(.reading(.stack)))
        case "topshelf": ShareCardSheet(api: api, request: ShareCard.Request(.reading(.topShelf)))
        case "yearcolor": ShareCardSheet(api: api, request: ShareCard.Request(.yearColor(2026)))
        case "clubfinish": ShareCardSheet(api: api, request: ShareCard.Request(.clubFinish(clubBookId: UUID(), bookId: entry.bookId, clubName: "The Night Owls")))
        case "pick": WithShelf(api: api) { PickVoteSheet(api: api) { _ in } }
        case "librarycard": LibraryCardSheet(api: api, username: "wren")
        case "readingmatch": ReadingMatchSheet(api: api, friendId: UUID())
        case "checkoutcard": LibraryCardSheet(api: api, username: "wren", side: .back)
        case "goal": GoalEditor(api: api, years: [GoalYear(year: 2026)]) {}
        case "goals": GoalEditor(api: api, years: [GoalYear(year: 2026, goal: YearGoalChoice(unit: .books, target: 30)), GoalYear(year: 2027, startsLater: true)]) {}
        case "finishby":
            FinishBySheet(
                api: api, entry: entry,
                goal: FinishGoal(userBookId: entry.id, bookId: entry.bookId, finishBy: ShowcaseFixtures.day(17), remind: true, club: nil),
                today: ShowcaseFixtures.day(0), average: DailyAverage(pages: 21, minutes: 25)
            ) {}
        case "shelfgoal": WithShelf(api: api) { ShelfGoalSheet(api: api, goal: nil, today: ShowcaseFixtures.day(0)) {} }
        case "pacegoal":
            PaceGoalSheet(
                api: api, goal: PaceGoal(unit: .pages, from: 18, target: 22, endsOn: ShowcaseFixtures.day(38)),
                fresh: false, start: 18, unit: .pages, today: ShowcaseFixtures.day(0)
            ) {}
        case "delete": DeleteAccountSheet(api: api, username: "wren")
        case "picker": LibraryBookPicker(books: LayoutHarness.shelfBooks, exclude: [], title: "Pick a book") { _ in }
        case "report": ReportSheet(api: api, subject: .user, subjectId: UUID(), title: "Report Ana")
        case "log": LogProgressSheet(api: api, entry: entry, via: .other) {}
        case "search": BookSearchSheet(api: api, purpose: .shelf) {}
        case "poll": NewPollSheet(api: api, clubId: UUID()) {}
        case "password": SetPasswordView()
        case "friends": FindFriendsSheet(api: api)
        case "gift":
            GiveBookSheet(api: api, gift: .init(bookId: entry.bookId, title: title, author: entry.book.authors.first,
                                                coverURL: entry.coverUrl.flatMap(URL.init(string:)), friend: GiftFriend(username: "priya", firstName: "Priya")))
        case "favorites": FavoriteBookSheet(api: api, library: LayoutHarness.shelfBooks, books: .constant(Array(LayoutHarness.shelfBooks.prefix(3))))
        case "makeityours":
            // `-makeItYoursStep bookcase` starts on that step.
            WithShelf(api: api) {
                MakeItYoursView(api: api, model: MakeItYoursModel(load: { LayoutHarness.customizePreview.settings }, send: { _, _ in }),
                                step: UserDefaults.standard.string(forKey: "makeItYoursStep").flatMap(MakeItYoursStep.init(rawValue:)) ?? .genres)
            }
        case "widgets": NavigationStack { WidgetsPage() }
        case "whatsnew": WhatsNewSheet(update: Self.personalizationUpdate) { _ in }
        case "words":
            let _ = saveWords()
            NavigationStack { SavedWordsView() }
        // Where your books live, the pages of a home server and of Dropbox (with `-showcaseServer on
        // -showcaseDropbox on`), and connecting each.
        case "places": PlacesSheet()
        case "place-server": place(.homeServer)
        case "place-dropbox": place(.dropbox)
        case "connect-server": HomeServerSheet()
        case "connect-dropbox": DropboxSheet()
        case "share-book": ShareBookSheet(model: ClubLibraryModel(api: api, clubId: ShowcaseFixtures.club))
        default: Text("No sheet named \(name)")
        }
    }
}

/// The Library model that MainTabView gives every screen: these sheets open outside the tabs, so
/// one that reads it needs its own.
private struct WithShelf<Content: View>: View {
    @State private var shelf: ShelfModel
    private let content: Content

    init(api: AuroraAPI, @ViewBuilder content: () -> Content) {
        _shelf = State(initialValue: ShelfModel(api: api))
        self.content = content()
    }

    var body: some View {
        content.environment(shelf).task { await shelf.load(force: true) }
    }
}
#endif

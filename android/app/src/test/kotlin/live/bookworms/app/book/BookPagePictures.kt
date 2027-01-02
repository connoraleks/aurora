package live.bookworms.app.book

import androidx.compose.runtime.remember
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.waitUntilAtLeastOneExists
import androidx.compose.ui.test.waitUntilExactlyOneExists
import live.bookworms.app.data.AudibleEdition
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.BookQuotes
import live.bookworms.app.data.BookRatings
import live.bookworms.app.data.BookRow
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.ClubCard
import live.bookworms.app.data.ClubRead
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.LogEvent
import live.bookworms.app.data.ME
import live.bookworms.app.data.Meeting
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.Reply
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.data.RunningTimer
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.data.Session
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.BookKey
import live.bookworms.app.shell.ChaptersKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.rules.AudioChapter
import live.bookworms.rules.BookPerson
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Comics
import live.bookworms.rules.FinishEstimate
import live.bookworms.rules.FinishTime
import live.bookworms.rules.FriendBook
import live.bookworms.rules.GetACopy
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.Person
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.TextChapter
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class BookPagePictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        details = BookDetails(
            description = "Mara keeps the last lantern on a coast the ships have forgotten. When a boat comes in without a crew and with every lamp aboard still lit, she has until the winter tide to learn who sent it, and what they want her light for.",
            descriptionSource = "open_library", descriptionUrl = "https://openlibrary.org/works/OL1W",
            genres = listOf("fantasy" to "Fantasy", "mystery" to "Mystery", "literary" to "Literary fiction").map { (slug, label) -> BookDetails.Genre(slug, label) },
            publishedYear = 2020, pageCount = 272,
        )
        ratings = BookRatings(BookRatings.BookWorms(6, 4.5, 8, listOf("reflective", "dark"), "fast"), BookRatings.OpenLibrary(4.1, 12_431, 900, "https://openlibrary.org/works/OL1W"))
        stats = ReadingStats("2026-12-29", mapOf("c1" to FinishEstimate("160 pages left", 20.0, 3, "2027-01-01")))
    }

    private fun have(status: String, percent: Double, title: String = "The Lantern Keeper", change: (ShelfRow) -> ShelfRow = { it }) {
        val copy = change(row(title, status, percent, "Mara Ellison", id = "c1"))
        service.books = listOf(copy)
        service.book = BookRow("book-c1", copy.book.title, authors = copy.book.authors, seriesName = "Lights of the Coast", seriesPosition = 2.0, seriesSlug = "lights-of-the-coast")
    }

    private fun draw(name: String, shown: String, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText(shown), then = then) {
        val copies = remember { copiesHere() }
        val places = remember {
            Places().apply {
                select(Tab.Library)
                open(BookKey("book-c1"))
            }
        }
        MainScreen(service, copies, Account(ME, "sam@example.com"), places) {}
    }

    private fun log(vararg entries: Pair<Double, Int?>) {
        service.log = entries.mapIndexed { i, (percent, page) -> LogEvent(9L - i, "physical", percent, page = page, createdAt = "2026-12-${28 - i}T18:00:00Z") }
    }

    @Test fun reading() {
        have("reading", 41.8) { it.copy(startedOn = "2026-12-20") }
        log(41.8 to 112, 30.0 to 82)
        draw("book-reading", "About this book")
    }

    @Test fun `while it's timed`() {
        have("reading", 41.8) { it.copy(startedOn = "2026-12-20") }
        log(41.8 to 112, 30.0 to 82)
        service.timer = RunningTimer("c1", "book-c1", "The Lantern Keeper", "Mara Ellison", "2026-12-29T10:00:00Z", "2026-12-29T10:24:07Z", 0)
        draw("book-timed", "About this book")
    }

    @Test fun `the rest of the page, with what readers say open`() {
        have("finished", 100.0) { it.copy(startedOn = "2026-12-03", finishedOn = "2026-12-13") }
        service.private = setOf("c1")
        log(100.0 to null, 30.0 to 82)
        draw("book-more", "About this book") {
            onNode(hasContentDescription("What readers say", substring = true)).performSemanticsAction(SemanticsActions.OnClick) // It may be under the tabs.
            waitForIdle()
            onNode(isToggleable() and hasText("Spoiler shield")).performScrollTo()
        }
    }

    @Test fun `with your tags, open to change them`() {
        have("reading", 41.8) { it.copy(startedOn = "2026-12-20") }
        service.tags = mapOf("c1" to listOf("borrowed from Mom", "comfort read", "beach"), "c2" to listOf("book club", "beach"), "c3" to listOf("signed", "to reread one winter day"))
        draw("book-tags", "About this book") {
            onNode(hasText("Tags")).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
            waitForIdle()
            onNode(hasText("Add tag")).performScrollTo()
        }
    }

    @Test fun `a comic issue on your list, with a long name`() {
        have("want_to_read", 0.0, "The Unlikely Captain Meridian and the Clockwork Parliament of Birds #12") { it.copy(book = it.book.copy(comicKind = Comics.ISSUE)) }
        service.details = BookDetails(publishedYear = 2013)
        service.ratings = BookRatings()
        draw("book-issue", "No description for this one yet.")
    }

    @Test fun `without a connection`() {
        have("reading", 41.8)
        service.before = { if (it != "library") throw BackendError(null, "", "") }
        draw("book-offline", "Couldn't load the rest of this book.")
    }

    @Test fun `an issue, and the run it's from`() {
        have("reading", 0.0, "Tidebreakers (2019) #12") { it.copy(book = it.book.copy(comicKind = Comics.ISSUE)) }
        service.book = service.book!!.copy(comicKind = Comics.ISSUE, metronSeriesId = "33", seriesName = "Tidebreakers (2019)", seriesPosition = 12.0)
        draw("book-run", "Catch up on the run") {
            // "On a date" stays off: its day is the phone's own, so it would be another picture every day.
            onNode(hasText("More")).performScrollTo()
        }
    }

    @Test fun `where to get one you want`() {
        have("want_to_read", 0.0)
        val link = { id: String, name: String, mark: String, detail: String, tag: String, tone: String -> GetACopy.Link(id, name, mark, detail, "https://$id.example/", tag, tone) }
        service.copies = GetACopy(
            GetACopy.Note("good", "Free to read.", "This book is in the public domain in the US.", purchase = false),
            listOf(
                GetACopy.Group("free", "Free", purchase = false, links = listOf(link("a", "Standard Ebooks", "SE", "Ebook · nicer edition", "Free", "good"), link("b", "LibriVox", "LV", "Audiobook · read by volunteers", "Free", "good"))),
                GetACopy.Group("library", "Borrow from your library", purchase = false, GetACopy.Note("plain", null, "Read or listen in the library's app and log your progress here.", purchase = false), listOf(link("c", "Libby", "Li", "Searches OverDrive's site", "Library card", "plain"), link("d", "hoopla", "h", "If your library offers hoopla", "Library card", "plain"))),
                GetACopy.Group(
                    "print", "Print book", links = listOf(GetACopy.Link("bookshop", "Bookshop.org", "B", "Supports local bookshops", "https://bookshop.org/a/1234/9781635577808", "Buy", "plain")),
                    footnote = "Book Worms doesn't sell books; you buy from the store. Book Worms may earn a small commission if you buy or sign up through these links. The price is the same for you.",
                ),
            ),
        )
        draw("book-copies", "Get a copy") { onNode(hasText("Book Worms doesn't sell books", substring = true)).performScrollTo() }
    }

    @Test fun `one you read before you added it`() {
        have("want_to_read", 0.0)
        service.books = emptyList()
        draw("already-read", "Already read") {
            onNode(hasText("Already read")).performSemanticsAction(SemanticsActions.OnClick)
            waitUntilExactlyOneExists(hasText("Your rating (optional)"), 5_000)
        }
    }

    // What you make of it

    private fun rated() = have("finished", 100.0) {
        it.copy(startedOn = "2026-12-03", finishedOn = "2026-12-13", rating = 9, moods = listOf("dark", "hopeful", "tense"), pace = "slow", review = "I read the last fifty pages standing up in the kitchen. The lighthouse is the best character in it, and the ending trusts you.")
    }

    /** Somebody who finished it, as your people have it. */
    private fun reader(id: String, name: String, rating: Int?, words: String?, change: (ReviewCard) -> ReviewCard = { it }): ReviewCard {
        service.bookPeople += BookPerson(id, name.substringBefore(' ').lowercase(), name, null, "finished", 100.0, "ebook", rating, isFriend = true)
        return change(ReviewCard("r-$id", Person(id, name.substringBefore(' ').lowercase(), name), FriendBook("book-c1", "The Lantern Keeper", "Mara Ellison"), "finished", "2026-12-28T18:00:00Z", rating, words))
    }

    @Test fun `rated, with what your people said and your log open`() {
        rated()
        service.log = listOf(
            LogEvent(4, "physical", 100.0, page = 272, minutes = 45, createdAt = "2026-12-13T18:00:00Z"),
            LogEvent(3, "physical", 72.0, page = 196, createdAt = "2026-12-11T18:00:00Z", note = "Who lit the lamps?"),
            LogEvent(2, "audiobook", 41.8, positionSeconds = 12_840, chapter = "Winter tide", createdAt = "2026-12-08T18:00:00Z"),
            LogEvent(1, "physical", 30.0, page = 82, createdAt = "2026-12-05T18:00:00Z"),
        )
        service.reviewed = listOf(
            reader("u2", "Ana Lopez", 9, "Slow in the middle, then I couldn't put it down.") { it.copy(moods = listOf("hopeful"), pace = "slow") },
            reader("u3", "Leo Park", 6, "Can't believe who lit them.") { it.copy(spoilers = true) },
            reader("u4", "Mei Tanaka", 8, null),
            reader("u5", "Jonah Adeyemi-Castellanos", 10, "Yes."),
        )
        draw("book-reviews", "With your people") { onNode(hasText("Reading log")).performScrollTo().performSemanticsAction(SemanticsActions.OnClick) }
    }

    @Test fun `how fast your people read it`() {
        rated()
        service.reviewed = listOf(reader("u2", "Ana Lopez", 9, "Slow in the middle, then I couldn't put it down.") { it.copy(cheers = listOf(GivenCheer("clap", ME), GivenCheer("clap", "u3"))) })
        service.replies = mapOf("r-u2" to listOf(Reply("p1", Person("u3", "leo", "Leo Park"), "The last fifty pages!", "2026-12-28T19:00:00Z")))
        service.finishTimes = listOf(
            FinishTime("u2", "ana", "Ana Lopez", format = "ebook", place = 1, days = 4),
            FinishTime(ME, "sam", "Sam", format = "physical", place = 2, days = 11),
            FinishTime("u5", "jonah", "Jonah Adeyemi-Castellanos", format = "audiobook", place = 2, days = 11),
            FinishTime("u3", "leo", "Leo Park", day = 6, percent = 71.0),
        )
        draw("book-times", "With your people") { onNode(hasText("Quotes")).performScrollTo() }
    }

    @Test fun `with a club that's reading it and one that finished it`() {
        have("reading", 41.8)
        service.clubsReading = listOf(ClubRead("cb-1", "Tidewater", "current", "tide"), ClubRead("cb-2", "Quiet Pages", "finished", "quiet"))
        service.clubs = listOf(MyClub("tide", "Tidewater", ClubRole.Member, 4), MyClub("quiet", "Quiet Pages", ClubRole.Member, 2))
        service.clubCards = mapOf("tide" to ClubCard("tide", SpaceBook("book-c1", "The Lantern Keeper"), "cb-1", newComments = 3), "quiet" to ClubCard("quiet"))
        service.places = mapOf("cb-1" to listOf(ClubPlace(ME, 41.8), ClubPlace("u2", 71.4), ClubPlace("u3", 12.0)))
        service.bookPeople = listOf(
            BookPerson("u2", "ana", "Ana Lopez", null, "reading", 71.4, "ebook", null, isFriend = true),
            BookPerson("u3", "leo", "Leo Park", null, "reading", 12.0, "physical", null, isFriend = false),
        )
        service.meetings = listOf(Meeting("m-1", "tide", "Chapters 1 to 9", "2027-01-07T19:00:00+00:00", zone = "America/New_York", clubBookId = "cb-1"))
        draw("book-clubs", "With your people") { onNode(hasText("Quotes")).performScrollTo() }
    }

    @Test fun `one you finished`() {
        rated()
        draw("book-finished", "Share as picture")
    }

    @Test fun `others' words covered while you read`() {
        have("reading", 41.8) { it.copy(startedOn = "2026-12-20", rating = 7) }
        service.finishTimes = listOf(FinishTime("u2", "ana", "Ana Lopez", place = 1, days = 4), FinishTime(ME, "sam", "Sam", day = 10, percent = 41.8))
        service.reviewed = listOf(reader("u2", "Ana Lopez", 9, "Slow, then not.") { it.copy(myPercent = 41.8) }, reader("u3", "Leo Park", null, null) { it.copy(waits = true) })
        draw("book-covered", "With your people") { onNode(hasText("Finish times")).performScrollTo() }
    }

    @Test fun `the review sheet`() {
        rated()
        draw("review", "Edit review") {
            onNode(hasText("Edit review")).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
            waitUntilExactlyOneExists(hasText("Moods"), 5_000)
        }
    }

    private fun details(change: (ShelfRow) -> ShelfRow) {
        have("reading", 41.8, change = change)
        draw("details", "About this book") {
            onNode(hasContentDescription("More")).performClick()
            waitForIdle()
            onNode(hasText("Edit details")).performClick()
            waitUntilAtLeastOneExists(hasText("Use the book's series"), 5_000)
        }
    }

    @Test fun `the details sheet, with everything in it`() = details { it.copy(ownSeriesName = "The Coast", ownSeriesPosition = 2.0, format = "ebook", book = it.book.copy(seriesName = "Lights of the Coast", seriesPosition = 2.0)) }

    @Test fun `reporting a review`() {
        rated()
        service.reviewed = listOf(reader("u2", "Ana Lopez", 9, "Slow, then not."))
        draw("report", "With your people") {
            onNode(hasText("Report review")).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
            waitUntilExactlyOneExists(hasText("What's wrong?"), 5_000)
            onNode(hasText("Spam", substring = true)).performClick()
        }
    }

    // Its quotes

    private fun quoted() {
        have("reading", 41.8) { it.copy(startedOn = "2026-12-20") }
        service.quotes = BookQuotes(
            listOf(
                SavedQuote("q1", ME, "A light is a promise you make to people you will never meet.", "For the club, when we get to the storm.", 12.0, "The First Lamp", pinned = true, mine = true),
                SavedQuote("q2", ME, "She counted the ships, and then the spaces where ships had been.", percent = 31.0, placeLabel = "p. 84", visibility = "private", mine = true),
                SavedQuote("q3", "u2", "Nobody drowns in a story they are telling.", "This one stayed with me all week.", 24.0, "Winter Tide", username = "ana", displayName = "Ana Lopez"),
                SavedQuote("q4", "u3", "", covered = true, username = "leo", displayName = "Leo Park"),
            ),
            2, 61.0,
        )
        service.chapters = ChapterLists(listOf(TextChapter("The First Lamp", 0.0), TextChapter("Winter Tide", 20.0), TextChapter("A Boat with No Crew", 40.0)))
    }

    @Test fun `with its quotes open`() {
        quoted()
        draw("book-quotes", "About this book") {
            onNode(hasClickAction() and hasText("Quotes")).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
            waitUntilExactlyOneExists(hasText("Tap to reveal"), 5_000)
            onNode(hasText("Tap to reveal")).performScrollTo()
        }
    }

    @Test fun `saving a quote`() {
        quoted()
        draw("quote", "About this book") {
            onNode(hasClickAction() and hasText("Quotes")).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
            waitUntilExactlyOneExists(hasText("Add a quote"), 5_000)
            onNode(hasText("Add a quote")).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
            waitUntilExactlyOneExists(hasContentDescription("Chapter: A Boat with No Crew"), 5_000)
            onNode(hasSetTextAction() and hasText("The passage")).performTextInput("The boat had come in on a tide that did not exist.")
        }
    }

    // Its chapters

    private fun chapters(lists: ChapterLists, name: String, shown: String, then: ComposeUiTest.() -> Unit = {}) {
        have("reading", 41.8) { it.copy(totalPages = 272) }
        service.chapters = lists
        // The book's name and its lists come one after the other, in either order.
        picture(name, until = hasText(shown), then = { waitUntilAtLeastOneExists(hasText("The Lantern Keeper"), 5_000); then() }) {
            val copies = remember { copiesHere() }
            val places = remember {
                Places().apply {
                    select(Tab.Library)
                    open(BookKey("book-c1"))
                    open(ChaptersKey("book-c1"))
                }
            }
            MainScreen(service, copies, Account(ME, "sam@example.com"), places) {}
        }
    }

    private val both = ChapterLists(
        text = listOf("The Empty Boat" to 0.0, "What the Gulls Knew" to 22.5, "Winter Tide" to 48.0, "The Keeper's Log" to 70.0).map { (title, at) -> TextChapter(title, at) },
        audio = listOf("The Empty Boat" to 0.0, "Winter Tide" to 12_840.0).map { (title, at) -> AudioChapter(title, at) },
        audioSeconds = 25_080, textSource = "manual", audioSource = "audnexus", audibleAsin = "B0EXAMPLE1",
    )

    @Test fun `the chapters page`() = chapters(both, "chapters", "See or edit the lists")

    @Test fun `typing the chapters in`() = chapters(both, "chapter-lists", "See or edit the lists") {
        onNode(hasText("See or edit the lists")).performClick()
        waitUntilExactlyOneExists(hasText("Chapter titles may contain spoilers."), 5_000)
    }

    @Test fun `Audible's editions`() {
        service.editions = listOf(
            AudibleEdition("B0EXAMPLE1", "The Lantern Keeper", listOf("Mara Ellison"), listOf("Tobias Finch"), 25_080),
            AudibleEdition("B0EXAMPLE2", "The Lantern Keeper: Full Cast Edition, with a New Afterword by the Author", listOf("Mara Ellison"), listOf("Ines Duarte", "Tobias Finch", "Oona Birch"), 30_900),
        )
        chapters(ChapterLists(), "audible", "See or edit the lists") {
            onNode(hasText("Find audiobook chapter times")).performClick()
            waitUntilExactlyOneExists(hasText("Audiobook chapters"), 5_000)
            onNode(hasClickAction() and hasText("Search")).performClick()
            waitUntilExactlyOneExists(hasText("Editions"), 5_000)
        }
    }
}

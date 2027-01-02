package live.bookworms.app.book

import android.content.Intent
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.click
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isOn
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewModelScope
import java.time.Instant
import java.time.LocalDate
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.BookQuotes
import live.bookworms.app.data.BookRatings
import live.bookworms.app.data.BookRow
import live.bookworms.app.data.ClubCard
import live.bookworms.app.data.ClubRead
import live.bookworms.app.data.Collects
import live.bookworms.app.data.CoverOption
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.LogEvent
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.Someone
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.withPeople
import live.bookworms.app.goals.Goals
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.TagStore
import live.bookworms.app.library.row
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.shell.AuthorKey
import live.bookworms.app.shell.ChaptersKey
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.stats.someStats
import live.bookworms.app.timer.TimerModel
import live.bookworms.rules.BookPerson
import live.bookworms.rules.BookSpeed
import live.bookworms.rules.Borrowing
import live.bookworms.rules.CopyState
import live.bookworms.rules.FriendCopy
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Comics
import live.bookworms.rules.DailyAverage
import live.bookworms.rules.FinishEstimate
import live.bookworms.rules.FinishGoal
import live.bookworms.rules.FinishTime
import live.bookworms.rules.FriendBook
import live.bookworms.rules.GetACopy
import live.bookworms.rules.Moment
import live.bookworms.rules.Person
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class BookPageTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply {
        books = listOf(copy("reading", 41.8))
        book = BookRow("book-c1", "Piranesi", authors = listOf("Susanna Clarke"), seriesName = "Statues", seriesPosition = 2.0, seriesSlug = "statues")
        details = BookDetails(
            description = "A house of statues, and the tides that fill its halls. ".repeat(12).trim(), descriptionSource = "open_library", descriptionUrl = "https://openlibrary.org/works/OL1W",
            genres = listOf("fantasy" to "Fantasy", "mystery" to "Mystery", "literary" to "Literary fiction", "classics" to "Classics").map { (slug, label) -> BookDetails.Genre(slug, label) },
            publishedYear = 2020, pageCount = 272,
        )
        ratings = BookRatings(BookRatings.BookWorms(6, 4.5, 8, listOf("reflective", "dark"), "fast"), BookRatings.OpenLibrary(4.1, 12_431, 900, "https://openlibrary.org/works/OL1W"))
        log = listOf(
            LogEvent(2, "physical", 41.8, page = 112, createdAt = "2026-12-14T10:00:00Z", note = "The albatross!"),
            LogEvent(1, "physical", 30.0, page = 90, createdAt = "2026-12-13T10:00:00Z"),
        )
        stats = ReadingStats("2026-12-29", mapOf("c1" to FinishEstimate("160 pages left", 4.0, 1, "2026-12-30")))
    }
    private val notes = Notes()
    private val opened = mutableListOf<Any>()
    private var left = 0
    private var covers = true
    private var at: () -> Instant = Instant::now
    private val crowd by lazy { crowdOf(service, notes, opened, covers, now = at) }

    private fun copy(status: String, percent: Double, finished: String? = null, kind: String? = null) =
        row("Piranesi", status, percent, "Susanna Clarke", finished = finished, id = "c1").let { it.copy(startedOn = "2026-12-03", book = it.book.copy(comicKind = kind)) }

    private fun have(copy: ShelfRow?) {
        service.books = listOfNotNull(copy)
    }

    private fun show(bookId: String = "book-c1", waitFor: String = "Piranesi", with: (ShelfModel) -> Unit = {}) {
        val shelf = ShelfModel(service, copiesHere(), ME).also(with)
        val timer = TimerModel(service, notes) { Instant.parse(service.now) }
        val actions = BookActions(service, shelf, notes, timed = timer::logged) { "2026-12-29" }
        val adding = Adding(service, shelf, actions) { "2026-12-29" }
        val model = BookModel(service, shelf, bookId)
        val tags = TagStore(service, copiesHere(), ME)
        val goals = Goals(service, shelf, MyShelves(service, shelf.books, { shelf.refresh() }, copiesHere(), ME, notes), notes)
        page.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { BookPage(model, actions, adding, timer, tags, goals, PictureStudio(service, PictureFiles(RuntimeEnvironment.getApplication()), copiesHere(), ME), crowd, opened::add, {}, back = { left++ }, leave = { left++ }) } }
        }
        appears(waitFor)
    }

    private fun appears(words: String, inside: Boolean = false) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words, substring = inside)).fetchSemanticsNodes().isNotEmpty() }
    private fun goes(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isEmpty() }
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun switch(name: String) = page.onNode(isToggleable() and hasText(name))
    private fun says(words: String) = page.onNodeWithText(words).inView().assertIsDisplayed()

    /** Scrolled to, when it's on the page. What floats over it, and what a question says, is there already. */
    private fun SemanticsNodeInteraction.inView(): SemanticsNodeInteraction {
        page.waitForIdle()
        var over = fetchSemanticsNode().parent
        while (over != null && SemanticsActions.ScrollBy !in over.config) over = over.parent
        return if (over == null) this else performScrollTo()
    }
    private fun isGone(words: String) = page.onNodeWithText(words).assertDoesNotExist()

    /** What an open menu offers, top to bottom. */
    private fun menu(open: SemanticsNodeInteraction): List<String> {
        open.inView().performClick()
        page.waitForIdle()
        return page.onAllNodes(hasClickAction() and hasAnyAncestor(isPopup())).fetchSemanticsNodes().mapNotNull { node -> node.config.getOrNull(SemanticsProperties.Text)?.joinToString("") { it.text } }
    }

    private fun shut() {
        page.runOnUiThread { page.activity.onBackPressedDispatcher.onBackPressed() }
        page.waitForIdle()
    }

    // Where to have it

    private val library = GetACopy(groups = listOf(GetACopy.Group("library", "Borrow from your library", purchase = false, links = listOf(GetACopy.Link("libby", "Libby", "Li", "Searches OverDrive's site", "https://share.libbyapp.com/", "Library card")))))

    @Test fun `a book you want has a card for where to get it`() {
        have(copy("want_to_read", 0.0))
        service.copies = library
        show()
        appears("Get a copy")
        says("Libby")
        assertEquals(1, page.onAllNodes(hasText("Get a copy")).fetchSemanticsNodes().size)
    }

    private val printed = GetACopy.Group(
        "print", "Print book", links = listOf(GetACopy.Link("bookshop", "Bookshop.org", "B", "Supports local bookshops", "https://bookshop.org/book/9781635577808", "Buy")), footnote = "You buy from the store.",
    )

    @Test fun `in the US there's the print book too`() {
        have(copy("want_to_read", 0.0))
        service.copies = library.copy(groups = library.groups + printed)
        show()
        appears("Get a copy")
        says("Bookshop.org")
        says("You buy from the store.")
        assertEquals(listOf("copies book-c1 print"), service.asked.filter { it.startsWith("copies") })
    }

    @Test @Config(qualifiers = "en-rGB-w411dp-h891dp-xhdpi") fun `elsewhere it isn't asked for, and doesn't show`() {
        have(copy("want_to_read", 0.0))
        service.copies = library.copy(groups = library.groups + printed)
        show()
        appears("Get a copy")
        says("Libby")
        isGone("Bookshop.org")
        assertEquals(listOf("copies book-c1"), service.asked.filter { it.startsWith("copies") })
    }

    @Test fun `once you read it, that's a row of More`() {
        service.copies = library
        show()
        appears("Libraries")
        isGone("Libby")
        page.onNode(hasClickAction() and hasText("Get a copy")).inView().performClick()
        says("Libby")
    }

    @Test fun `not knowing where to get it isn't a failure`() {
        service.before = { if (it.startsWith("copies ")) throw BackendError(500, "", "") }
        show()
        appears("2020 ·\u00a0272\u00a0pages")
        isGone("Get a copy")
        isGone("Couldn't load the rest of this book.")
    }

    // The heading

    @Test fun `the heading says what the book is`() {
        show()
        appears("2020 ·\u00a0272\u00a0pages")
        named("Susanna Clarke").assertIsDisplayed()
        for (genre in listOf("Fantasy", "Mystery", "Literary fiction")) says(genre)
        isGone("Classics")
        page.onNodeWithContentDescription("4.1 stars from 12,431 ratings on Open Library").assertIsDisplayed()
        isGone("Private: only you see this book")
    }

    @Test fun `a private book says who sees it`() {
        service.private = setOf("c1")
        show()
        appears("Private: only you see this book")
    }

    // A day to finish it by

    private fun picked(finishBy: String?, club: FinishGoal.Club? = null) {
        service.stats = someStats.copy(estimates = service.stats.estimates, dailyAverage = DailyAverage(pages = 21), finishGoals = listOfNotNull(finishBy?.let { FinishGoal("c1", "book-c1", it, club = club) }))
    }
    private fun finishBy(value: String) = page.onNode(hasClickAction() and hasText("Finish by") and hasText(value))

    @Test fun `a day to finish it by is picked under More`() {
        picked(finishBy = null)
        have(copy("reading", 41.8).let { it.copy(book = it.book.copy(pageCount = 272)) })
        show()
        appears("Finish by")
        says("160 pages left · Could finish tomorrow")
        finishBy("Pick a day").inView().performClick()
        appears("Finish by a date")
        page.onNode(hasText("11 pages a day") and hasText("You read about 21 pages a day now, so this fits.")).assertIsDisplayed()
        button("Save").performClick()
        goes("Finish by a date")
        assertEquals(listOf("setFinishBy c1 2027-01-12 true"), service.asked.filter { "FinishBy" in it })
        finishBy("January 12").inView().assertIsDisplayed()
        // What that takes stands where your pace did.
        says("160 pages left · 11 pages a day to finish by January 12")
        isGone("160 pages left · Could finish tomorrow")
    }

    @Test fun `a club's day isn't yours`() {
        picked("2027-01-05", FinishGoal.Club("k", "Early Birds"))
        show()
        appears("Finish by")
        finishBy("Pick a day").inView().assertIsDisplayed()
        says("160 pages left · Could finish tomorrow")
    }

    @Test fun `a day that has passed leaves your pace`() {
        picked("2026-12-20")
        show()
        appears("Finish by")
        finishBy("December 20").inView().assertIsDisplayed()
        says("160 pages left · Could finish tomorrow")
    }

    @Test fun `a book you want to read can have a day, one you're done with can't`() {
        picked(finishBy = null)
        have(copy("want_to_read", 0.0))
        show()
        appears("Finish by")
        named("Status: Want to read").inView().performClick()
        button("Didn't finish").performClick()
        goes("Finish by")
    }

    // Where you are

    @Test fun `a book you're reading`() {
        show()
        appears("Page 112 of 272")
        says("41%")
        says("160 pages left · Could finish tomorrow")
        button("Log progress").assertIsDisplayed()
        button("I finished it").assertIsDisplayed()
        isGone("Your rating")
        assertEquals(listOf("Want to read", "Finished it today", "Finished it before…", "Didn't finish"), menu(named("Status: Reading")))
    }

    @Test fun `logging from the page moves the book`() {
        have(copy("reading", 41.8).copy(format = "physical", totalPages = 272))
        show()
        appears("Page 112 of 272")
        button("Log progress").performClick()
        appears("I finished the book")
        page.onNode(hasSetTextAction() and hasText("Page you're on")).performTextInput("136")
        button("Save").performClick()
        goes("I finished the book")
        appears("50%")
        assertEquals(136, service.logged.single().page)
    }

    @Test fun `a book on your list`() {
        have(copy("want_to_read", 0.0))
        show(waitFor = "On your list")
        says("Start it whenever you're ready.")
        assertEquals(listOf("Reading now", "Finished it today", "Finished it before…", "Didn't finish"), menu(named("Status: Want to read")))
        shut()
        button("Log progress").assertIsDisplayed()
        button("Start reading").performClick()
        appears("0%")
        assertTrue(service.asked.contains("setStatus c1 reading"))
        assertEquals("Moved to Reading now", notes.now.value?.text)
    }

    @Test fun `a book on your list that you once began`() {
        have(copy("want_to_read", 12.5).copy(format = "audiobook"))
        show(waitFor = "12% listened so far.")
    }

    @Test fun `a finished book`() {
        have(copy("finished", 100.0, finished = "2026-12-13"))
        show(waitFor = "Read in 11 days")
        appears("Dec 3 to Dec 13 · 2 sittings")
        isGone("Log progress")
        assertEquals(listOf("Reading it again", "Want to read", "Change finish date…", "Didn't finish"), menu(named("Status: Finished")))
    }

    @Test fun `a finished book can be shared as a picture`() {
        have(copy("finished", 100.0, finished = "2026-12-13"))
        show()
        appears("Share as picture")
        button("Share as picture").inView().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); "picture ${Moment.Finished("book-c1", "Piranesi")} square night" in service.asked }
        appears("The picture shows the book, your rating and how long it took. It doesn't name you.")
    }

    @Test fun `a private book can't, nor one that isn't known to be private or not`() {
        have(copy("finished", 100.0, finished = "2026-12-13"))
        val known = CompletableDeferred<Unit>()
        service.private = setOf("c1")
        service.before = { if (it == "privateIds") known.await() }
        show()
        appears("Read in 11 days")
        isGone("Share as picture")
        known.complete(Unit)
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(isToggleable() and isOn()).fetchSemanticsNodes().isNotEmpty() }
        isGone("Share as picture")
    }

    @Test fun `nor one you stopped reading`() {
        have(copy("did_not_finish", 40.0))
        show()
        appears("Didn't finish")
        isGone("Share as picture")
    }

    @Test fun `how fast you read it, once it's finished`() {
        service.speeds = listOf(BookSpeed("book-c1", "Piranesi", null, listening = false, pages = 272.0, seconds = 25_200.0, estimated = false))
        have(copy("finished", 100.0, finished = "2026-12-13"))
        show(waitFor = "Read in 11 days")
        appears("pages an hour")
        page.onNode(hasText("39") and hasText("pages an hour") and hasText("272 pages in 7h 0m")).assertExists()
        says("Only you")
    }

    @Test fun `read and heard, each says which`() {
        service.speeds = listOf(
            BookSpeed("book-c1", "Piranesi", null, listening = true, pages = 62.0, seconds = 3600.0, speed = 1.5, estimated = true),
            BookSpeed("book-c1", "Piranesi", null, listening = false, pages = 80.0, seconds = 7200.0, estimated = false),
        )
        have(copy("finished", 100.0, finished = "2026-12-13"))
        show(waitFor = "Read in 11 days")
        appears("pages an hour, reading")
        page.onNode(hasText("about 62") and hasText("pages an hour, listening at 1.5×")).assertExists()
    }

    @Test fun `the day you're on, and when you'd be done`() {
        have(copy("reading", 41.8).copy(startedOn = "2026-12-25"))
        service.stats = ReadingStats("2026-12-29", mapOf("c1" to FinishEstimate("160 pages left", 4.0, 1, "2026-12-30")))
        show(waitFor = "Day 5, on course for 6 days")
        says("160 pages left · Could finish tomorrow")
    }

    @Test fun `a comic issue has no such course`() {
        have(copy("reading", 41.8, kind = Comics.ISSUE).copy(startedOn = "2026-12-25"))
        show(waitFor = "160 pages left · Could finish tomorrow")
        page.onNodeWithText("Day 5", substring = true).assertDoesNotExist()
    }

    @Test fun `finished on a day you don't remember`() {
        service.log = emptyList()
        have(copy("finished", 100.0))
        show(waitFor = "In your read books")
        page.onAllNodes(hasText("Finished")).fetchSemanticsNodes().let { assertTrue(it.isNotEmpty()) }
    }

    @Test fun `a book you put away`() {
        have(copy("did_not_finish", 12.4))
        show(waitFor = "Stopped at 12%")
        assertEquals(listOf("Reading it again", "Want to read", "Finished it today", "Finished it before…"), menu(named("Status: Didn't finish")))
    }

    @Test fun `put away before it began`() {
        have(copy("did_not_finish", 0.0))
        show(waitFor = "Set aside")
    }

    @Test fun `a single comic issue is read, not finished`() {
        have(copy("reading", 0.0, kind = Comics.ISSUE))
        show()
        button("I read it").assertIsDisplayed()
        isGone("I finished it")
        assertEquals(listOf("Want to read", "Read it today", "Read it before…", "Didn't finish"), menu(named("Status: Reading")))
    }

    @Test fun `a read issue`() {
        service.log = emptyList()
        have(copy("finished", 100.0, finished = "2025-12-13", kind = Comics.ISSUE))
        show(waitFor = "Read Dec 13, 2025")
        named("Status: Read").assertIsDisplayed()
    }

    @Test fun `finishing it turns the card, and offers to take it back`() {
        show()
        button("I finished it").performClick()
        appears("Read in 27 days")
        assertEquals("Finished. Nice one!", notes.now.value?.text)
        page.runOnIdle { notes.undo() }
        appears("41%")
    }

    @Test fun `when a change doesn't save, it goes back and says why`() {
        show()
        service.before = { if (it.startsWith("setStatus")) throw BackendError(500, "", "") }
        menu(named("Status: Reading"))
        button("Want to read").performClick()
        appears("That didn't save.")
        says("41%")
        button("OK").performClick()
        goes("That didn't save.")
    }

    // The menu

    @Test fun `the menu for a book you're reading`() {
        show()
        assertEquals(listOf("Rate or review", "Edit details", "Choose cover art", "Remove from library"), menu(named("More")))
    }

    @Test fun `the menu for a finished one`() {
        have(copy("finished", 100.0))
        show()
        assertEquals(listOf("Log progress", "Edit details", "Choose cover art", "Remove from library"), menu(named("More")))
    }

    @Test fun `removing asks first, and then the page closes`() {
        show()
        menu(named("More"))
        button("Remove from library").performClick()
        appears("Remove this book from your library?")
        says("Its progress history, rating and review go too.")
        button("Cancel").performClick()
        goes("Remove this book from your library?")
        assertEquals(0, left)
        menu(named("More"))
        button("Remove from library").performClick()
        button("Remove").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); left == 1 }
        assertTrue(service.asked.contains("removeCopy c1"))
        assertEquals("You did that yourself", null, notes.now.value)
    }

    @Test fun `a book that left your library elsewhere says so as its page closes`() {
        lateinit var books: ShelfModel
        show { books = it }
        have(null)
        page.runOnUiThread { CoroutineScope(Dispatchers.Main).launch { books.refresh() } }
        page.waitUntil(5_000) { page.waitForIdle(); left == 1 }
        assertEquals("This book isn't in your library anymore.", notes.now.value?.text)
    }

    @Test fun `a book that wasn't removed is still there`() {
        show()
        service.before = { if (it.startsWith("removeCopy")) throw BackendError(500, "", "") }
        menu(named("More"))
        button("Remove from library").performClick()
        button("Remove").performClick()
        appears("The book wasn't removed.")
        assertEquals(0, left)
    }

    // About

    @Test fun `what it's about folds after four lines`() {
        show()
        appears("About this book")
        says("Book 2 in Statues · Hardcover")
        says("From Open Library")
        val text = page.onNode(hasText("A house of statues", substring = true))
        val short = text.getUnclippedBoundsInRoot().run { bottom - top }
        button("Read more").performScrollTo().performClick()
        page.waitForIdle()
        assertTrue(text.getUnclippedBoundsInRoot().run { bottom - top } > short)
        button("Show less").performScrollTo().performClick()
    }

    @Test fun `a summary that fits has nothing more to read`() {
        service.details = BookDetails(description = "ill it ".repeat(24).trim(), publishedYear = 2020)
        show()
        appears("About this book")
        isGone("Read more")
    }

    @Test fun `a small button takes no more height than what shows of it`() {
        have(copy("reading", 41.8))
        show()
        val status = named("Status: Reading")
        assertTrue(status.getUnclippedBoundsInRoot().run { bottom - top } >= 47.9.dp)
        val pill = page.onNode(hasText("Reading"), useUnmergedTree = true).getUnclippedBoundsInRoot()
        val number = page.onNode(hasText("41%"), useUnmergedTree = true).getUnclippedBoundsInRoot()
        assertTrue("It stands beside the number, not under it", pill.top < number.bottom && pill.bottom > number.top)
    }

    @Test fun `the rating beside the title opens what readers say`() {
        show()
        appears("About this book")
        isGone("12,431 ratings")
        says("Book Worms readers call it reflective, dark, fast-paced.")
        named("4.1 stars from 12,431 ratings on Open Library").performClick()
        appears("12,431 ratings")
        page.onNodeWithText("12,431 ratings").assertIsDisplayed()
        says("6 ratings")
        says("900 want to read it on Open Library.")
        named("What readers say: 4.5 stars on Book Worms, 4.1 stars on Open Library").performScrollTo().performClick()
        goes("12,431 ratings")
    }

    @Test fun `a book nobody knows anything about has no empty card`() {
        service.details = BookDetails()
        service.ratings = BookRatings()
        show()
        appears("Book 2 in Statues · Hardcover")
        isGone("About this book")
    }

    @Test fun `with only a year it says there's no description`() {
        service.details = BookDetails(publishedYear = 2020)
        show()
        appears("No description for this one yet.")
    }

    @Test fun `a collected edition says which issues are in it`() {
        service.collects = Collects("Hulk #1–5", 5, 2, "123")
        show()
        appears("Collects Hulk #1–5")
        says("You've read 2 of these 5 as single issues.")
    }

    // More

    private fun issue(position: Double? = 12.0) {
        have(copy("reading", 0.0, kind = Comics.ISSUE))
        service.book = BookRow("book-c1", "Saga (2012) #12", comicKind = Comics.ISSUE, metronSeriesId = "33", seriesName = "Saga (2012)", seriesPosition = position)
    }
    private val through get() = page.onNode(hasSetTextAction() and hasText("Read through issue"))

    @Test fun `the issues before this one can be marked read`() {
        issue()
        service.marked = 11
        show(waitFor = "Catch up on the run")
        through.inView().assert(hasText("11"))
        page.everyTargetIsBigEnough()
        button("Mark read").inView().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); notes.now.value != null }
        assertTrue("addSeries 33 finished 11.0 null" in service.asked)
        assertEquals("Marked 11 issues read.", notes.now.value?.text)
    }

    @Test fun `through any issue, on a day`() {
        issue(1.0)
        show(waitFor = "Catch up on the run")
        page.onNode(hasText("Mark read")).inView().assertIsNotEnabled()
        through.inView().performTextReplacement("7,5")
        switch("On a date").inView().performClick()
        button("Mark read").inView().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); "addSeries 33 finished 7.5 ${LocalDate.now()}" in service.asked }
    }

    @Test fun `issues that weren't marked say so`() {
        issue()
        service.before = { if (it.startsWith("addSeries")) throw BackendError(500, "", "") }
        show(waitFor = "Catch up on the run")
        button("Mark read").inView().performClick()
        appears("Couldn't mark those issues read.", inside = true)
    }

    @Test fun `only an issue of a series that's yours has a run to catch up on`() {
        issue()
        service.book = service.book!!.copy(metronSeriesId = null)
        show()
        page.waitUntil(5_000) { page.waitForIdle(); service.asked.any { it.startsWith("book ") } }
        isGone("Catch up on the run")
    }

    @Test fun `private and the spoiler shield are switches that say what they do`() {
        show()
        appears("Off. Friends and clubmates who can see your library see this book.")
        switch("Private").performScrollTo().assertIsOff().performClick()
        appears("On. Only you see this book: friends, clubs, feeds and pictures don't. It still counts in your stats.")
        switch("Private").assertIsOn()
        val was = service.books[0].spoilerShield
        switch("Spoiler shield").performScrollTo().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); service.books[0].spoilerShield != was }
        appears(if (was) "Off. You see all club discussion, even what's ahead." else "On. Club discussion past your place stays hidden.")
    }

    @Test fun `a book that couldn't be made private doesn't look it`() {
        show()
        service.before = { if (it.startsWith("setPrivate")) throw BackendError(500, "", "") }
        switch("Private").performScrollTo().performClick()
        appears("Couldn't make this book private.")
        says("It's still shared. Try again.")
        button("OK").performClick()
        switch("Private").assertIsOff()
    }

    @Test fun `a paper copy of yours can be lent from More`() {
        service.lending = emptyList()
        show()
        appears("Lend this copy")
        button("Lend this copy").inView().performClick()
        page.onNode(isToggleable() and hasText("Friends can borrow it")).inView().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); service.lending.any { it.copyId == "c1" } }
    }

    // A friend's copy

    private val piranesi = SpaceBook("book-c1", "Piranesi", listOf("Susanna Clarke"))

    /** On December 31 you have Leo's until January 2. */
    private fun borrowed() {
        service.withPeople()
        at = { NOON }
        service.itIs = NOON
        service.borrowing = listOf(Borrowing("l1", true, "leo-c1", service.somebody("leo"), piranesi, "book-c1", "2027-01-02", note = "Signed"))
        service.friendsLend = listOf(FriendCopy("leo-c1", service.somebody("leo"), piranesi, CopyState.Out, 28, "2027-01-02", withMe = true), FriendCopy("ana-c1", service.somebody("ana"), piranesi, CopyState.Home, 28))
    }

    @Test fun `a borrowed book says whose it is and when it goes back, right under where you are`() {
        borrowed()
        show()
        appears("Borrowed from Leo")
        says("Goes back by Jan 2 · “Signed”")
        val card = page.onNodeWithText("Borrowed from Leo").getUnclippedBoundsInRoot()
        assertTrue(button("Log progress").getUnclippedBoundsInRoot().bottom <= card.top && card.bottom <= page.onNodeWithText("About this book").getUnclippedBoundsInRoot().top)
        isGone("Get a copy")
        isGone("Lend this copy")
        page.everyTargetIsBigEnough()
        named("Two more weeks: Piranesi").inView().performClick()
        appears("Goes back by Jan 16 · “Signed”")
        isGone("Two more weeks")
        named("Message Leo").inView().performClick()
        assertTrue("write to leo" in opened)
        named("I gave it back: Piranesi").inView().performClick()
        goes("Borrowed from Leo")
        assertEquals(listOf("keepLonger l1", "returnLoan l1"), service.asked.filter { "Loan" in it || "keepLonger" in it })
        says("41%")
    }

    @Test fun `what didn't go back stays, and says why`() {
        borrowed()
        show()
        appears("Borrowed from Leo")
        service.before = { if (it.startsWith("returnLoan")) throw BackendError(500, "", "") }
        named("I gave it back: Piranesi").inView().performClick()
        appears("That didn't go through.")
        button("OK").performClick()
        says("Borrowed from Leo")
    }

    @Test fun `a borrowed book says so on the page of their edition too, whichever one is in your library`() {
        borrowed()
        service.borrowing = service.borrowing.map { it.copy(myBookId = "another-edition") }
        show()
        appears("Borrowed from Leo")
        named("I gave it back: Piranesi").inView().performClick()
        goes("Borrowed from Leo")
        assertTrue("returnLoan l1" in service.asked)
    }

    @Test fun `a borrowed book you took off your library can still be given back`() {
        borrowed()
        service.borrowing = service.borrowing.map { it.copy(myBookId = null) }
        have(null)
        show()
        appears("Borrowed from Leo")
        named("I gave it back: Piranesi").inView().performClick()
        goes("Borrowed from Leo")
        assertTrue("returnLoan l1" in service.asked)
    }

    @Test fun `not knowing whose it is says so`() {
        borrowed()
        service.before = { if (it == "myBorrowing") throw BackendError(500, "", "") }
        show()
        appears("Couldn't load the rest of this book.")
        isGone("Borrowed from Leo")
        service.before = {}
        button("Try again").performScrollTo().performClick()
        appears("Borrowed from Leo")
        goes("Couldn't load the rest of this book.")
    }

    @Test fun `friends who would lend it come first under Get a copy, whatever else is there`() {
        borrowed()
        service.borrowing = emptyList()
        service.friendsLend = service.friendsLend.map { it.copy(withMe = false, holder = null) }
        have(copy("want_to_read", 0.0))
        service.copies = library
        show()
        appears("Borrow Leo's copy")
        says("At home now")
        says("Libby")
        assertTrue(page.onNodeWithText("Borrow Ana's copy").getUnclippedBoundsInRoot().bottom <= page.onNodeWithText("Libby").getUnclippedBoundsInRoot().top)
        page.everyTargetIsBigEnough()
        named("Ask: Borrow Ana's copy").inView().performClick()
        named("Join waitlist: Borrow Leo's copy").inView().performClick()
        assertEquals(listOf<Any>("borrow ana-c1", "borrow leo-c1"), opened)
    }

    @Test fun `also with nowhere else to get it, and for a book that isn't yours`() {
        borrowed()
        service.borrowing = emptyList()
        service.friendsLend = service.friendsLend.drop(1)
        have(null)
        show()
        appears("Get a copy")
        says("Borrow Ana's copy")
    }

    @Test fun `once you read it, that's the value of its row`() {
        borrowed()
        service.borrowing = emptyList()
        service.friendsLend = service.friendsLend.drop(1)
        service.copies = library
        show()
        appears("A friend would lend it")
        isGone("Borrow Ana's copy")
        page.onNode(hasClickAction() and hasText("Get a copy")).inView().performClick()
        says("Borrow Ana's copy")
        says("Libby")
    }

    // When something is missing

    @Test fun `without a connection it shows what the phone knows, and tries again`() {
        service.before = { if (listOf("book", "details", "ratings", "collects").any(it::startsWith)) throw BackendError(null, "", "") }
        show()
        appears("Couldn't load the rest of this book.")
        says("41%")
        service.before = {}
        button("Try again").performScrollTo().performClick()
        appears("About this book")
        goes("Couldn't load the rest of this book.")
    }

    @Test fun `a book nobody has isn't found`() {
        service.book = null
        have(null)
        show("book-9", "Book not found")
        named("Back").performClick()
        assertEquals(1, left)
    }

    // Adding it

    private fun notMine() {
        have(null)
        service.log = emptyList()
        show(waitFor = "Already read")
    }

    @Test fun `a book that isn't in your library can be added`() {
        notMine()
        says("Piranesi")
        button("Want to read").assertIsEnabled()
        button("Reading now").assertIsEnabled()
        says("Add it to log your progress, however you're reading it, or to your history if you've already read it.")
        page.onNodeWithContentDescription("More").assertDoesNotExist()
        isGone("Reading log")
    }

    @Test fun `added to your list, the page is your copy's`() {
        notMine()
        button("Want to read").performClick()
        appears("On your list")
        isGone("Already read")
        assertEquals("want_to_read", service.books.single().status)
    }

    @Test fun `added as what you're reading`() {
        notMine()
        button("Reading now").performClick()
        appears("Log progress")
        assertEquals("reading", service.books.single().status)
    }

    @Test fun `while it's being added a second tap does nothing`() {
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("shelve")) gate.await() }
        notMine()
        button("Want to read").performClick()
        page.waitForIdle()
        button("Reading now").assertIsNotEnabled()
        button("Already read").assertIsNotEnabled()
        gate.complete(Unit)
        appears("On your list")
        assertEquals(1, service.asked.count { it.startsWith("shelve") })
    }

    @Test fun `a book that couldn't be added isn't there, and says why`() {
        service.before = { if (it.startsWith("shelve")) throw BackendError(503, "down", "") }
        notMine()
        button("Want to read").performClick()
        appears("Couldn't add Piranesi.", inside = true)
        assertTrue(service.books.isEmpty())
        button("Cancel").assertDoesNotExist()
        button("OK").performClick()
        button("Want to read").assertIsEnabled()
    }

    private fun gave(words: String) = page.onNodeWithContentDescription("Your rating").assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, words))

    private fun alreadyRead() {
        notMine()
        button("Already read").performClick()
        appears("I remember when I finished")
    }

    @Test fun `read before, on a day you don't remember`() {
        alreadyRead()
        says("It goes in your history as read, without counting toward any year or your time read.")
        gave("Not rated")
        button("Add").performClick()
        goes("I remember when I finished")
        appears("In your read books")
        assertEquals("finished", service.books.single().status)
        assertNull(service.books.single().finishedOn)
    }

    @Test fun `read before, on a day and with stars`() {
        alreadyRead()
        switch("I remember when I finished").performClick()
        page.onNodeWithText("Counts toward that year's books. Books you read before adding them don't add to your time read.").assertExists()
        page.onNodeWithContentDescription("Finished on", substring = true).assertExists()
        page.onNodeWithContentDescription("Your rating").performTouchInput { click(Offset(width * 0.75f, centerY)) }
        page.waitForIdle()
        gave("4 stars")
        button("Clear").performClick()
        gave("Not rated")
        page.onNodeWithContentDescription("Your rating").performTouchInput { click(Offset(width * 0.75f, centerY)) }
        button("Add").performClick()
        goes("I remember when I finished")
        assertEquals(LocalDate.now().toString() to 8, service.books.single().run { finishedOn to rating })
    }

    @Test fun `when half of it is saved the sheet stays, and Add does the rest`() {
        service.before = { if (it.startsWith("finishEarlier")) throw BackendError(503, "down", "") }
        alreadyRead()
        button("Add").performClick()
        appears("Couldn't add Piranesi.", inside = true)
        page.onNodeWithText("I remember when I finished").assertExists()
        service.before = {}
        button("Add").performClick()
        goes("I remember when I finished")
        appears("In your read books")
        assertEquals(1, service.asked.count { it.startsWith("shelve") })
    }

    // How it stands

    // Your rating and review

    /** Taps the stars at a share of their width. */
    private fun star(at: Float) {
        page.onNodeWithContentDescription("Your rating").performScrollTo().performTouchInput { click(Offset(width * at, centerY)) }
        page.waitForIdle()
    }

    private fun stars(words: String) = page.onNodeWithContentDescription("Your rating").assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, words))

    @Test fun `stars save on a tap`() {
        have(copy("finished", 100.0))
        show()
        says("Your rating")
        star(0.85f)
        page.waitUntil(5_000) { service.books[0].rating == 9 }
        stars("4.5 stars")
        button("Write a review").assertExists()
    }

    @Test fun `stars that didn't save go back`() {
        have(copy("reading", 41.8).copy(rating = 6))
        service.before = { if (it.startsWith("saveCopy")) throw BackendError(500, "", "") }
        show()
        says("Rate it so far")
        star(0.85f)
        appears("Couldn't save your rating.")
        stars("3 stars")
    }

    @Test fun `what you said shows, and opens to change`() {
        have(copy("finished", 100.0).copy(rating = 9, moods = listOf("dark", "hopeful"), pace = "fast", review = "The tides!"))
        show()
        says("Dark · hopeful · fast pace")
        says("The tides!")
        button("Edit review").performScrollTo().performClick()
        appears("Moods")
        page.onNodeWithContentDescription("Cancel").performClick()
        goes("Moods")
    }

    @Test fun `a book you haven't begun has nothing to rate`() {
        have(copy("want_to_read", 0.0))
        show()
        page.onNodeWithContentDescription("Your rating").assertDoesNotExist()
    }

    @Test fun `rate or review is in the menu`() {
        show()
        menu(named("More"))
        page.onNode(hasClickAction() and hasText("Rate or review") and hasAnyAncestor(isPopup())).performClick()
        appears("Moods")
    }

    @Test fun `never read it, from the review, asks to remove the book`() {
        have(copy("finished", 100.0).copy(rating = 9))
        show()
        button("Write a review").performScrollTo().performClick()
        appears("Moods")
        button("Remove rating and review").performScrollTo().performClick()
        button("Never read it? Remove the book").performClick()
        appears("Remove this book from your library?")
        assertEquals(1, service.books.size)
    }

    // Your reading log

    @Test fun `an entry comes off your log`() {
        show()
        button("Reading log").performScrollTo().performClick()
        says("The albatross!")
        page.onAllNodesWithContentDescription("Delete this entry").onFirst().performScrollTo().performClick()
        page.onNode(hasClickAction() and hasText("Delete") and hasAnyAncestor(isDialog())).performClick()
        goes("The albatross!")
        assertEquals(listOf(1L), service.log.map { it.id })
    }

    // Your people

    private val ana = Person("ana", "ana_reads", "Ana Reyes")

    private fun ana(change: (ReviewCard) -> ReviewCard = { it }) {
        service.people = listOf(Someone(ana))
        service.bookPeople = listOf(BookPerson("ana", "ana_reads", "Ana Reyes", status = "finished", percent = 100.0, rating = 8))
        service.reviewed = listOf(change(ReviewCard("r-ana", ana, FriendBook("book-c1", "Piranesi", null), "finished", "2026-12-20T10:00:00Z", 8, "Shit hot.")))
    }

    @Test fun `what your people said is on the page, in the words you asked for`() {
        ana()
        show()
        appears("With your people")
        says("S••• hot.")
        button("Ana Reyes finished it").performScrollTo().performClick()
        button("Reply").performScrollTo().performClick()
        assertEquals(listOf("person ana_reads", "review r-ana false"), opened)
    }

    @Test fun `a club of yours that reads it leads to its discussion, where nothing is new once you were there`() {
        service.clubs = listOf(MyClub("tide", "Tidewater", ClubRole.Member, 4))
        service.clubCards = mapOf("tide" to ClubCard("tide", SpaceBook("book-c1", "Piranesi"), "cb-1", newComments = 2))
        service.clubsReading = listOf(ClubRead("cb-1", "Tidewater", "current", "tide"))
        service.places = mapOf("cb-1" to listOf(ClubPlace(ME, 5.0), ClubPlace("ana", 71.0)))
        ana()
        show()
        appears("Tidewater is reading this")
        appears("Discussion · 2 new")
        named("Ana Reyes 71%, You 41%").assertDoesNotExist()
        page.onNodeWithContentDescription("Ana Reyes 71%, You 41%").assertExists()
        button("Discussion · 2 new").performScrollTo().performClick()
        assertEquals(listOf("talk of tide about cb-1"), opened)
        page.runOnIdle { crowd.clubs.seen("cb-1") }
        appears("Discussion")
        isGone("Discussion · 2 new")
    }

    @Test fun `and as they wrote it when you'd rather`() {
        covers = false
        ana()
        show()
        appears("Shit hot.")
    }

    @Test fun `it's asked for again once you've finished`() {
        ana { it.copy(review = null, rating = null, waits = true) }
        show()
        appears("You're reading this together. What Ana thought opens when you finish too.")
        ana()
        button("I finished it").performScrollTo().performClick()
        appears("S••• hot.")
    }

    @Test fun `a cheer shows at once`() {
        ana()
        show()
        appears("S••• hot.")
        val late = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("cheer ")) late.await() }
        named("Applause").performScrollTo().performClick()
        named("Applause, 1").assertIsDisplayed()
        late.complete(Unit)
    }

    @Test fun `whoever you block is off the page at once`() {
        ana()
        service.quotes = BookQuotes(listOf(SavedQuote("q1", "ana", "The tide keeps its own time.", username = "ana_reads", displayName = "Ana Reyes")))
        show()
        appears("S••• hot.")
        appears("Quotes")
        button("Quotes").performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        appears("“The tide keeps its own time.”")
        val late = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("bookPeople") || it.startsWith("quotes")) late.await() }
        page.runOnIdle { crowd.friends.viewModelScope.launch { crowd.friends.load(); crowd.friends.block(ana) } }
        goes("S••• hot.")
        appears("None of your friends or clubs have this one yet.")
        goes("“The tide keeps its own time.”")
        late.complete(Unit)
    }

    @Test fun `a review can be reported`() {
        ana()
        show()
        appears("Report review")
        button("Report review").performScrollTo().performClick()
        appears("What's wrong?")
        page.onNode(isSelectable() and hasText("Spam", substring = true)).performClick()
        button("Send report").performScrollTo().performClick()
        appears("Reported. Thanks.")
        assertTrue(service.asked.any { it.startsWith("report ana spam") })
    }

    @Test fun `with nobody you can share the book`() {
        show()
        appears("None of your friends or clubs have this one yet.")
        button("Share it").performScrollTo().performClick()
        val sent = shadowOf(page.activity).nextStartedActivity.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)!!
        assertEquals("https://bookworms.live/books/book-c1", sent.getStringExtra(Intent.EXTRA_TEXT))
    }

    @Test fun `not knowing isn't nobody`() {
        service.before = { if (it.startsWith("finishTimes")) throw BackendError(500, "", "") }
        show()
        appears("Couldn't load the rest of this book.")
        isGone("With your people")
        isGone("None of your friends or clubs have this one yet.")
        service.before = {}
        button("Try again").performScrollTo().performClick()
        appears("None of your friends or clubs have this one yet.")
        isGone("Couldn't load the rest of this book.")
    }

    // How fast they read it

    private fun times(vararg more: FinishTime) {
        service.finishTimes = listOf(FinishTime("ana", "ana_reads", "Ana Reyes", place = 1, days = 7)) + more
    }

    @Test fun `while you read, how fast others did leads to their days`() {
        times()
        show()
        appears("Ana finished it in 7 days")
        isGone("7 days")
        page.onNodeWithText("Ana finished it in 7 days").performScrollTo().performClick()
        appears("7 days")
        page.waitForIdle()
        button("Finish times").assertIsDisplayed()
        page.onNodeWithText("Ana finished it in 7 days").assertIsNotDisplayed()
    }

    @Test fun `once you've finished, everybody's days are open, and stay as you leave them`() {
        have(copy("finished", 100.0, "2026-12-12"))
        times(FinishTime(ME, "sam", "Sam Rivers", place = 2, days = 9))
        show()
        appears("9 days")
        isGone("Ana finished it in 7 days")
        button("Finish times").performScrollTo().performClick()
        goes("9 days")
    }

    // Its chapters

    @Test fun `the chapters have their own page, and what they change shows here`() {
        lateinit var shelf: ShelfModel
        show { shelf = it }
        button("Chapters").performScrollTo().performClick()
        assertEquals(listOf(ChaptersKey("book-c1")), opened)
        service.details = service.details!!.copy(chapterCount = 24)
        page.runOnIdle { shelf.chaptersChanged("another") }
        page.waitForIdle()
        isGone("2020 · 272 pages · 24 chapters")
        page.runOnIdle { shelf.chaptersChanged("book-c1") }
        appears("24\u00a0chapters", inside = true)
    }

    // Its details

    @Test fun `each author's name opens their page`() {
        show()
        named("Susanna Clarke").performClick()
        assertEquals(listOf(AuthorKey("Susanna Clarke")), opened)
    }

    @Test fun `edit details is in the menu`() {
        show()
        menu(named("More"))
        page.onNode(hasClickAction() and hasText("Edit details") and hasAnyAncestor(isPopup())).performClick()
        appears("Genre")
    }

    // Its cover

    private val another = "https://covers.example/2.jpg"

    private fun chooseAnother() {
        service.covers = listOf(CoverOption(another, "Otava · 2021", "fin"))
        appears("Upload your own")
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasContentDescription("Otava · 2021 · fin")).fetchSemanticsNodes().isNotEmpty() }
        named("Otava · 2021 · fin").performClick()
        goes("Upload your own")
    }

    @Test fun `a tap on your book's cover chooses another`() {
        service.covers = listOf(CoverOption(another, "Otava · 2021", "fin"))
        show()
        named("Choose cover art").performClick()
        chooseAnother()
        assertEquals(listOf("chooseCover book-c1 $another"), service.asked.filter { it.startsWith("chooseCover") })
        assertEquals(another, service.books.single().ownCoverUrl)
    }

    @Test fun `a cover that isn't saved is said, from the menu too`() {
        service.covers = listOf(CoverOption(another, "Otava · 2021", "fin"))
        service.before = { if (it.startsWith("chooseCover")) throw BackendError(500, "", "") }
        show()
        menu(named("More"))
        page.onNode(hasClickAction() and hasText("Choose cover art") and hasAnyAncestor(isPopup())).performClick()
        chooseAnother()
        appears("Couldn't change the cover.")
        assertNull(service.books.single().ownCoverUrl)
    }

    @Test fun `only a book of yours has its cover to choose`() {
        have(null)
        show()
        page.onNodeWithContentDescription("Piranesi by Susanna Clarke").assertExists()
        page.onNodeWithContentDescription("Choose cover art").assertDoesNotExist()
    }

    private fun left(words: String) = page.onNodeWithText(words).getUnclippedBoundsInRoot().left
    private fun top(words: String) = page.onNodeWithText(words).getUnclippedBoundsInRoot().top

    @Test fun `one column on a phone`() {
        show()
        appears("About this book")
        assertEquals(left("About this book"), left("More"))
        assertTrue(top("41%") < top("About this book") && top("About this book") < top("More"))
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `two cards beside each other from 600`() {
        show()
        appears("About this book")
        assertEquals(top("About this book"), top("With your people"))
        assertEquals(left("About this book"), left("More"))
        assertTrue(left("41%") < 60.dp && top("41%") < top("About this book") && top("About this book") < top("More") && left("With your people") > 300.dp)
    }

    @Test @Config(qualifiers = "w840dp-h700dp-land-xhdpi")
    fun `the summary beside where you are from 840`() {
        show()
        appears("About this book")
        assertTrue(left("About this book") > 400.dp)
        assertTrue(left("More") < 60.dp && top("More") > top("41%"))
    }

    @Test @Config(qualifiers = "w1150dp-h800dp-land-xhdpi")
    fun `three columns on a tablet`() {
        show()
        appears("About this book")
        assertEquals(top("About this book"), top("With your people"))
        assertEquals(left("About this book"), left("More"))
        assertTrue(left("41%") < left("About this book") && left("About this book") < left("With your people"))
    }

    @Test @Config(fontScale = 2f)
    fun `at double text nothing is cut and everything can be tapped`() {
        have(copy("finished", 100.0, finished = "2026-12-13"))
        show()
        appears("About this book")
        page.everyTargetIsBigEnough()
        nothingIsCut()
        have(copy("reading", 41.8))
    }

    @Test fun `everything can be tapped`() {
        show()
        appears("About this book")
        page.everyTargetIsBigEnough()
        nothingIsCut()
    }

    /** Every word can be read, but the summary's, which is folded on purpose. */
    private fun nothingIsCut() {
        val texts = page.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsActions.GetTextLayoutResult), useUnmergedTree = true).fetchSemanticsNodes()
        assertTrue(texts.isNotEmpty())
        val cut = texts.filter { node ->
            val layouts = mutableListOf<TextLayoutResult>()
            assertTrue(node.config[SemanticsActions.GetTextLayoutResult].action!!.invoke(layouts))
            layouts.any { it.didOverflowHeight || (0 until it.lineCount).any { line -> it.isLineEllipsized(line) || it.getLineRight(line) - it.getLineLeft(line) > it.size.width + 1 } }
        }.map { node -> node.config.getOrNull(SemanticsProperties.Text)?.joinToString { it.text } }
        assertEquals(emptyList<String?>(), cut.filter { it?.startsWith("A house of statues") != true })
    }
}

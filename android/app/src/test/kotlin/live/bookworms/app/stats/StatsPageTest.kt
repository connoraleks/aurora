package live.bookworms.app.stats

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.ALL_TIME
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.THIS_YEAR
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.share.MonthWrapModel
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.BookSpeed
import live.bookworms.rules.DayActivity
import live.bookworms.rules.Moment
import live.bookworms.rules.MonthWraps
import live.bookworms.rules.ReadingSpeed
import live.bookworms.rules.WrapLine
import live.bookworms.rules.WrapMonth
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class StatsPageTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply { stats = someStats }
    private val opened = mutableListOf<String?>()
    private val books = mutableListOf<String>()
    private var numbers = 0
    private var goals = 0
    private var backs = 0

    private lateinit var shelf: ShelfModel
    private val turn = StateRestorationTester(page)
    private var width by mutableStateOf(Dp.Unspecified)

    private fun show(copies: SavedCopies = copiesHere()) {
        shelf = ShelfModel(service, copies, ME)
        val fix = StreakFixModel(service, shelf, Notes())
        val extras = StatsExtras(service)
        val studio = PictureStudio(service, PictureFiles(RuntimeEnvironment.getApplication()), copies, ME)
        val months = MonthWrapModel(service)
        turn.setContent {
            BookWormsTheme {
                CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) {
                    Box(Modifier.width(width)) { StatsPage(shelf, fix, extras, StatsDoors(opened::add, books::add, { numbers++ }, { goals++ }), studio, months) { backs++ } }
                }
            }
        }
    }

    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty() }
    private fun saysSo(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasContentDescription(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun day(says: String) = page.onNode(hasClickAction() and hasContentDescription(says))
    private fun isGone(words: String) = page.onNodeWithText(words).assertDoesNotExist()
    private fun SemanticsNodeInteraction.place() = getUnclippedBoundsInRoot()

    private val cards = listOf("Daily rings", "Missed a day?", "Share as a picture", "Last 7 days", "The year", "Every day")

    @Test fun `your numbers, one card under the other`() {
        show()
        appears("5-day streak. Nice.")
        val tops = cards.map { heading(it).place().top }
        assertEquals(tops.sorted(), tops)
        for (words in listOf("67 of 30 pages ✓", "4 of 5 days", "5 of 7 days")) page.onNodeWithText(words, substring = true).assertExists()
        for (tile in listOf(listOf("STREAK", "5", "Longest 21"), listOf("THIS WEEK", "55", "pages"), listOf("IN 2026", "23", "books + 5 issues"))) {
            page.onNode(hasText(tile[0]) and hasText(tile[1]) and hasText(tile[2])).assertExists()
        }
        for (fact in listOf("7,420" to "pages finished", "25h" to "listened", "212" to "reading days")) page.onNode(hasText(fact.first) and hasText(fact.second)).assertExists()
        page.onNodeWithText("71 books · 5 comic issues · 19,004 pages · 75h listened · 611 days").assertExists()
        page.everyTargetIsBigEnough(narrow = hasContentDescription("day: ", substring = true))
    }

    // Pictures to share

    /** Its buttons, in order. */
    private fun offered() = page.onAllNodes(hasClickAction()).fetchSemanticsNodes().mapNotNull { it.config.getOrNull(SemanticsProperties.Text)?.joinToString("") { words -> words.text } }
        .filter { it.startsWith("My ") || it == "Today's bookmark" }

    @Test fun `what you read can be shared as a picture`() {
        show()
        appears("Share as a picture")
        page.onNodeWithText("For your story or a group chat. It doesn't name you.").assertExists()
        assertEquals(listOf("Today's bookmark", "My latest finishes, stacked", "My top shelf", "My 5-day streak", "My 2026 in books", "My 2026 in color", "My month in books"), offered())
        button("My 5-day streak").performScrollTo().performClick()
        appears("Share as picture")
        page.waitUntil(5_000) { page.waitForIdle(); "picture ${Moment.Streak(5)} square night" in service.asked }
    }

    @Test fun `a month has choices of its own first`() {
        show()
        appears("Share as a picture")
        button("My month in books").performScrollTo().performClick()
        appears("Nothing to wrap yet")
    }

    @Test fun `what there's nothing of isn't offered`() {
        service.stats = someStats.copy(streaks = ReadingStats.Streaks(), lastSevenDays = someStats.lastSevenDays.map { DayActivity(it.date) }, year = ReadingStats.Year(2026), allTime = ReadingStats.AllTime(), hasActivity = false)
        show()
        appears("Last 7 days")
        isGone("Share as a picture")
        assertEquals(emptyList<String>(), offered())
    }

    @Test fun `the rings lead to your goals`() {
        show()
        appears("Daily rings")
        button("Goals").performClick()
        assertEquals(1, goals)
    }

    @Test fun `a week of listening says how long`() {
        service.stats = someStats.copy(thisWeek = someStats.thisWeek.copy(pages = 0), year = someStats.year.copy(booksFinished = 1, issuesFinished = 0))
        show()
        appears("THIS WEEK")
        page.onNode(hasText("1h 5m") and hasText("listened")).assertExists()
        page.onNode(hasText("1") and hasText("book")).assertExists()
    }

    @Test fun `a day of the week and the year lead to your history`() {
        show()
        appears("Last 7 days")
        day("Sunday: 188 pages").performScrollTo().performClick()
        button("History").performScrollTo().performClick()
        assertEquals(listOf("2026-12-27", null), opened)
    }

    @Test fun `your speed by eye and by ear, then book by book`() {
        service.speeds = someSpeeds
        show()
        appears("Your speed")
        val tops = listOf("The year", "Your speed", "Every day").map { heading(it).place().top }
        assertEquals(tops.sorted(), tops)
        page.onNodeWithText("Only you").assertExists()
        // 417 pages in 10h 18m, and what was heard.
        page.onNode(hasText("40") and hasText("pages an hour, reading")).assertExists()
        page.onNode(hasText("62") and hasText("pages an hour, listening at 2×")).assertExists()
        assertTrue(heading("By book, reading").place().top < heading("By book, listening").place().top)
        page.onNode(hasClickAction() and hasText("Salt Road") and hasText("30") and hasText("60 pages in 2h 0m")).performScrollTo().performClick()
        page.onNode(hasClickAction() and hasText("The Lantern Keeper") and hasText("124 pages in 2h 0m, at 2×")).performScrollTo().performClick()
        assertEquals(listOf("book-2", "book-1"), books)
        page.everyTargetIsBigEnough(narrow = hasContentDescription("day: ", substring = true))
    }

    @Test fun `each list of your speeds has five books`() {
        service.speeds = List(7) { someSpeeds[2].copy(bookId = "book-$it", title = "Book number $it") }
        show()
        appears("Your speed")
        page.onNodeWithText("Book number 4").assertExists()
        isGone("Book number 5")
        isGone("By book, listening")
    }

    @Test fun `a guess from a screenshot says so`() {
        service.speeds = listOf(BookSpeed("book-1", "The Lantern Keeper", null, listening = true, pages = 62.0, seconds = 3600.0, speed = 1.5, estimated = true))
        show()
        appears("Your speed")
        page.onNode(hasText("about 62") and hasText("pages an hour, listening at 1.5×")).assertExists()
        page.onNode(hasClickAction() and hasText("about 62") and hasText("Estimate, from 1.5× in your last screenshot")).assertExists()
    }

    @Test fun `without a speed it says how to get one, and until that's known nothing`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("readingSpeeds")) answer.await() }
        show()
        appears("The year")
        isGone("Your speed")
        answer.complete(Unit)
        appears("Your speed")
        page.onNodeWithText(ReadingSpeed.NOTHING_YET).assertExists()
        isGone("Quickest reads")
    }

    @Test fun `your quickest books`() {
        service.quickest = someQuickest
        show()
        appears("Quickest reads")
        page.onNodeWithText("Ranked by pages a day, so long and short books compare fairly.").assertExists()
        page.onNode(hasClickAction() and hasText("Salt Road") and hasText("357 pages in 4 days") and hasText("89 a day")).performScrollTo().performClick()
        page.onNode(hasClickAction() and hasText("40 pages in 1 day") and hasText("40 a day")).performScrollTo().performClick()
        assertEquals(listOf("book-2", "book-1"), books)
    }

    @Test fun `a few lines of your books in numbers lead to the page`() {
        service.teaser = THIS_YEAR.teaser
        show()
        appears("Your books in numbers")
        val tops = listOf("Missed a day?", "Your books in numbers", "Last 7 days").map { heading(it).place().top }
        assertEquals(tops.sorted(), tops)
        page.onNodeWithText("You read most in 2026").assertExists()
        for (says in listOf("Fantasy: 6 books", "Most read author: Mara Ellison", "Average rating: 4.0 stars")) page.onNode(hasContentDescription(says)).assertExists()
        button("See all").performScrollTo().performClick()
        assertEquals(1, numbers)
        page.everyTargetIsBigEnough(narrow = hasContentDescription("day: ", substring = true))
    }

    @Test fun `without a finished book there are no such lines, and of all time they name no year`() {
        show()
        appears("Your speed")
        isGone("Your books in numbers")
        service.teaser = ALL_TIME.teaser?.copy(author = null, average = null)
        page.runOnUiThread { CoroutineScope(Dispatchers.Main).launch { shelf.refresh() } }
        appears("Your books in numbers")
        page.onNodeWithText("You read most").assertExists()
        page.onNode(hasContentDescription("Average rating", substring = true)).assertDoesNotExist()
    }

    @Test fun `they're asked for again when your books come again`() {
        show()
        appears("Your speed")
        service.speeds = someSpeeds
        page.runOnUiThread { CoroutineScope(Dispatchers.Main).launch { shelf.refresh() } }
        appears("Salt Road")
    }

    @Test fun `a missed day is marked as read, and taken back`() {
        show()
        appears("Missed a day?")
        appears("3 fixes left")
        day("Thursday, December 24: missed. Mark as read").performScrollTo().performClick()
        saysSo("Thursday, December 24: fixed. Undo")
        appears("2 fixes left")
        day("Thursday, December 24: fixed. Undo").performClick()
        saysSo("Thursday, December 24: missed. Mark as read")
        // A day you read isn't a button.
        page.onNode(hasContentDescription("Wednesday, December 23: read") and hasClickAction()).assertDoesNotExist()
        page.onNode(hasContentDescription("Wednesday, December 23: read")).assertExists()
    }

    @Test fun `while a day is on its way no other can go`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("fixDay")) answer.await() }
        show()
        appears("Missed a day?")
        day("Thursday, December 24: missed. Mark as read").performScrollTo().performClick()
        page.waitForIdle()
        day("Thursday, December 24: missed. Mark as read").assertIsNotEnabled()
        day("Saturday, December 26: fixed. Undo").assertIsNotEnabled()
        answer.complete(Unit)
        saysSo("Thursday, December 24: fixed. Undo")
        day("Saturday, December 26: fixed. Undo").assertIsEnabled()
    }

    @Test fun `with no fixes left a day can only be taken back`() {
        service.stats = someStats.copy(streakFix = someStats.streakFix!!.copy(left = 0))
        show()
        appears("No fixes left for now")
        day("Thursday, December 24: missed. Mark as read").assertIsNotEnabled()
        day("Saturday, December 26: fixed. Undo").assertIsEnabled()
    }

    @Test fun `a refusal is said in the card`() {
        service.before = { if (it.startsWith("fixDay")) throw BackendError(400, "P0001", "too_old") }
        show()
        appears("Missed a day?")
        day("Thursday, December 24: missed. Mark as read").performScrollTo().performClick()
        appears("You can fix a day from the past week.")
    }

    @Test fun `who never logged anything has no day to fix`() {
        service.stats = someStats.copy(hasActivity = false, rings = emptyList())
        show()
        appears("Last 7 days")
        isGone("Missed a day?")
        isGone("Daily rings")
    }

    @Test fun `numbers that don't come can be asked for again`() {
        service.before = { throw BackendError(null, "offline", "") }
        show()
        appears("Couldn't load your stats")
        service.before = {}
        button("Try again").performClick()
        appears("Last 7 days")
        isGone("Couldn't load your stats")
    }

    @Test fun `numbers from last time say so`() {
        val copies = copiesHere()
        runBlocking { copies.write(ME, "stats", ReadingStats.serializer(), someStats) }
        service.before = { if (it.startsWith("stats")) throw BackendError(503, "", "") }
        show(copies)
        appears("Last 7 days")
        appears("These may be out of date. Couldn't load your stats.")
    }

    @Test fun `until they come it says it's loading`() {
        service.before = { CompletableDeferred<Unit>().await() }
        show()
        saysSo("Loading your stats")
    }

    @Test @Config(qualifiers = "w700dp-h960dp-xhdpi")
    fun `from 600 wide the year stands beside today and the week`() {
        show()
        appears("The year")
        assertTrue(heading("The year").place().left > heading("Daily rings").place().right)
        assertTrue(heading("The year").place().top < heading("Last 7 days").place().top)
        page.everyTargetIsBigEnough(narrow = hasContentDescription("day: ", substring = true))
    }

    /** From one column to two, or back. */
    private fun turned(to: Dp) {
        width = to
        turn.emulateSavedInstanceStateRestore()
        page.waitForIdle()
    }

    @Test @Config(qualifiers = "w891dp-h1200dp-xhdpi")
    fun `a picture stays open when the phone is turned`() {
        width = 411.dp
        show()
        appears("Share as a picture")
        button(Moment.Streak(5).label).performScrollTo().performClick()
        appears("Share as picture")
        turned(891.dp)
        appears("Share as picture")
        turned(411.dp)
        appears("Share as picture")
        assertEquals("not drawn twice", 1, service.asked.count { it.startsWith("picture") })
    }

    @Test @Config(qualifiers = "w891dp-h1200dp-xhdpi")
    fun `a month's choices stay as they were when the phone is turned`() {
        width = 411.dp
        service.wraps = listOf(WrapMonth("2026-12", "December 2026", listOf(WrapLine("pages", "90 pages read"), WrapLine("days", "2 days reading"))))
        show()
        appears("Share as a picture")
        button(MonthWraps.TITLE).performScrollTo().performClick()
        appears("90 pages read")
        page.onNode(isToggleable() and hasText("90 pages read")).performSemanticsAction(SemanticsActions.OnClick)
        turned(891.dp)
        appears("90 pages read")
        page.onNode(isToggleable() and hasText("90 pages read")).assertIsOff()
    }

    @Test fun `with large text the tiles and the facts go under each other`() {
        RuntimeEnvironment.setFontScale(2f)
        show()
        appears("THIS WEEK")
        assertTrue(page.onNode(hasText("STREAK") and hasText("5")).place().bottom <= page.onNode(hasText("THIS WEEK") and hasText("55")).place().top)
        page.everyTargetIsBigEnough(narrow = hasContentDescription("day: ", substring = true))
    }
}

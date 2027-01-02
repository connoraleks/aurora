package live.bookworms.app.home

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import androidx.compose.ui.unit.dp
import java.time.LocalDateTime
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.ReadingNow
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.EMMA
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.OnPeople
import live.bookworms.app.friends.SALT
import live.bookworms.app.friends.before
import live.bookworms.app.friends.withActivity
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.stats.someStats
import live.bookworms.rules.Cheer
import live.bookworms.rules.CheeredCopy
import live.bookworms.rules.CheeredLog
import live.bookworms.rules.FriendBook
import live.bookworms.rules.HomeOrder
import live.bookworms.rules.ReceivedCheer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

class FriendsNowTest : OnPeople() {
    private lateinit var home: HomeCards

    private fun show(vararg cards: String, without: List<String> = emptyList()) {
        service.home = HomeOrder.of(cards.toList(), without)
        val shelf = ShelfModel(service, copies, ME)
        val actions = BookActions(service, shelf, notes) { "2026-12-31" }
        val start = GettingStarted(service, store, yourClubs, copies, ME, notes)
        home = HomeCards(service, copies, ME, notes)
        CoroutineScope(Dispatchers.Main).launch { home.load() }
        shows {
            CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) {
                HomeScreen(
                    shelf, Me("Sam Reed", "sam"), home, actions, service::chapters, start, yearGoals(service, shelf, copies, notes), {}, {}, {}, {}, HomeFriends(activity, doors, { opened += "cheers" }, league, {}) { time }, clubs, CardClubs(service, ME), AlmostThere(service, copies, ME), {}, 0, { LocalDateTime.of(2026, 12, 31, 12, 0) }, next = {},
                ) { opened += it }
            }
        }
        until { home.known.value }
        appears("Good afternoon, Sam.")
    }

    private fun library(reading: Boolean = true) {
        service.withActivity()
        service.stats = someStats
        service.books = listOfNotNull(row("Piranesi", percent = 41.8).takeIf { reading }, row("Persuasion", percent = 10.0, updated = "2026-11-01T10:00:00Z").takeIf { reading }, row("Circe", "want_to_read"))
    }

    private val leo get() = page.onNode(hasClickAction() and hasText("Leo"))
    private val book get() = page.onNode(hasClickAction() and hasText("Piranesi"))
    private val week get() = page.onNode(hasClickAction() and hasText("This week"))
    private val cheer get() = page.onNode(hasClickAction() and hasText("Leo cheered your progress in Emma", substring = true))
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun SemanticsNodeInteraction.place() = getUnclippedBoundsInRoot()
    private fun follow(vararg all: SemanticsNodeInteraction) = all.map { it.place() }.zipWithNext { a, b -> assertTrue("$a then $b", a.bottom <= b.top) }

    @Test fun `who reads now stands under your book, with theirs and how long, and leads to their page`() {
        library()
        show()
        appears("READING NOW")
        leo.assert(hasText("Emma") and hasText("18 min"))
        follow(book, cheer, leo, week)
        page.everyTargetIsBigEnough()
        leo.performScrollTo().performClick()
        assertEquals(listOf("person leo_reads"), opened)
    }

    @Test fun `holding a friend offers their page, a message, their book and their guestbook`() {
        library()
        show()
        appears("READING NOW")
        for (choice in listOf("View profile", "Message", "View book", "Sign guestbook")) {
            leo.performSemanticsAction(SemanticsActions.OnLongClick)
            pick(choice)
        }
        assertEquals(listOf("person leo_reads", "write to leo", "book emma", "guestbook leo_reads"), opened)
    }

    @Test fun `somebody from a club has no guestbook to sign, and can't be written to`() {
        library()
        service.readers = listOf(ReadingNow(service.somebody("priya"), SALT, before(3), before(3), fromLog = true))
        show()
        appears("READING NOW")
        page.onNode(hasClickAction() and hasText("Priya")).performSemanticsAction(SemanticsActions.OnLongClick)
        appears("View book")
        assertFalse(has(hasText("Sign guestbook")) || has(hasText("Message")))
    }

    @Test fun `pulling the page down asks for friends too`() {
        library()
        service.readers = emptyList()
        show()
        appears("cheered your")
        service.withActivity()
        page.onNode(hasScrollAction() and hasAnyDescendant(isHeading() and hasText("Also reading"))).performTouchInput { swipeDown() }
        appears("READING NOW")
    }

    @Test fun `with nobody reading there's no such row`() {
        library()
        service.readers = emptyList()
        show()
        appears("cheered your")
        assertFalse(has(hasText("READING NOW")))
    }

    @Test fun `whoever stopped reading leaves while you look, and the row goes with the last`() {
        library()
        service.readers += ReadingNow(service.somebody("ana"), SALT, before(3), before(3), fromLog = true)
        show()
        appears("3m ago")
        time = NOON.plusSeconds(480)
        page.mainClock.advanceTimeBy(60_000)
        until { !has(hasClickAction() and hasText("Leo")) }
        appears("11m ago")
        time = NOON.plusSeconds(1200)
        page.mainClock.advanceTimeBy(60_000)
        goes("READING NOW")
    }

    @Test fun `with another card first the cheers stay on top, and the row stands where you put it`() {
        library()
        show("week", "current", "also", "friends")
        appears("READING NOW")
        follow(heading("Good afternoon, Sam."), cheer, week, book, heading("Also reading"), leo)
    }

    @Test fun `a Home arranged before this one keeps its order and its hidden cards`() {
        library()
        show("next", "week", "also", "current", without = listOf("week"))
        appears("READING NOW")
        follow(cheer, heading("Up next"), heading("Also reading"), book, leo)
        assertFalse(has(hasText("This week")))
        assertEquals(emptyList<String>(), service.asked.filter { it.startsWith("saveHome") })
    }

    @Test fun `switched off it's away`() {
        library()
        show(without = listOf("friends"))
        appears("cheered your")
        assertFalse(has(hasText("READING NOW")))
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `from 600 wide the usual Home has both under your book and your week`() {
        library()
        show()
        appears("READING NOW")
        assertEquals(book.place().top.value, week.place().top.value, 0.6f)
        follow(week, cheer, leo, heading("Also reading"))
        assertTrue("a cheer runs on past the book", called("Clear cheers").place().right > week.place().left)
        page.everyTargetIsBigEnough()
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `hiding only that row leaves the usual Home as it is`() {
        library()
        service.stats = ReadingStats("2026-12-31")
        service.books = service.books.filter { it.book.title != "Persuasion" }
        show(without = listOf("friends"))
        appears("Up next")
        assertTrue("with nothing else to show, that one stands beside your book", heading("Up next").place().left >= book.place().right)
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `in your own order the next card stands beside your book and what's under it`() {
        library()
        show("current", "friends", "also", "next", "week")
        appears("READING NOW")
        follow(book, cheer, leo)
        val also = heading("Also reading").place()
        assertEquals(book.place().top.value, also.top.value, 0.6f)
        assertTrue(also.left >= book.place().right && leo.place().right <= also.left)
    }

    @Test fun `between books your friends still show, under what's said in its place`() {
        library(reading = false)
        show()
        appears("READING NOW")
        follow(page.onNode(hasText("NOTHING ON THE GO")), cheer, leo, week)
    }

    private fun cheered(who: String, cheer: Cheer, minutes: Long, book: FriendBook = EMMA, log: Long = 1) = ReceivedCheer(service.somebody(who), cheer, before(minutes), log = CheeredLog(log, 40.0, book))

    @Test fun `the three newest cheers, those for one thing on one line`() {
        library()
        service.cheersGot = listOf(cheered("leo", Cheer.Fire, 1), cheered("ana", Cheer.Clap, 2), cheered("priya", Cheer.Party, 3, SALT), ReceivedCheer(service.somebody("ana"), Cheer.Clap, before(4), copy = CheeredCopy("r", book = SALT)))
        show()
        appears("Leo and Ana cheered your progress in Emma")
        appears("Priya cheered your progress in The Salt Road")
        assertFalse(has(says("your finish of")))
    }

    @Test fun `a line leads to all of them`() {
        library()
        show()
        appears("cheered your")
        cheer.performClick()
        assertEquals(listOf("cheers"), opened)
    }

    @Test fun `cleared they go at once, and for good`() {
        library()
        show()
        appears("cheered your")
        called("Clear cheers").performClick()
        goes("cheered your")
        until { service.clearedAt != null }
    }

    @Test fun `when that didn't work they're back, and it says so`() {
        library()
        show()
        appears("cheered your")
        service.before = { if (it == "clearCheers") throw lost }
        called("Clear cheers").performClick()
        until { has(hasText(BookActions.OFFLINE.substringBefore(". "), substring = true) and hasAnyAncestor(isDialog())) }
        dialog("OK").performClick()
        cheer.assertExists()
    }

    @Test fun `with large text all of it is still there to read`() {
        RuntimeEnvironment.setFontScale(2f)
        library()
        show()
        appears("READING NOW")
        assertTrue(leo.place().run { right - left } <= 372.dp)
        page.everyTargetIsBigEnough()
    }
}

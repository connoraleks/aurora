package live.bookworms.app.home

import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import java.time.Instant
import live.bookworms.app.clubs.withClubs
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.withLeague
import live.bookworms.app.stats.someStats
import live.bookworms.rules.HomeCard
import live.bookworms.rules.HomeOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** How last week's league ended, on Home's Mondays. */
class LastWeekTest : OnHome() {
    private val ended = "Last week's league"
    private val card get() = page.onNode(hasClickAction() and hasText(ended))
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun SemanticsNodeInteraction.place() = getUnclippedBoundsInRoot()

    init {
        service.withLeague()
        service.withClubs()
        service.stats = someStats
        service.readers = emptyList()
        time = Instant.parse("2026-12-28T09:00:00Z")
    }

    @Test fun `on a Monday it stands right after the book, and is one way to all of it`() {
        show()
        appears(ended)
        card.assert(hasText("Full board") and hasText("Week of Dec 21 – 27")).assert(hasContentDescription("1st: You, 640 points") and hasContentDescription("3rd: Ana, 35 points"))
        assertTrue(page.onNode(hasClickAction() and hasText("CONTINUE READING")).place().bottom <= card.place().top && card.place().bottom <= page.onNode(hasClickAction() and hasText("This week")).place().top)
        page.everyTargetIsBigEnough()
        card.performScrollTo().performClick()
        assertEquals(listOf("last week"), opened)
    }

    @Test fun `not on any other day`() {
        time = Instant.parse("2026-12-29T09:00:00Z")
        show()
        page.waitForIdle()
        assertFalse(has(hasText(ended)))
        assertFalse("league 1" in service.asked)
    }

    @Test fun `not when nobody read, nor outside the league, nor of a week before`() {
        val leagues = service.leagues
        for (change in listOf<() -> Unit>(
            { service.leagues = leagues + (1 to leagues.getValue(1).map { it.copy(row = it.row.copy(points = 0, pages = 0, finishes = 0, days = 0)) }) },
            { service.leagueJoined = false },
            { service.leagues = leagues + (1 to leagues.getValue(1).map { it.copy(row = it.row.copy(weekStart = "2026-12-14")) }) },
        )) {
            service.leagues = leagues
            service.leagueJoined = true
            change()
            if (opened.isEmpty()) show() else later { league.loadLast(force = true) }
            opened += "shown"
            until { "league 1" in service.asked }
            page.waitForIdle()
            assertFalse(has(hasText(ended)))
            service.asked.clear()
        }
        service.leagues = leagues
        later { league.loadLast(force = true) }
        appears(ended)
    }

    @Test fun `left open past midnight it comes, and is gone a day later`() {
        time = Instant.parse("2026-12-27T23:59:00Z")
        show()
        assertFalse(has(hasText(ended)))
        time = Instant.parse("2026-12-28T00:01:00Z")
        page.mainClock.advanceTimeBy(60_000)
        appears(ended)
        time = Instant.parse("2026-12-29T00:01:00Z")
        page.mainClock.advanceTimeBy(60_000)
        goes(ended)
    }

    @Test fun `it goes where you put it, or away`() {
        service.home = HomeOrder.of(listOf("week", "also", "clubs", "next", "league", "current", "friends"), emptyList())
        show()
        appears(ended)
        assertTrue(heading("Your clubs").place().bottom <= card.place().top && card.place().bottom <= page.onNode(hasClickAction() and hasText("CONTINUE READING")).place().top)
        service.asked.clear()
        later { home.save(home.order.value.showing(HomeCard.League, false)) }
        goes(ended)
    }

    @Test @Config(qualifiers = "w700dp-h1200dp-xhdpi")
    fun `switched off it's away with two columns too`() {
        service.home = HomeOrder.of(emptyList(), listOf("league"))
        show()
        later { league.loadLast() }
        until { league.known.value.last != null }
        page.waitForIdle()
        assertFalse(has(hasText(ended)))
    }

    @Test fun `a pull asks for it again`() {
        service.before = { if (it == "league 1") throw lost }
        show()
        until { "league 1" in service.asked }
        assertFalse(has(hasText(ended)))
        service.before = {}
        page.onRoot().performTouchInput { swipeDown() }
        appears(ended)
    }

    @Test @Config(qualifiers = "w700dp-h1200dp-xhdpi")
    fun `with two columns it has its own row under the book and your week`() {
        show()
        appears(ended)
        val week = page.onNode(hasClickAction() and hasText("This week")).place()
        val book = page.onNode(hasClickAction() and hasText("CONTINUE READING")).place()
        assertTrue(week.left >= book.right)
        assertTrue(card.place().top >= week.bottom && card.place().left == book.left && card.place().right == week.right)
        assertTrue(heading("Your clubs").place().top >= card.place().bottom)
    }

    @Test @Config(qualifiers = "w1000dp-h1200dp-xhdpi")
    fun `on a wide page it stands under the book, beside your clubs`() {
        show()
        appears(ended)
        val book = page.onNode(hasClickAction() and hasText("CONTINUE READING")).place()
        assertTrue(card.place().top >= book.bottom && card.place().right == book.right)
        assertTrue(heading("Your clubs").place().left >= card.place().right)
    }

    @Test @Config(qualifiers = "w700dp-h1200dp-xhdpi")
    fun `it's under the book in an order of your own too`() {
        service.home = HomeOrder.of(listOf("current", "league", "clubs", "week", "also", "friends", "next"), emptyList())
        show()
        appears(ended)
        val book = page.onNode(hasClickAction() and hasText("CONTINUE READING")).place()
        assertTrue(card.place().top >= book.bottom && card.place().right == book.right)
        assertTrue(heading("Your clubs").place().left >= card.place().right)
    }
}

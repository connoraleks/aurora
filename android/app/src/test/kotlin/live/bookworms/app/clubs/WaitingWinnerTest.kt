package live.bookworms.app.clubs

import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import live.bookworms.rules.VoteStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** What won the club's vote, on the club's own page, while it waits to be started. */
class WaitingWinnerTest : OnTide() {
    private val reads by lazy { ClubReads(service, yourClubs, club, "tide", notes) { "2026-12-31" } }
    private val meetings by lazy { MeetingsModel(service, club, yourClubs, store, "tide", ME, notes) { time } }

    private fun show(role: ClubRole = ClubRole.Owner) {
        service.withVote(VoteStatus.Closed)
        role(role)
        page()
    }

    private fun page() {
        later { yourClubs.load() }
        inRoom { ClubPage(club, reads, meetings, yourBooks, ME, clubDoors, { time }) { opened += "back" } }
        appears("Tidewater")
    }

    @Test fun `who runs the club starts it from there`() {
        show()
        appears("Hild won the vote")
        assertTrue(has(says("Up next, when you're ready")))
        page.everyTargetIsBigEnough()
        called("Start Hild").press()
        appears("Start Hild now?")
        assertTrue(has(says("The club's done with The Salt Road")) || has(says("The Salt Road")))
        assertEquals(emptyList<String>(), asked("startClubBook"))
        button("Start Hild").press()
        until { !has(says("Hild won the vote")) }
        assertEquals(listOf("startClubBook cb-hild 2027-01-28"), asked("startClubBook"))
        assertFalse(has(says("Start Hild now?")))
    }

    @Test fun `when it couldn't be started it says so, and can be left for later`() {
        show()
        called("Start Hild").press()
        appears("Start Hild now?")
        fails("startClubBook", broken)
        button("Start Hild").press()
        appears("Couldn't start that book.")
        dialog("OK").press()
        button("Not yet").press()
        until { !has(says("Start Hild now?")) }
        assertTrue(has(says("Hild won the vote")))
    }

    @Test fun `a member reads when it comes, and how the vote went`() {
        show(ClubRole.Member)
        appears("Hild won the vote")
        assertTrue(has(says("Up next, after The Salt Road")))
        assertFalse(has(says("Start Hild")))
        button("Hild won the vote").press()
        assertEquals("vote of tide", opened.last())
    }

    @Test fun `it's there also while the club reads nothing`() {
        service.withVote(VoteStatus.Closed)
        service.clubPages += "tide" to service.clubPages.getValue("tide").let { its -> its.copy(books = its.books.filter { !it.current }) }
        page()
        appears("No book picked yet")
        assertTrue(has(says("Hild won the vote")))
    }

    @Test fun `once it's read or gone, or another round was picked, there's nothing`() {
        service.withVote(VoteStatus.Voting, listOf("n-circe"))
        page()
        appears("The Salt Road")
        assertFalse(has(says("the vote")) || has(says(" is next")))
    }

    @Test fun `not knowing what won doesn't make the page old`() {
        fails("lastPick", broken)
        show()
        appears("The Salt Road")
        assertFalse(has(says("out of date")) || has(says("Hild won the vote")))
    }

    @Test fun `without a connection it's still known`() {
        service.withVote(VoteStatus.Closed)
        later { club.load() }
        until { club.page.value.pick != null }
        val again = ClubModel(service, yourClubs, copies, ME, "tide")
        service.before = { throw lost }
        later { again.load() }
        until { again.page.value.club != null }
        assertEquals(club.page.value.pick, again.page.value.pick)
    }

    @Test @Config(fontScale = 2f) fun `at the largest text it still fits`() {
        show()
        appears("Hild won the vote")
        page.everyTargetIsBigEnough()
    }
}

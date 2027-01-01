package live.bookworms.app.home

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCard
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.NextMeeting
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.rules.BookPerson
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** The club that reads the book on Home's first card. */
class CardClubTest : OnHome() {
    init {
        service.bookPeople = listOf(BookPerson("ana", "ana_reads", "Ana Reyes", status = "reading", percent = 71.4), BookPerson("leo", "leo_reads", "Leo Park", status = "reading", percent = 12.0))
    }

    private val salt get() = service.clubCards.getValue("tide")
    private fun card(change: (ClubCard) -> ClubCard) {
        service.clubCards += "tide" to change(salt)
    }

    private fun finishBy(day: String?) {
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(books = club.books.map { it.copy(finishBy = day) }) }
    }

    private fun isThere(says: String) = has(hasClickAction() and hasContentDescription(says))
    private fun comes(says: String) = until { isThere(says) }
    private fun pull() = page.onNode(hasText("CONTINUE READING")).performTouchInput { swipeDown(startY = centerY, endY = centerY + 900f, durationMillis = 600) }
    private fun asked(what: String) = service.asked.filter { it.startsWith(what) }

    @Test fun `who is where, when it meets, and the way to it`() {
        show()
        comes("Ana Reyes 71%, You 41%, Leo Park 12%. Your club meets Thu, Jan 7")
        page.onNode(hasClickAction() and hasContentDescription("Your club meets", substring = true)).performSemanticsAction(SemanticsActions.OnClick)
        page.onNode(hasClickAction() and hasText("CONTINUE READING")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("club tide", "salt"), opened)
        assertTrue("it meets, so nobody asks for a day", asked("clubFinishDay").isEmpty())
        page.everyTargetIsBigEnough()
    }

    @Test fun `without a meeting it's the day to finish by, as long as that hasn't passed`() {
        card { it.copy(meeting = null) }
        finishBy("2027-01-16")
        show()
        comes("Ana Reyes 71%, You 41%, Leo Park 12%. Your club finishes by Jan 16")
        finishBy("2026-12-30")
        pull()
        comes("Ana Reyes 71%, You 41%, Leo Park 12%. With Tidewater")
    }

    @Test fun `you're where your library says, as soon as you log`() {
        show()
        comes("Ana Reyes 71%, You 41%, Leo Park 12%. Your club meets Thu, Jan 7")
        val before = asked("clubPlaces").size
        service.books = service.books.map { it.copy(percent = 80.0) }
        later { yourBooks.refresh() }
        comes("You 80%, Ana Reyes 71%, Leo Park 12%. Your club meets Thu, Jan 7")
        assertEquals(before, asked("clubPlaces").size)
    }

    @Test fun `alone in it there's no line to be on`() {
        service.places = mapOf("cb-salt" to listOf(ClubPlace(ME, 41.0)))
        show()
        comes("Your club meets Thu, Jan 7")
    }

    @Test fun `somebody whose page you can't see has no name`() {
        service.bookPeople = service.bookPeople.drop(1)
        show()
        comes("A clubmate 71%, You 41%, Leo Park 12%. Your club meets Thu, Jan 7")
    }

    @Test fun `what can't be asked stays, and at first it's only which club`() {
        card { it.copy(meeting = null) }
        finishBy("2027-01-16")
        service.before = { if (it.startsWith("clubPlaces") || it.startsWith("clubFinishDay") || it.startsWith("bookPeople")) throw BackendError(null, "offline", "") }
        show()
        comes("With Tidewater")
        service.before = {}
        pull()
        comes("Ana Reyes 71%, You 41%, Leo Park 12%. Your club finishes by Jan 16")
        service.before = { if (it.startsWith("clubPlaces") || it.startsWith("clubFinishDay") || it.startsWith("bookPeople")) throw BackendError(null, "offline", "") }
        val before = asked("clubPlaces").size
        pull()
        until { asked("clubPlaces").size > before }
        page.waitForIdle()
        assertTrue(isThere("Ana Reyes 71%, You 41%, Leo Park 12%. Your club finishes by Jan 16"))
    }

    @Test fun `of two clubs on it, the one that meets first`() {
        service.clubs += MyClub("moss", "Moss & Ink", ClubRole.Member, 2)
        service.clubCards += "moss" to ClubCard("moss", salt.book, "cb-moss", readers = 9, meeting = NextMeeting("m-2", "2027-01-05T19:00:00+00:00", "America/New_York"))
        service.places += "cb-moss" to listOf(ClubPlace("leo", 30.0))
        show()
        comes("You 41%, Leo Park 30%. Your club meets Tue, Jan 5")
        assertTrue(asked("clubPlaces cb-salt").isEmpty())
    }

    @Test fun `once you've left it's off the card`() {
        show()
        comes("Ana Reyes 71%, You 41%, Leo Park 12%. Your club meets Thu, Jan 7")
        service.clubs = service.clubs.filter { it.id != "tide" }
        later { yourClubs.load(force = true) }
        until { !has(hasContentDescription("Your club meets", substring = true)) }
        assertTrue(has(hasText("CONTINUE READING")))
    }

    @Test fun `it's about the book on the card`() {
        service.books += row("Emma", percent = 5.0, updated = "2026-12-31T10:00:00Z").copy(lastActiveAt = "2026-12-31T10:00:00Z")
        show()
        page.waitForIdle()
        assertTrue(has(hasText("CONTINUE READING") and hasText("Emma")))
        assertTrue(asked("clubPlaces").isEmpty())
        assertFalse(has(hasContentDescription("Your club meets", substring = true)))
        service.books = service.books.filter { it.book.title != "Emma" }
        later { yourBooks.refresh() }
        comes("Ana Reyes 71%, You 41%, Leo Park 12%. Your club meets Thu, Jan 7")
    }

    @Test fun `nothing stands there before it's known`() {
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("clubPlaces")) hold.await() }
        show()
        until { asked("clubPlaces").isNotEmpty() }
        assertFalse(has(hasContentDescription("With Tidewater")) || has(hasContentDescription("Your club meets", substring = true)))
        hold.complete(Unit)
        comes("Ana Reyes 71%, You 41%, Leo Park 12%. Your club meets Thu, Jan 7")
    }

    @Config(fontScale = 2f)
    @Test fun `with large text`() {
        show()
        comes("Ana Reyes 71%, You 41%, Leo Park 12%. Your club meets Thu, Jan 7")
        page.everyTargetIsBigEnough()
    }

    @Config(qualifiers = "w800dp-h1000dp-xhdpi")
    @Test fun `on a wide page, beside your week`() {
        show()
        comes("Ana Reyes 71%, You 41%, Leo Park 12%. Your club meets Thu, Jan 7")
        page.everyTargetIsBigEnough()
    }
}

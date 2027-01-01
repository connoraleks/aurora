package live.bookworms.app.clubs

import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.CoverOption
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** What the club shows for a book, chosen by who runs it. */
class ClubCoverTest : OnDiscussion() {
    private fun cover(n: Int) = "https://covers.example/$n.jpg"
    private fun shows(n: Int?) = talk { it.copy(book = it.book.copy(coverUrl = n?.let(::cover))) }

    init {
        service.covers = listOf(
            CoverOption(cover(1), "Harbor Press · 2021 · Paperback", "eng", recommended = true), CoverOption(cover(2), "Harbor Press · 2020 · Hardcover", "eng", current = true), CoverOption(cover(3), "Otava · 2021", "fin"),
        )
        shows(1)
    }

    private fun choose() {
        show()
        appears(first)
        to("Club cover art").press()
        appears("What Tidewater shows for The Salt Road. It follows the owner's cover art until you pick one.")
    }

    @Test fun `what the club shows is the current one, whatever you have`() {
        choose()
        appears("Otava · 2021 · fin")
        page.onNode(hasContentDescription("Current, Harbor Press · 2021 · Paperback")).assertIsNotEnabled()
        page.onNode(hasClickAction() and hasContentDescription("Harbor Press · 2020 · Hardcover")).assertIsEnabled()
        assertFalse("no picture of yours goes to a club", has(says("Upload your own")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `another one is picked, and it follows the owner's again`() {
        choose()
        appears("Otava · 2021 · fin")
        called("Otava · 2021 · fin").press()
        goes("It follows the owner's cover art")
        until { model.page.value.talk?.book?.coverUrl == cover(3) }
        to("Club cover art").press()
        appears("Current, Otava · 2021 · fin")
        button("Follow the owner's cover art").press()
        goes("It follows the owner's cover art")
        until { model.page.value.talk?.book?.coverUrl == null }
        assertEquals(listOf("setClubCover cb-salt ${cover(3)}", "setClubCover cb-salt null"), asked("setClubCover"))
    }

    @Test fun `a no is said, and the old one stays`() {
        choose()
        appears("Otava · 2021 · fin")
        fails("setClubCover", broken)
        called("Otava · 2021 · fin").press()
        appears("Couldn't change the cover.")
        assertEquals(cover(1), model.page.value.talk?.book?.coverUrl)
    }

    @Test fun `who doesn't run the club anymore hears so`() {
        choose()
        appears("Otava · 2021 · fin")
        role(ClubRole.Member)
        fails("setClubCover", BackendError(403, ClubCareBackend.NOT_YOURS, "no"))
        called("Otava · 2021 · fin").press()
        appears("Only club admins can choose the club's cover.")
        dialog("OK").press()
        goes("Club cover art")
    }

    @Test fun `a member can't choose it`() {
        role(ClubRole.Member)
        show()
        appears(first)
        assertFalse(has(says("Club cover art")))
    }

    @Test fun `it comes back after the phone turned`() {
        choose()
        appears("Otava · 2021 · fin")
        turn.emulateSavedInstanceStateRestore()
        appears("Otava · 2021 · fin")
        assertEquals("they're still there", 1, asked("coverOptions").size)
        assertTrue(has(hasText("Follow the owner's cover art")))
    }
}

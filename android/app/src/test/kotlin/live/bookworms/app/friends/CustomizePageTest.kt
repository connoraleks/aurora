package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performClick
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.Look
import live.bookworms.app.data.MyPage
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.SavedTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.rules.Bookplate
import live.bookworms.rules.Favorites
import live.bookworms.rules.Keepsake
import live.bookworms.rules.PagePanels
import live.bookworms.rules.Panel
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.Prompt
import live.bookworms.rules.PromptAnswer
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Customize your page: what each step is about, and what's chosen there now. */
class CustomizePageTest : OnYourPage() {
    private fun rows() = PageStep.entries.map { line(it.title).fetchSemanticsNode().config[SemanticsProperties.Text].drop(1).joinToString { words -> words.text } }

    @Test fun `each step says what's chosen there now, in one stop`() {
        service.books = listOf(row("Emma", "finished", rating = 9).copy(review = "Sharp and kind."), row("Dune"))
        service.mine = listOf(MyShelf("f", "Favorites"))
        service.look = Look("night")
        service.theme = SavedTheme("library", "amber", "serif")
        service.themeBook = GlowBook("dune", "Dune", null)
        service.built = ShelfLook(ShelfStyle.Oak, keepsakes = listOf(Keepsake.Plant, Keepsake.Mug))
        service.profile = service.profile.copy(genres = listOf("Fantasy"))
        service.bookplate = Bookplate(PlateFrame.Round, PlateInk.Navy, PlateMotif.Cat)
        service.myPage = MyPage(
            "Rereading Emma", "${before(60)}", top = listOf("Emma", "Circe", "Dune").map { SpaceBook(it, it) }, favorites = Favorites(listOf("Jane Austen", "Madeline Miller"), listOf("Dune")),
            answers = listOf(PromptAnswer(Prompt.Snack, "Toast"), PromptAnswer(Prompt.Where, "The bath")), reviewId = "Emma", shelfId = "f", panels = PagePanels(hidden = listOf(Panel.Guestbook, Panel.Quotes)),
        )
        customize()
        appears("Rereading Emma")
        until { has(hasText("Emma, Favorites")) && has(hasText("Night, Old library, Dune")) && has(hasText("Oak, 2 keepsakes")) }
        assertEquals(listOf("Rereading Emma", "On", "Night, Old library, Dune", "Oak, 2 keepsakes", "3 of 8", "4 picked", "2 answered", "Emma, Favorites", "10 of 12 showing"), rows())
        assertTrue(has(isHeading() and hasText("Customize your page")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `and None where nothing is`() {
        service.look = Look("paper")
        customize()
        appears("12 of 12 showing")
        until { has(hasText("Paper, Book Worms")) }
        assertEquals(listOf("None", "None", "Paper, Book Worms", "None", "None", "None", "None", "None", "12 of 12 showing"), rows())
    }

    @Test fun `a status nobody sees anymore says so`() {
        service.myPage = MyPage("Rereading Emma", "${before(8 * 24 * 60)}")
        customize()
        appears("Not showing anymore")
        assertEquals("Not showing anymore", rows().first())
    }

    @Test fun `but a pinned one stays, however old`() {
        service.myPage = MyPage("Rereading Emma", "${before(8 * 24 * 60)}", pinned = true)
        customize()
        appears("Rereading Emma")
    }

    @Test fun `a review whose words are gone and a shelf that's gone aren't chosen`() {
        service.books = listOf(row("Emma", "finished"))
        service.myPage = MyPage(reviewId = "Emma", shelfId = "gone")
        customize()
        appears("12 of 12 showing")
        until { rows()[7] == "None" }
    }

    @Test fun `a step opens over the page, which has it as soon as it's saved`() {
        customize()
        appears("12 of 12 showing")
        line("Status line").performClick()
        until { step == PageStep.Status }
        appears("Pin it so it stays")
        write("Your status", "Up late")
        assertEquals(listOf("""savePage {"status_text":"Up late","status_pinned":false}"""), save())
        until { rows().first() == "Up late" }
    }

    @Test fun `it says when it couldn't be loaded, and tries again`() {
        service.before = { if (it == "myPage") throw lost }
        customize()
        appears("Couldn't load your page. Check your connection and try again.")
        assertFalse(has(hasText("Status line")))
        service.before = {}
        button("Try again").performClick()
        appears("12 of 12 showing")
        assertFalse(has(hasText("Try again")))
    }

    @Test fun `Back leaves`() {
        customize()
        page.onNode(hasContentDescription("Back")).performClick()
        assertEquals(1, backs)
    }
}

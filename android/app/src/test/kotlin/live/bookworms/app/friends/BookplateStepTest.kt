package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Me
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import live.bookworms.rules.Bookplate
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private const val MAKE = "Make a bookplate"
private const val REMOVE = "Remove bookplate"

/** The Bookplate step of Customize your page. */
class BookplateStepTest : OnYourPage() {
    private val cat = Bookplate(PlateFrame.Seal, PlateInk.Navy, PlateMotif.Cat, "SR")

    private fun opened(plate: Bookplate? = cat) {
        service.bookplate = plate
        service.profile = service.profile.copy(displayName = "Sam Reed")
        open(PageStep.Bookplate, if (plate == null) MAKE else REMOVE)
    }

    /** What the largest one is now, by what's read out. */
    private fun plate(words: String) = until { has(hasContentDescription("Bookplate: $words")) }
    private fun choice(name: String) = page.onNode(hasClickAction() and (hasContentDescription(name) or hasText(name)))
    private fun take(name: String) = choice(name).performSemanticsAction(SemanticsActions.OnClick)
    private fun picked() = page.onAllNodes(isSelected()).fetchSemanticsNodes().map { it.config.getOrNull(SemanticsProperties.ContentDescription)?.single() ?: "${it.config[SemanticsProperties.Text].single()}" }
    private fun type(words: String) = field("Initials").performTextReplacement(words)

    @Test fun `without one there are samples, and yours starts with your initials`() {
        opened(null)
        assertFalse(has(hasText("Shape")))
        button("Save").assertIsNotEnabled()
        page.everyTargetIsBigEnough()
        button(MAKE).performClick()
        plate("open book, initials S R")
        assertEquals(listOf("Round", "Oxblood", "Open book"), picked())
        assertEquals(listOf("""saveBookplate {"frame":"round","ink":"oxblood","motif":"book","initials":"SR"}"""), save())
    }

    @Test fun `shape, ink, drawing and initials`() {
        opened()
        assertEquals(listOf("Seal", "Navy", "Cat"), picked())
        page.everyTargetIsBigEnough()
        take("Plate")
        take("Rust")
        take("Lighthouse")
        plate("lighthouse, initials S R")
        assertEquals(listOf("Plate", "Rust", "Lighthouse"), picked())
        type("j")
        plate("lighthouse, initials J")
        assertEquals(listOf("""saveBookplate {"frame":"plate","ink":"rust","motif":"lighthouse","initials":"J"}"""), save())
    }

    @Test fun `every ink and every drawing can be picked`() {
        opened()
        for (ink in PlateInk.entries) choice(ink.label).assertExists()
        for (motif in PlateMotif.entries) choice(motif.label).assertExists()
    }

    @Test fun `initials are three capitals and digits, whatever is typed`() {
        opened()
        type("élan 1")
        plate("cat, initials E L A")
        field("Initials").assert(hasText("ELA"))
        type("🐛")
        plate("cat")
        assertEquals(listOf("""saveBookplate {"frame":"seal","ink":"navy","motif":"cat"}"""), save())
    }

    @Test fun `without a drawing and without initials there's nothing to print`() {
        opened()
        take("None, initials only")
        plate("initials S R")
        button("Save").assertIsEnabled()
        type("")
        appears("Pick a drawing or type your initials.")
        button("Save").assertIsNotEnabled()
        type("ass")
        appears("Pick different initials.")
        button("Save").assertIsNotEnabled()
        type("AB")
        page.waitForIdle()
        assertFalse(has(hasText("Pick different initials.")))
        assertEquals(listOf("""saveBookplate {"frame":"seal","ink":"navy","initials":"AB"}"""), save())
    }

    @Test fun `closing with initials that can't be printed offers no way to save them`() {
        opened()
        type("ass")
        appears("Pick different initials.")
        page.onNode(hasContentDescription("Cancel")).performClick()
        until { has(hasText("Discard what you wrote?")) }
        page.onAllNodesWithText("Save").fetchSemanticsNodes().let { assertEquals("only the sheet's own, which waits", 1, it.size) }
    }

    @Test fun `it can be removed, and made again`() {
        opened()
        tap(REMOVE)
        appears(MAKE)
        button("Save").assertIsEnabled()
        tap(MAKE)
        plate("open book, initials S R")
        tap(REMOVE)
        appears(MAKE)
        assertEquals(listOf("saveBookplate null"), save())
    }

    @Test fun `taken back, nothing changed`() {
        opened()
        take("Rust")
        button("Save").assertIsEnabled()
        take("Navy")
        button("Save").assertIsNotEnabled()
    }

    @Test fun `your picture is drawn again with it, and Save stays there when only that failed`() {
        service.me = Me("Sam Reed", "sam", "https://pictures.example/bookplate-1.png")
        opened()
        take("Rust")
        service.before = { if (it.startsWith("setAvatar")) throw BackendError(null, "offline", "") }
        button("Save").performClick()
        appears("Your bookplate is saved, but your picture isn't. ${BookActions.OFFLINE}")
        button("Save").assertIsEnabled()
        service.before = {}
        service.asked.clear()
        button("Save").performClick()
        until { step == null }
        assertEquals(emptyList<String>(), sent)
        assertTrue(service.asked.any { it.startsWith("setAvatar bookplate-") })
    }

    @Test fun `one that didn't save says so and stays as you made it`() {
        opened()
        take("Rust")
        service.before = { if (it.startsWith("saveBookplate")) throw BackendError(500, "XX000", "no") }
        button("Save").performClick()
        appears(BookActions.DIDNT_SAVE)
        assertTrue("Rust" in picked())
    }

    @Test fun `it says where it shows`() {
        opened()
        assertTrue(has(hasText("A little emblem of your own. It signs your guestbook notes and stamps the pictures you share, like your library card. To use it as your picture too, choose Change picture in Settings.")))
        assertTrue(has(SemanticsMatcher.expectValue(SemanticsProperties.ContentDescription, listOf("Ink"))))
    }
}

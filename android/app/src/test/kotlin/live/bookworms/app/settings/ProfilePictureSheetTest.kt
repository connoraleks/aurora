package live.bookworms.app.settings

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import live.bookworms.rules.Bookplate
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.StarterPicture
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private const val ADD = "Add a picture"
private const val CHANGE = "Change picture"
private const val REMOVE = "Remove picture"
private const val UPLOAD = "Upload a photo"
private const val MINE = "Use my bookplate"

/** Your picture in Settings, and the sheet to choose it in. */
class ProfilePictureSheetTest : OnSettings() {
    private val cat = Bookplate(PlateFrame.Seal, PlateInk.Navy, PlateMotif.Cat, "SR")

    /** What it is already. */
    private fun has(file: String) {
        val url = "https://pictures.example/$ME/$file"
        service.me = Me("Sam Reed", "sam", url)
        service.profile = service.profile.copy(avatarUrl = url)
    }

    private fun sheet(from: String = ADD) {
        open()
        tap(from)
        appears("Pictures")
    }

    private fun there(matcher: SemanticsMatcher) = page.onAllNodes(matcher).fetchSemanticsNodes().isNotEmpty()
    private fun shows(name: String) = until { there(hasContentDescription(name)) }
    private fun take(name: String) = called(name).performSemanticsAction(SemanticsActions.OnClick)

    /** The color, and the drawing if it's one. */
    private fun picked() = page.onAllNodes(isSelected() and SemanticsMatcher.keyIsDefined(SemanticsProperties.ContentDescription)).fetchSemanticsNodes().map { it.config[SemanticsProperties.ContentDescription].single() }.filter { it !in listOf("Home", "Library", "Search", "Social", "You") }
    private val kept get() = service.asked.filter { it.startsWith("setAvatar") }
    private fun closes() = until { !there(hasText("Pictures")) }

    @Test fun `without a picture you can add one`() {
        sheet()
        assertFalse(there(hasText(REMOVE)))
        shows("Your picture now")
        assertFalse(there(hasText(MINE)))
        button("Save").assertIsNotEnabled()
        for (color in listOf("Brick", "Amber", "Moss", "Teal", "Blue", "Plum", "Rose", "Ink")) called(color).assertExists()
        for (drawing in listOf("Bookworm", "Cat", "Owl", "Fox", "Dragon", "Ghost", "Teacup", "Reading lamp", "Sleepy moon", "Audiobook", "Mushroom house", "Book stack")) called(drawing).assertExists()
        assertEquals("the color your own first picture has", listOf(StarterPicture.of(ME).color.replaceFirstChar(Char::uppercase)), picked())
        page.everyTargetIsBigEnough()
    }

    @Test fun `a drawing in a color is saved once, and Settings has it at once`() {
        sheet()
        take("Fox")
        take("Teal")
        shows("Fox on teal")
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setAvatar")) slow.await() }
        val press = button("Save").fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread { repeat(2) { assertTrue(press()) } }
        page.waitForIdle()
        slow.complete(Unit)
        closes()
        assertEquals(1, kept.size)
        assertTrue(kept.single(), Regex("setAvatar ready-fox-teal-[0-9]+\\.png").matches(kept.single()))
        appears(CHANGE)
        appears(REMOVE)
        tap(CHANGE)
        shows("Fox on teal")
        assertEquals(listOf("Teal", "Fox"), picked())
        button("Save").assertIsNotEnabled()
    }

    @Test fun `it opens on the drawing you have, and only another one can be saved`() {
        has("ready-owl-rose-1.png")
        sheet(CHANGE)
        assertEquals(listOf("Rose", "Owl"), picked())
        button("Save").assertIsNotEnabled()
        take("Ink")
        button("Save").assertIsEnabled()
        take("Rose")
        button("Save").assertIsNotEnabled()
    }

    @Test fun `your bookplate can be your picture`() {
        service.bookplate = cat
        sheet()
        appears(MINE)
        button(MINE).performClick()
        shows("Bookplate: cat, initials S R")
        button(MINE).assertIsPicked()
        button("Save").performClick()
        closes()
        assertTrue(kept.single(), Regex("setAvatar bookplate-[0-9]+\\.png").matches(kept.single()))
        tap(CHANGE)
        shows("Bookplate: cat, initials S R")
        button("Save").assertIsNotEnabled()
    }

    @Test fun `your bookplate can be drawn again when the picture is one from before`() {
        service.bookplate = cat
        has("bookplate-1.png")
        sheet(CHANGE)
        shows("Bookplate: cat, initials S R")
        button("Save").assertIsNotEnabled()
        button(MINE).performClick()
        button("Save").performClick()
        closes()
        assertTrue(kept.single(), Regex("setAvatar bookplate-[0-9]+\\.png").matches(kept.single()))
    }

    @Test fun `a photo is yours once it's saved, and it stays while the phone turns`() {
        sheet()
        gallery.opening = CompletableDeferred()
        button(UPLOAD).performClick()
        appears("Opening…")
        button("Opening…").assertIsNotEnabled()
        gallery.opening.complete(Unit)
        shows("Your photo")
        turn.emulateSavedInstanceStateRestore()
        shows("Your photo")
        assertEquals(emptyList<String>(), kept)
        button("Save").performClick()
        closes()
        assertTrue(kept.single(), Regex("setAvatar [0-9]+\\.jpg").matches(kept.single()))
        assertArrayEquals(gallery.photo!!.jpeg, service.picture!!.bytes)
    }

    @Test fun `picking something else while the photo opens leaves the photo out`() {
        sheet()
        gallery.opening = CompletableDeferred()
        button(UPLOAD).performClick()
        appears("Opening…")
        take("Cat")
        appears(UPLOAD)
        gallery.opening.complete(Unit)
        page.waitForIdle()
        assertTrue("Cat" in picked())
        assertFalse(there(hasContentDescription("Your photo")))
        button("Save").assertIsEnabled()
    }

    @Test fun `a photo that can't be opened says so, and leaving the gallery changes nothing`() {
        sheet()
        take("Cat")
        gallery.photo = null
        button(UPLOAD).performClick()
        appears("Couldn't open that photo. Try another one.")
        assertTrue("Cat" in picked())
        gallery.picked = null
        button(UPLOAD).performClick()
        page.waitForIdle()
        assertTrue("Cat" in picked())
        take("Owl")
        assertFalse(there(hasText("Couldn't open that photo. Try another one.")))
    }

    @Test fun `one that didn't save says so, and stays to be tried again`() {
        sheet()
        take("Cat")
        service.before = { if (it.startsWith("setAvatar")) throw BackendError(null, "offline", "") }
        button("Save").performClick()
        appears("Couldn't save your picture. ${BookActions.OFFLINE}")
        assertTrue("Cat" in picked())
        service.before = {}
        button("Save").performClick()
        closes()
        appears(CHANGE)
    }

    @Test fun `closing with another one asks, and what you left isn't there the next time`() {
        sheet()
        take("Cat")
        called("Cancel").performClick()
        appears("Save your changes?")
        dialog("Discard").performClick()
        closes()
        assertEquals(emptyList<String>(), kept)
        tap(ADD)
        appears("Pictures")
        shows("Your picture now")
        assertFalse("Cat" in picked())
    }

    @Test fun `it can be removed`() {
        has("7.jpg")
        open()
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setAvatar")) slow.await() }
        tap(REMOVE)
        appears("Removing…")
        button("Removing…").assertIsNotEnabled()
        button(CHANGE).assertIsNotEnabled()
        slow.complete(Unit)
        appears(ADD)
        assertFalse(there(hasText(REMOVE)))
        assertEquals(listOf("setAvatar none"), kept)
    }

    @Test fun `one that can't be removed says so there, or in a note once you left`() {
        has("7.jpg")
        open()
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setAvatar")) { slow.await(); throw BackendError(500, "XX000", "no") } }
        tap(REMOVE)
        slow.complete(Unit)
        appears("Couldn't remove your picture. Try again.")
        val again = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setAvatar")) { again.await(); throw BackendError(500, "XX000", "no") } }
        tap(REMOVE)
        goes("Couldn't remove your picture.")
        page.runOnIdle { places.back() }
        goes(REMOVE)
        again.complete(Unit)
        appears("Couldn't remove your picture. Try again.")
    }

    private fun androidx.compose.ui.test.SemanticsNodeInteraction.assertIsPicked() = assertTrue(fetchSemanticsNode().config[SemanticsProperties.Selected])
}

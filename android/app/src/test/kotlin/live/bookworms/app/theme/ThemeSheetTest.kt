package live.bookworms.app.theme

import androidx.activity.ComponentActivity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.Look
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedTheme
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.rules.ThemeChoices
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class ThemeSheetTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply {
        look = Look("night", "cover", 80)
        books = listOf(row("Emma", updated = "2026-12-01T10:00:00Z"), row("Dracula", updated = "2026-12-20T10:00:00Z"))
    }
    private val copies = copiesHere()
    private val themes = AppThemeStore(service, copies)
    private val notes = Notes()
    private val turn = StateRestorationTester(page)
    private var open by mutableStateOf(true)
    private val sent get() = service.asked.filter { it.startsWith("save") }

    private fun show(there: String = "Heading font") {
        val shelf = ShelfModel(service, copies, ME)
        val looks = ShelfLooks(service, copies, ME, notes)
        val model = ThemeModel(service, themes, ME, notes)
        turn.setContent { BookWormsTheme { if (open) ThemeSheet(model, shelf, looks, notes) { open = false } } }
        appears(there)
    }

    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun there(words: String) = page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty()
    private fun appears(words: String) = until { there(words) }
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun tap(name: String) = button(name).performScrollTo().performClick()
    private fun called(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun row(name: String, color: String) = page.onNode(hasText(name) and hasClickAction() and SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, color)).assertExists()
    private val strength get() = hasContentDescription("Glow strength")
    private val field get() = page.onNode(hasSetTextAction())

    /** Saves, and the sheet goes. */
    private fun save(): List<String> {
        button("Save").performClick()
        until { !open }
        return sent
    }

    @Test fun `Night or Paper shows in the sheet as you pick it, and in the app once it's saved`() {
        show()
        tap("Paper")
        button("Paper").assertIsSelected()
        assertEquals("night", themes.shown.value.look.theme)
        assertEquals(listOf("""saveLook {"theme":"paper"}"""), save())
        assertEquals("paper", themes.shown.value.look.theme)
    }

    @Test fun `a ready-made theme brings its font, and leaves your cards`() {
        service.theme = SavedTheme(cards = "plain")
        show()
        tap("Old library")
        button("Old library").assertIsSelected()
        button("Solid").assertIsSelected()
        assertEquals(1, save().size)
        val saved = service.worn.theme
        assertEquals(ThemeChoices.ready.first { it.label == "Old library" }, ThemeChoices.ready(saved))
        assertEquals("plain", saved.cards)
    }

    @Test fun `your own colors are there when you come back from a ready-made theme, and the font stays`() {
        service.theme = SavedTheme("custom", "custom", "mono", backdropColor = "#123456", accentColor = "#e53935")
        show()
        button("Your own").assertIsSelected()
        tap("Old library")
        val font = ThemeChoices.ready.first { it.label == "Old library" }.font
        tap("Your own")
        assertEquals(1, save().size)
        with(service.worn.theme) {
            assertEquals("#123456", backdropColor)
            assertEquals("#e53935", accentColor)
            assertEquals(font, this.font)
        }
    }

    @Test fun `a color of your own is picked from its row`() {
        show()
        tap("Backdrop")
        page.onNode(hasContentDescription("Red") and hasClickAction()).performScrollTo().performClick()
        called("Close").performClick()
        until { page.onAllNodes(hasSetTextAction()).fetchSemanticsNodes().isEmpty() }
        row("Backdrop", "Red")
        assertEquals(listOf("""saveTheme {"backdrop":"custom","backdrop_color":"#e53935"}"""), save())
    }

    @Test fun `cards of your own color have a row for it`() {
        show()
        page.onNode(hasText("Card color")).assertDoesNotExist()
        page.onNode(hasClickAction() and hasText("Custom")).performScrollTo().performClick()
        appears("Card color")
        assertEquals(listOf("""saveTheme {"card_style":"custom","card_color":"${ThemeChoices.CUSTOM_CARD}"}"""), save())
    }

    @Test fun `the glow has no strength when it's off`() {
        show()
        page.onNode(strength).performScrollTo().performSemanticsAction(SemanticsActions.SetProgress) { it(120f) }
        page.onNode(strength and SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "120%")).assertExists()
        tap("Off")
        page.onNode(strength).assertDoesNotExist()
        tap("Calm")
        page.onNode(strength and SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "120%")).assertExists()
        assertEquals(listOf("""saveLook {"backdrop_style":"calm","backdrop_intensity":120}"""), save())
    }

    @Test fun `it says which book your theme glows with, or how to have one`() {
        service.theme = SavedTheme("rain", "sky", "sans")
        service.glow = listOf(GlowBook("one", "The Lantern Keeper"))
        show()
        appears(ThemeChoices.glowLine("The Lantern Keeper", true))
        tap("Off")
        until { !there(ThemeChoices.glowLine("The Lantern Keeper", true)) }
    }

    @Test fun `without a book it says how to have one`() {
        service.theme = SavedTheme("rain", "sky", "sans")
        show()
        appears(ThemeChoices.glowLine(null, true))
        page.onNode(hasText("Use these colors across the app") and hasClickAction()).performScrollTo().performClick()
        appears(ThemeChoices.glowLine(null, false))
        assertEquals(listOf("""saveTheme {"app_wide":false}"""), save())
    }

    @Test fun `a theme book is picked from your library, with a line about it, and taken away`() {
        show()
        tap("Pick from your library")
        appears("Search your library")
        page.onNode(hasClickAction() and hasContentDescription("Dracula", substring = true)).performClick()
        until { !there("Search your library") && there("Dracula") }
        field.performScrollTo().performTextReplacement("Bats, " + "x".repeat(200))
        button("Save").performClick()
        until { !open }
        assertEquals("book-Dracula", service.themeBook?.id)
        assertEquals(140, service.themeNote.length)

        page.runOnUiThread { open = true }
        appears("Remove")
        tap("Remove")
        appears("Pick from your library")
        button("Save").performClick()
        until { !open }
        assertEquals(null, service.themeBook)
        assertEquals("", service.themeNote)
    }

    @Test fun `leaving with changes asks, and Save there saves`() {
        show()
        tap("Paper")
        called("Cancel").performClick()
        appears("Save your changes?")
        page.onAllNodes(hasText("Save") and hasClickAction()).onLast().performClick()
        until { !open }
        assertEquals(listOf("""saveLook {"theme":"paper"}"""), sent)
    }

    @Test fun `leaving with nothing changed just closes, also after going back to what it was`() {
        show()
        tap("Paper")
        tap("Night")
        called("Cancel").performClick()
        until { !open }
        assertEquals(emptyList<String>(), sent)
    }

    @Test fun `what you're trying is still there after a turn, and isn't loaded over`() {
        service.themeBook = GlowBook("emma", "Emma")
        show()
        tap("Paper")
        tap("Old library")
        field.performScrollTo().performTextReplacement("Every winter")
        turn.emulateSavedInstanceStateRestore()
        appears("Heading font")
        button("Paper").assertIsSelected()
        button("Old library").assertIsSelected()
        page.onNode(hasSetTextAction() and hasText("Every winter")).assertExists()
        assertEquals(1, service.asked.count { it == "myTheme" })
    }

    @Test fun `when it can't be loaded there's nothing to save, and trying again helps`() {
        service.before = { if (it == "myTheme") throw BackendError(null, "offline", "") }
        show("Couldn't load your page. Check your connection and try again.")
        button("Save").assertIsNotEnabled()
        service.before = {}
        button("Try again").performClick()
        appears("Heading font")
    }

    @Test fun `a save that fails says so and keeps what you picked`() {
        show()
        tap("Old library")
        service.before = { if (it.startsWith("saveTheme")) throw BackendError(500, "x", "") }
        button("Save").performClick()
        until { page.onAllNodes(hasText("Couldn't", substring = true)).fetchSemanticsNodes().isNotEmpty() || page.onAllNodes(hasText("didn't save", substring = true)).fetchSemanticsNodes().isNotEmpty() }
        assertTrue(open)
        button("Old library").assertIsSelected()
        service.before = {}
        save()
        assertEquals("Old library", ThemeChoices.ready(service.worn.theme)?.label)
    }

    @Test fun `without your look, what's about the app is left out`() {
        service.before = { if (it == "look") throw BackendError(500, "x", "") }
        show()
        page.onNode(isHeading() and hasText("Night or Paper")).assertDoesNotExist()
        page.onNode(isHeading() and hasText("Cover glow")).assertDoesNotExist()
        page.onNode(isHeading() and hasText("Cards")).assertExists()
    }

    @Test fun `your bookcase's look is one tap away`() {
        show()
        tap("Bookcase look")
        until { page.onAllNodes(isHeading() and hasText("Bookcase look")).fetchSemanticsNodes().isNotEmpty() }
    }
}

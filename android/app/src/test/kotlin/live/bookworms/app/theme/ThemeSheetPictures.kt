package live.bookworms.app.theme

import androidx.compose.runtime.remember
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.Look
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedTheme
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.design.Theme
import live.bookworms.app.design.picture
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.rules.Mode
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class ThemeSheetPictures {
    private val service = FakeBackend().apply {
        books = listOf(row("The Lantern Keeper", author = "Mara Ellison"))
        status = "Reading by the window"
    }
    private val copies = copiesHere()

    private fun draw(name: String, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText("Heading font"), then = then) {
        val night = Theme.colors.mode == Mode.Night
        val notes = remember { Notes() }
        val model = remember {
            service.look = Look(if (night) "night" else "paper", "cover", 100)
            ThemeModel(service, AppThemeStore(service, copies), ME, notes)
        }
        ThemeSheet(model, remember { ShelfModel(service, copies, ME) }, remember { ShelfLooks(service, copies, ME, notes) }, notes) {}
    }

    /** With this at the top, or as near to it as the sheet goes. */
    private fun ComposeUiTest.at(words: String) {
        val list = onNode(hasScrollAction() and !hasSetTextAction())
        val down = onNode(hasText(words) and (isHeading() or hasClickAction())).fetchSemanticsNode().positionInRoot.y - list.fetchSemanticsNode().positionInRoot.y - with(density) { 8.dp.toPx() }
        list.performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, down) }
    }
    private fun ComposeUiTest.tap(name: String) = onNode(hasText(name) and hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)

    @Test fun `the theme from the top`() = draw("theme-sheet")

    @Test fun `cards and the glow`() = draw("theme-sheet-cards") { at("Backdrop") }

    @Test fun `the font and your book`() {
        service.theme = SavedTheme("rain", "sky", "sans")
        service.themeBook = GlowBook("lantern", "The Lantern Keeper")
        service.themeNote = "I reread it every winter"
        draw("theme-sheet-foot") { at("Heading font") }
    }

    @Test fun `a theme of your own`() {
        service.theme = SavedTheme("custom", "custom", "rounded", cards = "custom", backdropColor = "#5b2a86", accentColor = "#ffb74d", cardColor = "#2f6f73")
        draw("theme-sheet-own")
    }

    @Test fun `a color`() = draw("theme-color") {
        tap("Backdrop")
        waitUntil(timeoutMillis = 5_000) { onAllNodes(hasContentDescription("Hue")).fetchSemanticsNodes().isNotEmpty() }
    }
}

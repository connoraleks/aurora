package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import java.io.File
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.BookWormsTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class AddByHandTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend()
    private val notes = Notes()
    private val shelf = ShelfModel(service, SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies")), ME)
    private val adding = Adding(service, shelf, BookActions(service, shelf, notes) { "2026-12-29" }) { "2026-12-29" }
    private var open by mutableStateOf(true)

    private fun show(title: String = "The Lantern Keeper") {
        page.setContent { BookWormsTheme { if (open) AddByHand(title, adding, notes) { open = false } } }
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("Add a book")).fetchSemanticsNodes().isNotEmpty() }
    }

    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun choice(name: String) = page.onNode(isSelectable() and hasText(name))
    private fun cancel() = page.onNodeWithContentDescription("Cancel").performClick()
    private fun closes() = page.waitUntil(5_000) { page.waitForIdle(); !open }

    @Test fun `it opens with what you looked for as the title`() {
        show()
        field("The Lantern Keeper").assertExists()
        choice("Reading").assertIsSelected()
        field("Author").performTextInput(" Ada Vale ")
        choice("Want to read").performClick()
        button("Add to my library").performClick()
        closes()
        val added = service.catalog.values.single()
        assertEquals("The Lantern Keeper" to listOf("Ada Vale"), added.title to added.authors)
        assertEquals("want_to_read", service.books.single().status)
        assertEquals("Added to Want to read", notes.now.value?.text)
    }

    @Test fun `without a title there's nothing to add, and an author isn't needed`() {
        show("")
        button("Add to my library").assertIsNotEnabled()
        field("Title").performTextInput("  ")
        button("Add to my library").assertIsNotEnabled()
        field("Title").performTextInput("Emma")
        button("Add to my library").assertIsEnabled().performClick()
        closes()
        assertEquals(emptyList<String>(), service.catalog.values.single().authors)
    }

    @Test fun `what you typed isn't lost to a slip`() {
        show()
        field("Author").performTextInput("Ada Vale")
        cancel()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("Discard what you wrote?")).fetchSemanticsNodes().isNotEmpty() }
        button("Keep writing").performClick()
        assertTrue(open)
        field("Ada Vale").performTextClearance()
        cancel()
        closes()
    }

    @Test fun `when it can't be added the words stay`() {
        service.before = { if (it.startsWith("addToCatalog")) throw BackendError(null, "offline", "") }
        show()
        button("Add to my library").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("Couldn't add The Lantern Keeper.", substring = true)).fetchSemanticsNodes().isNotEmpty() }
        field("The Lantern Keeper").assertExists()
        assertTrue(service.books.isEmpty())
    }
}

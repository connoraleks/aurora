package live.bookworms.app.importing

import android.net.Uri
import android.view.View
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.compose.setContent
import androidx.activity.result.ActivityResultRegistry
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.activity.result.contract.ActivityResultContract
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import androidx.core.app.ActivityOptionsCompat
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ImportCheck
import live.bookworms.app.data.ImportRecord
import live.bookworms.app.data.ImportSource
import live.bookworms.app.data.Imports
import live.bookworms.app.data.ME
import live.bookworms.app.data.ReadExport
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.shell.LocalPageRoom
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class ImportPageTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val file = Uri.parse("content://files/mine.csv")
    private fun book(n: Int, status: String = "finished") = JsonObject(mapOf("title" to JsonPrimitive("Book $n"), "status" to JsonPrimitive(status)))
    private val service = FakeBackend().apply {
        export = ReadExport(ImportSource.StoryGraph, ReadExport.Summary(25, 20, 1, 4, 0, 6, 1), 2, (1..25).map { book(it, if (it > 21) "want_to_read" else "finished") })
    }
    private var asked = emptyList<String>()

    /** Android's own list of files, where [file] is tapped. */
    private val files = object : ActivityResultRegistryOwner {
        override val activityResultRegistry = object : ActivityResultRegistry() {
            override fun <I, O> onLaunch(requestCode: Int, contract: ActivityResultContract<I, O>, input: I, options: ActivityOptionsCompat?) {
                asked = (input as Array<*>).map { it.toString() }
                dispatchResult(requestCode, file)
            }
        }
    }

    private fun show() {
        shadowOf(RuntimeEnvironment.getApplication().contentResolver).registerInputStreamSupplier(file) { "Title,Author".byteInputStream() }
        val model = ImportModel(service, ShelfModel(service, SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies")), ME), Notes())
        page.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp), LocalActivityResultRegistryOwner provides files) { ImportPage(model) {} } }
        }
        page.waitForIdle()
    }

    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun there(words: String) = page.onAllNodes(hasText(words, substring = true) or hasContentDescription(words)).fetchSemanticsNodes().isNotEmpty()
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); there(words) }
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }

    @Test fun `each place says how to get the file out`() {
        show()
        button("Goodreads").assertIsSelected()
        assertTrue(there("On goodreads.com, open My Books"))
        button("Audible").performClick()
        assertTrue(there("Pick Audible, tap Submit Request"))
        button("Open Request your data").performScrollTo().performClick()
        assertEquals("https://www.amazon.com/hz/privacy-central/data-requests/preview.html", shadowOf(page.activity).nextStartedActivity.dataString)
        button("Choose Audible file").assertExists()
        page.everyTargetIsBigEnough()
    }

    @Test fun `a file is looked at before anything goes in`() {
        show()
        button("Choose Goodreads file").performScrollTo().performClick()
        appears("25 books in your StoryGraph export")
        assertEquals("A phone names a CSV many ways", listOf("*/*"), asked)
        assertTrue("readExport mine.csv 12" in service.asked)
        for (line in listOf("20 read", "1 reading now", "4 want to read", "1 custom shelf", "2 rows with nothing to import (skipped)")) assertTrue(line, there(line))
        assertFalse("There are none", there("did not finish"))
        button("Import 25 books").assertExists()
        page.onNode(isToggleable() and hasText("Import my want-to-read list (4)")).performScrollTo().performClick()
        page.onNode(isToggleable() and hasText("Import my reviews (6)")).performScrollTo().performClick()
        page.everyTargetIsBigEnough()
        button("Import 21 books").performScrollTo().performClick()
        appears("Import finished")
        assertEquals(listOf("importRows import-1 20 false false", "importRows import-1 1 false false"), service.asked.filter { it.startsWith("importRows") })
        assertTrue(there("21 new books added."))
        button("Import another file").performScrollTo().performClick()
        button("Choose StoryGraph file").assertExists()
    }

    @Test fun `it says how far it is, and the screen stays on`() {
        val second = CompletableDeferred<Unit>()
        var times = 0
        service.before = { if (it.startsWith("importRows") && ++times == 2) second.await() }
        show()
        button("Choose Goodreads file").performScrollTo().performClick()
        appears("Import 25 books")
        button("Import 25 books").performScrollTo().performClick()
        appears("Importing 20 of 25…")
        assertTrue(there("20 added, 0 already here. Keep the app open until it's done."))
        assertTrue(on())
        second.complete(Unit)
        appears("Import finished")
        assertFalse(on())
    }

    private fun View.on(): Boolean = keepScreenOn || this is ViewGroup && (0 until childCount).any { getChildAt(it).on() }
    private fun on() = page.activity.window.decorView.on()

    @Test fun `without a connection the rest can follow`() {
        var times = 0
        service.before = { if (it.startsWith("importRows") && ++times > 1) throw BackendError(null, "offline", "") }
        show()
        button("Choose Goodreads file").performScrollTo().performClick()
        appears("Import 25 books")
        button("Import 25 books").performScrollTo().performClick()
        page.mainClock.advanceTimeBy(2_500)
        appears("Stopped at 20 of 25")
        service.before = {}
        button("Go on").performScrollTo().performClick()
        appears("25 new books added.")
    }

    @Test fun `a file that's no export says so`() {
        service.export = null
        show()
        button("Choose Goodreads file").performScrollTo().performClick()
        appears("That doesn't look like an export.")
        button("OK").performClick()
        button("Choose Goodreads file").assertExists()
    }

    @Test fun `matches to check, and imports to take back after a question`() {
        service.imports = Imports(
            listOf(ImportRecord("i2", "goodreads", added = 312, merged = 4, createdAt = "2026-12-20T10:00:00.5+00:00"), ImportRecord("i1", "hardcover", added = 9, createdAt = "2026-11-02T10:00:00+00:00", undoneAt = "2026-11-03T10:00:00+00:00")),
            listOf(ImportCheck("c1", ImportCheck.Original("Emma: A Novel"), ImportCheck.Book("b1", "Emma", listOf("Jane Austen"), publishedYear = 1815))),
        )
        show()
        appears("Check these matches")
        assertTrue(there("Jane Austen · 1815") && there("Your export: Emma: A Novel"))
        page.everyTargetIsBigEnough()
        button("Wrong book").performClick()
        until { !there("Check these matches") }
        assertTrue("resolveCheck c1 false" in service.asked)
        page.onNodeWithText("Goodreads · Dec 20, 2026").performScrollTo().assertExists()
        assertTrue(there("312 added, 4 filled in") && there("Undone"))
        page.onNode(hasClickAction() and hasContentDescription("Undo the import from Goodreads, Dec 20, 2026")).performScrollTo().performClick()
        appears("Undo this import?")
        assertFalse("undoImport i2" in service.asked)
        button("Undo import").performClick()
        until { "undoImport i2" in service.asked && page.onAllNodes(hasText("Undone")).fetchSemanticsNodes().size == 2 }
    }
}

package live.bookworms.app.book

import android.graphics.Bitmap
import android.net.Uri
import androidx.activity.ComponentActivity
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.result.ActivityResultRegistry
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.activity.result.contract.ActivityResultContract
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.core.app.ActivityOptionsCompat
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.CoverOption
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.LocalPhotos
import live.bookworms.app.design.Photos
import live.bookworms.app.design.PickedPhoto
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class CoverSheetTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private fun cover(n: Int) = "https://covers.example/$n.jpg"

    private val service = FakeBackend().apply {
        books = listOf(row("Piranesi", percent = 41.0, author = "Susanna Clarke", id = "c1"))
        covers = listOf(
            CoverOption(cover(1), "Bloomsbury · 2021 · Paperback", "eng", recommended = true),
            CoverOption(cover(2), "Bloomsbury · 2020 · Hardcover", "eng", current = true),
            CoverOption(cover(3), "Otava · 2021", "fin"),
        )
    }
    private val notes = Notes()
    private val shelf = ShelfModel(service, copiesHere(), ME)
    private val actions = BookActions(service, shelf, notes) { "2026-12-30" }
    private val turns by lazy { StateRestorationTester(page) }
    private var open by mutableStateOf(true)
    private val picks = mutableListOf<String?>()

    /** The phone's own photo picker: [picked] is what's tapped there, or null to leave it. */
    private var picked: Uri? = Uri.parse("content://photos/1")
    private val gallery = object : ActivityResultRegistryOwner {
        override val activityResultRegistry = object : ActivityResultRegistry() {
            override fun <I, O> onLaunch(requestCode: Int, contract: ActivityResultContract<I, O>, input: I, options: ActivityOptionsCompat?) {
                dispatchResult(requestCode, picked)
            }
        }
    }
    /** One in a cloud album takes a while. */
    private var opening = CompletableDeferred(Unit)
    private var photo: PickedPhoto? = PickedPhoto(byteArrayOf(1, 2, 3), Bitmap.createBitmap(20, 30, Bitmap.Config.ARGB_8888))

    private fun show() {
        turns.setContent {
            CompositionLocalProvider(LocalActivityResultRegistryOwner provides gallery, LocalPhotos provides Photos { opening.await(); photo }) {
                BookWormsTheme { if (open) CoverSheet(service.books[0], actions, { picks += it }) { open = false } }
            }
        }
        appears("Choose cover art")
    }

    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun covers() = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasContentDescription("Otava · 2021 · fin")).fetchSemanticsNodes().isNotEmpty() }
    private fun closes() = page.waitUntil(5_000) { page.waitForIdle(); !open }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }

    @Test fun `every edition, with what's known of it`() {
        show()
        covers()
        page.onNodeWithText("Show off the edition you own. Your pick appears in your library, on your profile and in what friends see you reading.").assertExists()
        page.onNodeWithText("A photo of your copy, or art for an edition that isn't listed. Friends see it too; clubs keep the standard cover.").assertExists()
        named("Suggested, Bloomsbury · 2021 · Paperback").assertIsEnabled()
        page.onNode(hasContentDescription("Current, Bloomsbury · 2020 · Hardcover")).assertIsNotEnabled()
        page.onNodeWithText("Go back to the standard cover").assertDoesNotExist()
        page.everyTargetIsBigEnough()
    }

    @Test fun `a tap picks it and closes`() {
        show()
        covers()
        page.mainClock.autoAdvance = false
        named("Otava · 2021 · fin").performClick()
        assertEquals("At once", listOf<String?>(cover(3)), picks)
        named("Suggested, Bloomsbury · 2021 · Paperback").performClick()
        page.mainClock.autoAdvance = true
        closes()
        assertEquals("Only the first", listOf<String?>(cover(3)), picks)
    }

    @Test fun `with a pick of yours there's a way back`() {
        service.books = service.books.map { it.copy(ownCoverUrl = cover(3)) }
        show()
        button("Go back to the standard cover").performClick()
        assertEquals(listOf<String?>(null), picks)
        closes()
    }

    @Test fun `a book with no other editions says so`() {
        service.covers = emptyList()
        show()
        appears("Open Library doesn't list other editions of this book with covers.")
        button("Upload your own").assertIsEnabled()
    }

    @Test fun `when Open Library doesn't answer you can ask again`() {
        service.before = { if (it.startsWith("coverOptions")) throw BackendError(502, "website", "") }
        show()
        appears("Open Library didn't answer. Try again in a minute.")
        service.before = {}
        button("Try again").performClick()
        covers()
        page.onNodeWithText("Open Library didn't answer. Try again in a minute.").assertDoesNotExist()
        assertEquals(2, asked("coverOptions").size)
    }

    @Test fun `offline it says that`() {
        service.before = { if (it.startsWith("coverOptions")) throw BackendError(null, "offline", "") }
        show()
        appears(BookActions.OFFLINE)
    }

    @Test fun `what it found stays when the phone turns, and is asked anew the next time`() {
        show()
        covers()
        turns.emulateSavedInstanceStateRestore()
        covers()
        assertEquals(1, asked("coverOptions").size)
        named("Cancel").performClick()
        closes()
        open = true
        covers()
        assertEquals(2, asked("coverOptions").size)
    }

    @Test fun `a picture of yours is sent, and the sheet closes once it's saved`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("uploadCover")) answer.await() }
        show()
        covers()
        button("Upload your own").performClick()
        appears("Uploading…")
        button("Uploading…").assertIsNotEnabled()
        page.onNode(hasContentDescription("Otava · 2021 · fin")).assertIsNotEnabled()
        turns.emulateSavedInstanceStateRestore()
        appears("Uploading…")
        assertTrue(open)
        answer.complete(Unit)
        closes()
        assertEquals(listOf("uploadCover book-c1 3"), asked("uploadCover"))
        assertEquals(service.pictures.single(), service.books[0].coverUrl)
        assertEquals("Nobody else has to save it", emptyList<String?>(), picks)
    }

    @Test fun `leaving the photos picks nothing`() {
        picked = null
        show()
        covers()
        button("Upload your own").performClick()
        page.waitForIdle()
        button("Upload your own").assertIsEnabled()
        assertEquals(emptyList<String>(), asked("uploadCover"))
    }

    @Test fun `a picture that can't be opened, or doesn't get there, is said in the sheet`() {
        photo = null
        show()
        covers()
        button("Upload your own").performClick()
        appears("Couldn't read that picture. Try another one.")
        assertEquals(emptyList<String>(), asked("uploadCover"))
        photo = PickedPhoto(byteArrayOf(1), Bitmap.createBitmap(2, 3, Bitmap.Config.ARGB_8888))
        service.before = { if (it.startsWith("uploadCover")) throw BackendError(500, "", "") }
        button("Upload your own").performClick()
        appears("Couldn't upload that picture. Try again.")
        page.onNodeWithText("Couldn't read that picture. Try another one.").assertDoesNotExist()
        named("Otava · 2021 · fin").assertIsEnabled()
        assertTrue(open)
        assertNull(notes.now.value)
    }

    @Test fun `it's sent though it was still being fetched from an album when you left the page`() {
        opening = CompletableDeferred()
        show()
        covers()
        button("Upload your own").performClick()
        appears("Uploading…")
        named("Cancel").performClick()
        closes()
        page.runOnUiThread { page.activity.viewModelStore.clear() }
        opening.complete(Unit)
        page.waitUntil(5_000) { page.waitForIdle(); service.books[0].ownCoverUrl != null }
        assertEquals(service.pictures.single(), service.books[0].coverUrl)
        assertNull(notes.now.value)
    }

    @Test fun `it's said that it couldn't be opened though you left the page`() {
        opening = CompletableDeferred()
        photo = null
        show()
        covers()
        button("Upload your own").performClick()
        appears("Uploading…")
        named("Cancel").performClick()
        closes()
        page.runOnUiThread { page.activity.viewModelStore.clear() }
        opening.complete(Unit)
        page.waitUntil(5_000) { page.waitForIdle(); notes.now.value != null }
        assertEquals("Couldn't read that picture. Try another one.", notes.now.value?.text)
    }

    @Test fun `it's sent though you close the sheet, and a note tells when it failed`() {
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("uploadCover")) {
                answer.await()
                throw BackendError(500, "", "")
            }
        }
        show()
        covers()
        button("Upload your own").performClick()
        appears("Uploading…")
        named("Cancel").performClick()
        closes()
        assertFalse(open)
        answer.complete(Unit)
        page.waitUntil(5_000) { page.waitForIdle(); notes.now.value != null }
        assertEquals("Couldn't upload that picture. Try again.", notes.now.value?.text)
    }
}

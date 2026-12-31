package live.bookworms.app.settings

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.activity.ComponentActivity
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.compose.setContent
import androidx.activity.result.ActivityResultRegistry
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.activity.result.contract.ActivityResultContract
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.core.app.ActivityOptionsCompat
import androidx.core.net.toUri
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.time.LocalDateTime
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Notes
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.SettingsKey
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Your library and all your data as files, from Settings. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class SavedFileTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { file = "Title,Author\nDune,Frank Herbert\n".encodeToByteArray() }
    private val copies = copiesHere()
    private val places = Places().apply { open(SettingsKey) }
    private val written = ByteArrayOutputStream()
    private val names = mutableListOf<String>()
    private val kinds = mutableListOf<String>()

    /** What the phone's own page answers. */
    private var answer: Uri? = "content://files/7".toUri()
    private val phone = object : ActivityResultRegistryOwner {
        override val activityResultRegistry = object : ActivityResultRegistry() {
            override fun <I, O> onLaunch(requestCode: Int, contract: ActivityResultContract<I, O>, input: I, options: ActivityOptionsCompat?) {
                val asked = contract.createIntent(page.activity, input)
                assertEquals(Intent.ACTION_CREATE_DOCUMENT, asked.action)
                kinds += asked.type!!
                names += asked.getStringExtra(Intent.EXTRA_TITLE)!!
                dispatchResult(requestCode, if (answer == null) Activity.RESULT_CANCELED else Activity.RESULT_OK, Intent().setData(answer))
            }
        }
    }

    private fun show() {
        shadowOf(page.activity.contentResolver).registerOutputStream("content://files/7".toUri(), written)
        page.setContent {
            CompositionLocalProvider(LocalActivityResultRegistryOwner provides phone) {
                BookWormsTheme { MainScreen(service, copies, Account(ME, "sam@example.com"), places, { LocalDateTime.of(2026, 12, 30, 9, 0) }) {} }
            }
        }
        there("Library for Goodreads (CSV)")
    }

    private fun there(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun tap(words: String) = page.onNode(hasClickAction() and hasText(words)).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)

    @Test fun `it's prepared, then saved where you say`() {
        val ready = CompletableDeferred<Unit>()
        service.before = { if (it == "goodreadsFile") ready.await() }
        show()
        tap("Library for Goodreads (CSV)")
        there("Preparing…")
        page.onNodeWithText("Preparing…").assertIsNotEnabled()
        assertEquals("the phone isn't asked before there's something to save", emptyList<String>(), names)
        ready.complete(Unit)
        there("Saved. Goodreads, StoryGraph and Hardcover can import it.")
        assertEquals(listOf("book-worms-library-2026-12-30.csv") to listOf("text/csv"), names to kinds)
        assertEquals("Title,Author\nDune,Frank Herbert\n", written.toString())
        page.onNodeWithText("Library for Goodreads (CSV)").assertIsEnabled()
        page.everyTargetIsBigEnough()
    }

    @Test fun `everything Book Worms has about you, in one file`() {
        service.data = """{"profile":{}}"""
        show()
        service.before = { if (it == "myData") throw BackendError(null, "", "") }
        tap("Download my data")
        there("Couldn't prepare your data.")
        page.onNodeWithText("OK").performClick()
        service.before = {}
        tap("Download my data")
        there("Saved. It holds everything Book Worms has about you.")
        assertEquals(listOf("book-worms-2026-12-30.json") to listOf("application/json"), names to kinds)
        assertEquals("""{"profile":{}}""", written.toString())
    }

    @Test fun `without a connection there's no empty file`() {
        service.before = { if (it == "goodreadsFile") throw BackendError(null, "", "") }
        show()
        tap("Library for Goodreads (CSV)")
        there("Couldn't prepare your library.")
        assertEquals(emptyList<String>(), names)
        page.onNodeWithText("You're offline. Check your connection and try again.").assertIsDisplayed()
        page.onNodeWithText("OK").performClick()
        service.before = {}
        tap("Library for Goodreads (CSV)")
        there("Saved. Goodreads, StoryGraph and Hardcover can import it.")
    }

    @Test fun `when you change your mind nothing is said`() {
        answer = null
        show()
        tap("Library for Goodreads (CSV)")
        page.waitUntil(5_000) { page.waitForIdle(); names.isNotEmpty() }
        there("Library for Goodreads (CSV)")
        page.onNode(hasText("Saved.", substring = true)).assertDoesNotExist()
        assertEquals("", written.toString())
    }

    @Test fun `a place that can't be written to says so`() {
        answer = "content://files/8".toUri()
        shadowOf(page.activity.contentResolver).registerOutputStreamSupplier("content://files/8".toUri()) { throw IOException("full") }
        show()
        tap("Library for Goodreads (CSV)")
        there("Couldn't save the file.")
    }

    @Test fun `a file Android threw away while you chose a place isn't said to be saved`() {
        val notes = Notes()
        val model = SavedFile(CoroutineScope(Dispatchers.Unconfined), notes, FileKind.Library) { ByteArray(0) }
        var wrote = false
        page.runOnUiThread { model.save { wrote = true; true } }
        page.waitForIdle()
        assertEquals("Couldn't save the file. Try again.", model.problem.value)
        assertEquals(false to null, wrote to notes.now.value)
    }
}

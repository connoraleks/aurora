package live.bookworms.app.log

import android.net.Uri
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.result.ActivityResultRegistry
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.activity.result.contract.ActivityResultContract
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.waitUntilAtLeastOneExists
import androidx.core.app.ActivityOptionsCompat
import java.io.File
import live.bookworms.app.data.AudibleEdition
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.picture
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.rules.TextChapter
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class LogPictures {
    private val book = row("The Lantern Keeper", percent = 41.0, author = "Mara Ellison", id = "c1").copy(format = "physical", totalPages = 272)
    private val chapters = ChapterLists(text = listOf(TextChapter("The Empty Boat", 0.0), TextChapter("What the Gulls Knew", 40.0), TextChapter("Winter Tide", 70.0)))

    private fun draw(name: String, copy: ShelfRow, lists: ChapterLists = ChapterLists(), timed: Timed? = null, found: List<AudibleEdition> = emptyList(), read: PictureText = PictureText.Unread, then: ComposeUiTest.() -> Unit = {}) =
        picture(name, until = hasText("Log progress"), then = then) {
            val service = remember { FakeBackend().apply { editions = found } }
            val actions = remember { BookActions(service, ShelfModel(service, SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies")), ME), Notes()) { "2026-12-29" } }
            val photos = remember {
                object : ActivityResultRegistryOwner {
                    override val activityResultRegistry = object : ActivityResultRegistry() {
                        override fun <I, O> onLaunch(requestCode: Int, contract: ActivityResultContract<I, O>, input: I, options: ActivityOptionsCompat?) {
                            dispatchResult(requestCode, Uri.EMPTY)
                        }
                    }
                }
            }
            CompositionLocalProvider(LocalActivityResultRegistryOwner provides photos, LocalPictureReader provides PictureReader { read }) { LogSheet(copy, { lists }, actions, {}, timed) }
        }

    @Test fun `by page`() = draw("log-page", book) { onNode(hasSetTextAction() and hasText("Page you're on")).performTextInput("136") }

    @Test fun `by percent`() = draw("log-percent", book.copy(format = "ebook"), timed = Timed(25))

    @Test fun `by time left, with a problem`() = draw("log-time", book.copy(format = "audiobook", totalSeconds = 36_000)) {
        onNode(hasClickAction() and hasText("Save")).performClick()
    }

    @Test fun `filled in from a screenshot`() = draw("log-screenshot", book.copy(format = "audiobook", totalSeconds = 36_300), chapters, read = PictureText.Words("Chapter 12\n14:03\t4h 20m left\t-22:09\n1.5x")) {
        onNode(hasClickAction() and hasText("Fill in from a screenshot")).performClick()
        waitUntilAtLeastOneExists(hasText("Read Chapter 12", substring = true), 5_000)
    }

    @Test fun `by chapter`() = draw("log-chapter", book.copy(format = "audiobook", totalSeconds = 36_000), chapters) {
        onNode(isSelectable() and hasText("Chapter")).performClick()
        waitForIdle()
        onNode(hasSetTextAction() and hasText("Time in the chapter")).performTextInput("12:30")
    }

    @Test fun `choosing a chapter`() = draw("log-chapters", book.copy(format = "audiobook", totalSeconds = 36_000), chapters) {
        onNode(isSelectable() and hasText("Chapter")).performClick()
        waitForIdle()
        onNode(hasClickAction() and hasContentDescription("Chapter: What the Gulls Knew")).performClick()
    }

    @Test fun `without a format`() = draw("log-blank", book.copy(format = null, totalPages = null, percent = 0.0))

    @Test fun `by chapter, for a book without any`() = draw("log-finder", book, found = List(3) { AudibleEdition("B$it", "The Lantern Keeper", listOf("Mara Ellison"), listOf(listOf("Tobias Finch", "Ines Duarte", "Oona Birch")[it]), 25_080 + it * 900) }) {
        onNode(isSelectable() and hasText("Chapter")).performClick()
        waitUntilAtLeastOneExists(hasText("The Lantern Keeper"), 5_000)
    }
}

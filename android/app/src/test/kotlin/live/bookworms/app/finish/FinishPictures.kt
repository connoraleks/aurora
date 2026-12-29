package live.bookworms.app.finish

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import java.io.File
import live.bookworms.app.book.FinishDateSheet
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.page
import live.bookworms.app.design.picture
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class FinishPictures {
    /** Confetti as it is a second in. */
    @Test fun `the stamp and its confetti`() = picture("finish-stamp") {
        Box(Modifier.fillMaxSize().page(), contentAlignment = Alignment.Center) {
            Confetti({ 1_000f }, Modifier.fillMaxSize())
            Stamp("DEC 29, 2026")
        }
    }

    private fun sheet(name: String, status: String, finished: String?, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText("I remember when"), then = then) {
        val service = remember { FakeBackend() }
        val actions = remember { BookActions(service, ShelfModel(service, SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies")), ME), Notes()) }
        FinishDateSheet(row("The Lantern Keeper", status, finished = finished), actions) {}
    }

    @Test fun `the day it was finished`() = sheet("finish-date", "finished", "2026-05-14")

    @Test fun `picking it`() = sheet("finish-pick", "finished", "2026-05-14") { onNode(hasClickAction() and hasContentDescription("Finished on: May 14, 2026")).performClick() }

    @Test fun `a day you don't remember`() = sheet("finish-before", "reading", null)
}

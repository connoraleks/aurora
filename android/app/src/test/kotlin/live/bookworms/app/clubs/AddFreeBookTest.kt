package live.bookworms.app.clubs

import android.os.Looper
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performTextReplacement
import java.time.Duration
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubLibrary
import org.junit.Test
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Putting free books in the club's library. */
class AddFreeBookTest : OnLibrary() {
    private val box get() = page.onNode(hasSetTextAction() and hasText("Search for a free book"))

    private fun add(prepare: () -> Unit = {}) {
        open(prepare = prepare)
        called("Add a free book").press()
        appears(ClubLibrary.ADD_NOTE)
    }

    private fun type(words: String) {
        box.performTextReplacement(words)
        page.waitForIdle()
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(400))
        page.waitForIdle()
    }

    @Test fun `offers a few, and marks what's in`() {
        add()
        appears("Try one of these")
        for (line in listOf("Frankenstein", "Mary Shelley", "Emma")) appears(line)
        called("Add Frankenstein").press()
        called("Add Dracula").press()
        until { page.onAllNodes(hasText("In the library")).fetchSemanticsNodes().size == 2 }
        called("Add Emma").assertExists()
        page.everyTargetIsBigEnough()
        called("Close").press()
        goes(ClubLibrary.ADD_NOTE)
        to(says("5 books"))
    }

    @Test fun `finds by what's typed`() {
        add()
        type("moby")
        appears("Moby-Dick")
        without("Try one of these")
        appears("In the library")
        type("zzz")
        appears("No free edition found")
        appears("Try fewer words, or the original title.")
        type("")
        appears("Try one of these")
    }

    @Test fun `says under a book why it can't`() {
        add()
        fails("addTo", BackendError(422, "website", "no", forReader = "The club library is full. Remove a book to add another."))
        called("Add Emma").press()
        appears("The club library is full. Remove a book to add another.")
        called("Add Emma").assertExists()
    }

    @Test fun `waits while it's on its way in`() {
        add()
        val wait = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addTo")) wait.await() }
        called("Add Emma").press()
        appears("Adding Emma")
        wait.complete(Unit)
        appears("In the library")
    }

    @Test fun `can be asked again when nobody answers`() {
        add { fails("freeBooks", lost) }
        appears("You're offline. Check your connection and try again.")
        service.before = {}
        button("Try again").press()
        appears("Frankenstein")
    }

    @Test fun `keeps the words when the phone turns`() {
        add()
        type("moby")
        turn.emulateSavedInstanceStateRestore()
        appears("Moby-Dick")
        page.onNode(hasSetTextAction() and hasText("moby")).assertExists()
    }

    @Test fun `an empty library leads here too`() {
        open { service.libraries = emptyMap() }
        to(says("Nothing here yet"))
        button("Add a free book").press()
        appears("Try one of these")
    }

    @Test @Config(fontScale = 2f, qualifiers = "w320dp-h700dp-xhdpi")
    fun `fits the largest text on a narrow phone`() {
        add()
        appears("Frankenstein")
        page.everyTargetIsBigEnough()
    }
}

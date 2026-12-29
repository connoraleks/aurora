package live.bookworms.app.pick

import android.content.ClipboardManager
import android.content.Intent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.dp
import androidx.lifecycle.lifecycleScope
import java.io.File
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.PickVote
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.PickVoteBook
import live.bookworms.rules.PickVotes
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
class PickVotePageTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply {
        books = listOf(row("Emma", "finished"), row("Salt", "want_to_read"), row("Harbor", "want_to_read"), row("Diary", "want_to_read"), row("Lantern", "reading"), row("Reef", "want_to_read"))
        private = setOf("Diary")
    }
    private val opened = mutableListOf<String>()
    private lateinit var shelf: ShelfModel

    private fun running(closed: Boolean = false, vararg votes: Int) = PickVote(
        "k3m9x2ab", "Sam", Instant.now().plus(Duration.ofHours(71)).toString(), closed, votes.sum(),
        listOf("Salt", "Harbor").mapIndexed { i, it -> PickVoteBook("book-$it", it, listOf("Ana Writer"), votes = votes.getOrElse(i) { 0 }) },
    )

    private fun show() {
        shelf = ShelfModel(service, SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies")), ME)
        val model = PickVoteModel(service, Notes())
        page.setContent { BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { PickVotePage(model, shelf, opened::add) {} } } }
        page.waitForIdle()
    }

    private fun button(name: String) = page.onNode(hasClickAction() and (hasText(name) or hasContentDescription(name)))
    private fun there(words: String) = page.onAllNodes(hasText(words) or hasContentDescription(words)).fetchSemanticsNodes().isNotEmpty()
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); there(words) }
    private fun goes(words: String) = page.waitUntil(5_000) { page.waitForIdle(); !there(words) }
    private fun asked(what: String) = page.waitUntil(5_000) { page.waitForIdle(); what in service.asked }
    private fun add(title: String) {
        button("Add a book").performScrollTo().performClick()
        appears("$title, Ana Writer")
        button("$title, Ana Writer").performScrollTo().performClick()
        appears("Remove $title")
        goes("Pick a book")
    }

    @Test fun `two books, a day, and the link is there to send`() {
        show()
        appears("Pick at least 2 books")
        button("Pick at least 2 books").assertIsNotEnabled()
        add("Salt")
        add("Lantern")
        page.everyTargetIsBigEnough()
        button("1 day").performClick()
        button("Get the link").performScrollTo().performClick()
        asked("startPickVote [book-Salt, book-Lantern] 24")
        appears("Your vote is open")
        page.onNodeWithText("No votes yet").assertExists()
        page.onNodeWithText("Send friends the link: bookworms.live/pick/abc123").assertExists()
        page.onNodeWithText("Get the link").assertDoesNotExist()
        button("Share the link").performScrollTo().performClick()
        val sent = shadowOf(page.activity).nextStartedActivity.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)!!
        assertEquals("What should Sam read next? https://bookworms.live/pick/abc123", sent.getStringExtra(Intent.EXTRA_TEXT))
        page.everyTargetIsBigEnough()
    }

    @Test fun `the ones you want to read come first, and private ones never`() {
        show()
        appears("Add a book")
        button("Add a book").performClick()
        appears("Emma, Ana Writer")
        page.onNodeWithContentDescription("Diary, Ana Writer").assertDoesNotExist()
        fun top(title: String) = page.onNodeWithContentDescription("$title, Ana Writer").fetchSemanticsNode().positionInRoot.y
        assertTrue(top("Reef") < top("Emma"))
        assertTrue(top("Reef") < top("Lantern"))
        page.onNode(hasSetTextAction()).performTextInput("lant")
        goes("Emma, Ana Writer")
        page.onNodeWithContentDescription("Lantern, Ana Writer").assertExists()
        page.onNode(hasSetTextAction()).performTextInput("zzz")
        appears("No matches in your library.")
    }

    @Test fun `none is offered until it's known which are private`() {
        service.before = { if (it == "privateIds") throw BackendError(null, "", "") }
        show()
        appears("Add a book")
        button("Add a book").performClick()
        appears("Couldn't check which of your books are private. Check your connection and try again.")
        page.onNodeWithContentDescription("Salt, Ana Writer").assertDoesNotExist()
        service.before = {}
        button("Try again").performClick()
        appears("Salt, Ana Writer")
    }

    @Test fun `a book comes out again, and four is the most`() {
        show()
        appears("Add a book")
        for (title in listOf("Salt", "Harbor", "Reef", "Emma")) add(title)
        page.onNodeWithContentDescription("Add a book").assertDoesNotExist()
        button("Remove Harbor").performClick()
        appears("Add a book")
        page.onNodeWithContentDescription("Remove Harbor").assertDoesNotExist()
    }

    @Test fun `how it's going, and each book opens`() {
        service.vote = running(votes = intArrayOf(3, 1))
        show()
        appears("Your vote is open")
        page.onNodeWithText("Closes in 3 days").assertExists()
        page.onNodeWithText("Salt is ahead").assertExists()
        button("Harbor, 1 vote of 4").performClick()
        assertEquals(listOf("book-Harbor"), opened)
        button("Copy link").performScrollTo().performClick()
        appears("Copied")
        val held = page.activity.getSystemService(ClipboardManager::class.java).primaryClip!!.getItemAt(0).text
        assertEquals("https://bookworms.live/pick/k3m9x2ab", held.toString())
    }

    @Test fun `ending it asks first, and then you can ask again`() {
        service.vote = running(votes = intArrayOf(3, 1))
        show()
        appears("End it now")
        button("End it now").performScrollTo().performClick()
        page.onNodeWithText("Nobody can vote after that. The link shows how it went.").assertExists()
        assertFalse(service.asked.any { it.startsWith("closePickVote") })
        button("End the vote").performClick()
        appears("The pick: Salt")
        page.onNodeWithText("Your last vote").assertExists()
        page.onNodeWithText("Share the link").assertDoesNotExist()
        page.onNodeWithText("Ask again").assertExists()
        page.onNodeWithText("Get the link").assertDoesNotExist()
        page.onNodeWithText("Pick at least 2 books").assertExists()
    }

    @Test fun `deleting it asks first`() {
        service.vote = running(votes = intArrayOf(0, 0))
        show()
        appears("Delete this vote")
        button("Delete this vote").performScrollTo().performClick()
        page.onNodeWithText("Its votes go with it and the link stops working.").assertExists()
        page.onNode(hasClickAction() and hasText("Delete") and !hasContentDescription("Delete this vote")).performClick()
        goes("Your vote is open")
        page.onNodeWithText(PickVotes.INVITE).assertExists()
    }

    @Test fun `a vote that was started though no answer came is there, and not started twice`() {
        service.after = { if (it == "startPickVote") throw BackendError(null, "", "") }
        show()
        appears("Add a book")
        add("Salt")
        add("Harbor")
        button("Get the link").performScrollTo().performClick()
        appears("Your vote is open")
        page.onNodeWithText("OK").assertDoesNotExist()
        assertEquals(1, service.asked.count { it.startsWith("startPickVote") })
    }

    @Test fun `what the database says no to is said in words, and your picks stay`() {
        service.before = { if (it.startsWith("startPickVote")) throw BackendError(400, "P0001", "pick_vote_rate_limit", forReader = "That's a lot of votes for one day. Try again tomorrow.") }
        show()
        appears("Add a book")
        add("Salt")
        add("Harbor")
        button("Get the link").performScrollTo().performClick()
        appears("That's a lot of votes for one day.")
        button("OK").performClick()
        page.onNodeWithContentDescription("Remove Salt").assertExists()
        button("Get the link").assertIsEnabled()
    }

    @Test fun `one that left your library since isn't put up`() {
        show()
        appears("Add a book")
        for (title in listOf("Salt", "Harbor", "Reef")) add(title)
        service.books = service.books.filter { it.book.title != "Harbor" }
        page.activity.lifecycleScope.launch { shelf.refresh() }
        goes("Remove Harbor")
        button("Get the link").performScrollTo().performClick()
        appears("Your vote is open")
        assertTrue(service.asked.any { it.startsWith("startPickVote [book-Salt, book-Reef]") })
    }

    @Test fun `votes that can't be asked for`() {
        service.before = { if (it == "pickVote") throw BackendError(500, "", "") }
        show()
        appears("Votes aren't available right now")
        service.before = {}
        button("Try again").performClick()
        appears("Pick at least 2 books")
    }
}

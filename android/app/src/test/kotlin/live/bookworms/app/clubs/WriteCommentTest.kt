package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.test.espresso.Espresso
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.TextChapter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** Saying something in a club: what it's about, when it opens for the others, and that it goes up once. */
class WriteCommentTest : OnDiscussion() {
    private val chapters = ChapterLists(text = listOf(TextChapter("The Harbor", 0.0), TextChapter("The Map", 35.0), TextChapter("The Ferry", 60.0)))
    private val late = BackendError(504, "timeout", "")
    private val offline = BackendError(null, "offline", "")

    private fun box(name: String = "What did you think?") = page.onNode(hasSetTextAction() and hasText(name) and hasAnyAncestor(isDialog()))
    private fun inSheet(name: String) = page.onAllNodes((hasText(name) or hasContentDescription(name)) and hasClickAction() and hasAnyAncestor(isDialog())).onLast()
    private fun sent() = service.asked.filter { it.startsWith("comment ") || it.startsWith("markPassage ") }

    private fun write() {
        show()
        appears("TIDEWATER")
        to("What did you think?").press()
        appears("New comment")
    }

    private fun about(choice: String) {
        inSheet("About Page 131, where I am. Change what your comment is about").press()
        page.waitForIdle()
        page.onAllNodes(hasText(choice) and hasClickAction()).onLast().press()
    }

    /** The pill under a passage. */
    private fun under(name: String) = page.onNode(hasText(name) and hasClickAction() and SemanticsMatcher.keyNotDefined(SemanticsProperties.ContentDescription)).press()

    private fun at(place: String) = until { has(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, place)) }

    private fun slide(name: String, to: Float) = page.onNode(hasContentDescription(name) and SemanticsMatcher.keyIsDefined(SemanticsActions.SetProgress)).performSemanticsAction(SemanticsActions.SetProgress) { assertTrue(it(to)) }

    @Test fun `something new is about where you are`() {
        write()
        appears("Opens for each person at 41%.")
        assertFalse(has(says("past where you are")))
        inSheet("Post").assertIsNotEnabled()
        box().performTextInput("  Salt!  ")
        inSheet("Post").assertIsEnabled()
        page.everyTargetIsBigEnough()
        inSheet("Post").press()
        goes("New comment")
        assertEquals(listOf("markPassage cb-salt pages 40.63 41.0 null: Salt!"), sent())
        there("Salt!")
    }

    @Test fun `or about pages you name, kept within the book`() {
        write()
        about("A page or pages")
        box("First page").performTextReplacement("300")
        box("Last page").performTextReplacement("250")
        appears("Opens for each person at 94%.")
        appears("That's past where you are, so you're tagging it for readers further along.")
        box().performTextInput("Look here")
        inSheet("Post").press()
        goes("New comment")
        assertEquals(listOf("markPassage cb-salt pages 77.81 93.75 null: Look here"), sent())
    }

    @Test fun `no page before the first, or after the last`() {
        write()
        about("A page or pages")
        assertEquals("it starts where you are", 2, page.onAllNodes(hasSetTextAction() and hasText("131")).fetchSemanticsNodes().size)
        box("First page").performTextReplacement("900")
        box("Last page").performTextReplacement("999999")
        appears("Opens for each person once they finish the book.")
        box().performTextInput("The last page")
        inSheet("Post").press()
        goes("New comment")
        assertEquals(listOf("markPassage cb-salt pages 99.69 100.0 null: The last page"), sent())
    }

    @Test fun `an empty one is the first`() {
        write()
        about("A page or pages")
        box("First page").performTextReplacement("")
        box("Last page").performTextReplacement("320")
        box().performTextInput("All of it")
        inSheet("Post").press()
        goes("New comment")
        assertEquals(listOf("markPassage cb-salt pages 0.0 100.0 null: All of it"), sent())
    }

    @Test fun `a copy without pages has a place instead`() {
        talk { it.copy(pages = null) }
        reads { it.copy(totalPages = null) }
        show()
        appears(first)
        to("About 41%, where I am").press()
        appears("Another place")
        page.onNode(hasText("Another place") and hasClickAction()).press()
        appears("New comment")
        at("41%")
        assertFalse("that's where you are", has(says("past where you are")))
        slide("Place in the book", 60f)
        appears("Opens for each person at 60%.")
        slide("Place in the book", 0f)
        appears("Everyone in the club can read this.")
        box().performTextInput("Go in cold")
        inSheet("Post").press()
        goes("New comment")
        assertEquals(listOf("comment cb-salt 0.0 null to null under null: Go in cold"), sent())
    }

    @Test fun `or about a chapter you've reached`() {
        service.chapters = chapters
        write()
        about("The Map")
        appears("Opens for each person once they finish this chapter.")
        assertFalse("you're in it", has(says("past where you are")))
        box().performTextInput("What a map")
        inSheet("Post").press()
        goes("New comment")
        assertEquals(listOf("markPassage cb-salt chapter 35.0 60.0 The Map: What a map"), sent())
    }

    @Test fun `once you've finished it's about all of it`() {
        reads { it.copy(status = "finished") }
        write()
        appears("Opens for each person once they finish the book.")
        box().performTextInput("What a book")
        inSheet("Post").press()
        goes("New comment")
        assertEquals(listOf("comment cb-salt 100.0 null to null under null: What a book"), sent())
    }

    @Test fun `under a passage it answers who spoke first there, and opens when that does`() {
        saying("salt") { it.copy(body = "So that's the shit salt.") }
        show()
        appears(first)
        to("Page 100")
        under("Reply")
        appears("Replying to Leo Park")
        assertTrue(has(hasText("So that's the s••• salt.") and hasAnyAncestor(isDialog())))
        assertTrue(has(hasText("Page 100") and hasAnyAncestor(isDialog())))
        appears("Opens for each person at 32%.")
        box("Write a reply…").performTextInput("Yes!")
        inSheet("Reply").press()
        goes("Replying to")
        assertEquals(listOf("comment cb-salt 31.25 The Harbor to salt under p-salt: Yes!"), sent())
        there("Yes!")
    }

    @Test fun `and nobody when nobody did`() {
        saying("salt") { it.copy(deletedAt = "2026-12-31T00:00:00+00:00") }
        show()
        appears(first)
        to("Page 100")
        under("Comment")
        appears("New comment")
        assertFalse(has(says("Replying to")))
        box().performTextInput("First!")
        inSheet("Post").press()
        goes("New comment")
        assertEquals(listOf("comment cb-salt 31.25 The Harbor to null under p-salt: First!"), sent())
    }

    @Test fun `an answer is safe to read after a chapter`() {
        service.chapters = chapters
        show()
        appears(first)
        to("Reply to Ana Reyes").press()
        appears("Clubmates see it once they finish that chapter.")
        box("Write a reply…").performTextInput("Same")
        inSheet("Safe to read after: The Map (where you are)").press()
        appears("The Harbor")
        page.onAllNodes(hasText("The Harbor") and hasClickAction()).onLast().press()
        inSheet("Reply").press()
        goes("Replying to")
        assertEquals(listOf("comment cb-salt 35.0 The Harbor to start under null: Same"), sent())
    }

    @Test fun `without chapters it's up to a percent, never before what it answers`() {
        show()
        appears(first)
        to("Reply to your comment").press()
        appears("Spoilers up to")
        at("41%")
        slide("Spoilers up to", 5f)
        at("24%")
        slide("Spoilers up to", 70f)
        appears("That's past where you are")
        box("Write a reply…").performTextInput("It gets worse")
        inSheet("Reply").press()
        goes("Replying to")
        assertEquals(listOf("comment cb-salt 70.0 null to map under null: It gets worse"), sent())
    }

    @Test fun `an answer to an answer opens no earlier than either`() {
        saying("yes") { it.copy(anchor = 30.2) }
        show()
        appears(first)
        to("Reply to Leo Park").press()
        slide("Spoilers up to", 0f)
        at("31%")
    }

    @Test fun `an answer to the end stays at the end`() {
        reads { it.copy(status = "finished") }
        show()
        appears(first)
        to("What an ending.")
        to("Reply to Leo Park")
        page.onAllNodes(hasContentDescription("Reply to Leo Park")).onLast().press()
        appears("Spoilers up to")
        assertTrue(has(hasText("The end") and hasAnyAncestor(isDialog())))
        box("Write a reply…").performTextInput("I cried")
        inSheet("Reply").press()
        goes("Replying to")
        assertEquals(listOf("comment cb-salt 100.0 null to end under null: I cried"), sent())
    }

    @Test fun `what you wrote stays until it's known to be up, and then it's there once`() {
        write()
        box().performTextInput("Once")
        service.after = { if (it.startsWith("markPassage")) throw late }
        service.before = { if (it.startsWith("yourComments")) throw offline }
        inSheet("Post").press()
        appears("Couldn't post that.")
        turn.emulateSavedInstanceStateRestore()
        appears("New comment")
        assertTrue(has(hasSetTextAction() and hasText("Once")))
        service.after = {}
        service.before = {}
        inSheet("Post").press()
        goes("New comment")
        assertEquals(1, sent().size)
        assertEquals(1, service.talks.getValue("cb-salt").comments.count { it.body == "Once" })
    }

    @Test fun `what you picked is still picked after the phone turned`() {
        write()
        about("A page or pages")
        box("First page").performTextReplacement("12")
        box("Last page").performTextReplacement("14")
        box().performTextInput("Hm")
        turn.emulateSavedInstanceStateRestore()
        appears("New comment")
        inSheet("Post").press()
        goes("New comment")
        assertEquals(listOf("markPassage cb-salt pages 3.44 4.38 null: Hm"), sent())
    }

    @Test fun `a second tap while it's going up does nothing`() {
        write()
        box().performTextInput("Twice")
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("markPassage")) answer.await() }
        val post = page.onNode(hasText("Post") and hasClickAction()).fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread {
            post()
            post()
        }
        page.waitForIdle()
        answer.complete(Unit)
        goes("New comment")
        assertEquals(1, service.talks.getValue("cb-salt").comments.count { it.body == "Twice" })
    }

    @Test fun `leaving with words asks first`() {
        write()
        box().performTextInput("Half a th")
        called("Cancel").press()
        appears("Discard what you wrote?")
        dialog("Keep writing").press()
        goes("Discard what you wrote?")
        page.runOnUiThread { Espresso.pressBackUnconditionally() }
        appears("Discard what you wrote?")
        page.onAllNodes(hasText("Discard") and hasClickAction()).onLast().press()
        goes("New comment")
        assertTrue(sent().isEmpty())
        to("What did you think?").press()
        appears("New comment")
        assertFalse("it starts empty", has(says("Half a th")))
    }

    @Test fun `out of the club the words stay until you've seen why`() {
        write()
        box().performTextInput("Farewell")
        service.clubs = service.clubs.filter { it.id != "tide" }
        inSheet("Post").press()
        appears("Couldn't post that. Are you still in this club?")
        assertTrue(has(hasSetTextAction() and hasText("Farewell")))
        called("Cancel").press()
        appears("Discard what you wrote?")
        page.onAllNodes(hasText("Discard") and hasClickAction()).onLast().press()
        appears("Discussion not found")
    }

    @Test fun `what it answers was deleted meanwhile, and it still goes up`() {
        show()
        appears(first)
        to("Reply to Ana Reyes").press()
        appears("Replying to Ana Reyes")
        saying("start") { it.copy(deletedAt = "2026-12-31T00:00:00+00:00", body = "") }
        later { model.load() }
        page.waitForIdle()
        assertTrue("you still see what you're answering", has(hasText(first) and hasAnyAncestor(isDialog())))
        box("Write a reply…").performTextInput("Still true")
        inSheet("Reply").press()
        goes("Replying to")
        there("Still true")
        there("Comment deleted.")
    }

    @Test fun `too long is said, not cut off`() {
        write()
        box().performTextReplacement("a".repeat(4001))
        appears("4,001 / 4,000")
        inSheet("Post").assertIsNotEnabled()
        box().performTextReplacement("😀".repeat(4000))
        appears("4,000 / 4,000")
        inSheet("Post").assertIsEnabled()
        box().performTextReplacement("short")
        goes("/ 4,000")
    }

    @Test fun `yours can be changed`() {
        show()
        appears(first)
        more("your comment", "Edit")
        appears("Edit comment")
        inSheet("Save").assertIsNotEnabled()
        box("Comment").performTextReplacement("The map is right.")
        inSheet("Save").press()
        goes("Edit comment")
        assertEquals(listOf("editComment map The map is right."), asked("editComment"))
        there("The map is right.")
        there("edited")
    }

    @Test fun `and not when it was deleted elsewhere`() {
        show()
        appears(first)
        more("your comment", "Edit")
        appears("Edit comment")
        box("Comment").performTextReplacement("The map is right.")
        saying("map") { it.copy(deletedAt = "2026-12-31T00:00:00+00:00", body = "") }
        inSheet("Save").press()
        appears("That comment was deleted.")
        assertTrue(has(hasSetTextAction() and hasText("The map is right.")))
    }

    @Test fun `a comment's own menu answers it too`() {
        show()
        appears(first)
        more("your comment", "Reply")
        appears("Replying to")
        assertTrue(has(hasText("The map is wrong, and she knows it.") and hasAnyAncestor(isDialog())))
    }

    @Config(fontScale = 2f)
    @Test fun `large words have room`() {
        write()
        about("A page or pages")
        for (words in listOf("First page", "Last page", "Opens for each person at 41%.")) {
            appears(words)
            assertTrue(words, page.onAllNodes(says(words) and hasAnyAncestor(isDialog())).onLast().fetchSemanticsNode().size.height > 0)
        }
        page.everyTargetIsBigEnough()
        assertTrue(page.onNode(hasText("Post") and hasClickAction()).fetchSemanticsNode().config.contains(SemanticsProperties.Disabled))
    }
}

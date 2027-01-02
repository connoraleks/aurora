package live.bookworms.app.friends

import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.Reply
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.design.everyTargetIsBigEnough
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** A review on its own page, with what others said to it. */
class ReviewPageTest : OnPeople() {
    @Before fun answered() {
        service.withActivity()
        service.replies = mapOf(
            "r-ana" to listOf(Reply("a1", service.somebody("leo"), "First!", before(20)), Reply("a2", service.somebody("ana"), "Glad you liked it.", before(10)), Reply("a3", service.you, "Next on my list.", before(0))),
            "mine" to listOf(Reply("b1", service.somebody("ana"), "You were right.", before(5)), Reply("b2", service.you, "Told you.", before(3))),
        )
        service.reviewed += ReviewCard("mine", service.you, SALT, "finished", before(60 * 24 * 3), rating = 8, review = "Slow, then not.")
    }

    private var left = 0
    private val model by lazy { ReviewModel(service, activity, store, copy) }
    private var copy = "r-ana"

    private fun show(id: String = "r-ana", shown: Boolean = false, covers: Boolean = true) {
        copy = id
        runBlocking { store.load(force = true) }
        shows { ReviewPage(model, activity, shown, covers, doors, now = { time }) { left++ } }
    }

    private fun ana(change: (ReviewCard) -> ReviewCard) {
        service.reviewed = service.reviewed.map { if (it.id == "r-ana") change(it) else it }
    }

    private val box get() = page.onNode(hasSetTextAction())
    private fun back() = page.runOnIdle { page.activity.onBackPressedDispatcher.onBackPressed() }
    private fun at(words: String) = page.onAllNodes(hasText(words)).onFirst().fetchSemanticsNode().positionInRoot.y

    @Test fun `their words, and the replies under them, the oldest first`() {
        show()
        appears("I read it twice.")
        assertTrue(has(hasText("finished The Copper Orchard 🎉")))
        assertTrue(has(hasText("1 h ago")))
        assertTrue(at("First!") < at("Glad you liked it.") && at("Glad you liked it.") < at("Next on my list."))
        assertEquals("only at the one whose review it is", 1, page.onAllNodes(hasText("Reviewer")).fetchSemanticsNodes().size)
        assertTrue(has(hasText("20 min ago")))
        assertTrue(has(hasText("Just now")))
        assertFalse("you're there already", has(hasClickAction() and hasText("3 replies")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `a friend can be answered in private instead`() {
        show()
        appears("First!")
        button("Message Ana privately instead").performScrollTo().performClick()
        assertEquals(listOf("write to ana"), opened)
    }

    @Test fun `who isn't a friend can't, and you don't write to yourself`() {
        service.friendIds = listOf("leo")
        show()
        appears("First!")
        assertFalse(has(hasText("privately", substring = true)))
    }

    @Test fun `under your own there's nobody to write to`() {
        show("mine")
        appears("Told you.")
        assertFalse(has(hasText("privately", substring = true)))
    }

    @Test fun `faces, the book and a cheer do what they do elsewhere`() {
        show()
        appears("First!")
        called("Leo Park's page").performScrollTo().performClick()
        page.onNode(hasClickAction() and hasText("finished The Copper Orchard", substring = true)).performScrollTo().performClick()
        assertEquals(listOf("person leo_reads", "book copper"), opened)
        called("Applause, 1").performScrollTo().performClick()
        appears("Applause, 2")
        called("Applause, 2").assertIsSelected()
        assertTrue("cheer review r-ana clap true" in service.asked)
    }

    @Test fun `you delete yours, after a question`() {
        show()
        appears("Next on my list.")
        page.onNode(hasClickAction() and hasText("Delete")).performScrollTo().performClick()
        appears("Delete this reply?")
        appears("It's deleted for good.")
        dialog("Cancel").performClick()
        assertTrue(has(hasText("Next on my list.")))
        page.onNode(hasClickAction() and hasText("Delete")).performClick()
        dialog("Delete").performClick()
        goes("Next on my list.")
        assertTrue("removeReply a3" in service.asked)
    }

    @Test fun `and you report others'`() {
        show()
        appears("First!")
        page.onAllNodes(hasClickAction() and hasText("Report")).apply { assertEquals(2, fetchSemanticsNodes().size) }.onFirst().performScrollTo().performClick()
        appears("What's wrong?")
        page.onNode(hasText("Spam", substring = true) and hasClickAction()).performClick()
        page.onNode(hasText("Send report") and hasClickAction()).performClick()
        appears("Reported. Thanks.")
        assertTrue(service.asked.any { it.startsWith("reportReply a1 ") })
    }

    @Test fun `under your own review others' replies have both in a menu, also when held`() {
        show("mine")
        appears("You were right.")
        assertTrue("you", has(hasText("You") and hasClickAction()))
        assertFalse(has(hasClickAction() and hasText("Report")))
        assertEquals("your own", 1, page.onAllNodes(hasClickAction() and hasText("Delete")).fetchSemanticsNodes().size)
        called("More for Ana Reyes' reply").performScrollTo().performClick()
        pick("Report")
        appears("Report reply")
        called("Cancel").performClick()
        goes("What's wrong?")
        page.onNode(hasText("You were right.")).performTouchInput { longClick() }
        pick("Delete")
        dialog("Delete").performClick()
        goes("You were right.")
        assertTrue("removeReply b1" in service.asked)
    }

    @Test fun `nobody has answered`() {
        service.replies = emptyMap()
        show()
        appears("No replies yet. Be the first.")
        assertTrue(has(says("Reply to Ana…")))
    }

    @Test fun `nor under yours`() {
        service.replies = emptyMap()
        show("mine")
        appears("No replies yet.")
        assertFalse(has(says("Be the first")))
        assertTrue(has(says("Answer your friends…")))
    }

    @Test fun `a reply goes up once, and the box is empty for the next`() {
        show()
        appears("First!")
        button("Reply").assertIsNotEnabled()
        box.performTextInput("  ")
        button("Reply").assertIsNotEnabled()
        box.performTextInput("Same here.")
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("answer")) hold.await() }
        button("Reply").assertIsEnabled().performScrollTo().performClick()
        page.waitForIdle()
        assertFalse("not before the database has it", has(hasText("Same here.") and !hasSetTextAction()))
        hold.complete(Unit)
        until { has(hasText("Same here.") and !hasSetTextAction()) }
        assertFalse(has(hasSetTextAction() and hasText("Same here.", substring = true)))
        assertEquals(1, service.asked.count { it.startsWith("answer ") })
        assertEquals("answer r-ana Same here.", service.asked.single { it.startsWith("answer ") })
    }

    @Test fun `one that didn't go up stays in the box, and says why`() {
        show()
        appears("First!")
        box.performTextInput("Same here.")
        service.before = { throw lost }
        button("Reply").performScrollTo().performClick()
        appears("You're offline")
        assertTrue(has(hasSetTextAction() and hasText("Same here.")))
    }

    @Test fun `it counts near the end, and points out more than a thousand letters without cutting any`() {
        show()
        appears("First!")
        box.performTextInput("a".repeat(800))
        page.waitForIdle()
        assertFalse(has(says("/1000")))
        box.performTextInput("b")
        appears("801/1000")
        box.performTextInput("c".repeat(300))
        appears("1101/1000")
        assertTrue(has(hasText("That's 1,101 characters. This can have 1,000.")))
        button("Reply").assertIsNotEnabled()
        box.performTextReplacement("Same here.")
        goes("This can have")
        button("Reply").assertIsEnabled()
    }

    @Test fun `Back asks first when something is typed`() {
        show()
        appears("First!")
        box.performTextInput("Same")
        called("Back").performClick()
        appears("Discard what you wrote?")
        dialog("Keep writing").performClick()
        assertEquals(0, left)
        back()
        dialog("Discard").performClick()
        page.waitForIdle()
        assertEquals(1, left)
    }

    @Test fun `and doesn't when nothing is`() {
        show()
        appears("First!")
        called("Back").performClick()
        assertEquals(1, left)
    }

    @Test fun `what's typed and what you asked to see are still there when the phone turns`() {
        ana { it.copy(myPercent = 40.0) }
        show()
        appears("Show anyway")
        assertFalse("nothing of the replies", has(says("First!")) || has(says("Replies")) || has(hasSetTextAction()))
        assertFalse(has(says("I read it twice.")))
        button("Show anyway").performClick()
        appears("First!")
        box.performTextInput("Same")
        turn.emulateSavedInstanceStateRestore()
        appears("First!")
        assertTrue(has(hasSetTextAction() and hasText("Same")))
    }

    @Test fun `one you asked to see where you came from is open`() {
        ana { it.copy(myPercent = 40.0) }
        show(shown = true)
        appears("First!")
    }

    @Test fun `one that waits shows neither words nor replies`() {
        ana { it.copy(waits = true, review = null, rating = null) }
        show()
        appears("You're reading this together.")
        assertFalse(has(says("First!")) || has(hasSetTextAction()))
    }

    @Test fun `swear words are covered when you want them to be`() {
        service.replies = mapOf("r-ana" to listOf(Reply("a1", service.somebody("leo"), "Damn shit!", before(20))))
        show()
        appears("Leo Park")
        assertFalse(has(says("shit")))
    }

    @Test fun `one that isn't there says so`() {
        service.reviewed = emptyList()
        show()
        appears("That review isn't there anymore")
        assertTrue(has(says("It was taken down, or its book was made private.")))
        called("Back").performClick()
        assertEquals(1, left)
    }

    @Test fun `without a connection you can try again`() {
        service.before = { if (it.startsWith("review ")) throw lost }
        show()
        appears("You're not connected. Connect to see this review.")
        service.before = {}
        button("Try again").performClick()
        appears("First!")
    }

    @Test fun `an old one says that it may be out of date`() {
        show()
        appears("First!")
        service.before = { throw lost }
        runBlocking { model.load() }
        appears("These may be out of date.")
        assertTrue(has(says("First!")))
    }

    @Test fun `whoever you block on the way is gone when you're back`() {
        show()
        appears("First!")
        runBlocking { store.block(service.somebody("ana")) }
        appears("That review isn't there anymore")
        assertFalse(has(says("I read it twice.")) || has(says("Glad you liked it.")))
    }
}

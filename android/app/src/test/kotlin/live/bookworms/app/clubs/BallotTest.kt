package live.bookworms.app.clubs

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.center
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Nomination
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.BookVote
import live.bookworms.rules.VoteStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** Ranking the books, and what it shows once that's sent. */
class BallotTest : OnVote() {
    private fun voting(vararg sent: String) {
        open(VoteStatus.Voting, sent.toList())
        appears(if (sent.isEmpty()) "On the ballot" else "Your vote is in")
    }

    private fun put(title: String, place: Int) = called("Put $title in place $place").press()
    private fun told(words: String) = until { page.onAllNodes(SemanticsMatcher.expectValue(SemanticsProperties.LiveRegion, LiveRegionMode.Polite) and hasContentDescription(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun rows() = page.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsActions.CustomActions)).fetchSemanticsNodes().sortedBy { it.boundsInRoot.top }
    private fun order() = rows().map { row -> row.config[SemanticsProperties.Text].joinToString(" ") { it.text } }
    private fun way(title: String, way: String) = page.runOnUiThread { rows().first { row -> row.config[SemanticsProperties.Text].any { it.text == title } }.config[SemanticsActions.CustomActions].first { it.label == way }.action() }
    private fun cast() = asked("castBallot")
    private fun enabled(name: String) = SemanticsProperties.Disabled !in button(name).fetchSemanticsNode().config

    @Test fun `you tap the books in the order you want them, and send it`() {
        voting()
        for (words in listOf("Your favorite", "1 of 4 has voted. You can change your vote until voting closes.")) assertTrue(words, has(hasText(words)))
        assertFalse("nothing to send", enabled("Cast my vote"))
        put("Circe", 1)
        told("Circe, place 1")
        for (words in listOf("Left out for now", "Your next one", "Tap the rest in order. A book you leave out gets no points.", "Not sent yet. This device keeps your order.")) assertTrue(words, has(hasText(words)))
        put("Hild", 2)
        put("Matrix", 3)
        appears("That's all of them. Drag to change the order.")
        for (gone in listOf("Left out for now", "Your next one")) assertFalse(gone, has(hasText(gone)))
        assertEquals(listOf("1 Circe Madeline Miller", "2 Hild Nicola Griffith", "3 Matrix Lauren Groff"), order())
        page.everyTargetIsBigEnough()
        assertEquals(emptyList<String>(), cast())
        button("Cast my vote").press()
        appears("Your vote is in")
        assertEquals(listOf("castBallot r-feb [n-circe, n-hild, n-matrix]"), cast())
        told("Your vote is in")
    }

    @Test fun `a book in the order moves by its handle, and by TalkBack's own ways`() {
        voting()
        put("Circe", 1)
        put("Hild", 2)
        put("Matrix", 3)
        called("Move Matrix").press()
        page.waitForIdle()
        pick("Move to the top")
        until { order().first().startsWith("1 Matrix") }
        told("Matrix, place 1")
        way("Matrix", "Move down")
        until { order().first().startsWith("1 Circe") }
        told("Matrix, place 2")
        assertEquals(listOf("n-circe", "n-matrix", "n-hild"), model.page.value.order)
    }

    @Test fun `or by dragging it`() {
        voting()
        put("Circe", 1)
        put("Hild", 2)
        called("Move Circe").performScrollTo().performTouchInput { swipe(center, center + Offset(0f, 400f), 400) }
        until { model.page.value.order == listOf("n-hild", "n-circe") }
        told("Circe, place 2")
    }

    @Test fun `one is left out again, and a tap on it opens its page`() {
        voting()
        put("Circe", 1)
        put("Hild", 2)
        page.onNode(hasClickAction() and hasText("Circe")).press()
        assertEquals(listOf("book b-circe"), opened)
        called("Leave out Circe").press()
        told("Circe left out")
        until { order() == listOf("1 Hild Nicola Griffith") }
        called("Put Circe in place 2")
        called("Leave out Hild").press()
        appears("On the ballot")
        assertFalse(enabled("Cast my vote"))
        assertFalse("nothing changed", has(says("Not sent yet")))
    }

    @Test fun `once it's in it shows your first three, the rest, and how many voted`() {
        // One more than stand up front.
        more = { it.copy(nominations = it.nominations + Nomination("n-dune", DUNE, club = true)) }
        voting("n-circe", "n-hild", "n-dune", "n-matrix")
        for (words in listOf("Circe is your first pick.", "4. Matrix", "2 of 4 have voted.", "The winner shows here once voting closes.")) assertTrue(words, has(hasText(words)))
        for (one in listOf("1. Circe", "2. Hild", "3. Dune")) called(one)
        assertFalse("nothing to do", has(says("Tap the books")) || has(hasText("Cast my vote")))
        called("1. Circe").press()
        assertEquals(listOf("book b-circe"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `your vote is changed, or kept as it was`() {
        voting("n-circe", "n-hild")
        button("Change my vote").press()
        appears("Change what you like. Your old vote counts until you save.")
        assertFalse("nothing changed yet", enabled("Save my new order"))
        called("Leave out Circe").press()
        appears("Not saved yet. This device keeps your order.")
        button("Keep my vote as it was").press()
        appears("Circe is your first pick.")
        button("Change my vote").press()
        put("Matrix", 3)
        turn.emulateSavedInstanceStateRestore()
        appears("Change what you like. Your old vote counts until you save.")
        button("Save my new order").press()
        appears("Your vote is in")
        assertEquals(listOf("castBallot r-feb [n-circe, n-hild, n-matrix]"), cast())
        assertTrue("as many as before", has(hasText("2 of 4 have voted.")))
    }

    @Test fun `what wasn't sent is still to send`() {
        voting()
        put("Circe", 1)
        fails("castBallot", lost)
        button("Cast my vote").press()
        appears("You're offline.")
        dialog("OK").performClick()
        assertTrue(has(hasText("Not sent yet. This device keeps your order.")))
        assertTrue(enabled("Cast my vote"))
        assertEquals(listOf("1 Circe Madeline Miller"), order())
    }

    @Test fun `while it's sent nothing else moves`() {
        voting("n-circe")
        button("Change my vote").press()
        put("Hild", 2)
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("cast")) held.await() }
        button("Save my new order").press()
        until { cast().isNotEmpty() }
        for (name in listOf("Keep my vote as it was", "Close voting")) assertFalse(name, enabled(name))
        for (name in listOf("Leave out Hild", "Move Hild", "Put Matrix in place 3")) called(name).assertIsNotEnabled()
        held.complete(Unit)
        appears("Your vote is in")
    }

    @Test fun `the only book is ranked too`() {
        more = { it.copy(nominations = it.nominations.take(1)) }
        voting()
        put("Hild", 1)
        appears("That's the only book this time.")
        assertFalse("nowhere to move", has(hasContentDescription("Move Hild")))
        button("Cast my vote").press()
        called("1. Hild")
    }

    @Test fun `a book that left meanwhile goes from the order, and it's sent again`() {
        voting()
        put("Hild", 1)
        put("Matrix", 2)
        change { it.copy(nominations = it.nominations.filter { one -> one.book.title != "Matrix" }) }
        fails("castBallot", BackendError(400, BookVote.BOOKS_CHANGED, "not in this round"))
        button("Cast my vote").press()
        appears("The books changed.")
        dialog("OK").performClick()
        until { order() == listOf("1 Hild Nicola Griffith") }
        service.before = {}
        button("Cast my vote").press()
        appears("Your vote is in")
        assertEquals("castBallot r-feb [n-hild]", cast().last())
    }

    @Test fun `fifty books are still ranked one by one, down to the last`() {
        more = { it.copy(nominations = List(50) { at -> it.nominations.first().let { one -> one.copy(id = "n-$at", book = one.book.copy(id = "b-$at", title = "Book ${at + 1}")) } }) }
        voting()
        for (at in 1..50) put("Book $at", at)
        appears("That's all of them. Drag to change the order.")
        called("Move Book 50").performScrollTo().performTouchInput { swipe(center, center - Offset(0f, 300f), 400) }
        until { rows().indexOfFirst { row -> row.config[SemanticsProperties.Text].any { it.text == "Book 50" } } < 49 }
        button("Cast my vote").performScrollTo().press()
        appears("Your vote is in")
        assertTrue(has(hasText("4. Book 4")))
    }

    @Test fun `a vote holds fifty, and then one has to go for another`() {
        fun books(count: Int): (RoundDetail) -> RoundDetail = { it.copy(nominations = List(count) { at -> it.nominations.first().let { one -> one.copy(id = "n-$at", book = one.book.copy(id = "b-$at", title = "Book ${at + 1}")) } }) }
        more = books(51)
        voting()
        later { model.arrange(List(50) { "n-$it" }) }
        appears("A vote holds 50 books. Leave one out to add another.")
        assertFalse(has(hasText("Your next one")))
        called("Put Book 51 in place 51").assertIsNotEnabled()
        called("Leave out Book 1").performScrollTo().press()
        put("Book 51", 50)
        button("Cast my vote").performScrollTo().press()
        appears("Your vote is in")
    }

    @Test @Config(fontScale = 2f, qualifiers = "w320dp-h600dp-xhdpi") fun `at the largest text a title has room on a small phone`() {
        val long = "The Wonderful Adventures of Nils Holgersson"
        more = { it.copy(nominations = it.nominations.map { one -> one.copy(book = one.book.copy(title = long)) }.take(1)) }
        voting()
        put(long, 1)
        val title = page.onNode(hasText(long), useUnmergedTree = true).fetchSemanticsNode()
        assertTrue("${title.size}", title.size.width >= with(page.density) { 120.dp.toPx() })
    }

    @Test fun `what only TalkBack hears leaves no gap`() {
        voting()
        val intro = page.onNode(hasText("Nominate, rank, and let the count decide.")).fetchSemanticsNode().boundsInRoot
        val heard = page.onNode(SemanticsMatcher.keyIsDefined(SemanticsProperties.LiveRegion)).fetchSemanticsNode().boundsInRoot
        val steps = page.onNode(hasText("1 Nominate"), useUnmergedTree = true).fetchSemanticsNode().boundsInRoot
        assertTrue("$intro $heard $steps", steps.top - intro.bottom < with(page.density) { 52.dp.toPx() })
    }

    @Test fun `who runs it closes it once everybody voted`() {
        more = { it.copy(votesIn = 4) }
        voting("n-circe")
        appears("Everyone has voted.")
        assertTrue(has(hasText("Close voting to see the winner.")))
    }

    @Test @Config(fontScale = 2f) fun `at the largest text it all still fits a finger`() {
        voting()
        put("Circe", 1)
        page.everyTargetIsBigEnough()
        button("Cast my vote").press()
        appears("Your vote is in")
        page.everyTargetIsBigEnough()
    }
}

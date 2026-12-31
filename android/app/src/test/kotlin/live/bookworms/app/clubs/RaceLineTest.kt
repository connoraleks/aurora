package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.width
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.unit.dp
import live.bookworms.app.friends.OnPeople
import live.bookworms.rules.Race
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class RaceLineTest : OnPeople() {
    private fun show(vararg rows: Race.Row, me: String? = "me") = shows {
        Box(Modifier.width(332.dp)) { RaceLine(rows.toList(), me, "the line", { Box(Modifier.fillMaxSize().testTag(it)) }) }
    }

    /** Where the middle of a face is, as a share of what the middles can reach. */
    private fun at(id: String) = page.onNode(hasTestTag(id), useUnmergedTree = true).fetchSemanticsNode().boundsInRoot.let { (it.center.x / page.density.density - 16) / 300 }

    @Test fun `everyone stands at their place`() {
        show(Race.Row("ana", 71.0), Race.Row("me", 42.0), Race.Row("leo", 0.0), Race.Row("ines", 30.0, finished = true))
        assertEquals(1f, at("ines"), 0.01f)
        assertEquals(0.71f, at("ana"), 0.01f)
        assertEquals(0.42f, at("me"), 0.01f)
        assertEquals(0f, at("leo"), 0.01f)
    }

    @Test fun `two at the same place stand side by side`() {
        show(Race.Row("ana", 50.0), Race.Row("me", 50.0))
        assertEquals("you keep yours", 0.5f, at("me"), 0.01f)
        assertEquals(34f / 300, at("me") - at("ana"), 0.01f)
    }

    @Test fun `of a crowd three show, and how many more there are`() {
        show(*(1..6).map { Race.Row("r$it", 20.0) }.toTypedArray(), Race.Row("me", 20.0))
        assertTrue(page.onAllNodes(hasText("+4"), useUnmergedTree = true).fetchSemanticsNodes().size == 1)
        assertTrue(page.onAllNodes(hasTestTag("me"), useUnmergedTree = true).fetchSemanticsNodes().size == 1)
        assertTrue(page.onAllNodes(hasTestTag("r3"), useUnmergedTree = true).fetchSemanticsNodes().isEmpty())
    }

    @Test fun `it's one thing to TalkBack`() {
        show(Race.Row("ana", 50.0), Race.Row("me", 20.0))
        page.onNode(says("the line")).assertExists()
        assertEquals(1, page.onAllNodes(says("the line")).fetchSemanticsNodes().size)
        assertTrue(page.onAllNodes(hasTestTag("ana")).fetchSemanticsNodes().isEmpty())
    }
}

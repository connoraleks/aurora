package live.bookworms.app.design

import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.junit4.ComposeTestRule
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue

/**
 * Walks what's on the page and measures everything that can be tapped: 48 dp each way, or the finger misses.
 * Links inside a sentence are as high as its lines, as everywhere, so they don't count.
 * What must stand seven to a line can be [narrow]: 32 dp wide.
 */
internal fun ComposeTestRule.everyTargetIsBigEnough(narrow: SemanticsMatcher = SemanticsMatcher("none") { false }) {
    waitForIdle()
    val least = with(density) { 48.dp.toPx() } - 1
    val targets: List<SemanticsNode> = onAllNodes(hasClickAction()).fetchSemanticsNodes().filter { node -> node.config.none { it.key.name == "LinkTestMarker" } }
    assertTrue("there is something to tap", targets.isNotEmpty())
    assertEquals(listOf<String>(), targets.filter { (it.size.width < least && !(narrow.matches(it) && it.size.width >= least / 1.5f)) || it.size.height < least }.map { "${it.config} is ${it.size}" })
}

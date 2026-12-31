package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

/** How somebody arranged their page, and the words they put on it. */
class ProfileShowcaseTest {
    @Serializable
    private data class Stored(val order: List<String>, val hidden: List<String>)

    @Serializable
    private data class Arranged(val order: List<Panel>, val visible: List<Panel>)

    @Test fun `panels stand in their order, and a new one beside its neighbor`() = replay<Stored, Arranged>("page-panels") { (order, hidden) -> PagePanels.of(order, hidden).run { Arranged(this.order, visible) } }

    @Serializable
    private data class Question(val key: String, val label: String)

    @Test fun `the questions somebody can answer`() = assertEquals(known<List<Question>>("page-prompts"), mapOf("prompts" to Prompt.entries.map { Question(it.key, it.label) }))

    @Test fun `names as typed, tidied`() = replay<List<String>, List<String>>("clean-names", ProfileShowcase::cleanNames)

    @Test fun `a long review is cut at a word`() = replay<String, Excerpt>("review-excerpt", ProfileShowcase::excerpt)
}

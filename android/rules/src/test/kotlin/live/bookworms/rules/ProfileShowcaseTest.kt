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

    @Serializable
    private data class Said(val key: String, val label: String, val hint: String)

    @Test fun `what each panel is, and what's on it`() = assertEquals(known<List<Said>>("panel-words"), mapOf("panels" to Panel.entries.map { Said(it.key, it.label, it.hint) }))

    @Serializable
    private data class Kept(val order: List<Panel>, val hidden: List<Panel>)

    @Test fun `the usual order is kept as none`() = replay<Kept, Stored>("panels-to-store") { (order, hidden) -> PagePanels(order, hidden).stored.let { Stored(it.first, it.second) } }

    @Test fun `a panel goes and comes back in its place`() {
        val away = PagePanels().showing(Panel.Reading, false).showing(Panel.Reading, false)
        assertEquals(listOf(Panel.Reading), away.hidden)
        assertEquals(Panel.entries - Panel.Reading, away.visible)
        assertEquals(PagePanels(), away.showing(Panel.Reading, true))
    }

    @Serializable
    private data class Library(val all: List<String>, val chosen: List<String>)

    @Test fun `names from your library, the ones you have most of first`() = replay<Library, List<String>>("suggest-names") { (all, chosen) -> ProfileShowcase.suggested(all, chosen) }

    @Serializable
    private data class Typed(val key: Prompt, val answer: String)

    @Test fun `answers as typed, tidied`() = replay<List<Typed>, List<Typed>>("clean-prompts") { typed -> ProfileShowcase.cleanAnswers(typed.map { PromptAnswer(it.key, it.answer) }).map { Typed(it.prompt, it.answer) } }

    @Serializable
    private data class Limits(val status: Int, val top: Int, val names: Int, val name: Int, val answers: Int, val answer: Int)

    @Test fun `as much as fits`() = assertEquals(
        known<Limits>("page-limits"),
        mapOf("limits" to ProfileShowcase.run { Limits(StatusLine.LONGEST, TopBooks.MOST, MOST_FAVORITES, LONGEST_NAME, MOST_ANSWERS, LONGEST_ANSWER) }),
    )

    @Test fun `a long review is cut at a word`() = replay<String, Excerpt>("review-excerpt", ProfileShowcase::excerpt)
}

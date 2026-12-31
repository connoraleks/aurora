package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Test

class PublicPageWordsTest {
    @Serializable
    data class Said(val label: String, val hint: String)

    @Test fun `the switch says what it does, or why it can't`() = replay<String, Said>("public-page-words") { Said(PublicPageWords.SWITCH, PublicPageWords.hint(WhoSees.of(it))) }
}

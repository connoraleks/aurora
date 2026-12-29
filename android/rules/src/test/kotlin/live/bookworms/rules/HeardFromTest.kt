package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Test

class HeardFromTest {
    @Serializable
    data class Choice(val key: String, val label: String)

    @Test
    fun `offers the website's choices, in its order`() = replay<String, List<Choice>>("heard-from") {
        HeardFrom.entries.map { Choice(it.key, it.label) }
    }
}

package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Test

/** The card the app writes about a reader. */
class ReaderPortraitTest {
    @Serializable
    private data class Share(val format: String, val label: String, val percent: Int)

    @Serializable
    private data class Said(val ready: Boolean, val headline: String, val formats: List<Share>, val numbers: List<PortraitNumber>, val lines: List<PortraitLine>, val datesHidden: Boolean)

    @Test fun `it says of a reader what the website says`() = replay<JsonElement, Said?>("portrait") { raw ->
        ReaderPortrait.of(raw)?.run { Said(ready, headline, formats.map { Share(it.format.key, it.format.label, it.percent) }, numbers, lines, datesHidden) }
    }

    @Test fun `nothing sent is no portrait`() = assertEquals(null, ReaderPortrait.of(null))
}

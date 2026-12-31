package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Test

/** What anybody may open. */
class PublicPageTest {
    @Serializable
    private data class Said(val name: String, val topBooks: List<SpaceBook>, val reading: List<PublicPage.Reading>, val finished: List<PublicPage.Finished>, val heading: String)

    @Test fun `it reads as on the website`() = replay<JsonElement, Said?>("public-page") { raw -> PublicPage.of(raw)?.run { Said(name, topBooks, reading, finished, finishedHeading) } }

    @Test fun `it's empty when there's no book to show`() {
        val emma = SpaceBook("e", "Emma")
        val none = PublicPage("Ana Reyes")
        val some = listOf(none.copy(topBooks = listOf(emma)), none.copy(reading = listOf(PublicPage.Reading(emma, 4))), none.copy(finished = listOf(PublicPage.Finished(emma, null))))
        assertEquals(listOf(true, false, false, false), (listOf(none) + some).map { it.isEmpty })
    }
}

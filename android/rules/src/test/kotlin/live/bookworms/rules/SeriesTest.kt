package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Test

class SeriesTest {
    @Serializable
    data class Book(
        val title: String,
        val subtitle: String? = null,
        val authors: List<String> = emptyList(),
        @SerialName("series_name") val name: String? = null,
        @SerialName("series_position") val position: Double? = null,
        @SerialName("series_count") val count: Int? = null,
    )

    @Serializable
    data class Named(val name: String, val position: Double?, val count: Int? = null)

    @Serializable
    data class Copy(
        val id: String = "",
        val status: String,
        @SerialName("updated_at") val updatedAt: String,
        @SerialName("series_name") val name: String? = null,
        // The database may send a number as text.
        @SerialName("series_position") val position: JsonPrimitive? = null,
        @SerialName("title_series") val titled: Named? = null,
        val book: Book,
    ) {
        fun source() = SeriesSource(
            title = book.title,
            subtitle = book.subtitle,
            authors = book.authors,
            bookSeries = book.name,
            bookPosition = book.position,
            bookCount = book.count,
            ownSeries = name,
            ownPosition = position?.let { it.doubleOrNull ?: it.content.toDoubleOrNull() },
            titleSeries = titled?.let { TitleSeries(it.name, it.position, it.count) },
        )
    }

    @Serializable
    data class Placement(val key: String, val name: String, val position: Double?, val count: Int?, val confirmed: Boolean)

    @Serializable
    data class Both(val copy: Placement?, val book: Placement?)

    private fun SeriesPlacement.answer() = Placement(key, name, position, count, confirmed)

    @Test
    fun `finds a copy's series like the website`() = replay<Copy, Both>("series") {
        Both(Series.of(it.source())?.answer(), Series.ofBook(it.source())?.answer())
    }

    @Serializable
    private data class Line(
        @SerialName("series_name") val name: String? = null,
        @SerialName("series_position") val position: Double? = null,
        @SerialName("series_count") val count: Int? = null,
    )

    @Test
    fun `says which book of a series it is, like the website`() = replay<Line, String?>("series-line") { Series.line(it.name, it.position, it.count) }

    @Test
    fun `finds the series named after its first book`() = replay<List<Copy>, Map<String, Named>>("series-by-title") { copies ->
        Series.byTitle(copies.associate { it.id to it.source() }).mapValues { (_, series) -> Named(series.name, series.position, series.count) }
    }

    @Serializable
    data class Typed(val copy: Copy, val name: String, val position: String)

    @Test
    fun `saves a typed series like the website`() = replay<Typed, JsonElement>("series-edit") {
        when (val edit = Series.edit(it.copy.source(), it.name, it.position)) {
            SeriesEdit.Unchanged -> JsonNull
            is SeriesEdit.Problem -> buildJsonObject { put("error", edit.words) }
            is SeriesEdit.Save -> buildJsonObject {
                put("series_name", edit.name)
                // As JavaScript writes it: 2, not 2.0.
                put("series_position", edit.position?.let { p -> if (p % 1 == 0.0) JsonPrimitive(p.toInt()) else JsonPrimitive(p) } ?: JsonNull)
            }
        }
    }

    @Test
    fun `writes a number the way it was meant`() {
        assertEquals("2", Series.number(2.0))
        assertEquals("2.5", Series.number(2.5))
    }

    @Test
    fun `reads a number from any keyboard`() {
        val source = SeriesSource("Golden Son")
        assertEquals(SeriesEdit.Save("Red Rising", 2.5), Series.edit(source, "Red Rising", "٢,٥"))
    }
}

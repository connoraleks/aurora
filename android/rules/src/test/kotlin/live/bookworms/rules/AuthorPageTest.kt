package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class AuthorPageTest {
    @Serializable
    data class Mine(
        val id: String,
        val status: String,
        val rating: Int? = null,
        @SerialName("total_pages") val ownPages: Int? = null,
        @SerialName("series_name") val ownSeries: String? = null,
        @SerialName("series_position") val ownPosition: Double? = null,
        @SerialName("updated_at") val updatedAt: String,
        val book: Book,
    ) {
        @Serializable
        data class Book(
            val id: String,
            val title: String,
            val subtitle: String?,
            val authors: List<String>,
            @SerialName("cover_url") val cover: String?,
            @SerialName("page_count") val pages: Int?,
            @SerialName("published_year") val year: Int?,
            @SerialName("series_name") val series: String?,
            @SerialName("series_position") val position: Double?,
            @SerialName("series_count") val count: Int?,
        )

        fun copy() = AuthorCopy(
            id = id, status = status, rating = rating, bookId = book.id, coverUrl = book.cover, pages = ownPages ?: book.pages, year = book.year,
            source = SeriesSource(book.title, book.subtitle, book.authors, book.series, book.position, book.count, ownSeries, ownPosition),
        )
    }

    @Serializable
    data class Asked(val mine: List<Mine>, val catalog: List<FoundBook>) {
        fun space(): AuthorSpace {
            val copies = mine.map { it.copy() }
            return AuthorPage.space(copies, catalog, AuthorPage.readInSeries(copies.map { it.status to it.source }))
        }
    }

    @Test
    fun `lays out an author's books like the website`() = replay<Asked, AuthorSpace>("author-space") { it.space() }

    @Serializable
    data class Sorting(val sort: String, val label: String, val tiles: List<AuthorTile>)

    @Test
    fun `sorts them like the website`() = replay<Sorting, List<String>>("author-sorts") { asked ->
        val sort = AuthorSort.entries.first { it.key == asked.sort }
        assertEquals(asked.label, sort.label)
        AuthorPage.sorted(asked.tiles, sort).map { it.title }
    }

    @Serializable
    data class Lines(val places: List<Int>, val labels: List<List<String>>, val spoken: List<String>, val next: String?)

    @Test
    fun `says each book's place like the website`() = replay<Asked, Lines>("author-series-lines") { asked ->
        val space = asked.space()
        Lines(
            places = space.series.map(AuthorPage::placeInSeries),
            labels = space.series.map { it.tiles.map(AuthorPage::tileLabel) },
            spoken = (space.series.flatMap { it.tiles } + space.standalone).map(AuthorPage::spoken),
            next = space.upNext?.let(AuthorPage::upNext),
        )
    }

    @Test
    fun `says when an author lived, like the website`() = replay<String?, String?>("author-life", AuthorPage::life)
}

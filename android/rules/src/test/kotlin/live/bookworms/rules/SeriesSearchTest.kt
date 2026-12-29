package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

/** Series in Search and on their own page, answered by the website. */
class SeriesSearchTest {
    @Serializable
    data class Ranking(val query: String, val limit: Int, val series: List<BookSeries>)

    @Test
    fun `puts the best fit first like the website`() = replay<Ranking, List<BookSeries>>("series-rank") { SeriesSearch.rank(it.query, it.series, it.limit) }

    @Serializable
    data class Mine(val query: String, val shelf: List<AuthorPageTest.Mine>)

    @Test
    fun `finds the series of your books like the website`() = replay<Mine, List<BookSeries>>("series-library") { asked ->
        SeriesSearch.library(asked.query, asked.shelf.map { it.copy() })
    }

    @Serializable
    data class Merging(val query: String, val limit: Int, val shelf: List<AuthorPageTest.Mine>, val catalog: List<BookSeries>)

    @Serializable
    data class Merged(val key: String, val name: String, val author: String?, val count: Int, val books: List<BookSeries.Cover>, val libraryCount: Int, val line: String)

    @Test
    fun `lists yours before the catalog's like the website`() = replay<Merging, List<Merged>>("series-merge") { asked ->
        SeriesSearch.merge(SeriesSearch.library(asked.query, asked.shelf.map { it.copy() }), asked.catalog, asked.limit)
            .map { Merged(it.key, it.name, it.author, it.count, it.books, it.libraryCount, SeriesSearch.line(it)) }
    }

    @Serializable
    data class Page(val name: String, val author: String?, val shelf: List<AuthorPageTest.Mine>, val found: List<FoundBook>)

    @Serializable
    data class Laid(val tiles: List<AuthorTile>, val mine: Int, val missing: List<String>, val titles: List<String>, val count: String)

    @Test
    fun `lays out a series like the website`() = replay<Page, Laid>("series-space") { asked ->
        val space = SeriesSearch.space(asked.name, asked.author, asked.shelf.map { it.copy() }, asked.found)
        Laid(space.tiles, space.mine, space.missing.map { it.key }, space.tiles.map(SeriesSearch::numbered), SeriesSearch.countLine(space.tiles.size, space.mine))
    }

    @Serializable
    data class Rest(val mine: Int, val missing: Int)

    @Test
    fun `words the button for the rest like the website`() = replay<Rest, String?>("series-add-rest") { SeriesSearch.addRestLabel(it.mine, it.missing) }

    @Test
    fun `asks above ten and adds sixty at most, as the website does`() = assertEquals(10 to 60, SeriesSearch.ADD_ASKS to SeriesSearch.ADD_MOST)
}

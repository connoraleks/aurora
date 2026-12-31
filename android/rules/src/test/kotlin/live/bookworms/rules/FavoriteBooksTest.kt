package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

/** The books behind somebody's favorites and their name. */
class FavoriteBooksTest {
    @Serializable
    private data class Copy(val title: String, val author: String, val status: String, val rating: Int?, val touched: String, val cover: Boolean, val series: String?, val position: Double?) {
        val about get() = SeriesSource(title, authors = listOf(author), bookSeries = series, bookPosition = position)
    }

    private fun List<Copy>.shelved(): List<Shelved> {
        val named = Series.byTitle(associate { it.title to it.about })
        return map { Shelved(ShelfBook("copy-${it.title}", it.status, it.touched, null, it.about.copy(titleSeries = named[it.title]), it.rating), it.title, if (it.cover) cover(it.title) else null) }
    }

    private fun cover(title: String) = "https://covers.example/$title"

    @Serializable
    private data class Ask(val favorites: Favorites, val shelf: List<Copy>)

    @Serializable
    private data class Pile(val name: String, val books: List<String>, val detail: String, val key: String?)

    @Serializable
    private data class Piles(val authors: List<Pile>, val series: List<Pile>, val otherAuthors: List<String>, val otherSeries: List<String>)

    @Test fun `a favorite's books, best first, and what has none is a name`() = replay<Ask, Piles>("favorite-stacks") { (favorites, shelf) ->
        fun List<FavoriteBooks.Stack>.said() = map { Pile(it.name, it.books.map(SpaceBook::id), it.detail, it.key) }
        FavoriteBooks.of(emptyList(), favorites, shelf.shelved()).run { Piles(authors.said(), series.said(), otherAuthors, otherSeries) }
    }

    @Serializable
    private data class Banner(val top: List<String>, val favorites: Favorites, val shelf: List<Copy>)

    @Test fun `the covers behind a name take turns, none twice, and too few are none`() = replay<Banner, List<String>>("favorite-banner") { (top, favorites, shelf) ->
        FavoriteBooks.of(top.map { SpaceBook(it, it, coverUrl = cover(it)) }, favorites, shelf.shelved()).banner.map(SpaceBook::id)
    }

    @Test fun `a book of the Top 8 without a cover isn't behind the name`() {
        val top = "ABCDEF".map { SpaceBook("$it", "$it", coverUrl = if (it == 'C') null else cover("$it")) }
        assertEquals(listOf("A", "B", "D", "E", "F"), FavoriteBooks.of(top, Favorites(), emptyList()).banner.map(SpaceBook::id))
    }
}

package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

/** Search, authors and what adding a book says, answered by the website. */
class FindingTest {
    @Serializable
    data class Shelved(val id: String, val book: Book) {
        @Serializable
        data class Book(val title: String, val authors: List<String>, @SerialName("series_name") val series: String? = null)
    }

    @Test
    fun `reads words like the website`() = replay<String, List<String>>("search-words", SearchMatch::words)

    @Serializable
    data class Score(val query: String, val title: String, val others: List<String?>)

    @Test
    fun `scores a title like the website`() = replay<Score, Int>("search-score") { SearchMatch.score(it.query, it.title, it.others) }

    @Serializable
    data class Asked(val query: String, val shelf: List<Shelved>)

    @Test
    fun `finds your own books like the website`() = replay<Asked, List<String>>("search-library") { asked ->
        SearchMatch.library(asked.query, asked.shelf, limit = 3) { SearchMatch.Item(it.book.title, it.book.authors, it.book.series) }.map { it.id }
    }

    @Serializable
    data class PlaceFound(val id: String, val title: String)

    @Test
    fun `finds the app's own pages like the website`() = replay<String, List<PlaceFound>>("search-places") { query ->
        SearchMatch.places(query).map { PlaceFound(it.id, it.title) }
    }

    @Serializable
    data class ClubNamed(val name: String, val description: String?)

    @Serializable
    data class ClubsAsked(val query: String, val clubs: List<ClubNamed>)

    @Test
    fun `finds your clubs like the website`() = replay<ClubsAsked, List<String>>("search-clubs") { asked ->
        SearchMatch.clubs(asked.query, asked.clubs, name = { it.name }, about = { it.description }).map { it.name }
    }

    @Serializable
    data class Shown(val shown: List<List<String?>>, val results: List<FoundBook>)

    @Test
    fun `leaves out what's listed above, like the website`() = replay<Shown, List<String>>("search-without-shown") { asked ->
        SearchMatch.withoutShown(asked.results, asked.shown.map { (title, author) -> SearchMatch.bookKey(title!!, author) }.toSet()).map { "${it.title}/${it.shelf}" }
    }

    @Serializable
    data class Recent(val recent: List<String>, val query: String)

    @Test
    fun `remembers a search like the website`() = replay<Recent, List<String>>("search-recent") { SearchMatch.remember(it.recent, it.query) }

    @Test
    fun `says where a found book sits, like the website`() = replay<String, String?>("search-status", SearchMatch::statusLabel)

    @Serializable
    data class Known(val shelf: String?, val knownReaders: Int)

    @Test
    fun `says who has a found book already, like the website`() = replay<Known, String?>("search-known") { FoundBook("Emma", shelf = it.shelf, knownReaders = it.knownReaders).knownLabel }

    @Test
    fun `reads an author's name like the website`() = replay<String, String>("author-key", AuthorSearch::key)

    @Serializable
    data class NameAsked(val query: String, val name: String)

    @Test
    fun `scores an author like the website`() = replay<NameAsked, Int>("author-match") { AuthorSearch.match(it.query, it.name) }

    private fun mine(query: String, shelf: List<Shelved>) = AuthorSearch.inLibrary(query, shelf) { it.book.authors }

    @Serializable
    data class Counted(val name: String, val libraryCount: Int)

    @Test
    fun `counts your authors like the website`() = replay<Asked, List<Counted>>("author-library") { asked ->
        mine(asked.query, asked.shelf).map { Counted(it.name, it.libraryCount) }
    }

    @Serializable
    data class Merge(val query: String, val limit: Int, val shelf: List<Shelved>, val catalog: List<Author>)

    @Serializable
    data class Line(
        val name: String,
        val openLibraryKey: String?,
        val years: String?,
        val topWork: String?,
        val photoUrl: String?,
        val reads: Int? = null,
        val libraryCount: Int,
        val line: String,
    )

    @Test
    fun `lists your authors, then the catalog's, like the website`() = replay<Merge, List<Line>>("author-merge") { asked ->
        AuthorSearch.merge(mine(asked.query, asked.shelf), asked.catalog, asked.limit)
            .map { Line(it.name, it.openLibraryKey, it.years, it.topWork, it.photoUrl, it.reads, it.libraryCount, AuthorSearch.line(it)) }
    }

    @Serializable
    data class By(val name: String, val shelf: List<Shelved>)

    @Test
    fun `finds an author's books like the website`() = replay<By, List<String>>("author-books") { asked ->
        AuthorSearch.byAuthor(asked.shelf, asked.name) { it.book.authors }.map { it.id }
    }

    @Test
    fun `knows Open Library's ids like the website`() = replay<String, Boolean>("author-id", AuthorSearch::isOpenLibraryKey)

    @Serializable
    data class Move(val was: String?, val now: String)

    @Test
    fun `says where a book was, like the website`() = replay<Move, String?>("shelve-notice") { Shelving.notice(it.was, it.now) }

    @Test
    fun `opens the page whose name you typed`() {
        for (place in SearchPlace.entries) assertEquals(place, SearchMatch.places(place.title).first())
    }

    @Test
    fun `says a rating with how many gave it, and where`() {
        assertEquals("4.2★ · 1,204 on Open Library", OutsideRating(4.16, 1204, "Open Library").summary)
        assertEquals("5.0★ · 2 friends", OutsideRating(5.0, 2, "Book Worms").summary)
        assertEquals("4.0★ · 1 friend", OutsideRating(4.0, 1, "Book Worms").summary)
    }
}

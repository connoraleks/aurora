package live.bookworms.app.search

import live.bookworms.app.data.MyClub
import live.bookworms.app.library.row
import live.bookworms.rules.Author
import live.bookworms.rules.BookSeries
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Person
import org.junit.Assert.assertEquals
import org.junit.Test

class TopListTest {
    private val messiah = row("Dune Messiah", "want_to_read", author = "Frank Herbert", id = "c1")
    private val dune = FoundBook("Dune", authors = listOf("Frank Herbert"), publishedYear = 1965, openLibraryId = "OL1W")
    private val encyclopedia = FoundBook("The Dune Encyclopedia", authors = listOf("Willis McNelly"), openLibraryId = "OL2W")
    private val series = BookSeries("dune", "Dune", "Frank Herbert", 6)
    private val comic = ComicSeries("9", "Dune: House Atreides", kind = "issue")
    private val found = FoundNow(
        "dune", books = listOf(dune, encyclopedia, FoundBook("Dune Messiah", authors = listOf("Frank Herbert"), bookId = "book-c1", shelf = "want_to_read")),
        booksAre = Looking.Done, bookSeries = listOf(series), comics = listOf(comic), authors = listOf(Author("Brian Dune", "OL9A", reads = 3)),
    )

    private fun named(rows: List<TopRow>) = rows.map {
        when (it) {
            is TopRow.Mine -> "yours ${it.row.book.title}"
            is TopRow.Found -> "book ${it.book.title}"
            is TopRow.OfSeries -> "series ${it.series.name}"
            is TopRow.By -> "author ${it.author.name}"
            is TopRow.Comic -> "comic ${it.series.name}"
            is TopRow.Somebody -> "person ${it.person.displayName}"
            is TopRow.Club -> "club ${it.club.name}"
            is TopRow.Page -> "page ${it.place.title}"
        }
    }

    @Test fun `the best of every kind in one list, and whoever wrote it`() = assertEquals(
        listOf("series Dune", "book Dune", "yours Dune Messiah", "comic Dune: House Atreides", "author Frank Herbert", "book The Dune Encyclopedia", "author Brian Dune"),
        named(topRows("dune", listOf(messiah), found)),
    )

    @Test fun `each stands there once, under a name of its own`() {
        val rows = topRows("dune", listOf(messiah), found)
        assertEquals(rows.size, rows.map { it.key }.toSet().size)
    }

    @Test fun `one added since the catalog answered stands there once too`() {
        val late = found.copy(books = listOf(dune, FoundBook("Dune Messiah", authors = listOf("Frank Herbert"), openLibraryId = "OL3W")))
        fun messiahs(known: Map<String, String>) = named(topRows("dune", listOf(messiah), late, known = known)).filter { "Messiah" in it }
        assertEquals(listOf("yours Dune Messiah"), messiahs(mapOf("OL3W" to "book-c1")))
        // By its name alone it could be another volume.
        assertEquals(2, messiahs(emptyMap()).size)
    }

    @Test fun `a book added from the list stays where it was`() {
        val before = named(topRows("dune", emptyList(), found))
        val added = row("Dune", "want_to_read", author = "Frank Herbert", id = "c2")
        assertEquals(before.filter { it.startsWith("book") }, named(topRows("dune", listOf(added), found, kept = setOf("book-c2"))).filter { it.startsWith("book") })
    }

    @Test fun `an author whose books you have says so`() {
        val writer = topRows("dune", listOf(messiah), found.copy(authors = emptyList())).filterIsInstance<TopRow.By>().single().author
        assertEquals("Frank Herbert" to 1, writer.name to writer.libraryCount)
    }

    @Test fun `a club of yours by its name, its first letters or what it says about itself, before anybody else's`() {
        val clubs = listOf(MyClub("c1", "Desert Reads", ClubRole.Member, 4, "Dune, mostly."), MyClub("c2", "Dune Club", ClubRole.Owner, 3), MyClub("c3", "Quiet Pages", ClubRole.Member, 2))
        fun found(words: String) = named(topRows(words, emptyList(), FoundNow(words), clubs = clubs))
        assertEquals(listOf("club Dune Club", "club Desert Reads"), found("dune"))
        assertEquals(listOf("club Quiet Pages"), found("qui pa"))
        assertEquals(listOf("club Dune Club", "person Dune Young"), named(topRows("dune", emptyList(), FoundNow("dune", people = listOf(Person("y", "y_reads", "Dune Young"))), clubs = clubs.drop(1))))
        assertEquals(listOf("club Dune", "book Dune"), named(topRows("dune", emptyList(), FoundNow("dune", books = listOf(dune)), clubs = listOf(MyClub("c4", "Dune", ClubRole.Member, 2)))).take(2))
        assertEquals(1, topRows("dune", emptyList(), FoundNow("dune"), clubs = clubs.drop(1)).map { it.key }.toSet().size)
    }

    @Test fun `people by their name or their username, a friend before a stranger who fits as well`() {
        val ana = Person("ana", "ana_reads", "Dune Reyes")
        val people = listOf(Person("x", "dunes", "Xavier"), ana, Person("y", "y_reads", "Dune Young"))
        assertEquals(
            listOf("person Dune Reyes", "person Xavier", "person Dune Young"),
            named(topRows("dune", emptyList(), FoundNow("dune", people = people), friends = listOf(ana))),
        )
    }

    @Test fun `the app's own pages`() =
        assertEquals(listOf("page Book awards"), named(topRows("pulitzer", emptyList(), FoundNow("pulitzer"))))
}

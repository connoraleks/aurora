package live.bookworms.app.clubs

import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.FreeBook
import live.bookworms.app.data.LibraryBook
import live.bookworms.app.data.ME
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.library.row
import live.bookworms.rules.ClubLibrary
import live.bookworms.rules.SpaceBook

val MOBY = SpaceBook("b-moby", "Moby-Dick", listOf("Herman Melville"))
val GARDEN = SpaceBook("b-garden", "The Secret Garden", listOf("Frances Hodgson Burnett"))
val WALDEN = SpaceBook("b-walden", "Walden", listOf("Henry David Thoreau"))
val CLOCK = SpaceBook("b-clock", "The Tidal Clock", listOf("Ines Duarte"))

internal fun ofBook(book: SpaceBook, status: String, percent: Double = 0.0, rating: Int? = null): ShelfRow =
    row(book.title, status, percent, author = book.authors.first(), rating = rating, id = "my-${book.id}").let { it.copy(book = it.book.copy(id = book.id)) }

private fun free(title: String, author: String, year: Int, id: String? = null, ebook: Boolean = true, audiobook: Boolean = true) =
    FreeBook(id, title, listOf(author), null, year, ebook, audiobook, candidate = if (id == null) buildJsonObject { put("title", title) } else null)

/**
 * Tidewater's library. You added The Secret Garden, Ana Moby-Dick, which she and Leo are reading, and Leo Walden, which
 * you both finished. Somebody who left and somebody who never was in the club read Moby-Dick too. You're reading the club's book, and The Tidal Clock is next.
 */
fun FakeBackend.withLibrary() = apply {
    withClubs()
    clubPages = clubPages + ("tide" to clubPages.getValue("tide").let { it.copy(books = it.books + ClubBook("cb-clock", CLOCK, current = false)) })
    books = listOf(ofBook(ROAD, "reading", 41.0), ofBook(WALDEN, "finished", 100.0, rating = 9), row("Kindred", "want_to_read", id = "kindred"))
    libraries = mapOf("tide" to listOf(
        LibraryBook(GARDEN, 1911, "frances-hodgson-burnett/the-secret-garden", null, ME, "2026-12-22T10:00:00+00:00"),
        LibraryBook(MOBY, 1851, "herman-melville/moby-dick", "1234", "ana", "2026-12-20T10:00:00+00:00"),
        LibraryBook(WALDEN, null, null, "5678", "leo", "2026-12-18T10:00:00+00:00"),
    ))
    clubCopies = listOf(
        ClubLibrary.Copy("leo", "b-moby", "reading", 12.6, null), ClubLibrary.Copy("ana", "b-moby", "reading", 63.0, null), ClubLibrary.Copy("left", "b-moby", "reading", 30.0, null),
        ClubLibrary.Copy("stranger", "b-moby", "reading", 90.0, null), ClubLibrary.Copy("leo", "b-walden", "finished", 100.0, 8), ClubLibrary.Copy(ME, "b-walden", "reading", 20.0, null),
        ClubLibrary.Copy("ana", "salt", "reading", 71.4, null), ClubLibrary.Copy("leo", "salt", "want_to_read", 0.0, null),
    )
    classics = listOf(free("Frankenstein", "Mary Shelley", 1818, "b-frank"), free("Dracula", "Bram Stoker", 1897), free("Emma", "Jane Austen", 1815, "b-Emma", audiobook = false))
    freeBooks = classics + listOf(free("Dracula's Guest", "Bram Stoker", 1914, ebook = false), free("Moby-Dick", "Herman Melville", 1851, "b-moby"))
}

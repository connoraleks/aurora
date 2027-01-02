package live.bookworms.app.shelves

import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.MyShelf
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.ROADS
import live.bookworms.app.friends.before
import live.bookworms.app.friends.withPeople
import live.bookworms.app.library.row
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.Person
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.ShelfAudience
import live.bookworms.rules.ShelfViewer
import live.bookworms.rules.SpaceBook

val GOBLIN = SpaceBook("book-goblin", "The Goblin Almanac", listOf("Tess Marrow"))
val KETTLE = SpaceBook("book-kettle", "Kettle and Crow", listOf("Ida Renn"))
val INN = SpaceBook("book-inn", "The Inn at Low Water", listOf("Bea Strand"))
val TEA = SpaceBook("book-tea", "A Thief of Tea", listOf("Odile Marsh"))

fun FakeBackend.suggested(id: String, who: String?, book: SpaceBook, note: String? = null) = SharedShelf.Suggested(id, who?.let(::somebody), book, note, before(60 * 20))
fun FakeBackend.said(id: String, who: Person, words: String, minutesAgo: Long = 60) = SharedShelf.Said(id, who, words, before(minutesAgo))

/**
 * Ana shared "Cozy for beginners" yesterday: The Goblin Almanac, which you've read, Kettle and Crow, which you're
 * 41% into, and The Inn at Low Water, which Leo suggested and you don't have. Leo cheered and answered. Yours are
 * "Rainy days", with Kettle and Crow first, and "Someday", with nothing on it. Leo suggests A Thief of Tea for the first.
 */
fun FakeBackend.withShares() = apply {
    withPeople()
    itIs = NOON
    books = listOf(row("Kettle and Crow", "reading", 41.6, "Ida Renn", id = "kettle"), row("The Goblin Almanac", "finished", 100.0, "Tess Marrow", id = "goblin"), row("Tide Charts", "finished", 100.0, "Wren Ellis", id = "tide"))
    mine = listOf(MyShelf("rainy", "Rainy days", "For when it pours.", listOf("kettle", "tide")), MyShelf("someday", "Someday"))
    val (ana, leo) = listOf("ana", "leo").map(::somebody)
    shelfPages = listOf(
        SharedShelf(
            "cozy", "Cozy for beginners", "Start here.", numbered = true, ShelfAudience.Library, before(60 * 26), ana, ShelfViewer.Friend, count = 3,
            books = listOf(SharedShelf.Entry(null, GOBLIN, "The one everyone means."), SharedShelf.Entry(null, KETTLE), SharedShelf.Entry(null, INN, "Warmest of them.", leo)),
            cheers = listOf(GivenCheer("clap", "leo")), replies = listOf(said("a1", leo, "No Salt Road?")), canAnswer = true,
        ),
        SharedShelf("rainy", "Rainy days", owner = you, viewer = ShelfViewer.Owner, count = 2, suggestions = listOf(suggested("g1", "leo", TEA, "It's the rainiest."))),
    )
    catalog += ROADS.id to live.bookworms.rules.FoundBook(ROADS.title, authors = ROADS.authors)
}

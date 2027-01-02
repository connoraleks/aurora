package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Shelves friends share, from the rows as the database hands them over. */
class SharedShelfTest {
    private val priya = Person("priya", "priya", "Priya Shah")
    private val sam = Person("sam", "sam", "Sam")
    private fun book(id: String) = SpaceBook(id, "Book $id", listOf("Somebody"))

    @Serializable
    private data class Read(
        val said: List<String?>, val `is`: List<Boolean>, val counts: List<Int?>, val books: List<List<String?>>, val from: List<String?>?, val cheers: List<List<String>>, val last: List<String>?,
        val replies: List<List<String>>, val suggestions: List<List<String?>>,
    )

    @Test fun `what of a shelf can be read`() = replay<JsonElement?, Read?>("shelf-read") { row ->
        SharedShelf.of(row)?.run {
            Read(
                listOf(id, name, description, audience.key, sharedAt, owner.displayName, viewer.key), listOf(numbered, canAnswer), listOf(count, myRead, missing, replyCount, copies?.count),
                books.map { listOf(it.copyId, it.book.id, it.book.coverUrl, it.note, it.suggestedBy?.displayName, it.mine?.status) },
                copiedFrom?.let { listOf(it.owner?.displayName, it.shelfId, SharedShelves.copiedFrom(it)) }, cheers.map { listOf(it.emoji, it.from) }, lastReply?.let { listOf(it.authorName, it.body) },
                replies.map { listOf(it.id, it.author.id, it.body) }, suggestions.map { listOf(it.id, it.from?.id, it.book.id, it.note) },
            )
        }
    }

    @Test fun `a row that isn't a shelf is left out alone`() = replay<JsonElement?, List<String>>("shelf-rows") { rows -> SharedShelf.all(rows).map { it.id } }

    @Test fun `how much fits`() = replay<String, List<Int>>("shelf-most") { listOf(SharedShelves.REPLY, SharedShelves.NOTE, SharedShelves.SHOWN, SharedShelves.COVERS) }

    @Serializable
    private data class Counted(val count: Int, val myRead: Int?, val numbered: Boolean)

    @Test fun `how many books, and how many you've read`() = replay<Counted, List<String?>>("shelf-facts") { (count, read, numbered) ->
        shelf.copy(count = count, myRead = read, numbered = numbered).let { listOf(SharedShelves.facts(it), SharedShelves.progress(it), SharedShelves.feedFacts(it)) }
    }

    @Serializable
    private data class Shown(val count: Int, val shown: Int)

    @Test fun `how many covers don't fit`() = replay<Shown, String?>("shelf-covers") { (count, shown) -> SharedShelves.more(shelf.copy(count = count, books = List(shown) { SharedShelf.Entry(null, book("$it")) })) }

    @Test fun `what you don't have`() = replay<Int?, List<String?>>("shelf-add") { listOf(SharedShelves.addMissing(it), SharedShelves.added(it ?: 0)) }

    @Serializable
    private data class Mine(val status: String, val percent: Double)

    @Test fun `where a book stands in your library`() = replay<Mine?, String?>("shelf-mark") { SharedShelves.mark(it?.run { SharedShelf.Mine(status, percent) }) }

    @Test fun `who your library is for`() = replay<String, String>("shelf-library") { SharedShelves.said(ShelfAudience.Library, WhoSees.of(it)) }

    @Serializable
    private data class Status(val shared: Boolean, val cheers: Int, val replies: Int, val copies: Int?, val latest: String?)

    @Test fun `what came of sharing it`() = replay<Status, String?>("shelf-status") { (shared, cheers, replies, copies, latest) ->
        SharedShelves.status(shelf.copy(sharedAt = if (shared) AT else null, cheers = List(cheers) { GivenCheer("clap", "u$it") }, replyCount = replies, copies = copies?.let { SharedShelf.Copies(it, latest) }), "Dec 27")
    }

    @Test fun `what a friend you send it to gets`() = replay<String, String>("shelf-message") { SharedShelves.message(it, WebLinks.shelf("5a170000-0000-4000-8000-00000000000a")) }

    @Test fun `what the database refused`() = replay<String?, List<String>>("shelf-refused") { listOf(SharedShelves.shareError(it), SharedShelves.replyError(it), SharedShelves.suggestionError(it, "Priya")) }

    // The iPhone app's own words

    @Test fun `who can see it, in one line, and what nobody else can open`() {
        assertEquals(listOf("Starts the same as your library.", "Nobody else can open it.", "Opens without an account too. Never a private book."), ShelfAudience.entries.map(SharedShelves::line))
        assertEquals("Same as my library", SharedShelves.said(ShelfAudience.Library, null))
        assertEquals("Anyone with the link", SharedShelves.said(ShelfAudience.Link, WhoSees.OnlyMe))
        assertTrue(SharedShelves.closed(ShelfAudience.Private, WhoSees.Everyone))
        assertTrue(SharedShelves.closed(ShelfAudience.Library, WhoSees.OnlyMe))
        assertFalse(SharedShelves.closed(ShelfAudience.Link, WhoSees.OnlyMe))
        assertFalse("nobody could say yet", SharedShelves.closed(ShelfAudience.Library, null))
        assertEquals("Only you can open this shelf, so there is nothing to share yet.", SharedShelves.closedNote(ShelfAudience.Private))
        assertEquals("Your library is set to Only me, so this shelf is too. Pick “Anyone with the link” to share it anyway.", SharedShelves.closedNote(ShelfAudience.Library))
    }

    @Test fun `a copy that couldn't be made, and no replies yet`() {
        assertEquals("You can have up to 100 shelves. Delete one to save a copy.", SharedShelves.copyError("You can have up to 100 shelves."))
        assertEquals("Rename one of your copies of this shelf first.", SharedShelves.copyError("shelf_copy_name"))
        assertEquals("That shelf isn't there anymore.", SharedShelves.copyError("shelf not found"))
        assertEquals("Couldn't save a copy. Try again.", SharedShelves.copyError(null))
        assertEquals("Nothing yet. Friends who open your shelf can answer here.", SharedShelves.noReplies(mine = true, canAnswer = true, "Priya"))
        assertEquals("Be the first to tell Priya what you think.", SharedShelves.noReplies(mine = false, canAnswer = true, "Priya"))
        assertEquals("Nothing yet.", SharedShelves.noReplies(mine = false, canAnswer = false, "Priya"))
    }

    @Test fun `whoever you blocked is nowhere on it`() {
        val clean = shelf.without(setOf("sam"))
        assertNull(clean.books[0].suggestedBy)
        assertEquals("the book stays, with its note", "Cozy.", clean.books[0].note)
        assertEquals(listOf("leo"), clean.cheers.map { it.from })
        assertEquals(listOf("r2"), clean.replies.map { it.id })
        assertEquals(1, clean.replyCount)
        assertNull(clean.lastReply)
        assertEquals(emptyList<String>(), clean.suggestions.map { it.id })
        assertEquals("Saved from a friend's shelf", clean.copiedFrom?.let(SharedShelves::copiedFrom))
        assertNull("nothing leads to their shelf", clean.copiedFrom?.shelfId)
        assertEquals(shelf, shelf.without(setOf("ines")))
        assertEquals(shelf, shelf.without(emptySet()))
    }

    @Test fun `as it stands in Activity`() {
        val row = shelf.copy(books = List(9) { SharedShelf.Entry(null, book("$it")) }, count = 9).row()
        assertEquals(5, row.books.size)
        assertEquals("+4", SharedShelves.more(row))
        assertEquals(emptyList<Any>(), row.replies + row.suggestions)
        assertEquals(shelf.lastReply to 2, row.lastReply to row.replyCount)
    }

    private val shelf = SharedShelf(
        "s1", "Cozy", owner = priya, viewer = ShelfViewer.Friend, count = 1, books = listOf(SharedShelf.Entry(null, book("b1"), "Cozy.", sam)), copiedFrom = SharedShelf.CopiedFrom(sam, "s0", "Cozier"),
        cheers = listOf(GivenCheer("clap", "sam"), GivenCheer("fire", "leo")), replyCount = 2, lastReply = SharedShelf.Last("sam", "Sam", "Hm.", AT),
        replies = listOf(SharedShelf.Said("r1", sam, "Hm.", AT), SharedShelf.Said("r2", priya, "Yes?", AT)), suggestions = listOf(SharedShelf.Suggested("g1", sam, book("b2"), null, AT)), sharedAt = AT,
    )

    private companion object {
        const val AT = "2026-12-27T15:00:00Z"
    }
}

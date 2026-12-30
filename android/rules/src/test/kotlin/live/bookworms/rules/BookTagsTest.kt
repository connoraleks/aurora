package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class BookTagsTest {
    @Serializable
    data class Count(val tag: String, val books: Int)

    @Serializable
    data class Index(val byBook: Map<String, List<String>>, val all: List<Count>)

    private fun TagIndex.plain() = Index(byBook, all.map { Count(it.tag, it.books) })

    /** The tags the website's answers about tags of yours go by. */
    private val mine = BookTags.index(mapOf("a" to listOf("Beach", "comfort read"), "b" to listOf("beach", "Éclair"), "c" to listOf("Beach", "borrowed from Mom", "zoo", "Zoo"), "f" to listOf("éclair", "ÉCLAIR", "Apple")))

    @Test fun `tidies what's typed`() = replay<String, String>("tags-clean", BookTags::clean)

    @Serializable
    data class Typed(val typed: String, val onBook: List<String>)

    @Test fun `says why a tag can't go on`() = replay<Typed, String?>("tags-problem") { BookTags.problem(it.typed, it.onBook) }

    @Test fun `counts two spellings of a tag as one`() = replay<Map<String, List<String>>, Index>("tags-index") { BookTags.index(it).plain() }

    @Serializable
    data class Suggest(val onBook: List<String>, val typed: String, val limit: Int)

    @Test fun `offers the tags a book doesn't have`() = replay<Suggest, List<String>>("tags-suggest") { BookTags.suggestions(mine.all, it.onBook, it.typed, it.limit) }

    @Test fun `keeps the spelling you use`() = replay<String, String>("tags-spelling") { BookTags.knownSpelling(mine.all, it) }

    @Test fun `names a book's tags`() = replay<List<String>, String>("tags-line", BookTags::line)

    @Test fun `says when a tag is too long, instead of cutting it`() {
        assertEquals(false, BookTags.tooLong(" ${"x".repeat(24)} , "))
        assertEquals(true, BookTags.tooLong("x".repeat(25)))
        assertEquals("a family counts by its five parts", false, BookTags.tooLong("\uD83D\uDC68\u200D\uD83D\uDC69\u200D\uD83D\uDC67".repeat(4) + "four"))
    }

    @Test fun `puts a tag on and takes it off`() {
        val more = mine.with("d", "Beach", on = true)
        assertEquals(listOf("Beach"), more.byBook["d"])
        assertEquals(TagCount("Beach", 4), more.all[0])
        assertEquals("twice is once", more.byBook, more.with("d", "beach", on = true).byBook)
        assertEquals(mine.byBook, more.with("d", "BEACH", on = false).byBook)
        assertEquals(setOf("a", "b", "c"), mine.books("beach"))
    }
}

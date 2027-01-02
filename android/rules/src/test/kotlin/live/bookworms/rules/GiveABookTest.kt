package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromJsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class GiveABookTest {
    @Serializable
    data class Theirs(val status: String, val comicKind: String?)

    @Test
    fun `a book they want can be given, a comic can't`() = replay<Theirs, Boolean>("can-give") { GiveABook.canGive(it.status, it.comicKind) }

    private val json = Json { ignoreUnknownKeys = true }

    private val gifts = cases("print-gift").map { (_, gift) -> json.decodeFromJsonElement<BookGift>(gift) }

    @Test
    fun `it's the printed book, at its own page`() {
        val (plain, coded) = gifts.map { it.shown() }
        assertEquals("Print book · Bookshop.org", plain!!.choices.single().title)
        assertEquals("https://bookshop.org/book/9781635577808", plain.choices.single().url)
        assertEquals("Priya isn't told you looked. You buy from the store.", plain.footnote)
        assertEquals("https://bookshop.org/a/1234/9781635577808", coded!!.choices.single().url)
    }

    @Test
    fun `without an edition there's nothing to give, and nothing but a book's page is led to`() {
        assertNull(gifts.last().shown())
        val one = gifts.first().choices.single()
        for (url in listOf("https://bookshop.org/search?keywords=piranesi", "http://bookshop.org/book/9781635577808", "https://bookshop.org.evil.example/book/9781635577808", "intent://x")) {
            assertNull(url, BookGift(listOf(one.copy(url = url))).shown())
        }
        assertEquals("what can be shown stays", listOf(one), BookGift(listOf(one.copy(url = "https://libro.fm/x"), one)).shown()?.choices)
    }
}

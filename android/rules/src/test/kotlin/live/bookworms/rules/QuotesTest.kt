package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class QuotesTest {
    @Test fun `a passage is tidied`() = replay("quote-clean", Quotes::clean)

    @Serializable
    data class Named(val title: String, val startPercent: Double, val endPercent: Double)

    @Serializable
    data class Typed(val percent: Double?, val page: Int?, val totalPages: Int?, val chapter: Named?)

    @Test fun `where a quote is`() = replay<Typed, QuotePlace>("quote-place") {
        Quotes.place(it.percent, it.page, it.totalPages, it.chapter?.run { Chapter(3, title, startPercent, endPercent, null, null) })
    }

    @Test fun `how a place reads`() = replay<QuotePlace, String?>("quote-place-text") { Quotes.placeText(it.percent, it.label) }

    @Serializable
    data class Locked(val count: Int, val next: Double?)

    @Test fun `and on somebody's page`() = replay<Int, String?>("quote-locked-page", Quotes::lockedOnPage)

    @Test fun `what's further on is counted`() = replay<Locked, String?>("quote-locked") { Quotes.locked(it.count, it.next) }

    @Serializable
    data class Shared(val body: String, val title: String, val authors: List<String>, val link: String?)

    @Test fun `a quote as a message`() = replay<Shared, String>("quote-share") { Quotes.shareText(it.body, it.title, it.authors, it.link) }

    @Serializable
    data class Post(val body: String, val note: String?)

    @Test fun `a quote as a post`() = replay<Post, String>("quote-comment") { Quotes.comment(it.body, it.note) }

    @Serializable
    data class Asked(val body: String, val percent: Double?, val visibility: String)

    @Test fun `what can't be saved says why`() = replay<Asked, String?>("quote-problem") { Quotes.problem(it.body, it.percent, it.visibility == "private") }

    @Serializable
    data class Card(val body: String, val shape: String)

    @Test fun `how much a picture holds`() = replay<Card, String?>("quote-card-problem") { QuoteCards.problem(it.body, PictureShape.of(it.shape)!!) }

    private fun quote(body: String = "Beware.", title: String = "Emma") = Moment.Quote(body, title, "Jane Austen", null, "b1")

    @Test fun `a picture's file is named after the book`() = replay<String, String>("quote-file") { quote(title = it).fileName }

    @Test fun `the length is the database's, a character for an emoji`() {
        assertEquals(3, Quotes.length("a📚b"))
        assertNull(Quotes.problem("📚".repeat(1000), 1.0, onlyMe = false))
        assertEquals("Quotes can be 1,000 characters at most. This one is 1,001.", Quotes.problem("📚".repeat(1001), 1.0, onlyMe = false))
    }

    @Test fun `a page for a percent, and back`() {
        assertEquals(listOf(1, 1, 175, 214, 350), listOf(0.0, 0.1, 50.0, 61.14, 100.0).map { Quotes.pageAt(it, 350) })
        assertEquals(listOf(214, null, null, null, null, null), listOf("p. 214", "p. ", "p. 2a", "Chapter 12", null, "p. 99999999999").map(Quotes::pageIn))
    }

    @Test fun `a quote's picture says what it is and refuses what doesn't fit`() {
        val quote = quote()
        assertEquals("The card names the book and its author, not you. Share sends a Book Worms link with the picture, so friends can join.", quote.note)
        assertEquals("The quote on a card", quote.alt)
        assertEquals("https://bookworms.live/books/b1", quote.link("https://bookworms.live"))
        assertFalse(quote.cutOut)
        assertNull(quote.problem(PictureShape.Square))
        assertEquals("That's too long for a square card (about 740 characters fit). Try the tall one, or trim the passage.", quote("word ".repeat(200)).problem(PictureShape.Square))
        assertNull("only a quote can be too long", Moment.Streak(5).problem(PictureShape.Square))
    }
}

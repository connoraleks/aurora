package live.bookworms.rules

import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromJsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Help me pick, Discover, awards and where to get a copy. */
class PickingTest {
    @Serializable
    data class Vote(val closed: Boolean, val votes: List<Int?>) {
        val books get() = votes.mapIndexed { i, n -> PickVoteBook("$i", "Book ${i + 1}", emptyList(), null, n) }
    }

    @Serializable
    data class Standing(val result: String, val leaders: List<String>, val shows: Boolean, val labels: List<String>)

    @Test
    fun `says how a vote stands like the website`() = replay<Vote, Standing>("pick-vote") { vote ->
        Standing(
            result = PickVotes.result(vote.books, vote.closed),
            leaders = PickVotes.leaders(vote.books).map { it.title },
            shows = PickVotes.showsCounts(vote.books),
            labels = vote.votes.map { PickVotes.votesLabel(it ?: 0) },
        )
    }

    @Serializable
    data class Closing(val now: String, val closesAt: String)

    @Test
    fun `says how long is left like the website`() = replay<Closing, String>("pick-vote-time") { PickVotes.timeLeft(Instant.parse(it.closesAt), Instant.parse(it.now)) }

    @Serializable
    data class Length(val hours: Int, val label: String)

    @Serializable
    data class VoteWords(val title: String, val invite: String, val note: String, val min: Int, val max: Int, val lengths: List<Length>, val hours: Int, val address: String)

    @Test
    fun `uses the website's words`() = replay<String, VoteWords>("pick-vote-words") { code ->
        VoteWords(
            PickVotes.TITLE, PickVotes.INVITE, PickVotes.NOTE, PickVotes.MIN, PickVotes.MAX,
            PickVotes.LENGTHS.map { (hours, label) -> Length(hours, label) }, PickVotes.DEFAULT_HOURS, PickVotes.address(code),
        )
    }

    @Test
    fun `says why a vote was refused like the website`() = replay<String, String?>("pick-vote-problems", PickVotes::problem)

    @Test
    fun `leaves another failure to the app`() = assertNull(PickVotes.problem("permission denied"))

    @Serializable
    data class LengthWords(val key: String, val label: String, val note: String)

    @Test
    fun `has the website's lengths`() = replay<Int, List<LengthWords>>("discover-lengths") { Discovery.LENGTHS.map { LengthWords(it.key, it.label, it.note) } }

    @Serializable
    data class Dismissed(val later: Boolean, val reason: String?, val pages: Int?, val author: String?)

    @Test
    fun `says what Discover will do like the website`() = replay<Dismissed, String>("discover-dismissed") { asked ->
        val choice = Dismissal.entries.first { it.later == asked.later && it.reason == asked.reason }
        choice.note(asked.pages, asked.author)
    }

    // DiscoverTests.swift: testPutsADismissedSuggestionBackWhereItWas.
    @Test
    fun `every popular genre is one we know`() {
        assertEquals(emptyList<String>(), Genres.POPULAR.filter { Genres.label(it) == null })
        assertEquals(12, Genres.POPULAR.size)
    }

    @Serializable
    data class ReadOf(val read: Int, val total: Int)

    @Test
    fun `counts an award's winners like the website`() = replay<ReadOf, String>("award-read") { Awards.readLine(it.read, it.total) }

    private val json = Json { ignoreUnknownKeys = true }
    private val cards = cases("get-a-copy").map { (_, card) -> json.decodeFromJsonElement<GetACopy>(card) }

    @Test
    fun `without shops, free and library copies are left`() {
        val (classic, tor, piranesi) = cards.map { it.shown(shops = false)!! }
        assertEquals(listOf("free", "library"), classic.groups.map { it.key })
        assertEquals(listOf("standard_ebooks", "gutenberg", "librivox"), classic.groups[0].links.map { it.id })
        assertEquals("Free to read.", classic.note?.lead)
        assertEquals(0, classic.shopCount)
        assertEquals("What it said was about buying.", null, tor.note)
        assertEquals(listOf("library"), tor.groups.map { it.key })
        assertEquals(listOf("library"), piranesi.groups.map { it.key })
    }

    @Test
    fun `with shops, all but Apple's own are there`() {
        val classic = cards[0].shown(shops = true)!!
        assertEquals(listOf("free", "library", "ebook", "audiobook", "apps"), classic.groups.map { it.key })
        assertEquals(listOf("kindle", "audible"), classic.groups.last().links.map { it.id })
        assertEquals(6, classic.shopCount)
    }

    private val printed = cases("print-book").map { (_, card) -> json.decodeFromJsonElement<GetACopy>(card) }

    @Test
    fun `where shops don't show, the print book alone does, and only when it's asked for`() {
        val (classic, piranesi, none) = printed.map { it.shown(shops = false, print = true)!! }
        assertEquals(listOf("free", "library", "print"), classic.groups.map { it.key })
        assertEquals("It never waits behind a line.", false, classic.foldPurchases)
        assertEquals(1, classic.shopCount)
        assertEquals("Free to read.", classic.note?.lead)
        val group = classic.groups.last()
        assertEquals("Print book", group.title)
        assertEquals("Book Worms doesn't sell books; you buy from the store.", group.footnote)
        assertEquals("https://bookshop.org/book/9780141439518", group.links.single().url)
        assertEquals("Buy", group.links.single().tagLabel)

        assertEquals("https://bookshop.org/a/1234/9781635577808", piranesi.groups.last().links.single().url)
        assertTrue(piranesi.groups.last().footnote!!.endsWith("The price is the same for you."))
        assertEquals(listOf("library"), none.groups.map { it.key })
        assertEquals(listOf("free", "library"), printed[0].shown(shops = false)!!.groups.map { it.key })
    }

    @Test
    fun `a print book that isn't one edition's own page doesn't show`() {
        val group = printed[0].groups.single { it.key == "print" }
        fun at(url: String) = GetACopy(groups = listOf(group.copy(purchase = false, links = listOf(group.links.single().copy(url = url))))).shown(shops = false, print = true)
        assertEquals(1, at("https://bookshop.org/book/9780141439518")?.groups?.size)
        for (url in listOf(
            "https://bookshop.org/search?keywords=Emma", "http://bookshop.org/book/9780141439518", "https://bookshop.org.example/book/9780141439518", "https://bookshop.org/p/books/-/9780141439518",
            "https://bookshop.org/book/978014143951", "https://bookshop.org/book/9780141439518?next=https://a.example", "https://bookshop.org/a/x/9780141439518", "https://bookshop.org/ebooks/9780141439518",
        )) assertNull(url, at(url))
    }

    @Test
    fun `the print book is sold in the US`() {
        assertTrue(PrintShop.sellsIn("US"))
        for (country in listOf("", "GB", "CA", "us ", "DE")) assertFalse(country, PrintShop.sellsIn(country))
    }

    @Test
    fun `nothing to show is no card`() {
        assertNull(GetACopy(groups = emptyList()).shown(shops = false))
        assertNull(cards[1].copy(groups = cards[1].groups.filter { it.purchase }).shown(shops = false))
    }
}

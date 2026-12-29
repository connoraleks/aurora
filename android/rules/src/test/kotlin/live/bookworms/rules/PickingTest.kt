package live.bookworms.rules

import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromJsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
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
    fun `puts a dismissed book back where it was`() {
        fun row(id: String, vararg keys: String) = SuggestionRow(id, id, items = keys.map { Suggestion(it, candidate = FoundBook(it)) })
        val before = listOf(row("picked", "b"), row("loved", "a", "b", "c"))
        fun back(vararg now: SuggestionRow) = Discovery.puttingBack(Suggestion("b", candidate = FoundBook("b")), now.toList(), before).map { row -> row.items.map { it.key } }
        assertEquals(listOf(listOf("b"), listOf("a", "b", "c")), back(row("loved", "a", "c")))
        assertEquals("Another was dismissed since, and stays away.", listOf(listOf("b"), listOf("c", "b")), back(row("loved", "c")))
        assertEquals("Discover loaded again and has it already.", listOf(listOf("b"), listOf("a", "b", "c")), back(*before.toTypedArray()))
    }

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

    @Test
    fun `nothing to show is no card`() {
        assertNull(GetACopy(groups = emptyList()).shown(shops = false))
        assertNull(cards[1].copy(groups = cards[1].groups.filter { it.purchase }).shown(shops = false))
    }
}

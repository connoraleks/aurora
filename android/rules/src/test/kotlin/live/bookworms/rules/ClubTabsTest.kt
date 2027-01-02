package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Test

/** A club's page in its tabs says and holds what the website's does. */
class ClubTabsTest {
    @Serializable
    private data class Says(val tabs: List<String>, val name: String, val readTogether: String, val leaderboard: String, val library: String)

    @Test fun `its words`() = replay<String?, Says>("club-tab-words") { Says(ClubTab.entries.map { it.label }, ClubTabs.NAME, ClubTabs.READ_TOGETHER, ClubTabs.LEADERBOARD, ClubTabs.LIBRARY) }

    @Serializable
    private data class Waits(val chat: Int, val yourVote: Boolean, val comments: Int, val reports: Int)

    @Test fun `what waits on Reading`() = replay<Waits, Int>("club-tab-waits") { ClubTabs.readingWaits(it.yourVote, it.comments, it.reports, it.chat) }

    @Serializable
    private data class Book(val id: String, val title: String, val authors: List<String>, @SerialName("cover_url") val cover: String?) {
        fun known() = SpaceBook(id, title, authors, cover)
    }

    @Serializable
    private data class Books(val finished: List<Book>, val current: Book?, val upNext: List<Book>, val shared: List<Book>)

    @Test fun `the covers across its top`() = replay<Books, List<String>>("club-banner") { asked ->
        ClubTabs.banner(asked.finished.map(Book::known), asked.current?.known(), asked.upNext.map(Book::known), asked.shared.map(Book::known)).map { it.id }
    }

    @Serializable
    private data class Since(val year: Int?, val month: Int?, val value: String, val label: String)

    @Test fun `since when it reads together`() = replay<List<ReadWhen>, Since?>("club-since") { finished ->
        ClubTabs.since(finished, "2026-12-10")?.let { since -> ClubTabs.sinceStat(since)?.let { Since(since.year, since.month, it.value, it.label) } }
    }

    @Serializable
    private data class Leads(val upNext: String?, val finished: Int)

    @Serializable
    private data class Row(val title: String, val status: String)

    @Test fun `the way to its books`() = replay<Leads, Row>("club-books-row") { asked -> ClubTabs.booksRow(asked.upNext, asked.finished).let { Row(it.first, it.second) } }

    @Serializable
    private data class Week(@SerialName("user_id") val userId: String, @SerialName("days_this_week") val days: Int)

    @Test fun `who leads the week`() = replay<List<Week>, String>("club-leader") { board -> ClubTabs.leader(board.map { Race.Week(it.userId, it.days, 0, 0) }) { if (it == "me") "You" else "Ana" } }
}

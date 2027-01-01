package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Test

/** The weekly league between friends, as the website says it. */
class LeagueTest {
    private fun row(userId: String, points: Int = 0, rank: Int = 1, pages: Int = points, finishes: Int = 0, days: Int = 0, daysRank: Int = 1) = LeagueRow("2027-01-04", userId, pages, finishes, days, points, rank, daysRank)

    @Test fun `a week has a name`() = replay<String, String>("league-weeks") { League.weekLabel(it) }

    @Serializable
    private data class Read(val pages: Int, val finishes: Int, val days: Int)

    @Test fun `what somebody read`() = replay<Read, String>("league-details") { row("ana", pages = it.pages, finishes = it.finishes, days = it.days).detail }

    @Serializable
    private data class Place(@SerialName("user_id") val userId: String, val points: Int, val rank: Int)

    @Test fun `the first three`() = replay<List<Place>, List<String>>("league-podium") { all -> League.podium(all.map { row(it.userId, it.points, it.rank) }) { it }.map { it.userId } }

    @Serializable
    private data class Yours(val rank: Int, val points: Int)

    @Serializable
    private data class Standing(val joined: Boolean, val mine: Yours?, val players: Int, val duelInvites: Int, val duelsRunning: Int)

    @Serializable
    private data class Line(val title: String, val detail: String, val answer: Boolean)

    @Test fun `in one line`() = replay<Standing, Line>("league-row") { one -> LeagueLine.of(one.joined, one.mine?.let { row("me", it.points, it.rank) }, one.players, one.duelInvites, one.duelsRunning).let { Line(it.title, it.detail, it.answer) } }

    @Serializable
    private data class Way(val key: String, val label: String, val hint: String)

    @Serializable
    private data class Words(val rules: String, val lengths: List<Int>, val ways: List<Way>)

    @Test fun `its rules and what a duel can be about`() = replay<JsonElement?, Words>("league-words") { Words(League.RULES, Duels.LENGTHS, DuelMetric.entries.map { Way(it.key, it.label, it.hint) }) }

    @Test fun `by days read, and who read more first`() {
        val all = listOf(row("ana", daysRank = 2, pages = 900), row("leo", daysRank = 1, pages = 10), row("joss", daysRank = 2, pages = 950), row("sam", daysRank = 1, pages = 40))
        assertEquals(listOf("sam", "leo", "joss", "ana"), League.byDays(all) { it }.map { it.userId })
    }
}

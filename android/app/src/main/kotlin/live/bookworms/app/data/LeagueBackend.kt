package live.bookworms.app.data

import java.time.ZoneId
import live.bookworms.rules.Duel
import live.bookworms.rules.DuelMetric
import live.bookworms.rules.FriendBook
import live.bookworms.rules.LeagueRow
import live.bookworms.rules.Person

/** Somebody's week, and who it is. */
data class LeaguePlace(val row: LeagueRow, val person: Person)

/** One week of the league, who's first at the top. There's nobody on it until you've [joined]. */
data class LeagueBoard(val joined: Boolean, val places: List<LeaguePlace> = emptyList())

/** A duel with the [other] of the two, and the [book] of a race when it's still there. */
data class DuelWith(val duel: Duel, val other: Person, val book: FriendBook? = null)

/** The weekly league with your friends, and duels. The database counts all of it, and decides who sees whose week. */
interface LeagueBackend {
    /** This week's, which began on Monday where you are, or that of so many [weeksAgo]. */
    suspend fun league(weeksAgo: Int, zone: ZoneId): LeagueBoard

    suspend fun setLeagueJoined(joined: Boolean)

    /** Invitations, then what's running, then what ended in the last month. */
    suspend fun duels(): List<DuelWith>

    /** For so many [days], or through a book. The other one is told. */
    suspend fun createDuel(opponent: String, metric: DuelMetric, days: Int?, bookId: String?, zone: ZoneId)

    /** A friend you turn down isn't told. */
    suspend fun answerDuel(id: String, accept: Boolean, zone: ZoneId)

    /** Your own invitation, or a race that's on. */
    suspend fun cancelDuel(id: String)

    companion object {
        /** The database's no to a duel that can't be. Its message says why, in words for the reader (Duels.says). */
        const val NOT_THAT = "22023"
    }
}

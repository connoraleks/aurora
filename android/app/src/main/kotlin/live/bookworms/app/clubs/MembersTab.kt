package live.bookworms.app.clubs

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import live.bookworms.app.R
import live.bookworms.app.data.Club
import live.bookworms.rules.ClubTabs

/** Who is in the club, who of them read most this week, and what they earned together. */
@Composable
internal fun MembersTab(at: AtClub, club: Club, board: Board, me: String, doors: ClubDoors) = Halves({
    MembersCard(club, at.places, at.known.room, at.known.titles, doors)
}) {
    val leader = remember(club, board, me) {
        val here = club.members.associateBy { it.userId }
        // A board that can't be asked now may be of a week that's over.
        board.weeks?.takeIf { board.old == null }?.let { weeks -> ClubTabs.leader(weeks.filter { it.userId in here }) { if (it == me) "You" else here.getValue(it).name } }
    }
    ClubRows(listOf(ClubRow(ClubTabs.LEADERBOARD, R.drawable.trophy, leader) { doors.people(club.id) }))
    TrophiesCard(club, at.known.quests, at.known.goal, doors)
}

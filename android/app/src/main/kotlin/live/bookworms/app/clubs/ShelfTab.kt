package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.data.Club
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.friends.NumberCell
import live.bookworms.app.friends.NumberCells
import live.bookworms.rules.ClubRoom
import live.bookworms.rules.ClubTabs
import live.bookworms.rules.ClubWords
import live.bookworms.rules.Days

/** What the club read together, in numbers too, the books it can pick from, and those its members have in common. */
@Composable
internal fun ShelfTab(club: Club, known: KnownClub, me: String, today: String, zone: ZoneId, doors: ClubDoors) = Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
    ClubShelfCard(club, doors)
    Halves({
        known.room?.let { RoomNumbers(it, club, today, zone) }
        ClubRows(listOf(
            ClubRow(ClubTabs.LIBRARY, R.drawable.shelves, known.numbers.free?.let(ClubWords::library)) { doors.library(club.id) },
            ClubRow("Wishlists", R.drawable.heart, known.numbers.inCommon?.let { shared -> known.numbers.lists?.let { ClubWords.wishlists(shared, it) } }) { doors.wishlists(club.id) },
        ))
    }) { known.room?.let { SharedBooksCard(club, it, me, doors) } }
}

/** What it has read together, in big numbers, and since when. */
@Composable
private fun RoomNumbers(room: ClubRoom, club: Club, today: String, zone: ZoneId) = GlassPanel(Modifier.fillMaxWidth(), padding = 18.dp) {
    val before = ClubTabs.since(club.finished.map { it.read }, Days.dayKey(room.since, zone.id))?.let(ClubTabs::sinceStat)
    NumberCells(Modifier.fillMaxWidth()) { for (stat in room.stats(club.finished.size, today, zone, before)) NumberCell(stat.value, stat.label) }
}

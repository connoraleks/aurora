package live.bookworms.app.home

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.DayOfWeek
import java.time.LocalDate
import live.bookworms.app.R
import live.bookworms.app.data.LeaguePlace
import live.bookworms.app.design.Beside
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.friends.LeagueStore
import live.bookworms.app.friends.Podium
import live.bookworms.app.friends.Shown
import live.bookworms.rules.League

/** How last week's league ended, which is only for Monday. Null on other days, and when nobody read or you aren't in it. */
@Composable
internal fun endedLeague(league: LeagueStore, today: LocalDate): List<LeaguePlace>? {
    val known by league.known.collectAsStateWithLifecycle()
    if (today.dayOfWeek != DayOfWeek.MONDAY) return null
    key(today) { Shown { league.loadLast() } }
    return known.last?.takeIf { it.firstOrNull()?.row?.weekStart == "${today.minusDays(7)}" && League.podium(it) { place -> place.row }.isNotEmpty() }
}

/** Who came first, second and third in the league last week (LastWeekLeagueCard on the iPhone). All of it is one way to the full [board]. */
@Composable
internal fun LastWeekCard(places: List<LeaguePlace>, me: String, board: () -> Unit, modifier: Modifier = Modifier) = GlassPanel(modifier.widthIn(max = 760.dp).fillMaxWidth().clip(PanelShape).clickable(role = Role.Button, onClick = board)) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Beside(Modifier.fillMaxWidth()) {
            Text("Last week's league", style = Theme.display(22))
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("Full board", color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
                TextIcon(R.drawable.forward, 16.dp, Theme.colors.accent)
            }
        }
        Podium(places, me, open = null)
    }
}

package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import live.bookworms.app.data.Club
import live.bookworms.app.design.CoverCard
import live.bookworms.app.design.Theme
import live.bookworms.app.home.twoColumns
import live.bookworms.app.shell.InSight
import live.bookworms.app.shell.staysInSight
import live.bookworms.rules.ClubRoom
import live.bookworms.rules.ClubTab
import live.bookworms.rules.ClubTabs
import live.bookworms.rules.SpaceBook

private val Inset = 18.dp
private val BesideName = 320.dp

/** How much of the emblem hangs up into the covers. */
private const val HANGING = 0.55f

/**
 * The top of a club's page, the same on every tab: the books it read across it, its emblem hanging up
 * into them beside its name and motto, and the tabs under it, or with room in its corner. They're
 * [held] in sight.
 */
@Composable
internal fun ClubTop(club: Club, room: ClubRoom?, open: ClubTab, waits: Int, held: InSight, pick: (ClubTab) -> Unit) {
    val books = remember(club, room) { ClubTabs.banner(club.finished.map { it.book }, club.current?.book, club.upNext.map { it.book }, room?.shared.orEmpty().map { it.book }) }
    BoxWithConstraints(Modifier.zIndex(1f)) {
        if (twoColumns(maxWidth, Theme.largeText)) {
            Header(club, books, 104.dp, if (books.isEmpty()) 68.dp else 96.dp, beside = BesideName + 14.dp)
            ClubTabBar(open, waits, Modifier.align(Alignment.BottomEnd).padding(end = Inset, bottom = if (books.isEmpty()) 26.dp else Inset).width(BesideName).staysInSight(held), pick)
        } else Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Header(club, books, 88.dp, if (books.isEmpty()) 68.dp else 84.dp)
            ClubTabBar(open, waits, Modifier.fillMaxWidth().staysInSight(held), pick)
        }
    }
}

/** Its covers reach [high] down, and its name leaves room for what's [beside] it. */
@Composable
private fun Header(club: Club, books: List<SpaceBook>, high: Dp, emblem: Dp, beside: Dp = 0.dp) {
    val over = books.isNotEmpty()
    val hangs = over && club.look.emblem != null
    CoverCard(books, high) {
        // No word is on a cover: the name starts where they have faded out.
        val top = if (!over) Inset else if (hangs) high + 6.dp - emblem * HANGING else high + 6.dp
        val picture = @Composable { ClubEmblem(club.look, emblem, says = club.look.emblemLabel(club.name)) }
        val words = @Composable { modifier: Modifier ->
            Column(modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(club.name, Modifier.semantics { heading() }, style = Theme.display(28))
                ClubMotto(club.look)
            }
        }
        Box(Modifier.fillMaxWidth().padding(start = Inset, top = top, end = Inset + beside, bottom = Inset), Alignment.CenterStart) {
            if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                picture()
                words(Modifier)
            } else Row(Modifier.heightIn(min = if (beside > 0.dp && !over) 68.dp else 0.dp), Arrangement.spacedBy(14.dp), if (over) Alignment.Bottom else Alignment.CenterVertically) {
                picture()
                words(Modifier.weight(1f).padding(top = if (hangs) emblem * HANGING else 0.dp))
            }
        }
    }
}

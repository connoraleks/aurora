package live.bookworms.app.notifications

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import java.time.Instant
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Lines
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.rules.AppPlace
import live.bookworms.rules.Notification
import live.bookworms.rules.Words

/** What's new, for a page that shows some of it. [open] goes where it leads, and [all] to the bell's list. [covers]: swear words in it are covered. */
class NewsHere(val store: NotificationStore, val covers: Boolean, val open: (AppPlace) -> Unit, val all: () -> Unit)

/** The newest of what you haven't read, on Home (NewForYouCard on the iPhone). [news] has something in it. */
@Composable
internal fun NewForYouCard(news: List<Notification>, now: Instant, here: NewsHere, modifier: Modifier = Modifier) = TitledCard("New for you", modifier, end = {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        TextButton(Words.fresh(news.size) + if (news.size > MOST) " · see all" else "", here.all, color = Theme.colors.inkMuted, style = Theme.callout)
        CardAction("Clear all", onClick = here.store::readAll)
    }
}) {
    val moves = NewsMoves(here.covers, here.open, here.store::read)
    Lines(news.take(MOST), { it.id }) { NewsRow(it, now, moves) }
}

/** How many lines of it Home has. */
private const val MOST = 5

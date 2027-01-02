package live.bookworms.app.notifications

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.friends.Shown
import live.bookworms.app.friends.moment
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.LongPage
import live.bookworms.rules.AppPlace

/** The bell's list (NotificationsView on the iPhone): what's new for you, and what was. [covers]: swear words in it are covered. */
@Composable
fun NotificationsPage(store: NotificationStore, covers: Boolean, now: () -> Instant, open: (AppPlace) -> Unit, back: () -> Unit) {
    val news by store.now.collectAsStateWithLifecycle()
    val at = moment(now)
    val moves = remember(store, covers, open) { NewsMoves(covers, open, store::read) }
    Shown { store.load() }
    LongPage(back, "Notifications", gap = 16.dp, again = { store.load(force = true) }) {
        val rows = news.rows
        val old = news.old
        when {
            rows == null -> item("waiting") { if (old == null) WhenSlow { Waiting("Loading your notifications") } else NotLoaded(old, "your notifications") { store.load(force = true) } }
            old != null -> item("old") { OutOfDate(old, what = "notifications") }
            rows.isEmpty() -> item("nothing") { EmptyNote("Nothing yet", "Replies, club posts you can read without spoilers, meetings, votes and friend requests show up here.") }
        }
        val (fresh, earlier) = rows.orEmpty().partition { it.isUnread }
        if (fresh.isNotEmpty()) item("new") {
            TitledCard("New", end = { CardAction("Mark all read", onClick = store::readAll) }) { Lines(fresh, { it.id }) { NewsRow(it, at, moves) } }
        }
        // The list stops at the newest, and the bell counts those before them too.
        val older = news.badges.unread
        if (rows != null && fresh.isEmpty() && older > 0) item("older") {
            TitledCard("New", end = { CardAction("Mark all read", onClick = store::readAll) }) { Hint(if (older == 1) "1 older one is unread too." else "$older older ones are unread too.") }
        }
        if (earlier.isNotEmpty()) item("earlier") {
            TitledCard("Earlier") { Lines(earlier, { it.id }) { NewsRow(it, at, moves) } }
        }
    }
}

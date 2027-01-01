package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import java.time.Instant
import kotlinx.coroutines.launch
import live.bookworms.app.book.BookPageLayout
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.WhenSlow
import live.bookworms.rules.Person
import live.bookworms.rules.Words

/** Asks how your friends are doing while the page is on the screen. */
@Composable
internal fun Shown(load: suspend () -> Unit) {
    val life = LocalLifecycleOwner.current
    val ask by rememberUpdatedState(load)
    LaunchedEffect(life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { ask() } }
}

@Composable
internal fun Shown(store: FriendStore) = Shown { store.load() }

/**
 * Your friends, what waits for your answer, and what they do (FriendsView on the iPhone): under each
 * other, or with room what they do [beside] the rest. What they do is in the last item. [lit]: the line of it you came for.
 * The [rows] under what waits for you each lead to a page of their own.
 */
internal fun LazyListScope.friendsPart(lists: FriendLists?, trouble: Old?, feed: Feed?, beside: BookPageLayout, now: Instant, moves: PeopleMoves, answers: ReviewMoves, again: suspend () -> Unit, lit: String? = null, rows: (@Composable (Modifier) -> Unit)? = null) {
    if (lists == null) return item("waiting") { NoPeople(trouble, again) }
    if (trouble != null) item("old") { OutOfDate(trouble, what = "friends") }
    val faces = @Composable { FaceRow(remember(lists, now) { lists.at(now) }, now, moves.doors) }
    val forYou: (@Composable (Modifier) -> Unit)? = if (lists.incoming.isEmpty()) null else ({ ForYou(lists.incoming, moves, it) })
    val activity = @Composable { modifier: Modifier -> ActivityCard(feed, says = trouble == null, answers, again, modifier, lit) }
    when (beside) {
        BookPageLayout.Single -> {
            item("faces") { faces() }
            if (forYou != null) item("for you") { forYou(Modifier) }
            if (rows != null) item("rows") { rows(Modifier) }
            item("activity") { activity(Modifier) }
        }
        BookPageLayout.TwoCards -> {
            item("faces") { faces() }
            // By themselves they'd stand beside a hole.
            if (rows != null && forYou == null) item("rows") { rows(Modifier) }
            item("cards") {
                if (forYou == null) activity(Modifier) else Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                        forYou(Modifier)
                        rows?.invoke(Modifier)
                    }
                    activity(Modifier.weight(1f))
                }
            }
        }
        BookPageLayout.SideBySide, BookPageLayout.SideBySideTwoCards -> item("cards") {
            Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                Column(Modifier.width(360.dp), verticalArrangement = Arrangement.spacedBy(24.dp)) {
                    faces()
                    forYou?.invoke(Modifier)
                    rows?.invoke(Modifier)
                }
                activity(Modifier.weight(1f))
            }
        }
    }
}

/** They're on their way, or can't be asked. */
@Composable
internal fun NoPeople(trouble: Old?, again: suspend () -> Unit) {
    if (trouble == null) WhenSlow { Waiting("Loading your friends") } else NotLoaded(trouble, "your friends", again)
}

/** Nothing is known of [what], and the last try failed. */
@Composable
internal fun NotLoaded(trouble: Old?, what: String, again: suspend () -> Unit) {
    val scope = rememberCoroutineScope()
    var trying by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
        Text(
            if (trouble == Old.Offline) "You're not connected. Connect to see $what." else "Couldn't load $what.",
            Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted,
        )
        PillButton("Try again", {
            scope.launch {
                trying = true
                try {
                    again()
                } finally {
                    trying = false
                }
            }
        }, Modifier.widthIn(min = 160.dp), working = trying)
    }
}

/** Everything that waits for your answer. */
@Composable
private fun ForYou(asked: List<Person>, moves: PeopleMoves, modifier: Modifier = Modifier) = TitledCard("For you", modifier, end = { Count(asked.size, "waiting") }) {
    Lines(asked, { it.id }) { person ->
        PersonRow(person, { moves.doors.person(person.username) }, "Friend request") {
            PersonPill("Accept", person, strong = true, moves::accept)
            PersonPill("Decline", person, act = moves::end)
        }
    }
}

/** How many there are, at the end of a card's title. TalkBack says of what. */
@Composable
internal fun Count(count: Int, says: String) = Words.formatCount(count).let { number ->
    Text(number, Modifier.semantics { contentDescription = "$number $says" }, color = Theme.colors.inkMuted, style = Theme.callout.copy(fontFeatureSettings = "tnum"))
}

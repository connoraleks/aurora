package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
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
internal fun Shown(store: FriendStore) {
    val life = LocalLifecycleOwner.current
    LaunchedEffect(store, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { store.load() } }
}

/** Your friends, and what waits for your answer (FriendsView on the iPhone). */
internal fun LazyListScope.friendsPart(lists: FriendLists?, trouble: Old?, now: Instant, moves: PeopleMoves) {
    if (lists == null) return item("waiting") { NoPeople(trouble, moves.store) }
    if (trouble != null) item("old") { OutOfDate(trouble, what = "friends") }
    item("faces") { FaceRow(remember(lists, now) { lists.at(now) }, now, moves.doors) }
    if (lists.incoming.isNotEmpty()) item("for you") { ForYou(lists.incoming, moves, Modifier.widthIn(max = 640.dp)) }
}

/** They're on their way, or can't be asked. */
@Composable
internal fun NoPeople(trouble: Old?, store: FriendStore) {
    if (trouble == null) return WhenSlow { Waiting("Loading your friends") }
    val scope = rememberCoroutineScope()
    var trying by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
        Text(
            if (trouble == Old.Offline) "You're not connected. Connect to see your friends." else "Couldn't load your friends.",
            Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted,
        )
        PillButton("Try again", {
            scope.launch {
                trying = true
                try {
                    store.load(force = true)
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

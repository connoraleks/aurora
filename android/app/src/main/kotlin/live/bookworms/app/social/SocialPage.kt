package live.bookworms.app.social

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Segments
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.friends.Shown
import live.bookworms.app.friends.WithPeople
import live.bookworms.app.friends.friendsPart
import live.bookworms.app.friends.moment
import live.bookworms.app.shell.LongPage
import live.bookworms.app.shell.TabTitle

/** The three parts of Social. */
enum class SocialPart { Friends, Clubs, Messages }

/** Your friends, your clubs and your messages behind one switch (SocialView on the iPhone). */
@Composable
fun SocialPage(part: SocialPart, turn: (SocialPart) -> Unit, friends: FriendStore, doors: PeopleDoors, toTop: Int = 0, now: () -> Instant = Instant::now) {
    val list = rememberLazyListState()
    val seen = remember { toTop }
    LaunchedEffect(toTop) { if (toTop != seen) list.animateScrollToItem(0) }
    val lists by friends.lists.collectAsStateWithLifecycle()
    val trouble by friends.trouble.collectAsStateWithLifecycle()
    val at = moment(now)
    if (part == SocialPart.Friends) Shown(friends)
    WithPeople(friends, doors) { moves ->
        LongPage(null, list = list, again = if (part == SocialPart.Friends) ({ friends.load(force = true) }) else null) {
            item("head") {
                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    TabTitle("Social")
                    Segments("Social", SocialPart.entries, part, { it.name }, Modifier.widthIn(max = 420.dp), pick = turn)
                }
            }
            when (part) {
                SocialPart.Friends -> friendsPart(lists, trouble, at, moves)
                SocialPart.Clubs -> item("clubs") { Hint("Your clubs will be here.") }
                SocialPart.Messages -> item("messages") { Hint("Your messages will be here.") }
            }
        }
    }
}

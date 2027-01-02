package live.bookworms.app.social

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.book.BookPageLayout
import live.bookworms.app.clubs.ClubsHere
import live.bookworms.app.clubs.clubsPart
import live.bookworms.app.clubs.now
import live.bookworms.app.design.Segments
import live.bookworms.app.design.Theme
import live.bookworms.app.friends.ActivityStore
import live.bookworms.app.friends.BuddyStore
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.LeagueStore
import live.bookworms.app.friends.LendingStore
import live.bookworms.app.friends.NotesStore
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.friends.ReviewMoves
import live.bookworms.app.friends.Shown
import live.bookworms.app.friends.SlimRow
import live.bookworms.app.friends.WithPeople
import live.bookworms.app.friends.friendsPart
import live.bookworms.app.friends.moment
import live.bookworms.app.friends.rememberSentMoves
import live.bookworms.app.library.Adding
import live.bookworms.app.messages.ChatsStore
import live.bookworms.app.messages.NewMessageSheet
import live.bookworms.app.messages.chatsPart
import live.bookworms.app.shell.LongPage
import live.bookworms.app.shell.TabTitle
import live.bookworms.rules.Badges

/** The three parts of Social. */
enum class SocialPart { Friends, Clubs, Messages }

/** Your friends, your clubs and your messages behind one switch (SocialView on the iPhone). [covers]: swear words are covered. [cheers]: you came for the newest cheer you got, and once it's found, [cheered]. [badges]: how much is new in each part. The [league]'s page is a [board] away. What friends sent you is in [notes], what you read together in [buddies], what you'd lend each other in [loans], and a book of it gets to yours by [adding]. Your chats are in [messages]. */
@Composable
fun SocialPage(part: SocialPart, turn: (SocialPart) -> Unit, activity: ActivityStore, friends: FriendStore, doors: PeopleDoors, covers: Boolean, clubs: ClubsHere, league: LeagueStore, board: () -> Unit, notes: NotesStore, buddies: BuddyStore, loans: LendingStore, adding: Adding, messages: ChatsStore, toTop: Int = 0, now: () -> Instant = Instant::now, cheers: Boolean = false, cheered: () -> Unit = {}, badges: Badges = Badges()) {
    val list = rememberLazyListState()
    val seen = remember { toTop }
    LaunchedEffect(toTop) { if (toTop != seen) list.animateScrollToItem(0) }
    val lists by friends.lists.collectAsStateWithLifecycle()
    val trouble by friends.trouble.collectAsStateWithLifecycle()
    val at = moment(now)
    val large = Theme.largeText
    val feed by activity.feed.collectAsStateWithLifecycle()
    val answers = remember(activity, doors, covers) { ReviewMoves(activity.userId, covers, doors, activity::cheer) }
    val clubsNow = clubs.now(at)
    val standing by league.known.collectAsStateWithLifecycle()
    val line = standing.line(activity.userId)
    val lent by loans.shelf.collectAsStateWithLifecycle()
    val again: suspend () -> Unit = {
        coroutineScope {
            launch { league.load(force = true) }
            launch { notes.load(force = true) }
            launch { buddies.load(force = true) }
            launch { loans.load(force = true) }
            launch { loans.loadShelf(force = true) }
            activity.load(force = true)
        }
    }
    var lit by remember { mutableStateOf<String?>(null) }
    if (part == SocialPart.Clubs) Shown { clubs.load() }
    if (part == SocialPart.Messages) Shown { messages.watch() }
    val chats by messages.shown.collectAsStateWithLifecycle()
    /** You're picking whom to write to. */
    var writing by rememberSaveable { mutableStateOf(false) }
    if (writing) NewMessageSheet(friends, doors.messages.write, { turn(SocialPart.Friends) }) { writing = false }
    if (part == SocialPart.Friends) {
        Shown { activity.load() }
        Shown { league.load() }
        Shown { notes.load() }
        Shown { buddies.load() }
        Shown { loans.load() }
        Shown { loans.loadShelf() }
        LaunchedEffect(cheers) {
            if (!cheers) return@LaunchedEffect
            try {
                val newest = activity.newestCheer()
                // By the next frame the page has all its parts.
                withFrameNanos {}
                list.scrollToItem((list.layoutInfo.totalItemsCount - 1).coerceAtLeast(0))
                lit = newest
            } finally {
                cheered()
            }
        }
        LaunchedEffect(lit) {
            if (lit == null) return@LaunchedEffect
            delay(LIT)
            lit = null
        }
    }
    val sent by notes.forYou.collectAsStateWithLifecycle()
    val reads by buddies.mine.collectAsStateWithLifecycle()
    val yours by loans.mine.collectAsStateWithLifecycle()
    val sentMoves = rememberSentMoves(notes, buddies, loans, at.atZone(ZoneId.systemDefault()).toLocalDate().toString(), at, adding, activity.userId, covers, doors)
    WithPeople(friends, doors) { moves ->
        LongPage(null, list = list, again = when (part) {
            SocialPart.Friends -> again
            SocialPart.Clubs -> clubsNow.again
            SocialPart.Messages -> messages::load
        }) { width ->
            item("head") {
                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    TabTitle("Social")
                    Segments("Social", SocialPart.entries, part, { it.name }, Modifier.widthIn(max = 420.dp), fresh = {
                        when (it) {
                            // What's new among friends is on the page that's open.
                            SocialPart.Friends -> if (part == it) 0 else badges.friends
                            SocialPart.Clubs -> badges.inClubs
                            SocialPart.Messages -> badges.messages
                        }
                    }, pick = turn)
                }
            }
            val beside = BookPageLayout.of(width + 40.dp, large)
            when (part) {
                SocialPart.Friends -> friendsPart(lists, trouble, sent, reads, yours, sentMoves, feed, beside, at, moves, answers, again, lit, if (line == null && lent.line == null) null else { room ->
                    Column(room, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        lent.line?.let { SlimRow(R.drawable.swap, it.title, it.detail.orEmpty(), answer = false, doors.lending.shelf) }
                        line?.let { SlimRow(R.drawable.trophy, it.title, it.detail, it.answer, board) }
                    }
                })
                SocialPart.Clubs -> clubsPart(clubsNow, beside)
                SocialPart.Messages -> chatsPart(messages, activity.userId, chats, covers, at, doors.messages.chat) { writing = true }
            }
        }
    }
}

/** How long the line you came for stands out. */
private const val LIT = 2_500L

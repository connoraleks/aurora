package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.book.BookPageLayout
import live.bookworms.app.data.ClubInvitation
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.EvenGrid
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.WhenSlow
import live.bookworms.rules.ClubWords
import live.bookworms.rules.Days
import live.bookworms.rules.MeetingTimes
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Words

/** Your clubs for a page that shows them, with your library, which says where you are in their books. */
class ClubsHere(val store: ClubStore, val shelf: ShelfModel, val doors: ClubDoors) {
    suspend fun load(force: Boolean = false) = coroutineScope {
        launch { shelf.load(force) }
        store.load(force)
    }
}

/** How they stand now. [lists] and [books] are null until they're known. */
internal class ClubsNow(
    val lists: YourClubs?, val trouble: Old?, val books: List<ShelfRow>?, val answering: Map<String, Boolean>, val at: Instant,
    val doors: ClubDoors, val answer: (ClubInvitation, Boolean) -> Unit, val again: suspend () -> Unit,
)

/** Follows them, and says over the page what didn't work. */
@Composable
internal fun ClubsHere.now(at: Instant): ClubsNow {
    val lists by store.lists.collectAsStateWithLifecycle()
    val trouble by store.trouble.collectAsStateWithLifecycle()
    val books by shelf.books.collectAsStateWithLifecycle()
    val answering by store.answering.collectAsStateWithLifecycle()
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    problem?.let { Problem(it) { problem = null } }
    return ClubsNow(lists, trouble, books, answering, at, doors, { invitation, accept ->
        scope.launch {
            when (val outcome = store.answer(invitation, accept)) {
                is Outcome.Failed -> problem = outcome.words
                Outcome.Saved -> if (accept) doors.club(invitation.clubId)
                Outcome.Busy -> {}
            }
        }
    }) { load(force = true) }
}

/** Your clubs, what waits for your answer, and the ways into one (ClubsView on the iPhone): under each other, or with room your clubs [beside] the rest. */
internal fun LazyListScope.clubsPart(now: ClubsNow, beside: BookPageLayout) {
    val lists = now.lists ?: return item("waiting") { if (now.trouble == null) WhenSlow { Waiting("Loading your clubs") } else NotLoaded(now.trouble, "your clubs", now.again) }
    if (now.trouble != null) item("old") { OutOfDate(now.trouble, what = "clubs") }
    val none = lists.clubs.isEmpty()
    val top = @Composable {
        Top(lists, now.at)
        if (lists.invitations.isNotEmpty()) Invitations(lists.invitations, now)
    }
    when (beside) {
        // Your own come before the ways into another. Without one, starting it is the first thing to do.
        BookPageLayout.Single, BookPageLayout.TwoCards -> {
            item("top") { Column(verticalArrangement = Arrangement.spacedBy(24.dp)) { top() } }
            if (none) item("start") { StartOrJoin(now.doors) }
            item("clubs") { Clubs(lists, now, if (beside == BookPageLayout.TwoCards) 2 else 1) }
            if (!none) item("start") { StartOrJoin(now.doors) }
        }
        BookPageLayout.SideBySide, BookPageLayout.SideBySideTwoCards -> item("clubs") {
            Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                Column(Modifier.width(360.dp), verticalArrangement = Arrangement.spacedBy(24.dp)) {
                    top()
                    StartOrJoin(now.doors)
                }
                Box(Modifier.weight(1f)) { Clubs(lists, now, if (beside == BookPageLayout.SideBySideTwoCards) 2 else 1) }
            }
        }
    }
}

/** What they read, how many they are, and when the next meeting is (SocialHero on the iPhone). */
@Composable
private fun Top(lists: YourClubs, at: Instant) {
    val none = lists.clubs.isEmpty()
    val cards = lists.clubs.mapNotNull { lists.cards[it.id] }
    val books = cards.mapNotNull { it.book }.distinctBy { it.id }.take(3)
    val next = cards.mapNotNull { it.meeting }.filter { Days.instant(it.at) > at }.minByOrNull { Days.instant(it.at) }
    val meta = listOfNotNull(if (none) null else Words.counted(lists.clubs.size, "club"), next?.let { "next meeting ${MeetingTimes.text(it.at, ZoneId.systemDefault().id)}" })
    val words = @Composable { room: Modifier ->
        Column(room, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("Your clubs", Modifier.semantics { heading() }, style = Theme.display(30))
            if (meta.isNotEmpty()) Hint(meta.joinToString(" · "))
            Hint(if (none) "Start one for your friends, or join with an invite someone sent you." else "Read together, meet up, and talk it over without spoilers.")
        }
    }
    if (books.isEmpty()) return words(Modifier)
    if (Theme.largeText) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Fan(books)
            words(Modifier)
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(18.dp), verticalAlignment = Alignment.CenterVertically) {
            Fan(books)
            words(Modifier.weight(1f))
        }
    }
}

/** Up to three covers. The cards say whose books they are. */
@Composable
private fun Fan(books: List<SpaceBook>) = Box(Modifier.clearAndSetSemantics {}.padding(end = 14.dp * (books.size - 1), bottom = 6.dp * (books.size - 1))) {
    for ((i, book) in books.withIndex().reversed()) {
        BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.offset(14.dp * i, 6.dp * i).width(84.dp).rotate(if (i == 0) -2f else i * 5f).alpha(if (i == 0) 1f else if (i == 1) 0.9f else 0.75f))
    }
}

@Composable
private fun Clubs(lists: YourClubs, now: ClubsNow, across: Int) {
    if (lists.clubs.isEmpty()) return EmptyNote("You're not in any clubs yet", "Clubs you start or join show up here, with each one's book and next meeting.")
    // One alone takes all of it.
    EvenGrid(lists.clubs, { across.coerceAtMost(lists.clubs.size) }, { it.id }, gap = 16.dp, under = 16.dp) { ClubPanel(it, lists.cards[it.id], now.books, now.doors) }
}

@Composable
private fun StartOrJoin(doors: ClubDoors) = GlassPanel(Modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Beside(Modifier.fillMaxWidth(), equal = true) {
            PillButton("Start a club", doors.start)
            PillButton("Join with a code", doors.join, kind = PillKind.Secondary)
        }
        Hint("Got an invite link? Opening it takes you straight to the club.")
    }
}

/** Those who asked you into their club, with your answer. */
@Composable
private fun Invitations(all: List<ClubInvitation>, now: ClubsNow) = TitledCard(if (all.size == 1) "You're invited" else "${Words.formatCount(all.size)} invites") {
    Lines(all, { it.id }) { invitation ->
        val large = Theme.largeText
        Column(Modifier.padding(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                val book = invitation.book
                // The line beside it says its title.
                if (book != null && !large) Box(Modifier.clearAndSetSemantics {}) { BookCover(book.title, null, book.coverUrl, Modifier.width(44.dp), small = true) }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(invitation.club, style = Theme.display(18))
                    Hint(ClubWords.invitation(invitation.inviter, invitation.members, book?.title))
                    invitation.description?.let { Text(it, color = Theme.colors.inkMuted, maxLines = if (large) 6 else 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote) }
                }
            }
            val answer = now.answering[invitation.id]
            Beside(Modifier.fillMaxWidth(), equal = true) {
                PillButton(if (answer == true) "Joining…" else "Join", { now.answer(invitation, true) }, enabled = answer == null)
                PillButton("Decline", { now.answer(invitation, false) }, kind = PillKind.Secondary, enabled = answer == null)
            }
        }
    }
}

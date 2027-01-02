package live.bookworms.app.friends

import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import live.bookworms.app.R
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.ClearButton
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.Held
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.search.Looking
import live.bookworms.app.shell.LongPage
import live.bookworms.app.usage.CountEmpty
import live.bookworms.rules.FriendStatus
import live.bookworms.rules.Friends
import live.bookworms.rules.Person
import live.bookworms.rules.SearchKind
import live.bookworms.rules.SearchMatch

/**
 * Everybody in one place (FriendsListSheet on the iPhone): one box for your friends and for new
 * people, who you may know, your friends with what they're reading, whom you asked, and whom you
 * blocked. [find] opens it with the cursor in the box. [me] is your username, for the link to send
 * somebody who isn't here yet.
 */
@Composable
fun PeoplePage(store: FriendStore, model: PeopleModel, me: String?, doors: PeopleDoors, find: Boolean = false, now: () -> Instant = Instant::now, back: () -> Unit) {
    val text = rememberTextFieldState()
    val focus = remember { FocusRequester() }
    var ready by rememberSaveable { mutableStateOf(!find) }
    LaunchedEffect(Unit) {
        if (!ready) focus.requestFocus()
        ready = true
    }
    val lists by store.lists.collectAsStateWithLifecycle()
    val trouble by store.trouble.collectAsStateWithLifecycle()
    val found by model.found.collectAsStateWithLifecycle()
    val at = moment(now)
    val everybody = lists?.let { remember(it, at) { it.at(at) } }
    Shown(store)
    WithPeople(store, doors) { moves ->
        LongPage(back, "Friends", 640.dp, gap = 16.dp, again = { store.load(force = true) }) {
            item("box") {
                val keys = LocalFocusManager.current
                GlassField(
                    text, "Search friends or find people", Modifier.focusRequester(focus), keyboard = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
                    onChange = { model.look(text.text.toString()) }, onSubmit = { keys.clearFocus() },
                    start = { TextIcon(R.drawable.tab_search, 20.dp, Theme.card.inkMuted, Modifier.padding(end = 8.dp)) },
                    end = { if (text.text.isNotEmpty()) ClearButton { text.clearText(); focus.requestFocus() } },
                )
            }
            if (found.words.length >= SearchMatch.MIN_QUERY) {
                results(found, lists, everybody, me, at, moves, model::again)
            } else if (lists == null || everybody == null) {
                item("waiting") { NoPeople(trouble) { store.load(force = true) } }
            } else {
                trouble?.let { item("old") { OutOfDate(it, what = "friends") } }
                lists?.let { everyone(it, everybody, at, moves) }
                if (me != null) item("invite") { Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { Invite(me, moves) } }
            }
        }
    }
}

/** Your friends of that name, and others. */
private fun LazyListScope.results(found: FoundPeople, lists: FriendLists?, everybody: FriendLists.Moment?, me: String?, now: Instant, moves: PeopleMoves, again: () -> Unit) {
    val friends = everybody?.friends.orEmpty()
    val mine = Friends.match(friends, found.words)
    val ids = friends.mapTo(HashSet()) { it.id }
    val others = found.people.filter { it.id !in ids && lists?.standing(it.id) != Standing.Blocked }
    if (everybody != null && mine.isNotEmpty()) item("friends") { TitledCard("Your friends") { FriendLines(mine, everybody, now, moves) } }
    if (others.isNotEmpty()) item("others") {
        TitledCard(if (mine.isEmpty()) "People" else "More people") {
            Lines(others, { it.id }) { person -> PersonRow(person, { moves.doors.person(person.username) }) { NextStep(person, lists?.standing(person.id), moves) } }
        }
    }
    when {
        found.are == Looking.Failed -> item("failed") { NoAnswer(again) }
        mine.isNotEmpty() || others.isNotEmpty() -> {}
        found.are == Looking.Done -> item("nobody") { Nobody(me, moves) }
        else -> item("waiting") { Waiting("Looking for people") }
    }
    item("count") { CountEmpty(SearchKind.People, found.are == Looking.Done && mine.isEmpty() && others.isEmpty()) }
}

/** People couldn't be looked for. */
@Composable
internal fun NoAnswer(again: () -> Unit) = EmptyNote("Couldn't search for people", "Check your connection and try again.") { SmallPill("Try again", again) }

/** They may not be here yet, so there's your link to send them. */
@Composable
private fun Nobody(me: String?, moves: PeopleMoves) =
    EmptyNote("Nobody by that name yet", "Send them your link. Once they join, they can add you in one tap.", me?.let { { Invite(it, moves) } })

@Composable
internal fun Invite(me: String, moves: PeopleMoves) =
    PillButton("Invite a friend", { moves.invite(me) }, kind = PillKind.Secondary, icon = { TextIcon(R.drawable.share, 20.dp, Theme.card.ink) })

private fun LazyListScope.everyone(lists: FriendLists, everybody: FriendLists.Moment, now: Instant, moves: PeopleMoves) {
    if (lists.suggested.isNotEmpty()) item("suggested") {
        TitledCard("Suggested") {
            Lines(lists.suggested, { it.person.id }) { PersonRow(it.person, { moves.doors.person(it.person.username) }, it.label) { NextStep(it.person, lists.standing(it.person.id), moves, it.reason.action) } }
        }
    }
    item("friends") {
        val count = everybody.friends.size
        TitledCard("Your friends", end = if (count == 0) null else ({ Count(count, "friends") })) {
            if (count == 0) Hint("No friends yet. Search for someone by name or @username, or add people from your clubs.") else FriendLines(everybody.friends, everybody, now, moves)
        }
    }
    if (lists.outgoing.isNotEmpty()) item("sent") {
        TitledCard("Sent", end = { Count(lists.outgoing.size, "requests") }) {
            Lines(lists.outgoing, { it.id }) { PersonRow(it, { moves.doors.person(it.username) }) { PersonPill("Cancel", it, act = moves::end) } }
        }
    }
    if (lists.blocked.isNotEmpty()) item("blocked") {
        TitledCard("Blocked", end = { Count(lists.blocked.size, "people") }) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Hint("They can't see you and you can't see them. They aren't told.")
                Lines(lists.blocked, { it.id }) { PersonRow(it, null) { PersonPill("Unblock", it, act = moves::unblock) } }
            }
        }
    }
}

@Composable
private fun FriendLines(friends: List<Person>, everybody: FriendLists.Moment, now: Instant, moves: PeopleMoves) =
    Lines(friends, { it.id }) { FriendLine(it, everybody.statuses[it.id] ?: FriendStatus(), now, moves.doors) }

/** A friend, what they read or read last, and that book. */
@Composable
private fun FriendLine(person: Person, status: FriendStatus, now: Instant, doors: PeopleDoors) = Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
    HeldFriend(person, status.book?.id, friend = true, doors, Modifier.weight(1f)) { hold ->
        FriendWho(person, Friends.line(status, now) ?: "@${person.username}", status.reading != null, { doors.person(person.username) }, hold, Modifier.fillMaxWidth())
    }
    status.book?.let { book ->
        Held(book.asSpaceBook()) { hold ->
            Box(
                Modifier.clip(RoundedCornerShape(12.dp)).combinedClickable(role = Role.Button, onLongClickLabel = hold?.says, onLongClick = hold?.act) { doors.book(book.id) }.semantics { contentDescription = book.title }.padding(horizontal = 9.dp, vertical = 3.dp),
                contentAlignment = Alignment.Center,
            ) { Box(Modifier.size(30.dp, 45.dp).clearAndSetSemantics {}) { BookCover(book.title, book.author, book.coverUrl, Modifier.width(30.dp), small = true) } }
        }
    }
}

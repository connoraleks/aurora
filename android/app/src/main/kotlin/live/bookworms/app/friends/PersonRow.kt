package live.bookworms.app.friends

import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.Hold
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.Problem
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.shareWords
import live.bookworms.app.library.Outcome
import live.bookworms.app.messages.MessageDoors
import live.bookworms.rules.Person
import live.bookworms.rules.WebLinks

/**
 * Where people lead: to somebody's own page by their username, to a [book], to all your [people],
 * ready to find one more or to look at them, and to a [review] with its replies, by its copy's id,
 * [shown] when you asked already to see it past your spoiler shield. And to a friend's [guestbook], to sign it, and to an achievement by its key: a [trophy] of somebody's, or with nobody of yours. And to a [buddyRead], by its id, and to what friends lend you ([lending]). And to a [shelf] with a page of its own, by its id, or to what was said to it ([replies][atReplies]). And to your [messages] with somebody.
 */
class PeopleDoors(val person: (username: String) -> Unit, val book: (bookId: String) -> Unit, val people: (find: Boolean) -> Unit, val review: (copyId: String, shown: Boolean) -> Unit, val guestbook: (username: String) -> Unit, val trophy: (of: Person?, key: String) -> Unit, val buddyRead: (id: String) -> Unit, val lending: LendingDoors, val shelf: (id: String, atReplies: Boolean) -> Unit, val messages: MessageDoors)

/** To what friends would lend you, to one [copy] of it, to the shelf of what you lend ([yours]), and to your [library]. */
class LendingDoors(val shelf: () -> Unit, val copy: (copyId: String) -> Unit, val yours: () -> Unit, val library: () -> Unit)

/** What a page of people can do with them. [run] says why when something didn't work. */
internal class PeopleMoves(val store: FriendStore, val doors: PeopleDoors, private val share: (words: String) -> Unit, private val run: (suspend () -> Outcome) -> Unit) {
    fun add(person: Person) = run { store.add(person) }
    fun accept(person: Person) = run { store.accept(person) }

    /** Turns a request down, or takes yours back. */
    fun end(person: Person) = run { store.end(person) }
    fun unblock(person: Person) = run { store.unblock(person) }

    /** Your own link, for somebody who isn't here yet. */
    fun invite(username: String) = share(invitation(username))
}

/** What somebody who isn't here yet gets from you. */
internal fun invitation(username: String) = "Add me on Book Worms\n${WebLinks.person(username)}"

/** Gives a page what it can do with people, and shows over it why something didn't work. */
@Composable
internal fun WithPeople(store: FriendStore, doors: PeopleDoors, content: @Composable (PeopleMoves) -> Unit) {
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    content(remember(store, doors, scope, context) {
        PeopleMoves(store, doors, { if (!context.shareWords(it)) problem = NO_SHARING }) { change -> scope.launch { (change() as? Outcome.Failed)?.let { problem = it.words } } }
    })
    problem?.let { Problem(it) { problem = null } }
}

/** Somebody's picture, with a green ring while they read. It's as large with the ring as without. */
@Composable
internal fun Face(person: Person, reading: Boolean, size: Dp) =
    Avatar(person.avatarUrl, person.displayName, Modifier.size(size).then(if (reading) Modifier.border(2.5.dp, Theme.colors.success, CircleShape).padding(3.dp) else Modifier))

/** What holding somebody offers: their page, a message to a [friend], the book they're in or were in last, and a friend's guestbook. */
@Composable
internal fun HeldFriend(person: Person, bookId: String?, friend: Boolean, doors: PeopleDoors, modifier: Modifier = Modifier, content: @Composable (Hold) -> Unit) = Box(modifier) {
    var open by remember { mutableStateOf(false) }
    content(Hold("More") { open = true })
    ChoiceMenu(open, { open = false }, listOfNotNull(
        Choice("View profile", R.drawable.tab_you) { doors.person(person.username) },
        if (friend) Choice("Message", R.drawable.comment) { doors.messages.write(person) } else null,
        bookId?.let { Choice("View book", R.drawable.book) { doors.book(it) } },
        if (friend) Choice("Sign guestbook", R.drawable.signature) { doors.guestbook(person.username) } else null,
    ))
}

/** Somebody in a list, with why they're there or their username, and what can be done at the end or, without the room, under it. */
@Composable
internal fun PersonRow(person: Person, open: (() -> Unit)?, note: String? = null, actions: (@Composable () -> Unit)? = null) = Box(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
    val who = @Composable { Who(person, note ?: "@${person.username}", reading = false, if (open == null) Modifier else Modifier.clip(RowShape).clickable(role = Role.Button, onClick = open)) }
    if (actions == null) who() else Beside(Modifier.fillMaxWidth(), gap = 12.dp) {
        who()
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { actions() }
    }
}

/** Something to do with somebody in a list. TalkBack says with whom. */
@Composable
internal fun PersonPill(label: String, person: Person, strong: Boolean = false, act: (Person) -> Unit) = SmallPill(label, { act(person) }, says = "$label ${person.displayName}", strong = strong)

/** The way on from where it [stands] with somebody: [add] is what asking is called. */
@Composable
internal fun NextStep(person: Person, stands: Standing?, moves: PeopleMoves, add: String = "Add"): Unit = when (stands) {
    is Standing.AsksYou -> PersonPill("Accept", person, strong = true, moves::accept)
    is Standing.Asked -> Text("Requested", color = Theme.colors.inkMuted, style = Theme.footnote)
    Standing.None -> PersonPill(add, person, act = moves::add)
    // Friends already, or nobody knows yet.
    is Standing.Friend, Standing.Blocked, Standing.Unknown, null -> {}
}

/** A word on where it [stands] with somebody who was found, or else their username. */
internal fun noteOn(person: Person, stands: Standing?): String = when (stands) {
    is Standing.Friend -> "Friend"
    is Standing.AsksYou -> "Friend request"
    else -> "@${person.username}"
}

/** A friend's picture, name and [line], to tap or to hold. */
@Composable
internal fun FriendWho(person: Person, line: String, reading: Boolean, open: () -> Unit, hold: Hold, modifier: Modifier = Modifier) =
    Who(person, line, reading, modifier.clip(RowShape).combinedClickable(role = Role.Button, onLongClickLabel = hold.says, onLongClick = hold.act, onClick = open), if (reading) Theme.colors.success else Theme.colors.inkMuted)

private val RowShape = RoundedCornerShape(12.dp)

@Composable
private fun Who(person: Person, line: String, reading: Boolean, modifier: Modifier, color: Color = Theme.colors.inkMuted) = Row(modifier.heightIn(min = 48.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
    val large = Theme.largeText
    Face(person, reading, 40.dp)
    Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
        Text(person.displayName, color = Theme.colors.ink, maxLines = if (large) 3 else 1, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        Text(line, color = color, maxLines = if (large) 4 else 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
    }
}

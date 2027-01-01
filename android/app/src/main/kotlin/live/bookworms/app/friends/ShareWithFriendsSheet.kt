package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import kotlinx.serialization.Serializable
import live.bookworms.app.book.Heading
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PlaceSlider
import live.bookworms.app.design.Saving
import live.bookworms.app.design.Segments
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TickMark
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.rules.FriendNotes
import live.bookworms.rules.NoteKind
import live.bookworms.rules.Percent
import live.bookworms.rules.Person
import live.bookworms.rules.Words

/** The book that's shared with friends, and where you are in it: null when you don't read it. */
@Serializable
data class SharedBook(val id: String, val title: String, val start: Double? = null)

/** Yours, with the place a note starts at: the end once you're done, and none before you've begun. */
internal fun ShelfRow.shared() = SharedBook(bookId, book.title, if (status == "finished") 100.0 else percent.takeIf { status == "reading" || it > 0 })

/** What's on its way, and who has it already. */
internal class Delivery : Saving() {
    var arrived by mutableStateOf(emptySet<String>())
}

private val NoteKind.label get() = if (this == NoteKind.Recommend) "Recommend" else "Note at a spot"

private val NoteKind.hint get() = if (this == NoteKind.Recommend) "Your friend gets the book with your note, and can add it to Want to read in one tap."
else "Your friend is told a note is waiting, but can only read it once their own reading gets there. No spoilers."

/** Recommends a [book] to friends, or leaves them a note at a spot in it (ShareWithFriendsSheet on the iPhone). Without friends it leads to [find] some. */
@Composable
internal fun ShareWithFriendsSheet(book: SharedBook, store: NotesStore, friends: FriendStore, find: () -> Unit, close: () -> Unit) {
    val lists by friends.lists.collectAsStateWithLifecycle()
    val trouble by friends.trouble.collectAsStateWithLifecycle()
    LaunchedEffect(friends) { friends.load() }
    val all = lists?.friends
    var kind by rememberSaveable { mutableStateOf(NoteKind.Recommend) }
    var ticked by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var place by rememberSaveable { mutableDoubleStateOf(Percent.whole(book.start ?: 0.0).toDouble()) }
    val words = rememberTextFieldState()
    val text = words.text.trim().toString()
    var tried by rememberSaveable { mutableStateOf(false) }
    val delivery = viewModel(key = "share ${book.id}") { Delivery() }
    LaunchedEffect(delivery) { delivery.shown() }
    LaunchedEffect(delivery.arrived) {
        // Those who have it needn't get it again with the others.
        ticked = ticked - delivery.arrived
        delivery.arrived = emptySet()
    }
    AppSheet("Share with friends", {
        delivery.left(store.notes::show)
        close()
    }, unsaved = text.isNotEmpty(), done = delivery.done(text.isNotEmpty())) {
        when {
            all == null -> trouble.let { if (it == null) WhenSlow { Waiting("Loading your friends") } else NotLoaded(it, "your friends") { friends.load(force = true) } }
            all.isEmpty() -> {
                Hint("Add a friend first, then you can recommend books and leave each other notes.")
                PillButton("Find friends", find)
            }
            else -> {
                val to = all.filter { it.id in ticked }
                val tooLong = Words.length(text) > FriendNotes.MOST
                val missing = if (!tried) null else if (to.isEmpty()) Missing.Friends else if (tooLong || kind == NoteKind.Spot && text.isEmpty()) Missing.Words else null
                Text(book.title, style = Theme.display(22))
                FormPart(kind.hint) { Segments("What to do", NoteKind.entries, kind, { it.label }, enabled = !delivery.busy) { kind = it } }
                FormPart(wrong = "Pick at least one friend.".takeIf { missing == Missing.Friends }) {
                    Heading("To")
                    Friends(all, ticked, !delivery.busy) { id -> ticked = if (id in ticked) ticked - id else ticked + id }
                }
                if (kind == NoteKind.Spot) FormPart(if (book.start != null) "It starts where you are now (${Percent.text(book.start)})." else "Use the percent from your e-reader, or your page divided by the page count.") {
                    PlaceSlider("Where in the book", place, 0.0) { place = it }
                }
                FormPart(wrong = if (missing != Missing.Words) null else if (tooLong) "Notes can be ${FriendNotes.MOST} characters at most." else "Write the note first.") {
                    val name = if (kind == NoteKind.Spot) "Your note" else "Why they'd like it (optional)"
                    // The field says it to TalkBack.
                    Text(name, Modifier.clearAndSetSemantics {}, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                    GlassField(
                        words, if (kind == NoteKind.Spot) "Text me the SECOND you read this chapter." else "This is so you. Trust me.", name = name, lines = 8, least = 3, wrong = tooLong, enabled = !delivery.busy,
                        keyboard = KeyboardOptions(KeyboardCapitalization.Sentences),
                    )
                    Text("${Words.length(text)}/${FriendNotes.MOST}", Modifier.fillMaxWidth(), color = if (tooLong) Theme.colors.danger else Theme.colors.inkMuted, textAlign = TextAlign.End, style = Theme.footnote.copy(fontFeatureSettings = "tnum"))
                }
                FormPart(wrong = (delivery.answer as? Outcome.Failed)?.words) {
                    PillButton(if (kind == NoteKind.Spot) "Leave the note" else "Recommend", {
                        tried = true
                        if (to.isNotEmpty() && !tooLong && (kind == NoteKind.Recommend || text.isNotEmpty())) delivery.run {
                            store.send(book.id, to.map { it.id }, kind, place.toInt(), text) { delivery.arrived += it }
                        }
                    }, Modifier.fillMaxWidth(), working = delivery.busy)
                }
            }
        }
    }
}

private enum class Missing { Friends, Words }

/** Every friend, to tick. Two of one name are told apart. */
@Composable
private fun Friends(all: List<Person>, ticked: List<String>, enabled: Boolean, tick: (String) -> Unit) = Column(Modifier.fillMaxWidth()) {
    val twice = all.groupingBy { it.displayName }.eachCount()
    for (friend in all) Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).toggleable(friend.id in ticked, enabled, Role.Checkbox) { tick(friend.id) }.heightIn(min = 52.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        TickMark(friend.id in ticked)
        Avatar(friend.avatarUrl, friend.displayName, Modifier.size(32.dp).clearAndSetSemantics {})
        Text(if (twice.getValue(friend.displayName) > 1) "${friend.displayName} (@${friend.username})" else friend.displayName, Modifier.weight(1f), style = Theme.callout)
    }
}

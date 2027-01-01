package live.bookworms.app.friends

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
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
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import kotlinx.serialization.Serializable
import live.bookworms.app.book.Heading
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PlaceSlider
import live.bookworms.app.design.Saving
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.keptAsText
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.rules.BuddyReads
import live.bookworms.rules.FriendNotes
import live.bookworms.rules.NoteKind
import live.bookworms.rules.Percent
import live.bookworms.rules.Person
import live.bookworms.rules.Words

/** The book that's shared with friends, and where you are in it: null when you don't read it. Those who read it [with] you can only be left a note. */
@Serializable
data class SharedBook(val id: String, val title: String, val start: Double? = null, val with: List<Person>? = null)

/** Yours, with the place a note starts at: the end once you're done, and none before you've begun. */
internal fun ShelfRow.shared() = SharedBook(bookId, book.title, if (status == "finished") 100.0 else percent.takeIf { status == "reading" || it > 0 })

/** What's on its way, and who has it already. */
internal class Delivery : Saving() {
    var arrived by mutableStateOf(emptySet<String>())

    /** The buddy read that began while the sheet was there. */
    var began: String? = null
    var there = false
}

private enum class Way(val label: String, val hint: String, val action: String) {
    Recommend("Recommend", "Your friend gets the book with your note, and can add it to Want to read in one tap.", "Recommend"),
    Spot("Note at a spot", "Your friend is told a note is waiting, but can only read it once their own reading gets there. No spoilers.", "Leave the note"),
    Together(
        "Buddy read", "Read it together, up to ${BuddyReads.MOST} of you. Everyone who joins sees each other's progress in this book and can leave notes along the way. Add dates now or later, and split it into weeks on the buddy read.",
        "Start the buddy read",
    ),
}

/** With you they're as many as can read together. */
private const val WITH_YOU = BuddyReads.MOST - 1

/**
 * Recommends a [book] to friends, leaves them a note at a spot in it, or starts reading it together (ShareWithFriendsSheet
 * on the iPhone). Without friends it leads to [find] some, and what you [started] opens once the sheet is gone.
 */
@Composable
internal fun ShareWithFriendsSheet(book: SharedBook, store: NotesStore, buddies: BuddyStore, friends: FriendStore, find: () -> Unit, started: (String) -> Unit, today: () -> String, close: () -> Unit) {
    val lists by friends.lists.collectAsStateWithLifecycle()
    val trouble by friends.trouble.collectAsStateWithLifecycle()
    LaunchedEffect(friends) { if (book.with == null) friends.load() }
    val all = book.with ?: lists?.friends
    var way by rememberSaveable { mutableStateOf(if (book.with == null) Way.Recommend else Way.Spot) }
    var dated by rememberSaveable { mutableStateOf(false) }
    var span by rememberSaveable(stateSaver = keptAsText<ReadSpan>()) { mutableStateOf(ReadSpan.from(today())) }
    var ticked by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var place by rememberSaveable { mutableDoubleStateOf(Percent.whole(book.start ?: 0.0).toDouble()) }
    val words = rememberTextFieldState()
    val text = words.text.trim().toString()
    var tried by rememberSaveable { mutableStateOf(false) }
    val delivery = viewModel(key = "share ${book.id}") { Delivery() }
    LaunchedEffect(delivery) {
        delivery.there = true
        delivery.shown()
    }
    LaunchedEffect(delivery.arrived) {
        // Those who have it needn't get it again with the others.
        ticked = ticked - delivery.arrived
        delivery.arrived = emptySet()
    }
    AppSheet(if (book.with == null) "Share with friends" else "Leave a note", {
        val began = delivery.began
        delivery.began = null
        delivery.there = false
        delivery.left(store.notes::show)
        close()
        began?.let(started)
    }, unsaved = text.isNotEmpty(), done = delivery.done(text.isNotEmpty())) {
        when {
            all == null -> trouble.let { if (it == null) WhenSlow { Waiting("Loading your friends") } else NotLoaded(it, "your friends") { friends.load(force = true) } }
            all.isEmpty() -> {
                Hint("Add a friend first, then you can recommend books, leave each other notes and read together.")
                PillButton("Find friends", find)
            }
            else -> {
                val to = all.filter { it.id in ticked }
                val tooLong = Words.length(text) > FriendNotes.MOST
                val missing = when {
                    to.isEmpty() -> Missing.Friends
                    way == Way.Together -> if (to.size > WITH_YOU) Missing.Room else null
                    tooLong || way == Way.Spot && text.isEmpty() -> Missing.Words
                    else -> null
                }
                val told = missing.takeIf { tried || it == Missing.Room }
                Text(book.title, style = Theme.display(22))
                if (book.with == null) FormPart(way.hint) { Segments("What to do", Way.entries, way, { it.label }, enabled = !delivery.busy) { way = it } } else Hint(way.hint)
                FormPart(
                    "That's a full buddy read. $BIGGER".takeIf { way == Way.Together && to.size == WITH_YOU },
                    if (told == Missing.Friends) "Pick at least one friend." else if (told == Missing.Room) "A buddy read is up to ${BuddyReads.MOST} readers, you among them. $BIGGER" else null,
                ) {
                    Heading("To")
                    FriendTicks(all, ticked, !delivery.busy, WITH_YOU.takeIf { way == Way.Together }) { id -> ticked = if (id in ticked) ticked - id else ticked + id }
                }
                if (way == Way.Together) FormPart {
                    SwitchRow("Add dates", null, dated, { dated = it }, enabled = !delivery.busy)
                    if (dated) ReadDays(span) { span = it }
                }
                if (way == Way.Spot) FormPart(if (book.start != null) "It starts where you are now (${Percent.text(book.start)})." else "Use the percent from your e-reader, or your page divided by the page count.") {
                    PlaceSlider("Where in the book", place, 0.0) { place = it }
                }
                if (way != Way.Together) FormPart(wrong = if (told != Missing.Words) null else if (tooLong) "Notes can be ${FriendNotes.MOST} characters at most." else "Write the note first.") {
                    val name = if (way == Way.Spot) "Your note" else "Why they'd like it (optional)"
                    // The field says it to TalkBack.
                    Text(name, Modifier.clearAndSetSemantics {}, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                    GlassField(
                        words, if (way == Way.Spot) "Text me the SECOND you read this chapter." else "This is so you. Trust me.", name = name, lines = 8, least = 3, wrong = tooLong, enabled = !delivery.busy,
                        keyboard = KeyboardOptions(KeyboardCapitalization.Sentences),
                    )
                    Text("${Words.length(text)}/${FriendNotes.MOST}", Modifier.fillMaxWidth(), color = if (tooLong) Theme.colors.danger else Theme.colors.inkMuted, textAlign = TextAlign.End, style = Theme.footnote.copy(fontFeatureSettings = "tnum"))
                }
                FormPart(wrong = (delivery.answer as? Outcome.Failed)?.words) {
                    PillButton(way.action, {
                        tried = true
                        val ids = to.map { it.id }
                        if (missing == null) delivery.run {
                            if (way == Way.Together) buddies.start(book.id, ids, span.starts.takeIf { dated }, span.ends.takeIf { dated }) { if (delivery.there) delivery.began = it }
                            else store.send(book.id, ids, if (way == Way.Spot) NoteKind.Spot else NoteKind.Recommend, place.toInt(), text) { delivery.arrived += it }
                        }
                    }, Modifier.fillMaxWidth(), working = delivery.busy)
                }
            }
        }
    }
}

private enum class Missing { Friends, Room, Words }

private const val BIGGER = "For a bigger group, start a club in Social."

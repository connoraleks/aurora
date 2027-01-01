package live.bookworms.app.friends

import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.ZoneId
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.data.GlowBook
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.rememberGlow
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.CopyState
import live.bookworms.rules.FriendCopy
import live.bookworms.rules.Lending
import live.bookworms.rules.Person

/** One friend's copy (BorrowCopyView on the iPhone): who has it, who waits, and asking for it. */
@Composable
fun BorrowPage(copyId: String, store: LendingStore, shelf: ShelfModel, me: Person?, doors: PeopleDoors, today: () -> String, back: () -> Unit) {
    val known by store.shelf.collectAsStateWithLifecycle()
    val offers by store.offers.collectAsStateWithLifecycle()
    val books by shelf.books.collectAsStateWithLifecycle()
    /** The shelf was asked since this page opened, so what's not on it isn't lent. */
    var asked by remember(copyId) { mutableStateOf(false) }
    Shown {
        store.loadShelf(force = true)
        asked = true
    }
    Shown { shelf.load() }
    val copy = known.copies?.find { it.copyId == copyId } ?: if (asked && known.old == null) null else offers.values.firstNotNullOfOrNull { one -> one.copies?.find { it.copyId == copyId } }
    val message = rememberTextFieldState()
    val saving = rememberSaving("borrow $copyId")
    val leave = leaving(copy?.open == true && message.words.isNotEmpty() && !saving.busy, back)
    SubPage(leave, glow = rememberGlow(listOfNotNull(copy?.book?.let { GlowBook(it.id, it.title, it.coverUrl) })), again = {
        coroutineScope {
            launch { shelf.load(force = true) }
            store.loadShelf(force = true)
        }
    }) {
        when {
            copy != null -> {
                known.old?.let { OutOfDate(it, what = "lending shelf", whose = "your friends'") }
                val day = today()
                BookHeading(
                    copy.book, remember(books, copy.book) { books?.copyOf(copy.book) }, { Text(Lending.offer(copy, day).title, color = Theme.colors.inkMuted, style = Theme.callout.copy(fontWeight = FontWeight.Medium)) },
                    listOf(listOfNotNull(copy.book.authors.firstOrNull(), Lending.time(copy.remindDays)).joinToString(" · ")), doors.book,
                )
                Waitlist(copy, me, day)
                Ask(copy, message, saving.busy, day, { doors.book(copy.book.id) }, { request -> saving.run { store.cancel(request) } }) {
                    saving.run { store.ask(copyId, message.words).also { if (it == Outcome.Saved) message.clearText() } }
                }
            }
            known.old != null -> NotLoaded(known.old, "this copy") { store.loadShelf(force = true) }
            asked -> EmptyNote("This copy isn't on the lending shelf now")
            else -> WhenSlow { Waiting("Loading this copy") }
        }
    }
    LaunchedEffect(saving.answer) { if (saving.answer == Outcome.Saved) saving.told() }
    (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
}

/** It can be asked for. */
private val FriendCopy.open get() = !withMe && myRequest == null && !notNow

/** Who has it now, then everyone waiting, in order. */
@Composable
private fun Waitlist(copy: FriendCopy, me: Person?, today: String) {
    val now = Lending.now(copy, today)
    if (now == null && copy.waiting.isEmpty()) return
    val you = me ?: Person("", "", "You")
    TitledCard("Waitlist") {
        Lines(listOf(null).filter { now != null } + copy.waiting.withIndex(), { it?.index ?: "now" }) { one ->
            if (one == null) now?.let { LoanPerson(if (copy.withMe) you else it.person, if (copy.withMe) "You have it now" else it.title, it.detail) }
            else one.value.let { LoanPerson(if (it.me) you else it.person, if (it.me) "You" else it.person?.displayName ?: "A friend of ${Lending.first(copy.owner)}", Lending.asked(it.askedAt, today, ZoneId.systemDefault()), one.index + 1) }
        }
    }
}

/** What you can do about it: open it, wait, or ask. */
@Composable
private fun Ask(copy: FriendCopy, message: TextFieldState, busy: Boolean, today: String, open: () -> Unit, cancel: (requestId: String) -> Unit, ask: () -> Unit) {
    val name = Lending.first(copy.owner)
    val request = copy.myRequest
    when {
        copy.withMe -> PillButton("Open the book", open)
        request != null -> {
            Hint("${Lending.offer(copy, today).detail}. When $name says yes, it's in your Library, under Borrowed.")
            PillButton(if (copy.waiting.size > 1 || copy.state != CopyState.Home) "Leave the waitlist" else "Take back your request", { cancel(request) }, kind = PillKind.Secondary, working = busy)
        }
        copy.notNow -> Hint("$name said not right now. You can ask again in a couple of weeks.")
        else -> {
            val queue = copy.state != CopyState.Home || copy.waiting.isNotEmpty()
            LoanWords(
                "Add a message", Lending.MESSAGE, message, "No rush, any time after the holidays",
                if (queue) "$name sees this. You can leave the waitlist at any time." else "$name sees this, and says yes when they're ready to hand it over.", enabled = !busy,
            )
            PillButton(if (queue) "Join the waitlist" else "Ask to borrow", ask, Modifier.fillMaxWidth(), enabled = message.words.fits(Lending.MESSAGE), working = busy)
        }
    }
}

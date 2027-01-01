package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.clubs.SunkenPanel
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.FoldRow
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Overline
import live.bookworms.app.design.PickChip
import live.bookworms.app.design.Problem
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Question
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Saving
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Lending
import live.bookworms.rules.Loan
import live.bookworms.rules.LoanRequest
import live.bookworms.rules.MyCopy
import live.bookworms.rules.Remind
import live.bookworms.rules.Words

/** What lending needs to know wherever it stands. Your whole library can be [hidden], and then nobody sees what you'd lend. */
class LendingHere(val store: LendingStore, val hidden: Boolean, val today: () -> String)

/** "Lend this copy" among the rest about a book of yours (LendRow on the iPhone). A friend's copy has none. */
@Composable
internal fun LendRow(row: ShelfRow, lending: LendingHere, private: Boolean) {
    val known by lending.store.mine.collectAsStateWithLifecycle()
    Shown { lending.store.load() }
    val copy = known.copy(row.id)
    if (copy == null && known.borrowing?.let { Lending.borrowed(row.bookId, it) } != null) return
    val saving = rememberSaving("lend ${row.id}")
    DisposableEffect(saving) { onDispose { saving.left(lending.store.notes::show) } }
    FoldRow(R.drawable.swap, "Lend this copy", if (known.tells(copy)) Lending.rowValue(copy) else null) { LendContent(row.id, lending, private, saving) }
    RowDivider()
}

private fun KnownLoans.copy(copyId: String) = lending?.find { it.copyId == copyId }

/** Until it's known that it isn't a friend's, a copy that's on no shelf isn't said to be off it. */
private fun KnownLoans.tells(copy: MyCopy?) = copy != null || lending != null && borrowing != null

private enum class Saves { Switch, Other }

/**
 * Who has a copy of yours, who waits for it, and how you lend it (LendRowContent on the iPhone). Nothing shows
 * as done before it is. [unsaved] hears whether there are words that aren't saved.
 */
@Composable
internal fun LendContent(copyId: String, lending: LendingHere, private: Boolean, saving: Saving, unsaved: (Boolean) -> Unit = {}) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp)) {
    val store = lending.store
    val known by store.mine.collectAsStateWithLifecycle()
    val copy = known.copy(copyId)
    val today = lending.today()
    val saved = copy?.note.orEmpty()
    val note = rememberTextFieldState(saved)
    var before by rememberSaveable { mutableStateOf(saved) }
    LaunchedEffect(saved) {
        // What you're typing stays when another note arrives.
        if (note.words == before) note.setTextAndPlaceCursorAtEnd(saved)
        before = saved
    }
    val word = rememberTextFieldState()
    var asking by rememberSaveable { mutableStateOf(false) }
    var takingOff by rememberSaveable { mutableStateOf(false) }
    var saves by remember { mutableStateOf(Saves.Other) }
    val on = copy?.on == true
    val left = on && note.words != saved && before == saved || asking && copy?.loan?.askedBack == false && word.words.isNotEmpty()
    LaunchedEffect(left) { unsaved(left) }
    fun does(what: Saves = Saves.Other, work: suspend () -> Outcome) {
        saves = what
        saving.run(work)
    }

    if (!known.tells(copy)) {
        known.old.let { if (it == null) Waiting("Looking up how you lend it") else NotLoaded(it, "how you lend it") { store.load(force = true) } }
        return@Column
    }
    known.old?.let { OutOfDate(it, what = "loans") }
    val loan = copy?.loan
    if (loan != null) {
        Out(loan, today, word.takeIf { asking }, !saving.busy, { asking = it }, {
            does {
                store.askBack(loan.id, word.words).also {
                    if (it == Outcome.Saved) {
                        asking = false
                        word.clearText()
                    }
                }
            }
        }) { does { store.back(loan.id) } }
    } else if (copy?.kept == true) {
        SunkenPanel {
            Hint("It's home, and yours for now. " + if (copy.waiting.isEmpty()) "Friends can't ask for it until you're done with it." else "Friends stay on the waitlist until you're done with it.")
            SmallPill("Ready to lend again", { does { store.ready(copyId) } }, enabled = !saving.busy, strong = true)
        }
    }
    if (copy?.waiting?.isNotEmpty() == true) Waitlist(copy, today, !saving.busy) { request, yes -> does { store.answer(request, yes) } }
    if (private) Hint(Lending.PRIVATE_BOOK) else {
        val days = if (on) copy.remindDays else Lending.REMIND_FIRST
        SwitchRow(
            "Friends can borrow it", "They see it on the lending shelf and can ask", on.takeUnless { saving.busy && saves == Saves.Switch },
            { if (!it && copy?.waiting?.isNotEmpty() == true) takingOff = true else does(Saves.Switch) { store.lend(copyId, it, days, saved) } }, enabled = !saving.busy,
        )
        if (on) {
            Column(Modifier.semantics { contentDescription = REMIND }, Arrangement.spacedBy(8.dp)) {
                Text(REMIND, Modifier.semantics { heading() }, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                // A note that's half written isn't saved with it.
                Pills { for (each in Remind.entries) PickChip(each.label, each.days == days, { if (each.days != days) does { store.lend(copyId, true, each.days, saved) } }, enabled = !saving.busy) }
            }
            LoanWords("Note for whoever has it", Lending.NOTE, note, "Signed, please keep the jacket on", enabled = !saving.busy)
            if (note.words != saved) SmallPill("Save note", { does { store.lend(copyId, true, days, note.words) } }, enabled = !saving.busy && note.words.fits(Lending.NOTE), strong = true)
        }
        if (lending.hidden) Hint(Lending.HIDDEN_LIBRARY)
    }
    SmallPrint("${Lending.PROMISE} ${Lending.PAPER_ONLY}")

    if (takingOff) Question(
        "Take it off the lending shelf?", "Take it off", { does(Saves.Switch) { store.lend(copyId, false, null, null) } },
        when (val many = copy?.waiting.orEmpty().size) {
            0 -> null
            1 -> "One friend is waiting for it, and their request goes away."
            else -> "$many friends are waiting for it, and their requests go away."
        },
    ) { takingOff = false }
    (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
}

/** Who has it, how far they are, when it's due, and getting it back, with a [word] for them while you're asking. */
@Composable
private fun Out(loan: Loan, today: String, word: TextFieldState?, enabled: Boolean, ask: (Boolean) -> Unit, send: () -> Unit, back: () -> Unit) = SunkenPanel {
    LoanFace(loan.person) {
        Text(Lending.holder(loan.person, loan.percent), color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        loan.percent?.takeIf { it > 0 }?.let { ProgressLine(it, track = Theme.colors.line) }
    }
    Hint(if (loan.askedBack) "You asked for it back." else "${Lending.due(loan.dueOn, today)}.")
    if (word != null && !loan.askedBack) {
        LoanWords(
            "A word for ${Lending.first(loan.person, unknown = "your friend")}", Lending.MESSAGE, word, "No rush, finish it first",
            "Optional. ${Lending.first(loan.person, unknown = "Your friend")} gets one friendly message, and the book is yours until you lend it again.", enabled,
        )
        Pills {
            SmallPill("Send", send, enabled = enabled && word.words.fits(Lending.MESSAGE), strong = true)
            SmallPill("Cancel", { ask(false) }, enabled = enabled)
        }
    } else Pills {
        if (!loan.askedBack) SmallPill("Ask for it back", { ask(true) }, enabled = enabled)
        SmallPill("I have it back", back, enabled = enabled)
    }
}

/** Who asked, longest ago first. While it's out nobody else gets it. */
@Composable
private fun Waitlist(copy: MyCopy, today: String, enabled: Boolean, answer: (LoanRequest, yes: Boolean) -> Unit) = Column {
    Box(Modifier.semantics(mergeDescendants = true) { heading() }) { Overline("Waiting") }
    copy.waiting.forEachIndexed { i, request ->
        if (i > 0) RowDivider()
        val name = request.person?.displayName ?: A_FRIEND
        LoanPerson(request.person, name, request.message?.let(Lending::quoted) ?: Lending.asked(request.askedAt, today, ZoneId.systemDefault()), i + 1) {
            if (copy.loan == null) SmallPill("Lend it", { answer(request, true) }, says = "Lend it: $name", enabled = enabled, strong = i == 0 && !copy.kept)
            SmallPill("Not now", { answer(request, false) }, says = "Not now: $name", enabled = enabled)
        }
    }
}

internal fun String.fits(many: Int) = Words.length(this) <= many

private const val REMIND = "Remind them after"

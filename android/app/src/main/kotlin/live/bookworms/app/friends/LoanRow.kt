package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.Problem
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.app.search.CatalogMoves
import live.bookworms.rules.BorrowAction
import live.bookworms.rules.Borrowing
import live.bookworms.rules.FriendCopy
import live.bookworms.rules.Lending
import live.bookworms.rules.LoanRequest
import live.bookworms.rules.LoanWaiting

/** What can be done about the loans that wait for you, as of [today]: [answer] who asked, bring a book [back], or keep it [longer]. */
internal class LoanMoves(val today: String, val busy: Boolean, val answer: (LoanRequest, yes: Boolean) -> Unit, val back: (loanId: String) -> Unit, val longer: (loanId: String) -> Unit)

/** With why it didn't go through, over the page. */
@Composable
internal fun rememberLoanMoves(store: LendingStore, today: String): LoanMoves {
    val saving = rememberSaving("loans")
    (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
    return LoanMoves(today, saving.busy, { request, yes -> saving.run { store.answer(request, yes) } }, { id -> saving.run { store.back(id) } }, { id -> saving.run { store.longer(id) } })
}

/** "I gave it back" and, near the day, "Two more weeks" (ReturnButtons on the iPhone). */
@Composable
internal fun ReturnPills(loan: Borrowing, moves: LoanMoves, more: @Composable () -> Unit = {}) = Pills {
    SmallPill("I gave it back", { moves.back(loan.id) }, says = "I gave it back: ${loan.book.title}", enabled = !moves.busy)
    if (Lending.moreTime(loan, moves.today)) SmallPill("Two more weeks", { moves.longer(loan.id) }, says = "Two more weeks: ${loan.book.title}", enabled = !moves.busy)
    more()
}

/** A friend who asked for a book of yours, or a book that should go back soon (LoanInboxRow on the iPhone). Its cover leads to your copy. */
@Composable
internal fun LoanRow(waiting: LoanWaiting, moves: LoanMoves, books: CatalogMoves) = Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), Arrangement.spacedBy(12.dp)) {
    val (book, message) = when (waiting) {
        is LoanWaiting.Request -> waiting.copy.book to waiting.request.message
        // Your copy can be another edition than your friend's.
        is LoanWaiting.Return -> waiting.loan.run { book.copy(id = myBookId ?: book.id) } to null
    }
    WaitingCover(book, books)
    Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp)) {
        Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
            Text(book.title, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            Text(Lending.line(waiting, moves.today), color = Theme.colors.inkMuted, style = Theme.footnote)
            if (message != null) Text(Lending.quoted(message), style = Theme.callout)
        }
        when (waiting) {
            is LoanWaiting.Request -> Pills {
                SmallPill("Lend it", { moves.answer(waiting.request, true) }, says = "Lend it: ${book.title}", enabled = !moves.busy, strong = true)
                SmallPill("Not now", { moves.answer(waiting.request, false) }, says = "Not now: ${book.title}", enabled = !moves.busy)
            }
            is LoanWaiting.Return -> ReturnPills(waiting.loan, moves)
        }
    }
}

/** Friends' copies of a book that you could borrow, as of [today]. Each opens with its id. */
internal class Offers(val copies: List<FriendCopy>, val today: String, val open: (copyId: String) -> Unit)

/** Whose each is, how it stands, and the way to ask for it (BorrowOffers on the iPhone). */
@Composable
internal fun BorrowOffers(offers: Offers) = Column {
    offers.copies.forEachIndexed { i, copy ->
        if (i > 0) RowDivider()
        val offer = Lending.offer(copy, offers.today)
        LoanPerson(copy.owner, offer.title, offer.detail) {
            SmallPill(offer.action.label, { offers.open(copy.copyId) }, says = "${offer.action.label}: ${offer.title}", strong = offer.action == BorrowAction.Ask)
        }
    }
}

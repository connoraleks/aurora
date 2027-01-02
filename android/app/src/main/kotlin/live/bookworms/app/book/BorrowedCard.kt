package live.bookworms.app.book

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.friends.LoanMoves
import live.bookworms.app.friends.ReturnPills
import live.bookworms.rules.Borrowing
import live.bookworms.rules.Lending
import live.bookworms.rules.Person
import live.bookworms.rules.Words

/** Under where you are with a book you borrowed: whose it is, when it goes back, giving it back, and a word to them (BorrowedCard on the iPhone). */
@Composable
internal fun BorrowedCard(loan: Borrowing, moves: LoanMoves, write: (Person) -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    val line = Lending.borrowed(loan, moves.today)
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
            TextIcon(R.drawable.swap, 20.dp, Theme.colors.accent)
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Text(line.title, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                line.detail?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.callout) }
            }
        }
        ReturnPills(loan, moves) { loan.owner?.let { SmallPill("Message", { write(it) }, says = "Message ${Words.firstName(it.displayName)}") } }
    }
}

package live.bookworms.app.clubs

import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.isTraversalGroup
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.traversalIndex
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Theme
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.library.Held
import live.bookworms.app.library.says
import live.bookworms.app.search.authors
import live.bookworms.rules.BookVote
import live.bookworms.rules.SpaceBook

/** The vote you sent, as long as voting is open, and how many have: never who. [sent] are nominations' ids. */
@Composable
internal fun BallotSent(open: RoundDetail, sent: List<String>, everyone: Int, admin: Boolean, busy: Boolean, book: (String) -> Unit, change: () -> Unit) = Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
    val order = sent.mapNotNull { id -> open.nominations.find { it.id == id }?.book }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.padding(bottom = 4.dp).size(48.dp).background(Theme.colors.success.copy(alpha = 0.16f), CircleShape), contentAlignment = Alignment.Center) { Icon(painterResource(R.drawable.check), null, Modifier.size(26.dp), tint = Theme.colors.success) }
        Text(BookVote.VOTE_IN, Modifier.semantics { heading() }, textAlign = TextAlign.Center, style = Theme.display(26))
        order.firstOrNull()?.let { Text(BookVote.firstPick(it.title), color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.callout) }
    }
    VotePodium(order, book)
    PillButton("Change my vote", change, kind = PillKind.Secondary, enabled = !busy)
    RowDivider()
    VotedCount(open.votesIn, everyone, admin)
}

/** An order: the first three up front, the first one larger, and the rest under them. */
@Composable
internal fun VotePodium(order: List<SpaceBook>, open: (String) -> Unit) = Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(14.dp), horizontalAlignment = Alignment.CenterHorizontally) {
    BoxWithConstraints {
        val top = order.take(3).withIndex().toList()
        fun wide(at: Int) = if (at == 0) 128.dp else 88.dp
        val gaps = 16.dp * (top.size - 1)
        // Where they don't fit, each gets smaller by the same share.
        val share = ((maxWidth - gaps) / top.fold(0.dp) { all, one -> all + wide(one.index) }).coerceAtMost(1f)
        Row(Modifier.semantics { isTraversalGroup = true }, horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.Bottom) {
            for ((at, book) in if (top.size == 3) listOf(top[1], top[0], top[2]) else top) key(book.id) {
                Column(Modifier.width(wide(at) * share).semantics { traversalIndex = at.toFloat() }, verticalArrangement = Arrangement.spacedBy(6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Held(book.id) { hold ->
                        Box(Modifier.combinedClickable(role = Role.Button, onLongClickLabel = hold?.says, onLongClick = hold?.act) { open(book.id) }.clearAndSetSemantics {
                            contentDescription = "${at + 1}. ${book.title}"
                            role = Role.Button
                            onClick {
                                open(book.id)
                                true
                            }
                        }) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.fillMaxWidth()) }
                    }
                    // Every number is as tall as the first, so the covers stand on one line.
                    Box(Modifier.clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
                        Text("1", Modifier.alpha(0f), style = Theme.display(26))
                        Text("${at + 1}", color = if (at == 0) Theme.colors.accent else Theme.colors.inkMuted, style = Theme.display(if (at == 0) 26 else 20))
                    }
                }
            }
        }
    }
    if (order.size > 3) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { order.drop(3).forEachIndexed { at, book -> SmallPrint("${at + 4}. ${book.title}") } }
}

/** A piece for each of them, lit for those who have [done] it. More than [most] can't be told apart, and the words beside it say the same. */
@Composable
internal fun Pieces(done: Int, all: Int, most: Int = 16, height: Dp = 8.dp, off: Color = Theme.colors.surfaceSunken) {
    if (all <= most) Row(Modifier.fillMaxWidth().clearAndSetSemantics { testTag = "pieces" }, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
        for (at in 0 until all) Box(Modifier.weight(1f).height(height).background(if (at < done) Theme.colors.success else off, CircleShape))
    }
}

@Composable
private fun VotedCount(voted: Int, everyone: Int, admin: Boolean) = Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
    Pieces(voted, everyone)
    Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(BookVote.votedLine(voted, everyone), style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        SmallPrint(BookVote.winnerWait(voted >= everyone, admin))
    }
}

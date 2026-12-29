package live.bookworms.app.discover

import android.os.SystemClock
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import live.bookworms.app.data.Backend
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow

/** Between books: the first [MOST] of Discover's quick picks that aren't in your library yet. */
class NextReadModel(backend: Backend, parts: SuggestionParts, clock: () -> Long = SystemClock::elapsedRealtime) : ViewModel() {
    val list = Suggestions(viewModelScope, parts, clock, taste = true) {
        val picks = backend.discover(quick = true).flatMap { it.items }.distinctBy { it.key }.filter { !it.onShelf && it.shelf == null }
        listOf(SuggestionRow("next", TITLE, items = picks.take(MOST)))
    }

    private companion object {
        const val MOST = 3
    }
}

private const val TITLE = "Find your next read"

/**
 * Three to read next, on Home (NextReadCard on the iPhone). One you want leaves, and none comes in
 * its place while your finger is there. Without any there's no card.
 */
@Composable
fun NextReadCard(model: NextReadModel, doors: SuggestionDoors, more: () -> Unit, ask: () -> Unit, modifier: Modifier = Modifier) {
    Shown(model.list)
    WithMoves(model.list, doors) { moves ->
        val picks = moves.now.rows.orEmpty().flatMap { it.items }.filter { it.key !in moves.now.standing }
        if (picks.isNotEmpty()) {
            GlassPanel(modifier.fillMaxWidth()) {
                BoxWithConstraints {
                    val beside = maxWidth >= 320.dp && !Theme.largeText
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Beside(Modifier.fillMaxWidth(), under = 4.dp) {
                            Text(TITLE, Modifier.semantics { heading() }, style = Theme.display(22))
                            CardAction("See more", Modifier.reaching(), more)
                        }
                        Column {
                            for (item in picks) {
                                key(item.key) { Pick(item, moves, beside) }
                                RowDivider()
                            }
                        }
                        SmallPill("Let friends pick", ask)
                    }
                }
            }
        }
    }
}

/** One of them: a tap opens it, and the pill puts it on Want to read, [beside] it or under it. */
@Composable
private fun Pick(item: Suggestion, moves: SuggestionMoves, beside: Boolean) {
    val book = item.candidate
    val busy = moves.busy(item)
    val large = Theme.largeText
    val words = @Composable { modifier: Modifier ->
        Row(
            modifier.clickable(enabled = !busy, onClickLabel = "Open book page") { moves.open(item) }.padding(vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.clearAndSetSemantics {}) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(46.dp), small = true) }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(book.title, maxLines = if (large) 4 else 2, overflow = TextOverflow.Ellipsis, style = Theme.display(16))
                if (item.reason.isNotEmpty()) Text(item.reason, color = Theme.colors.accent, maxLines = if (large) 4 else 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
                item.rating?.let { Text(it.summary, color = Theme.colors.inkMuted, maxLines = if (large) 3 else 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote) }
            }
        }
    }
    val want = @Composable { modifier: Modifier -> SmallPill("Want to read", { moves.want(item) }, modifier, says = "Want to read ${book.title}", enabled = !busy) }
    if (beside) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            words(Modifier.weight(1f))
            want(Modifier)
        }
    } else {
        Column {
            words(Modifier.fillMaxWidth())
            // Under the words, past the cover.
            want(Modifier.padding(start = if (large) 0.dp else 58.dp, bottom = 14.dp))
        }
    }
}

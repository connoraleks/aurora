package live.bookworms.app.search

import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.serialization.Serializable
import live.bookworms.app.auth.takesFocus
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Theme
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Words

/** What was picked among what was found. */
@Serializable
internal sealed interface Picked {
    @Serializable
    data class Book(val book: FoundBook) : Picked

    /** One issue, or one volume. A trade of yours may have it already. */
    @Serializable
    data class Issue(val issue: ComicIssue, val inTrade: String? = null) : Picked
}

/** The book picked, above where it goes. */
@Composable
internal fun PickedBook(picked: Picked) = when (picked) {
    is Picked.Book -> picked.book.run {
        PickedLine(title, authors, coverUrl, listOf(authors.joinToString(), listOfNotNull(publishedYear?.toString(), pageCount?.let { Words.counted(it, "page") }).joinToString(" · ")), knownLabel)
    }
    is Picked.Issue -> picked.issue.run { PickedLine(title, emptyList(), coverUrl, listOf(facts.joinToString(" · ")), picked.inTrade?.let { "In your $it" }) }
}

@Composable
private fun PickedLine(title: String, authors: List<String>, coverUrl: String?, facts: List<String>, known: String?) = Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
    Box(Modifier.clearAndSetSemantics {}) { BookCover(title, authors.firstOrNull(), coverUrl, Modifier.width(72.dp), small = true) }
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(title, Modifier.takesFocus().focusable().semantics { heading() }, style = Theme.display(22, most = 1.5f))
        for (line in facts) if (line.isNotEmpty()) Hint(line)
        if (known != null) Text(known, style = Theme.callout.copy(fontWeight = FontWeight.Medium))
    }
}

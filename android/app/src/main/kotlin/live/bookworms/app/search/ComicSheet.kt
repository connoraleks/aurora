package live.bookworms.app.search

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.serialization.json.Json
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Adding
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.Comics

/** One issue, or one volume, on its way into your library. A trade of yours may have it already. */
@Composable
fun ComicSheet(issue: ComicIssue, adding: Adding, notes: Notes, inTrade: String? = null, close: () -> Unit) {
    var status by rememberSaveable { mutableStateOf("reading") }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("comic ${issue.metronId}")
    LaunchedEffect(saving.answer) { (saving.answer as? Outcome.Failed)?.let { wrong = it.words } }
    AppSheet(
        Comics.kindLabel(issue.kind) ?: "Comic",
        close = {
            saving.left(notes::show)
            close()
        },
        done = saving.done(unsaved = false),
        action = SheetAction("Add", saving.busy) {
            wrong = null
            saving.run { adding.addIssue(issue, status) }
        },
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.clearAndSetSemantics {}) { BookCover(issue.title, null, issue.coverUrl, Modifier.width(72.dp), small = true) }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(issue.title, style = Theme.display(22, most = 1.5f))
                Hint(issue.facts.joinToString(" · "))
                if (inTrade != null) Text("In your $inTrade", style = Theme.callout.copy(fontWeight = FontWeight.Medium))
            }
        }
        FormPart(wrong = wrong) {
            Segments("Where it goes", listOf("reading", "want_to_read", "finished"), status, { if (it == "reading") "Reading" else if (it == "finished") "Finished" else "Want to read" }) { status = it }
        }
    }
}

/** An issue stays open while the phone turns. */
internal val IssueSaver = Saver<ComicIssue?, String>({ issue -> issue?.let { Json.encodeToString(it) } }, { Json.decodeFromString<ComicIssue>(it) })

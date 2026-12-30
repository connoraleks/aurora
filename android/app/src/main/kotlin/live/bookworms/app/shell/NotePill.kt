package live.bookworms.app.shell

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalAccessibilityManager
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.floating
import live.bookworms.app.library.Note
import live.bookworms.app.library.Notes

/** "Moved to Reading now · Undo", over the tabs for a while (UndoToast on the iPhone). */
@Composable
internal fun NotePill(notes: Notes, modifier: Modifier = Modifier) {
    val now by notes.now.collectAsStateWithLifecycle()
    val readers = LocalAccessibilityManager.current
    LaunchedEffect(notes) { notes.run { readers?.calculateRecommendedTimeoutMillis(it, containsText = true, containsControls = true) ?: it } }
    // What it said stays while it goes.
    val last = remember { arrayOf<Note?>(null) }
    val note = now?.also { last[0] = it } ?: last[0]
    AnimatedVisibility(now != null, modifier, enter = fadeIn() + slideInVertically { it / 2 }, exit = fadeOut() + slideOutVertically { it / 2 }) {
        if (note != null) Pill(note, notes::undo)
    }
}

@Composable
private fun Pill(note: Note, undo: () -> Unit) = OnCard {
    Row(Modifier.floating(RoundedCornerShape(26.dp)).heightIn(min = 48.dp).padding(horizontal = 18.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(
            note.text, Modifier.weight(1f, fill = false).padding(vertical = 12.dp).semantics { liveRegion = LiveRegionMode.Polite },
            textAlign = TextAlign.Center, style = Theme.callout.copy(fontWeight = FontWeight.Medium),
        )
        if (note.undo != null) {
            TextButton(note.button, undo, Modifier.padding(start = 14.dp).widthIn(min = 48.dp), color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        }
    }
}

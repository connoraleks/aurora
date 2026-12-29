package live.bookworms.app.home

import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.R
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme

/** Whether you hid "Getting started". It's kept on the phone for each person. */
class GettingStarted(private val copies: SavedCopies, private val userId: String) : ViewModel() {
    private val state = MutableStateFlow<Boolean?>(null)
    /** Null until it's known. */
    val hidden: StateFlow<Boolean?> = state.asStateFlow()

    init {
        viewModelScope.launch {
            val kept = known()
            state.compareAndSet(null, kept)
        }
    }

    suspend fun known(): Boolean = copies.read(userId, COPY, Boolean.serializer()) == true

    fun hide() {
        state.value = true
        viewModelScope.launch { copies.write(userId, COPY, Boolean.serializer(), true) }
    }

    private companion object {
        const val COPY = "getting-started-hidden"
    }
}

/** "Getting started" (GettingStartedCard on the iPhone): add your first book, or bring your library. Clubs and friends join it once Android has them. */
@Composable
internal fun FirstBook(add: () -> Unit, import: () -> Unit, hide: () -> Unit, modifier: Modifier = Modifier) = GlassPanel(modifier.fillMaxWidth()) {
    Column {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Getting started", Modifier.weight(1f).semantics { heading() }, style = Theme.display(22))
            // Its mark lines up with the card's edge.
            IconButton(hide, Modifier.offset(x = 14.dp).size(48.dp).semantics { contentDescription = "Hide getting started" }) { TextIcon(R.drawable.close, 20.dp, Theme.colors.inkMuted) }
        }
        val large = Theme.largeText
        val go = @Composable { SmallPill("Add", add, says = "Add a book you're reading") }
        Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = if (large) Alignment.Top else Alignment.CenterVertically) {
            Box(Modifier.size(22.dp * LocalDensity.current.fontScale.coerceIn(1f, 2f)).padding(1.dp).border(1.5.dp, Theme.colors.inkMuted, CircleShape))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("Add a book you're reading", style = Theme.body.copy(fontWeight = FontWeight.Medium))
                Text("Any format: paper, e-reader or audiobook.", color = Theme.colors.inkMuted, style = Theme.footnote)
                if (large) Box(Modifier.padding(top = 10.dp)) { go() }
            }
            if (!large) go()
        }
        Row(
            Modifier.padding(top = 8.dp).clickable(role = Role.Button, onClick = import).defaultMinSize(minHeight = 48.dp).padding(vertical = 6.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            TextIcon(R.drawable.download, 22.dp, Theme.colors.accent)
            Text("Or bring your library from Goodreads, StoryGraph, Hardcover or Audible", color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
        }
    }
}

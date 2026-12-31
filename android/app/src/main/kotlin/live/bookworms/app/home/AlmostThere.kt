package live.bookworms.app.home

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.TrophyBackend
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.StampFace
import live.bookworms.app.design.Theme
import live.bookworms.rules.Achievements
import live.bookworms.rules.StampTone
import live.bookworms.rules.Trophy
import live.bookworms.rules.Words

/**
 * The achievement you're closest to, once you're halfway (AlmostThereCard on the iPhone). It's kept
 * on the phone, so Home opens as it was.
 */
class AlmostThere(private val backend: TrophyBackend, private val copies: SavedCopies, private val userId: String) : ViewModel() {
    private val closest = MutableStateFlow<Trophy?>(null)
    val now: StateFlow<Trophy?> = closest.asStateFlow()

    /** One question at a time, so an older answer never comes in after a newer one. */
    private val turn = Mutex()

    private val reading = viewModelScope.launch { closest.value = copies.read(userId, COPY, Trophy.serializer()) }

    /** What can't be asked is asked once more, and then stays as it was. */
    suspend fun load() = turn.withLock {
        reading.join()
        val near = Achievements.nearest(ask() ?: ask() ?: return@withLock)
        closest.value = near
        if (near == null) copies.remove(userId, COPY) else copies.write(userId, COPY, Trophy.serializer(), near)
    }

    private suspend fun ask(): List<Trophy>? = try {
        backend.trophies(userId)
    } catch (_: BackendError) {
        null
    }

    private companion object {
        const val COPY = "almost-there"
    }
}

@Composable
internal fun AlmostThereCard(one: Trophy, open: (key: String) -> Unit, modifier: Modifier = Modifier) =
    GlassPanel(modifier.fillMaxWidth(), padding = 0.dp) { AlmostThereRow(one, Modifier.clickable(role = Role.Button) { open(one.key) }.padding(20.dp)) }

/** What it is, what it takes and how far you are. */
@Composable
internal fun AlmostThereRow(one: Trophy, modifier: Modifier = Modifier) {
    val next = one.next ?: return
    val stamp = @Composable { StampFace(one.key, StampTone.Locked, 40.dp) }
    val words = @Composable { room: Modifier ->
        Column(room, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                buildAnnotatedString {
                    withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) { append("Almost there: ") }
                    append(one.nextName)
                },
                style = Theme.callout,
            )
            Text("${next.goal} · ${Words.formatCount(next.value.toInt())} of ${Words.formatCount(next.target)}", color = Theme.colors.inkMuted, style = Theme.footnote)
            ProgressLine(next.fraction * 100, Modifier.padding(top = 2.dp), fill = SolidColor(Theme.colors.accent))
        }
    }
    if (Theme.largeText) Column(modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) { stamp(); words(Modifier) }
    else Row(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { stamp(); words(Modifier.weight(1f)) }
}

package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.TrophyBackend
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.Achievements
import live.bookworms.rules.Trophy
import live.bookworms.rules.Words

/** One reader's achievements, [userId]'s, on a page of their own. */
class TrophiesModel(private val backend: TrophyBackend, private val userId: String) : ViewModel() {
    /** [all] is null until they were asked, and none of them means they aren't shared with you. */
    data class State(val all: List<Trophy>? = null, val old: Old? = null)

    private val state = MutableStateFlow(State())
    val now: StateFlow<State> = state.asStateFlow()

    /** One question at a time, so an older answer never comes in after a newer one. */
    private val turn = Mutex()

    /** What was there stays when no answer comes. */
    suspend fun load() = turn.withLock {
        state.value = try {
            State(backend.trophies(userId))
        } catch (e: BackendError) {
            state.value.copy(old = if (e.isOffline) Old.Offline else Old.Failed)
        }
    }
}

/**
 * All of a [reader]'s achievements, or with none of yours (TrophiesView on the iPhone): the one that led here
 * stands big on top ([opensOn], its key), and of yours those still to earn are among them. [mine] is there for yours.
 */
@Composable
fun TrophiesPage(model: TrophiesModel, reader: NumbersReader?, opensOn: String?, mine: TrophyMoves?, back: () -> Unit) {
    val known by model.now.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }
    if (mine != null) LaunchedEffect(model, mine) { mine.trophies.changed.drop(1).collect { model.load() } }
    var open by rememberSaveable { mutableStateOf<String?>(null) }
    val all = known.all
    val whose = if (reader == null) "your" else "these"
    SubPage(back, if (reader == null) "Your trophies" else "${Words.possessive(reader.firstName)} trophies", again = { model.load() }) {
        if (all == null) {
            if (known.old == null) WhenSlow { Waiting("Loading $whose trophies") } else GlassPanel(Modifier.fillMaxWidth()) { NotLoaded(known.old, "$whose trophies") { model.load() } }
            return@SubPage
        }
        known.old?.let { OutOfDate(it, what = "trophies", whose = if (reader == null) "your" else "their") }
        val shown = Achievements.shown(all, reader == null)
        when {
            // Their library was closed to you since the page before this one was drawn.
            all.isEmpty() -> EmptyNote("These trophies aren't shared with you.")
            shown.isEmpty() -> EmptyNote("${reader?.firstName ?: "This reader"} hasn't earned any yet.")
            else -> {
                shown.find { it.key == opensOn }?.let { one -> GlassPanel(Modifier.fillMaxWidth()) { TrophyDetails(one, all, mine, 88.dp, named = true) } }
                GlassPanel(Modifier.fillMaxWidth()) {
                    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                        Text("${Words.formatCount(all.count { it.earned })} earned", color = Theme.colors.inkMuted, style = Theme.footnote)
                        TrophyList(shown, reader == null) { open = it.key }
                    }
                }
            }
        }
    }
    all?.find { it.key == open }?.let { TrophySheet(it, all, mine) { open = null } }
}

package live.bookworms.app.goals

import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.launch
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.reaching
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.ShelfState
import live.bookworms.app.shell.SubPage

/** Everything you're aiming for, in one place (GoalsView on the iPhone). The one page where your goals are set: Home, Stats and Search lead here. */
@Composable
fun GoalsPage(shelf: ShelfModel, goals: Goals, open: (bookId: String) -> Unit, back: () -> Unit) {
    val stats by shelf.stats.collectAsStateWithLifecycle()
    val books by shelf.books.collectAsStateWithLifecycle()
    val now by shelf.state.collectAsStateWithLifecycle()
    val lost by shelf.statsLost.collectAsStateWithLifecycle()
    // It may be the first page after Android closed the app.
    val life = LocalLifecycleOwner.current
    LaunchedEffect(shelf, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { shelf.load() } }
    val scope = rememberCoroutineScope()
    SubPage(back, "Goals", again = { shelf.refresh() }) {
        val known = stats?.takeIf { it.known }
        if (known == null) {
            if (lost != null) EmptyNote("Your goals couldn't load", "Check your connection and try again.") { PillButton("Try again", { scope.launch { shelf.askStats() } }) } else Waiting("Loading your goals")
            return@SubPage
        }
        lost?.let { OutOfDate(it, what = "goals") }
        YearGoalCard(known, goals)
        if (known.rings.isNotEmpty()) DailyGoalCard(known, goals)
        val library = books
        when {
            library != null -> {
                FinishByCard(known, library, goals, open)
                ShelfGoalsCard(known, library, goals, open)
            }
            now is ShelfState.Failed -> EmptyNote("Your books couldn't load", "Check your connection and try again.") { PillButton("Try again", { scope.launch { shelf.refresh() } }) }
            else -> Waiting("Loading your books")
        }
        PaceGoalCard(known, goals)
    }
}

/** The small button at the end of a card's title or a line: what it's [called], or "Change", which alone doesn't tell TalkBack [what]. */
@Composable
internal fun Change(called: String?, what: String, act: () -> Unit) =
    CardAction(called ?: "Change", Modifier.reaching().then(if (called == null) Modifier.semantics { contentDescription = what } else Modifier), act)

@Composable
internal fun Quiet(words: String, modifier: Modifier = Modifier) = Text(words, modifier, color = Theme.colors.inkMuted, style = Theme.footnote)

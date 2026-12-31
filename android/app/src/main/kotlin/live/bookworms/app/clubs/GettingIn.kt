package live.bookworms.app.clubs

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.lifecycle.viewmodel.compose.viewModel
import live.bookworms.app.design.Saving
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome

/** What a sheet that gets you into a club is saving, and the club it led to. */
internal class GettingIn : Saving() {
    private var club: String? = null

    fun into(work: suspend () -> Made) = run {
        when (val made = work()) {
            is Made.Club -> Outcome.Saved.also { club = made.id }
            is Made.Failed -> Outcome.Failed(made.words)
            Made.Busy -> Outcome.Busy
        }
    }

    /** The sheet is gone, after [close]. The club [open]s when it was waited for, and not over what you do by then. */
    fun left(notes: Notes, close: () -> Unit, open: (clubId: String) -> Unit) {
        val into = club.takeIf { answer == Outcome.Saved }
        club = null
        left(notes::show)
        close()
        into?.let(open)
    }
}

@Composable
internal fun rememberGettingIn(name: String): GettingIn = viewModel(key = name) { GettingIn() }.also { LaunchedEffect(it) { it.shown() } }

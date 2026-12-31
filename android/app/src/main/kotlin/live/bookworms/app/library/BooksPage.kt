package live.bookworms.app.library

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Choice
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.PickMark
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Theme
import live.bookworms.app.shell.LocalPageRoom

/**
 * A page of your books. It asks for them each time it comes up, and again when it's pulled down or
 * its [content] says so, and then for what else is on it [besides]. `trying` while it asks again.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun BooksPage(model: ShelfModel, besides: suspend () -> Unit = {}, content: @Composable BoxScope.(state: ShelfState, trying: Boolean, again: () -> Unit) -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    val page = LocalLifecycleOwner.current
    LaunchedEffect(model, page) { page.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }

    val scope = rememberCoroutineScope()
    var asked by remember { mutableStateOf(false) }
    fun again() {
        scope.launch {
            asked = true
            try {
                coroutineScope {
                    launch { besides() }
                    model.load(force = true)
                }
            } finally {
                asked = false
            }
        }
    }

    val pull = rememberPullToRefreshState()
    // The Try again button turns by itself.
    val turns = asked && state !is ShelfState.Failed
    PullToRefreshBox(
        turns, ::again, Modifier.fillMaxSize(), pull,
        indicator = {
            PullToRefreshDefaults.Indicator(
                pull, turns, Modifier.align(Alignment.TopCenter).padding(top = LocalPageRoom.current.calculateTopPadding()),
                containerColor = Theme.card.surfaceRaised, color = Theme.card.accent,
            )
        },
    ) { content(state, asked, ::again) }
}

/** The books on the page, or [what] else is on it and [whose], are from last time. */
@Composable
internal fun OutOfDate(old: Old, modifier: Modifier = Modifier, what: String = "library", whose: String = "your") {
    val why = if (old == Old.Offline) "You're not connected." else "Couldn't load $whose $what."
    Text("These may be out of date. $why", modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.callout)
}

/** Your books couldn't be loaded, and there are none from last time. */
@Composable
internal fun NoBooks(offline: Boolean, trying: Boolean, modifier: Modifier = Modifier, again: () -> Unit) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(20.dp)) {
        Text(
            if (offline) "You're not connected. Connect to see your books." else "Couldn't load your library.",
            Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted,
        )
        PillButton("Try again", again, Modifier.widthIn(min = 160.dp), working = trying)
    }
}

/** What this phone knows shows at once, so a place for it only comes when that takes a while. */
@Composable
internal fun WhenSlow(content: @Composable () -> Unit) {
    var slow by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        delay(300)
        slow = true
    }
    if (slow) content()
}

/** What TalkBack calls a book. */
internal val ShelfRow.named: String get() = book.authors.firstOrNull()?.let { "${book.title} by $it" } ?: book.title

/** How much shows of a book that isn't picked, while others are. */
internal const val NotPicked = 0.6f

/** A cover to tap, or to hold for its menu. What's [under] it belongs to it, so a tap there opens the book too. TalkBack [says] it all at once. While several are being picked it's [picked] or not. */
@Composable
internal fun CoverButton(row: ShelfRow, says: String, open: () -> Unit, modifier: Modifier = Modifier, picked: Boolean? = null, place: Choice? = null, onShelf: Boolean = false, under: @Composable () -> Unit) = Held(row.takeIf { picked == null }, modifier, place) { hold ->
    val mark = picked?.let(::ToggleableState)
    CoverTap(says, open, if (picked == false) Modifier.alpha(NotPicked) else Modifier, hold = hold, picked = mark) {
        Box {
            BookCover(row.book.title, row.book.authors.firstOrNull(), row.coverUrl, lit = onShelf)
            if (mark != null) PickMark(mark, Modifier.align(Alignment.TopEnd).padding(6.dp))
        }
        under()
    }
}

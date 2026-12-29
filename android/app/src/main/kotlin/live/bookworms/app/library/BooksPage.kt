package live.bookworms.app.library

import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CoverShape
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Theme
import live.bookworms.app.shell.LocalPageRoom

/** Until books can be added here. */
internal const val ELSEWHERE = "Books you add on the website or iPhone app show up here."

/**
 * A page of your books. It asks for them each time it comes up, and again when it's pulled down or
 * its [content] says so. `trying` while it asks again.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun BooksPage(model: ShelfModel, content: @Composable BoxScope.(state: ShelfState, trying: Boolean, again: () -> Unit) -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    val page = LocalLifecycleOwner.current
    LaunchedEffect(model, page) { page.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }

    val scope = rememberCoroutineScope()
    var asked by remember { mutableStateOf(false) }
    fun again() {
        scope.launch {
            asked = true
            try {
                model.load(force = true)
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

/** The books on the page are from last time. */
@Composable
internal fun OutOfDate(old: Old, modifier: Modifier = Modifier) {
    val why = if (old == Old.Offline) "You're not connected." else "Couldn't load your library."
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

/** A cover to tap. What's [under] it belongs to it, so a tap there opens the book too. TalkBack [says] it all at once. */
@Composable
internal fun CoverButton(row: ShelfRow, says: String, open: () -> Unit, modifier: Modifier = Modifier, under: @Composable () -> Unit) {
    val touches = remember { MutableInteractionSource() }
    val pressed by touches.collectIsPressedAsState()
    val focused by touches.collectIsFocusedAsState()
    Column(
        modifier.alpha(if (pressed) 0.7f else 1f).clickable(touches, null, onClick = open)
            .clearAndSetSemantics {
                contentDescription = says
                role = Role.Button
                onClick { open(); true }
            },
    ) {
        BookCover(row.book.title, row.book.authors.firstOrNull(), row.coverUrl, if (focused) Modifier.border(3.dp, Theme.colors.focus, CoverShape) else Modifier)
        under()
    }
}

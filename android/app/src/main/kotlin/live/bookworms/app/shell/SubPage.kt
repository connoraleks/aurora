package live.bookworms.app.shell

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.design.GlowArt
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.page
import live.bookworms.app.library.coverColumns
import live.bookworms.app.library.coverGap
import live.bookworms.app.library.line

/** How a page of its own is held up: its [page], pulled down to ask [again], and the buttons that stay while it moves. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Frame(back: (() -> Unit)?, again: (suspend () -> Unit)?, end: (@Composable () -> Unit)?, glow: GlowArt? = null, bare: Boolean = back == null, page: @Composable () -> Unit) {
    val room = LocalPageRoom.current
    val direction = LocalLayoutDirection.current
    val top = room.calculateTopPadding()
    val scope = rememberCoroutineScope()
    var asked by remember { mutableStateOf(false) }
    val frame = remember { PageFrame() }
    // A tab's own first page lies on what's drawn there already.
    Box((if (bare) Modifier.fillMaxSize() else Modifier.page(glow)).onPlaced { frame.at = it }) {
        val page = @Composable { CompositionLocalProvider(LocalPageFrame provides frame, content = page) }
        if (again == null) {
            page()
        } else {
            val pull = rememberPullToRefreshState()
            PullToRefreshBox(
                asked,
                {
                    scope.launch {
                        asked = true
                        try {
                            again()
                        } finally {
                            asked = false
                        }
                    }
                },
                Modifier.fillMaxSize(), pull,
                indicator = {
                    PullToRefreshDefaults.Indicator(pull, asked, Modifier.align(Alignment.TopCenter).padding(top = top), containerColor = Theme.card.surfaceRaised, color = Theme.card.accent)
                },
            ) { page() }
        }
        if (back != null) RoundButton(R.drawable.back, "Back", back, Modifier.align(Alignment.TopStart).padding(start = room.calculateStartPadding(direction), top = top + 4.dp))
        if (end != null) Box(Modifier.align(Alignment.TopEnd).padding(end = room.calculateEndPadding(direction), top = top + 4.dp)) { end() }
    }
}

/** The title moves with the page, and the buttons beside it stay. */
@Composable
private fun PageName(title: String?) = Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 60.dp), contentAlignment = Alignment.Center) {
    if (title != null) Text(title, Modifier.semantics { heading() }, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.display(18, most = 1.3f))
}

/**
 * A page that lies on a tab's first one: a round way back, its [title] between that and what stands
 * at the [end], and its [content] in a column down the middle. With [again] it can be pulled down,
 * and one about a book is lit by its cover ([glow]).
 */
@Composable
internal fun SubPage(
    back: () -> Unit, title: String? = null, width: Dp = 640.dp, scroll: ScrollState = rememberScrollState(),
    again: (suspend () -> Unit)? = null, end: (@Composable () -> Unit)? = null, glow: GlowArt? = null, content: @Composable ColumnScope.() -> Unit,
) = Frame(back, again, end, glow) {
    val room = LocalPageRoom.current
    val direction = LocalLayoutDirection.current
    Box(Modifier.fillMaxSize().imePadding().verticalScroll(scroll), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.padding(start = room.calculateStartPadding(direction), end = room.calculateEndPadding(direction), top = room.calculateTopPadding() + 4.dp, bottom = room.calculateBottomPadding() + 40.dp).widthIn(max = width).fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            PageName(title)
            content()
        }
    }
}

/**
 * The same for a long page, whose parts come as they're scrolled to. They're told how wide it is.
 * Without a way [back] it's a tab's own first page, and brings its title itself.
 */
@Composable
internal fun LongPage(
    back: (() -> Unit)?, title: String? = null, width: Dp = 900.dp, list: LazyListState = rememberLazyListState(), gap: Dp = 24.dp,
    again: (suspend () -> Unit)? = null, end: (@Composable () -> Unit)? = null, glow: GlowArt? = null, content: LazyListScope.(width: Dp) -> Unit,
) = Frame(back, again, end, glow) {
    Middle(width, if (back == null) 20.dp else 4.dp) { across, around ->
        LazyColumn(Modifier.fillMaxSize(), list, around, verticalArrangement = Arrangement.spacedBy(gap)) {
            if (back != null) item("title") { PageName(title) }
            content(across)
        }
    }
}

/** And for a long page of covers, with a [frame] around them. They're told how wide it is too. A [bare] one lies on what's drawn behind it already. */
@Composable
internal fun GridPage(
    back: (() -> Unit)?, title: String?, width: Dp = 900.dp, again: (suspend () -> Unit)? = null, end: (@Composable () -> Unit)? = null, bare: Boolean = false,
    frame: @Composable (LazyGridState, width: Dp, @Composable () -> Unit) -> Unit = { _, _, page -> page() }, content: LazyGridScope.(width: Dp) -> Unit,
) = Frame(back, again, end, bare = bare) {
    val grid = rememberLazyGridState()
    Middle(width, 4.dp) { across, around ->
        frame(grid, across) {
            LazyVerticalGrid(GridCells.Fixed(coverColumns(across)), Modifier.fillMaxSize().imePadding(), grid, contentPadding = around, horizontalArrangement = Arrangement.spacedBy(coverGap(across))) {
                line("title") { PageName(title) }
                content(across)
            }
        }
    }
}

/** Hears how far up from the foot of the screen a page's own foot reaches, for what floats over both. */
internal val LocalPageFoot = staticCompositionLocalOf<(Dp) -> Unit> { {} }

/**
 * A page that's read from its end, such as a chat: its [title] stays between the two buttons, with what goes [under] it, and its
 * [foot] over the end of what's on it, above the keyboard. The [content] passes behind both, and is told
 * what room there is between them, in a column down the middle.
 */
@Composable
internal fun FootedPage(back: () -> Unit, width: Dp = 720.dp, end: (@Composable () -> Unit)? = null, glow: GlowArt? = null, title: @Composable () -> Unit, under: (@Composable () -> Unit)? = null, foot: (@Composable () -> Unit)? = null, content: @Composable (around: PaddingValues) -> Unit) = Frame(back, null, end, glow) {
    val room = LocalPageRoom.current
    val low = PaddingValues(bottom = room.calculateBottomPadding())
    val density = LocalDensity.current
    val footed = LocalPageFoot.current
    var above by remember { mutableIntStateOf(0) }
    var below by remember { mutableIntStateOf(0) }
    Box(Modifier.fillMaxSize().padding(low).consumeWindowInsets(low).imePadding()) {
        Middle(width, 0.dp) { _, around ->
            val direction = LocalLayoutDirection.current
            content(with(density) { PaddingValues(around.calculateStartPadding(direction), above.toDp() + 12.dp, around.calculateEndPadding(direction), below.toDp() + 12.dp) })
            Column(Modifier.fillMaxWidth().onSizeChanged { above = it.height }.padding(top = room.calculateTopPadding() + 4.dp)) {
                Box(Modifier.fillMaxWidth().padding(start = room.calculateStartPadding(direction) + 56.dp, end = room.calculateEndPadding(direction) + 56.dp), contentAlignment = Alignment.TopCenter) { title() }
                if (under != null) Box(Modifier.padding(start = around.calculateStartPadding(direction), end = around.calculateEndPadding(direction))) { under() }
            }
            if (foot != null) Box(
                Modifier.align(Alignment.BottomCenter).padding(start = around.calculateStartPadding(direction) - 8.dp, end = around.calculateEndPadding(direction) - 8.dp)
                    .onSizeChanged { below = it.height }.onGloballyPositioned { footed(with(density) { (it.findRootCoordinates().size.height - it.positionInRoot().y).toDp() }) },
                contentAlignment = Alignment.BottomCenter,
            ) { foot() }
        }
    }
}

/** A column down the middle, no wider than [width]: how wide it is, and what room there is around it. */
@Composable
private fun Middle(width: Dp, top: Dp, content: @Composable BoxScope.(across: Dp, around: PaddingValues) -> Unit) {
    val room = LocalPageRoom.current
    val direction = LocalLayoutDirection.current
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val start = room.calculateStartPadding(direction)
        val end = room.calculateEndPadding(direction)
        val across = minOf(maxWidth - start - end, width)
        val side = (maxWidth - start - end - across) / 2
        content(across, PaddingValues(start = start + side, end = end + side, top = room.calculateTopPadding() + top, bottom = room.calculateBottomPadding() + 40.dp))
    }
}

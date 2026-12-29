package live.bookworms.app.library

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CoverShape
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Theme
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.PageTitle
import live.bookworms.rules.Bookcase
import live.bookworms.rules.Percent
import live.bookworms.rules.SecondLine
import live.bookworms.rules.Words

/**
 * Your books, a shelf for each status. Only for looking, so far. [toTop] goes up with each tap on
 * the open tab, which brings the page back to its top.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LibraryScreen(model: ShelfModel, toTop: Int = 0) {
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

    val grid = rememberLazyGridState()
    val seen = remember { toTop }
    LaunchedEffect(toTop) { if (toTop != seen) grid.animateScrollToItem(0) }

    val room = LocalPageRoom.current
    val pull = rememberPullToRefreshState()
    PullToRefreshBox(
        isRefreshing = asked && state !is ShelfState.Failed, onRefresh = ::again, Modifier.fillMaxSize(), state = pull,
        indicator = {
            PullToRefreshDefaults.Indicator(
                pull, asked && state !is ShelfState.Failed, Modifier.align(Alignment.TopCenter).padding(top = room.calculateTopPadding()),
                containerColor = Theme.card.surfaceRaised, color = Theme.card.accent,
            )
        },
    ) {
        BoxWithConstraints {
            val direction = LocalLayoutDirection.current
            val start = room.calculateStartPadding(direction)
            val end = room.calculateEndPadding(direction)
            val width = maxWidth - start - end
            LazyVerticalGrid(
                GridCells.Fixed(columns(width)), Modifier.fillMaxSize(), grid,
                contentPadding = PaddingValues(start, room.calculateTopPadding() + 20.dp, end, room.calculateBottomPadding() + 24.dp),
                horizontalArrangement = Arrangement.spacedBy(if (width < Wide) 14.dp else 16.dp),
            ) {
                line("title") { PageTitle("Library") }
                when (val now = state) {
                    ShelfState.Loading -> waiting()
                    is ShelfState.Books -> books(now)
                    ShelfState.Empty -> line("empty") {
                        Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text("Your library is empty.")
                            Text("Books you add on the website or iPhone app show up here.", color = Theme.colors.inkMuted)
                        }
                    }
                    is ShelfState.Failed -> line("failed") { Failure(now.offline, asked, ::again) }
                }
            }
        }
    }
}

/** From here a row takes four. */
private val Wide = 440.dp

/** Three on a phone. On a wide screen four, and more once a cover would grow past its own size. */
private fun columns(width: Dp): Int = if (width < Wide) 3 else maxOf(4, (width / 150.dp).toInt())

/** Something as wide as the page. */
private fun LazyGridScope.line(key: String, content: @Composable () -> Unit) = item(key, { GridItemSpan(maxLineSpan) }, key) { content() }

private fun LazyGridScope.books(now: ShelfState.Books) {
    line("count") {
        Text(Words.counted(now.count, "book") + if (now.read > 0) ", ${Words.formatCount(now.read)} read" else "", Modifier.padding(top = 4.dp, bottom = 10.dp), color = Theme.colors.inkMuted)
    }
    now.old?.let { old ->
        line("old") {
            val why = if (old == Old.Offline) "You're not connected." else "Couldn't load your library."
            Text("These may be out of date. $why", Modifier.padding(bottom = 10.dp).semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.callout)
        }
    }
    for (shelf in now.shelves) {
        item("shelf ${shelf.key}", { GridItemSpan(maxLineSpan) }, "shelf") { ShelfName(shelf) }
        items(shelf.books, { it.id }, contentType = { "book" }) { Standing(it) }
    }
}

@Composable
private fun ShelfName(shelf: Shelf) {
    Row(Modifier.fillMaxWidth().padding(top = 10.dp, bottom = 12.dp).semantics(mergeDescendants = true) { heading() }, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(shelf.title, Modifier.weight(1f).alignByBaseline(), style = Theme.display(22))
        Text(Words.counted(shelf.books.size, "book"), Modifier.alignByBaseline(), color = Theme.colors.inkMuted, style = Theme.callout)
    }
}

/** A book on its shelf: its cover, and under it how far you are or your stars. */
@Composable
private fun Standing(row: ShelfRow) {
    val author = row.book.authors.firstOrNull()
    val second = Bookcase.secondLine(row.status, row.percent, row.rating, author)
    val says = listOfNotNull(
        if (author == null) row.book.title else "${row.book.title} by $author",
        when (second) {
            is SecondLine.Progress -> Percent.text(second.percent)
            is SecondLine.Stars -> Words.formatStars(second.rating)
            is SecondLine.Text -> null // The author, who is on the cover.
        },
    ).joinToString()
    Column(Modifier.clearAndSetSemantics { contentDescription = says }) {
        BookCover(row.book.title, author, row.coverUrl)
        Box(Modifier.fillMaxWidth().height(36.dp).padding(top = 9.dp)) {
            when (second) {
                is SecondLine.Progress -> ProgressLine(second.percent)
                is SecondLine.Stars -> Stars(second.rating)
                is SecondLine.Text -> {}
            }
        }
    }
}

/** How far you are, as a line that fills. */
@Composable
private fun ProgressLine(percent: Double) {
    Box(Modifier.fillMaxWidth().height(4.dp).clip(CircleShape).background(Theme.colors.surfaceSunken)) {
        Box(Modifier.fillMaxWidth(Percent.whole(percent) / 100f).height(4.dp).background(Brush.horizontalGradient(Theme.colors.aurora), CircleShape))
    }
}

/** Your rating, 1 to 10 halves, on five stars. */
@Composable
private fun Stars(rating: Int) {
    // Each drawing has a little room around it, so the row starts where the cover does.
    Row(Modifier.offset(x = (-2).dp)) {
        for (star in 1..5) {
            val drawing = when {
                rating >= star * 2 -> R.drawable.star_filled
                rating == star * 2 - 1 -> R.drawable.star_half
                else -> R.drawable.star
            }
            Icon(painterResource(drawing), null, Modifier.weight(1f, fill = false).size(16.dp), tint = Theme.colors.accent)
        }
    }
}

@Composable
private fun Failure(offline: Boolean, trying: Boolean, again: () -> Unit) {
    Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(20.dp)) {
        Text(
            if (offline) "You're not connected. Connect to see your books." else "Couldn't load your library.",
            Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted,
        )
        PillButton("Try again", again, Modifier.widthIn(min = 160.dp), working = trying)
    }
}

/** Where books will stand. What this phone knows shows at once, so these only come when that takes a while. */
private fun LazyGridScope.waiting() {
    line("waiting") {
        var slow by remember { mutableStateOf(false) }
        LaunchedEffect(Unit) {
            delay(300)
            slow = true
        }
        if (slow) {
            Row(
                Modifier.padding(top = 60.dp).clearAndSetSemantics { contentDescription = "Loading your library" },
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                repeat(3) { Box(Modifier.weight(1f).aspectRatio(2f / 3).background(Theme.card.surface, CoverShape)) }
            }
        }
    }
}

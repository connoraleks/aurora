package live.bookworms.app.timer

import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.RunningTimer
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.Question
import live.bookworms.app.design.Theme
import live.bookworms.app.design.floating
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.log.LogSheet
import live.bookworms.app.log.Timed
import live.bookworms.rules.Days
import live.bookworms.rules.ReadingTimer

/**
 * The reading timer over the tabs while there is one (ReadingTimerBar on the iPhone): the clock,
 * the book, Pause or Resume, and Stop and log. [stop] gets the copy and its minutes.
 */
@Composable
fun TimerBar(model: TimerModel, stop: (shelfId: String, minutes: Int?) -> Unit, modifier: Modifier = Modifier) {
    val now by model.now.collectAsStateWithLifecycle()
    // What it said stays while it goes.
    val last = remember { arrayOf<RunningTimer?>(null) }
    val timer = now?.also { last[0] = it } ?: last[0]
    AnimatedVisibility(now != null, modifier, enter = fadeIn() + slideInVertically { it / 2 }, exit = fadeOut() + slideOutVertically { it / 2 }) {
        if (timer != null) Bar(model, timer, stop)
    }
}

@Composable
private fun Bar(model: TimerModel, timer: RunningTimer, stop: (String, Int?) -> Unit) = OnCard {
    var asking by rememberSaveable { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    // On a phone, large words need the line to themselves.
    val stacked = Theme.largeText && LocalWindowInfo.current.containerDpSize.width < 600.dp
    val state = @Composable { modifier: Modifier ->
        // The seconds would be told one by one, so TalkBack gets what they're for.
        Row(modifier.clearAndSetSemantics { contentDescription = "Reading timer ${if (timer.isPaused) "paused" else "running"}, ${timer.title}" }, horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            if (!stacked) {
                Box(Modifier.size(40.dp).background(Theme.colors.accent.copy(alpha = 0.16f), CircleShape), contentAlignment = Alignment.Center) {
                    Icon(painterResource(R.drawable.timer), null, Modifier.size(22.dp), tint = Theme.colors.accent)
                }
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Clock(model, timer, Modifier.alignByBaseline())
                    if (timer.isPaused) Text(ReadingTimer.Words.PAUSED, Modifier.alignByBaseline(), color = Theme.colors.inkMuted, maxLines = 1, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
                }
                Text(timer.title, color = Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
            }
        }
    }
    val buttons = @Composable {
        if (timer.isPaused) Button(R.drawable.play, ReadingTimer.Words.RESUME) { scope.launch { model.resume() } }
        else Button(R.drawable.pause, ReadingTimer.Words.PAUSE) { scope.launch { model.pause() } }
        Button(R.drawable.stop, ReadingTimer.Words.STOP) {
            stop(timer.shelfId, model.minutes(timer.shelfId))
            scope.launch { model.pause() }
        }
        Button(R.drawable.remove, "${ReadingTimer.Words.DISCARD} timer", 22.dp, Theme.colors.inkMuted) { asking = true }
    }
    Box(Modifier.widthIn(max = 480.dp).fillMaxWidth().floating(RoundedCornerShape(18.dp)).padding(PaddingValues(start = 10.dp, end = 4.dp, top = 6.dp, bottom = 6.dp))) {
        if (stacked) {
            Column {
                state(Modifier.padding(start = 8.dp, end = 8.dp, top = 6.dp))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) { buttons() }
            }
        } else {
            Row(verticalAlignment = Alignment.CenterVertically) {
                state(Modifier.weight(1f))
                buttons()
            }
        }
    }
    if (asking) Question("Discard this timer?", ReadingTimer.Words.DISCARD, { scope.launch { model.discard() } }, message = "The time you read isn't saved.") { asking = false }
}

/** Counts up by itself, a second at a time, while somebody can see it. */
@Composable
private fun Clock(model: TimerModel, timer: RunningTimer, modifier: Modifier) {
    val life = LocalLifecycleOwner.current
    var seconds by remember(timer) { mutableIntStateOf(timer.elapsed(model.time())) }
    LaunchedEffect(timer, life) {
        if (timer.isPaused) return@LaunchedEffect
        val since = Days.instant(timer.startedAt).toEpochMilli()
        life.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                seconds = timer.elapsed(model.time())
                delay(1_000 - Math.floorMod(model.time().toEpochMilli() - since, 1_000L))
            }
        }
    }
    // Digits as wide as each other, so the clock doesn't tremble.
    Text(ReadingTimer.clock(seconds), modifier, maxLines = 1, style = Theme.body.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"))
}

@Composable
private fun Button(@DrawableRes icon: Int, name: String, size: Dp = 24.dp, color: Color = Theme.colors.ink, run: () -> Unit) =
    IconButton(run, Modifier.size(48.dp).semantics { contentDescription = name }) { Icon(painterResource(icon), null, Modifier.size(size), tint = color) }

/** The log sheet of a timer that was stopped. Closing it leaves the timer paused, saving ends it. */
@Composable
fun StoppedLog(shelfId: String, minutes: Int?, shelf: ShelfModel, actions: BookActions, chapters: suspend (bookId: String) -> ChapterLists, close: () -> Unit) {
    val books by shelf.books.collectAsStateWithLifecycle()
    val copy = books?.find { it.id == shelfId }
    if (copy != null) return LogSheet(copy, { chapters(copy.bookId) }, actions, close, Timed(minutes))

    // It may have started on the website, for a book this phone doesn't know yet.
    var wrong by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(shelfId) { wrong = if (shelf.refresh()) "This book isn't in your library." else BookActions.OFFLINE }
    AppSheet("Log progress", close) {
        Column(Modifier.fillMaxWidth().padding(vertical = 40.dp), verticalArrangement = Arrangement.spacedBy(12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            if (wrong == null) CircularProgressIndicator(Modifier.size(32.dp).semantics { contentDescription = "Loading" }, color = Theme.colors.inkMuted)
            Text(wrong ?: "Finding the book…", color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.callout)
        }
    }
}

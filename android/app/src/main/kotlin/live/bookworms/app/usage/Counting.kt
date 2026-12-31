package live.bookworms.app.usage

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.lifecycle.compose.LifecycleResumeEffect
import kotlinx.coroutines.delay
import live.bookworms.rules.Screen
import live.bookworms.rules.SearchKind
import live.bookworms.rules.Signal

/** The page that's on, each time it comes on. Null for one without a name: what happens there counts for the page before. */
@Composable
fun CountScreen(screen: Screen?) {
    val counts = LocalCounts.current
    LifecycleResumeEffect(counts, screen) {
        if (screen != null) counts.on(screen)
        onPauseOrDispose { }
    }
}

/** A sheet with a name of its own. When it closes, the page under it is on again. One with the name of the page under it is still that page. */
@Composable
fun CountSheet(screen: Screen) {
    val counts = LocalCounts.current
    LifecycleResumeEffect(counts, screen) {
        val under = counts.screen
        if (under != screen) counts.on(screen)
        onPauseOrDispose { if (under != screen) counts.on(under) }
    }
}

/** A search that finds nothing, once each time the page is open. It has to stay [empty] for two seconds, so half-typed words don't count. */
@Composable
fun CountEmpty(kind: SearchKind, empty: Boolean) {
    val counts = LocalCounts.current
    var told by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(empty) {
        if (!empty || told) return@LaunchedEffect
        delay(2_000)
        told = true
        counts.count(Signal.searchNoResults(kind))
    }
}

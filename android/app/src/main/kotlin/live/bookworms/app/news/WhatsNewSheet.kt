package live.bookworms.app.news

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.delay
import live.bookworms.app.R
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Overline
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.usage.CountSheet
import live.bookworms.rules.News
import live.bookworms.rules.NewsItem
import live.bookworms.rules.NewsUpdate
import live.bookworms.rules.Screen

/** Tells what's new once the page had a quiet second: nothing open over it, and nobody typing. Unless it [may], it waits. */
@Composable
internal fun NewsTeller(model: NewsModel, may: Boolean, door: (to: String) -> (() -> Unit)?) {
    val waiting by model.waiting.collectAsStateWithLifecycle()
    val telling by model.telling.collectAsStateWithLifecycle()
    if (may && waiting != null) {
        val quiet = LocalWindowInfo.current.isWindowFocused && WindowInsets.ime.getBottom(LocalDensity.current) == 0
        LaunchedEffect(quiet) {
            if (!quiet) return@LaunchedEffect
            delay(1_000)
            model.tell()
        }
    }
    telling?.let { WhatsNewSheet(it, door, model::close) }
}

/**
 * What's new since the last time, once after an update. The first few are listed and "Show N more"
 * has the rest. [door] is the way to where an item's button leads, if Android has that.
 */
@Composable
internal fun WhatsNewSheet(update: NewsUpdate, door: (to: String) -> (() -> Unit)?, close: () -> Unit) {
    CountSheet(Screen.WhatsNew)
    var all by rememberSaveable { mutableStateOf(false) }
    var leaves by rememberSaveable { mutableStateOf<String?>(null) }
    var done by rememberSaveable { mutableStateOf(false) }
    val first = News.first(update.items.size)
    AppSheet(
        "What's new",
        close = {
            close()
            // Only once the sheet is gone, so what's there can open one of its own.
            leaves?.let(door)?.invoke()
        },
        done = done, way = "Close", foot = { PillButton("Continue", { done = true }, Modifier.fillMaxWidth()) },
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Overline("Updated ${update.label}")
            Hint("A few things worth trying in this update.")
            NewsItems(if (all) update.items else update.items.take(first), { to -> door(to)?.let { { leaves = to; done = true } } }, Modifier.padding(top = 4.dp))
            if (!all && first < update.items.size) {
                TextButton("Show ${update.items.size - first} more", { all = true }, Modifier.align(Alignment.CenterHorizontally), color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            }
        }
    }
}

/** Each thing that's new: what it is, how to use it, and a button that goes there. */
@Composable
internal fun NewsItems(items: List<NewsItem>, door: (to: String) -> (() -> Unit)?, modifier: Modifier = Modifier) = Column(modifier) {
    items.forEachIndexed { i, item ->
        if (i > 0) RowDivider()
        val action = item.action
        val go = action?.let { door(it.to) }
        // The button's own room is enough under it.
        Row(Modifier.fillMaxWidth().padding(top = 14.dp, bottom = if (go == null) 14.dp else 2.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            if (!Theme.largeText) Picture(item)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                if (Theme.largeText) Picture(item, Modifier.padding(bottom = 8.dp))
                Text(item.title, color = Theme.colors.ink, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
                Hint(item.how)
                if (action != null && go != null) TextButton("${action.label} ›", go, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            }
        }
    }
}

@Composable
private fun Picture(item: NewsItem, modifier: Modifier = Modifier) = Box(
    modifier.size(40.dp * LocalDensity.current.fontScale.coerceIn(1f, 2f)).clip(RoundedCornerShape(12.dp)).background(Theme.colors.accentSoft), contentAlignment = Alignment.Center,
) { TextIcon(item.picture, 22.dp, Theme.colors.accent) }

/** The website's names for them (WHATS_NEW_ICONS). One this version doesn't know is a star. */
private val NewsItem.picture: Int
    get() = when (icon) {
        "sparkles" -> R.drawable.sparkles
        "download" -> R.drawable.download
        "check" -> R.drawable.check_circle
        "people" -> R.drawable.tab_social
        "list" -> R.drawable.list
        "bolt" -> R.drawable.bolt
        "book" -> R.drawable.book
        "chart" -> R.drawable.chart
        "search" -> R.drawable.tab_search
        else -> R.drawable.star
    }

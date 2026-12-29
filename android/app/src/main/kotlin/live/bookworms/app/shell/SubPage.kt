package live.bookworms.app.shell

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.page

/**
 * A page that lies on a tab's first one: a round way back, its [title] between that and what stands
 * at the [end], and its [content] in a column down the middle. With [again] it can be pulled down.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SubPage(
    back: () -> Unit, title: String? = null, width: Dp = 640.dp, scroll: ScrollState = rememberScrollState(),
    again: (suspend () -> Unit)? = null, end: (@Composable () -> Unit)? = null, content: @Composable ColumnScope.() -> Unit,
) {
    val room = LocalPageRoom.current
    val direction = LocalLayoutDirection.current
    val left = room.calculateStartPadding(direction)
    val right = room.calculateEndPadding(direction)
    val top = room.calculateTopPadding()
    val scope = rememberCoroutineScope()
    var asked by remember { mutableStateOf(false) }
    val page = @Composable {
        Box(Modifier.fillMaxSize().verticalScroll(scroll), contentAlignment = Alignment.TopCenter) {
            Column(
                Modifier.padding(start = left, end = right, top = top + 4.dp, bottom = room.calculateBottomPadding() + 40.dp).widthIn(max = width).fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                // The title moves with the page, and the buttons stay.
                Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 60.dp), contentAlignment = Alignment.Center) {
                    if (title != null) Text(title, Modifier.semantics { heading() }, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.display(18, most = 1.3f))
                }
                content()
            }
        }
    }
    Box(Modifier.page()) {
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
        RoundButton(R.drawable.back, "Back", back, Modifier.align(Alignment.TopStart).padding(start = left, top = top + 4.dp))
        if (end != null) Box(Modifier.align(Alignment.TopEnd).padding(end = right, top = top + 4.dp)) { end() }
    }
}

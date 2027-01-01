package live.bookworms.app.design

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

/** [words] that only TalkBack says, each time they're others: what just happened on a page that shows it. */
@Composable
fun Say(words: String?) = Box(Modifier.size(1.dp).semantics {
    liveRegion = LiveRegionMode.Polite
    if (words != null) contentDescription = words
})

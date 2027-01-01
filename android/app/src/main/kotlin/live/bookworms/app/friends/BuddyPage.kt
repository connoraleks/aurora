package live.bookworms.app.friends

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.shell.PageTitle
import live.bookworms.app.shell.PageTitle
import live.bookworms.app.shell.SubPage

/** A book you read together with friends. */
@Composable
fun BuddyPage(id: String, buddies: BuddyStore, back: () -> Unit) {
    val opened by buddies.opened.collectAsStateWithLifecycle()
    LaunchedEffect(id) { buddies.open(id) }
    SubPage(back, width = 720.dp) {
        opened[id]?.read?.let { PageTitle(it.book.title) }
    }
}

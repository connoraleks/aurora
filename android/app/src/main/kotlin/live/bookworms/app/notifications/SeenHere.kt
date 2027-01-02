package live.bookworms.app.notifications

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import live.bookworms.rules.Seen

/** What's new about [where] is on the screen, so it's read each time that comes up. Not before it's [known], which it isn't while it can't be asked. */
@Composable
internal fun SeenHere(store: NotificationStore, where: Seen, known: Boolean) {
    val life = LocalLifecycleOwner.current
    LaunchedEffect(store, where, known, life) {
        if (known) life.repeatOnLifecycle(Lifecycle.State.RESUMED) { store.seen(where) }
    }
}

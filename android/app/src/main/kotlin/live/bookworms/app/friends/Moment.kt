package live.bookworms.app.friends

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import java.time.Instant
import kotlinx.coroutines.delay

/** What time it is, twice a minute while somebody looks, so "18 min" goes on. */
@Composable
internal fun moment(now: () -> Instant): Instant {
    var at by remember { mutableStateOf(now()) }
    val life = LocalLifecycleOwner.current
    LaunchedEffect(life) {
        life.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                at = now()
                delay(30_000)
            }
        }
    }
    return at
}

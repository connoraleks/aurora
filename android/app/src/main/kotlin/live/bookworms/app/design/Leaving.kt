package live.bookworms.app.design

import androidx.activity.compose.BackHandler
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import kotlinx.coroutines.launch
import live.bookworms.app.library.Outcome

/** The way [back] from a page with a form, which asks first while something [waits] to be saved. */
@Composable
internal fun leaving(waits: Boolean, save: suspend () -> Outcome, discard: () -> Unit, back: () -> Unit): () -> Unit {
    val scope = rememberCoroutineScope()
    var asks by rememberSaveable { mutableStateOf(false) }
    BackHandler(waits) { asks = true }
    if (asks) Question("Save your changes?", "Discard", {
        discard()
        back()
    }, keep = "Keep editing", other = "Save" to { scope.launch { if (save() is Outcome.Saved) back() } }, loses = false) { asks = false }
    return { if (waits) asks = true else back() }
}

package live.bookworms.app.messages

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.FootedPage
import live.bookworms.app.shell.PageTitle

/** Your messages with [name], or a club's, until it's known which chat that is: [find] asks, and [found] goes there. Without one it says that there's [none]. */
@Composable
internal fun WriteToPage(name: String, none: String, find: suspend () -> String?, found: (conversation: String) -> Unit, back: () -> Unit) {
    var tries by remember { mutableIntStateOf(0) }
    var nothing by remember { mutableStateOf(false) }
    var trouble by remember { mutableStateOf<BackendError?>(null) }
    LaunchedEffect(tries) {
        trouble = null
        try {
            val chat = find()
            if (chat != null) found(chat) else nothing = true
        } catch (e: BackendError) {
            trouble = e
        }
    }
    FootedPage(back, title = { PageTitle(name) }) { around ->
        Box(Modifier.fillMaxSize().padding(around).verticalScroll(rememberScrollState())) {
            val now = trouble
            when {
                nothing -> EmptyNote(none)
                now == null -> WhenSlow { Waiting("Loading your messages") }
                now.code == ClubCareBackend.NOT_YOURS -> EmptyNote(none)
                else -> EmptyNote(if (now.isOffline) "You're not connected. Connect to see your messages." else "Couldn't open your messages.") { SmallPill("Try again", { tries++ }) }
            }
        }
    }
}

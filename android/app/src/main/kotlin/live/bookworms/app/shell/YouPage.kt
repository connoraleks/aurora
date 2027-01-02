package live.bookworms.app.shell

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Me
import live.bookworms.app.data.Profile
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.Old
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.notifications.HeadButtons

/** Your name and picture, as this phone last saw them and then as they are. */
class YouModel(private val backend: Backend, private val copies: SavedCopies, private val userId: String) : ViewModel() {
    private val now = MutableStateFlow<Me?>(null)
    val me: StateFlow<Me?> = now.asStateFlow()

    private val lost = MutableStateFlow<Old?>(null)

    /** Why they couldn't be asked the last time. */
    val old: StateFlow<Old?> = lost.asStateFlow()

    private var asking: Job? = null

    /** Each time the page comes up. */
    fun load(): Job = asking?.takeIf { it.isActive } ?: viewModelScope.launch {
        if (now.value == null) now.value = copies.read(userId, COPY, Me.serializer())
        try {
            val fresh = backend.me()
            lost.value = if (fresh == null) Old.Failed else null
            if (fresh == null) return@launch
            now.value = fresh
            copies.write(userId, COPY, Me.serializer(), fresh)
        } catch (e: BackendError) {
            // What it was last time stays.
            lost.value = if (e.isOffline) Old.Offline else Old.Failed
        }
    }.also { asking = it }

    /** You changed them here. */
    fun saw(profile: Profile) = has { copy(displayName = profile.displayName, username = profile.username) }

    fun pictured(url: String?) = has { copy(avatarUrl = url) }

    private fun has(change: Me.() -> Me) {
        val fresh = now.value?.change() ?: return
        now.value = fresh
        viewModelScope.launch { copies.write(userId, COPY, Me.serializer(), fresh) }
    }

    private companion object {
        const val COPY = "me"
    }
}

/** The You tab. Until your username is known, which your [page] goes by, it's your picture's place and your [email]. */
@Composable
fun YouPage(model: YouModel, email: String?, page: @Composable (username: String) -> Unit) {
    val me by model.me.collectAsStateWithLifecycle()
    val old by model.old.collectAsStateWithLifecycle()
    LifecycleResumeEffect(model) {
        model.load()
        onPauseOrDispose {}
    }
    val username = me?.username
    if (username != null) {
        key(username) { page(username) }
        return
    }
    LongPage(null, again = { model.load().join() }, end = { HeadButtons() }) {
        item("email") {
            Row(Modifier.padding(top = 40.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Avatar(null, email.orEmpty(), Modifier.size(64.dp))
                Text(email.orEmpty(), style = Theme.display(22))
            }
        }
        item("why") {
            old?.let { EmptyNote(if (it == Old.Offline) "You're not connected. Connect to see your page." else "Couldn't load your page.") { SmallPill("Try again", { model.load() }) } }
                ?: WhenSlow { Waiting("Loading your page") }
        }
    }
}

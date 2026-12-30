package live.bookworms.app.shell

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import java.time.LocalDate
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
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Question
import live.bookworms.app.design.Theme

/** Your name and picture, as this phone last saw them and then as they are. */
class YouModel(private val backend: Backend, private val copies: SavedCopies, private val userId: String) : ViewModel() {
    private val now = MutableStateFlow<Me?>(null)
    val me: StateFlow<Me?> = now.asStateFlow()

    private var asking: Job? = null

    /** Each time the page comes up. */
    fun load() {
        if (asking?.isActive == true) return
        asking = viewModelScope.launch {
            if (now.value == null) now.value = copies.read(userId, COPY, Me.serializer())
            try {
                val fresh = backend.me() ?: return@launch
                now.value = fresh
                copies.write(userId, COPY, Me.serializer(), fresh)
            } catch (_: BackendError) {
                // What it was last time stays.
            }
        }
    }

    /** You changed them here. */
    fun saw(profile: Profile) {
        val fresh = now.value?.copy(displayName = profile.displayName, username = profile.username) ?: return
        now.value = fresh
        viewModelScope.launch { copies.write(userId, COPY, Me.serializer(), fresh) }
    }

    private companion object {
        const val COPY = "me"
    }
}

@Composable
fun YouPage(model: YouModel, file: LibraryFile, email: String?, today: () -> LocalDate, signOut: () -> Unit) {
    val me by model.me.collectAsStateWithLifecycle()
    var asks by rememberSaveable { mutableStateOf(false) }
    LifecycleResumeEffect(model) {
        model.load()
        onPauseOrDispose {}
    }
    ComingPage("You", "Your page will be here.") {
        Row(Modifier.padding(vertical = 16.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Avatar(me?.avatarUrl, me?.displayName ?: email.orEmpty(), Modifier.size(64.dp))
            Column {
                Text(me?.displayName ?: email.orEmpty(), style = Theme.display(22))
                me?.let { Text("@${it.username}", color = Theme.colors.inkMuted) }
            }
        }
        LibraryFileButton(file, today, Modifier.widthIn(max = 440.dp).fillMaxWidth())
        PillButton("Sign out", { asks = true }, Modifier.widthIn(max = 440.dp).fillMaxWidth(), PillKind.Secondary)
    }
    if (asks) Question("Sign out of Book Worms?", "Sign out", signOut) { asks = false }
}

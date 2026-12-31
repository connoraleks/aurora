package live.bookworms.app.auth

import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.OwnPicture
import live.bookworms.app.data.UsernameTaken
import live.bookworms.app.usage.Counts
import live.bookworms.app.usage.NoCounts
import live.bookworms.rules.HeardFrom
import live.bookworms.rules.ProfilePicture
import live.bookworms.rules.ReadyPicture
import live.bookworms.rules.Signal
import live.bookworms.rules.StarterPicture
import live.bookworms.rules.Usernames

data class WelcomeState(
    /** The drawing a new reader starts with. It shows, and is kept, while there's no [pictureUrl]. */
    val starter: ReadyPicture,
    val pictureUrl: String? = null,
    val loaded: Boolean = false,
    val heardFrom: HeardFrom? = null,
    val saving: Boolean = false,
    val error: String? = null,
    /** Set up, so the app can open. */
    val done: Boolean = false,
)

/**
 * A new account's first screen. It starts with a name and username made from the address; this
 * asks for real ones, which is also what lets friends find you. The same steps and words as
 * WelcomeView on the iPhone.
 *
 * [draw] makes the file of a drawing.
 */
class WelcomeModel(
    private val backend: Backend,
    userId: String,
    private val email: String?,
    private val draw: suspend (ReadyPicture) -> ByteArray,
    private val now: () -> Long = System::currentTimeMillis,
    private val counts: Counts = NoCounts,
) : ViewModel() {
    private val shown = MutableStateFlow(WelcomeState(StarterPicture.of(userId)))
    val state: StateFlow<WelcomeState> = shown.asStateFlow()

    val name = TextFieldState()
    val username = TextFieldState()

    /** Whether the service said if you have a picture: until then, none is put in its place. */
    private var knowsPicture = false

    init {
        viewModelScope.launch {
            try {
                load()
            } catch (_: BackendError) {
                // Both boxes can still be filled in.
            }
            shown.update { it.copy(loaded = true) }
        }
    }

    private suspend fun load() {
        val me = backend.me()
        knowsPicture = true
        shown.update { it.copy(pictureUrl = me?.avatarUrl) }
        if (me == null) return
        if (username.text.isEmpty()) username.setTextAndPlaceCursorAtEnd(me.username)
        // A name copied from the address ("jane.doe92") isn't one: the box stays empty.
        if (name.text.isEmpty() && !Usernames.looksLikeEmailName(me.displayName, email)) name.setTextAndPlaceCursorAtEnd(me.displayName)
    }

    /** Your answer to how you heard about Book Worms. The same one again takes it back. */
    fun choose(answer: HeardFrom) = shown.update { it.copy(heardFrom = answer.takeIf { _ -> it.heardFrom != answer }) }

    fun save() {
        if (!shown.value.loaded || shown.value.saving) return
        val name = name.text.trim().toString()
        val username = Usernames.clean(username.text.toString())
        val problem = Usernames.problem(name, username)
        shown.update { it.copy(error = problem, saving = problem == null) }
        if (problem != null) return
        viewModelScope.launch {
            try {
                backend.completeProfile(username, name)
                counts.count(Signal.Onboarded)
                // Neither of these is worth holding anybody up for.
                orNot { keepStarter() }
                orNot { shown.value.heardFrom?.let { backend.saveHeardFrom(it) } }
                shown.update { it.copy(done = true) }
            } catch (_: UsernameTaken) {
                shown.update { it.copy(error = "That username is taken.") }
            } catch (_: BackendError) {
                shown.update { it.copy(error = "Couldn't save your profile. Try again.") }
            } finally {
                shown.update { it.copy(saving = false) }
            }
        }
    }

    private suspend fun keepStarter() {
        if (!knowsPicture) load()
        val (starter, picture) = shown.value
        if (picture == null) backend.setAvatar(OwnPicture(ProfilePicture.fileName(starter, now()), draw(starter)))
    }

    private suspend fun orNot(work: suspend () -> Unit) {
        try {
            work()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
        }
    }
}

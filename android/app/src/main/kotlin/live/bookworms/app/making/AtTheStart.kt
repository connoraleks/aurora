package live.bookworms.app.making

import android.os.SystemClock
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.AccountBackend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies

/** What this start of the app may open by itself. */
enum class Start { /** Nobody knows yet. */ Asking, Walkthrough, News, Nothing }

/**
 * Make it yours opens by itself once for each account (MakeItYoursOnce on the iPhone): right after signing
 * up, or for an older account the next time the app opens. Opening it any way counts, so closing it is
 * enough. The account remembers, for the website and the iPhone too, and a note on this phone saves asking.
 * One thing at a time: What's new waits until the walkthrough has been had, and then for the next start.
 */
class AtTheStart(private val backend: AccountBackend, private val copies: SavedCopies, private val userId: String, private val clock: () -> Long = SystemClock::elapsedRealtime) : ViewModel() {
    private val now = MutableStateFlow(Start.Asking)
    val opens: StateFlow<Start> = now.asStateFlow()
    private var asked = false

    /** Once while the app is open, or once more when no answer came. */
    suspend fun look() {
        if (asked) return
        asked = true
        var known = false
        try {
            val note = copies.read(userId, NOTE, String.serializer())
            if (note == null) {
                val since = clock()
                val had = backend.hadMakeItYours()
                if (had) note(ACCOUNT)
                say(if (had) Start.News else if (clock() - since > PATIENCE_MS) Start.Nothing else Start.Walkthrough)
            } else {
                say(Start.News)
                if (note == HERE) tell()
            }
            known = true
        } catch (_: BackendError) {
            // Never on a guess.
        } finally {
            asked = known
        }
    }

    /** Unless it was opened meanwhile. */
    private fun say(start: Start) = now.update { if (it == Start.Asking) start else it }

    /** Something else has the screen: the next time, then. */
    fun pass() {
        now.value = Start.Nothing
    }

    /** It's on the screen, and that's it for this account. */
    fun opened() {
        now.value = Start.Nothing
        viewModelScope.launch {
            if (copies.read(userId, NOTE, String.serializer()) == ACCOUNT) return@launch
            note(HERE)
            tell()
        }
    }

    private suspend fun tell() = try {
        backend.sawMakeItYours()
        note(ACCOUNT)
    } catch (_: BackendError) {
        // The next start tells it.
    }

    private suspend fun note(what: String) = copies.write(userId, NOTE, String.serializer(), what)

    private companion object {
        const val NOTE = "make-it-yours"

        /** It was open on this phone. */
        const val HERE = "here"

        /** The account knows. */
        const val ACCOUNT = "account"

        /** Longer than this and somebody is busy with something already. */
        const val PATIENCE_MS = 6_000L
    }
}

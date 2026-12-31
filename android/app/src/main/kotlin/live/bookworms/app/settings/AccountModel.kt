package live.bookworms.app.settings

import android.os.Build
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.util.Locale
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import live.bookworms.app.BuildConfig
import live.bookworms.app.auth.keepPassword
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Feedback
import live.bookworms.app.design.SUPPORT
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.usage.Counts
import live.bookworms.app.usage.NoCounts
import live.bookworms.rules.Signal

/** Your account itself: its password, what it has about you as files, and its end. */
class AccountModel(private val backend: Backend, val notes: Notes, private val counts: Counts = NoCounts) : ViewModel() {
    val session = backend.session
    val data = SavedFile(viewModelScope, notes, FileKind.Data, backend::myData)
    val library = SavedFile(viewModelScope, notes, FileKind.Library, backend::goodreadsFile)

    /** Never kept for when Android closes the app. */
    val password = TextFieldState()

    suspend fun savePassword(): Outcome = viewModelScope.outlasting(notes) {
        val wrong = backend.keepPassword(password.text.toString())
        if (wrong != null) return@outlasting Outcome.Failed(wrong)
        password.clearText()
        Outcome.Saved
    }

    /** How many reports wait, for whoever runs Book Worms. */
    val reports: StateFlow<Int?> get() = waiting
    private val waiting = MutableStateFlow<Int?>(null)

    fun lookForReports() {
        viewModelScope.launch {
            try {
                waiting.value = backend.openReports()
            } catch (_: BackendError) {
                // Then its line isn't there, as for everyone else.
            }
        }
    }

    suspend fun sendFeedback(words: String): Outcome = viewModelScope.outlasting(notes) {
        try {
            backend.sendFeedback(Feedback(words, "Settings", "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})", "${Build.MODEL}, Android ${Build.VERSION.RELEASE}"))
            counts.count(Signal.FeedbackSent)
            Outcome.Saved
        } catch (_: BackendError) {
            Outcome.Failed("Couldn't send that. Try again, or email $SUPPORT.")
        }
    }

    /** When it can't be told, it's no. */
    suspend fun joinedWithApple(): Boolean = try {
        backend.joinedWithApple()
    } catch (_: BackendError) {
        false
    }

    /** Once it's gone you [leave], wherever you are by then. */
    suspend fun delete(leave: () -> Unit): Outcome = viewModelScope.outlasting(notes) {
        try {
            backend.deleteAccount()
        } catch (e: BackendError) {
            // It may be gone all the same.
            if (!e.isUnsure || !isGone()) return@outlasting Outcome.Failed(NOT_DELETED)
        }
        leave()
        Outcome.Saved
    }

    private suspend fun isGone() = try {
        backend.profile()
        false
    } catch (e: BackendError) {
        e.code == BackendError.NO_PROFILE
    }

    companion object {
        const val NOT_DELETED = "Couldn't delete your account. Check your connection and try again."

        /** An @ in front and capitals are fine. */
        fun means(typed: CharSequence, username: String) = typed.trim().toString().lowercase(Locale.ROOT).replace("@", "") == username
    }
}

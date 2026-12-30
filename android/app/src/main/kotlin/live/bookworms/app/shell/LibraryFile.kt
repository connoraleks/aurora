package live.bookworms.app.shell

import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import java.io.IOException
import java.time.LocalDate
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Problem
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes

/** Your library as a file other apps can import. It's made first, so without a connection no empty file is left. */
class LibraryFile(private val backend: Backend, private val notes: Notes) : ViewModel() {
    /** Being made, or being written where you said. */
    private val busy = MutableStateFlow(false)
    val working: StateFlow<Boolean> = busy.asStateFlow()

    /** Made, and the phone has yet to ask where it goes. */
    private val made = MutableStateFlow(false)
    val ready: StateFlow<Boolean> = made.asStateFlow()

    private val wrong = MutableStateFlow<String?>(null)
    val problem: StateFlow<String?> = wrong.asStateFlow()

    private var file: ByteArray? = null

    fun prepare() {
        if (busy.value) return
        busy.value = true
        viewModelScope.launch {
            try {
                file = backend.goodreadsFile()
                made.value = true
            } catch (e: BackendError) {
                wrong.value = "Couldn't prepare your library. ${if (e.isOffline) BookActions.OFFLINE else "Try again."}"
            } finally {
                busy.value = false
            }
        }
    }

    /** The phone's own page is open. The file is kept until it answers. */
    fun asked() {
        made.value = false
    }

    /** [write] puts it where you said, or answers false. */
    fun save(write: suspend (ByteArray) -> Boolean) {
        val bytes = file
        file = null
        busy.value = true
        viewModelScope.launch {
            // Android may have closed the app behind its own page, and the file with it.
            val saved = bytes != null && write(bytes)
            busy.value = false
            if (saved) notes.show("Saved. Goodreads, StoryGraph and Hardcover can import it.") else fail("Couldn't save the file. Try again.")
        }
    }

    fun left() {
        file = null
    }

    fun fail(words: String) {
        wrong.value = words
    }

    fun heard() {
        wrong.value = null
    }
}

@Composable
fun LibraryFileButton(model: LibraryFile, today: () -> LocalDate, modifier: Modifier = Modifier) {
    val working by model.working.collectAsStateWithLifecycle()
    val ready by model.ready.collectAsStateWithLifecycle()
    val problem by model.problem.collectAsStateWithLifecycle()
    val phone = LocalContext.current.applicationContext.contentResolver
    val places = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/csv")) { place ->
        if (place == null) model.left() else model.save { phone.write(place, it) }
    }
    // Android opens no page for an app that isn't in front.
    LifecycleResumeEffect(ready) {
        if (ready) {
            model.asked()
            try {
                places.launch("book-worms-library-${today()}.csv")
            } catch (_: ActivityNotFoundException) {
                model.left()
                model.fail("This phone has no app to save a file with.")
            }
        }
        onPauseOrDispose {}
    }
    PillButton(if (working) "Preparing…" else "Library for Goodreads (CSV)", model::prepare, modifier, PillKind.Secondary, enabled = !working)
    problem?.let { Problem(it, model::heard) }
}

private suspend fun ContentResolver.write(place: Uri, bytes: ByteArray): Boolean = withContext(Dispatchers.IO) {
    try {
        openOutputStream(place, "wt")?.use { it.write(bytes) } != null
    } catch (_: IOException) {
        false
    } catch (_: RuntimeException) {
        false
    }
}

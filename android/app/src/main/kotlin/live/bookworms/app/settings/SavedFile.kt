package live.bookworms.app.settings

import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.io.IOException
import java.time.LocalDate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.Problem
import live.bookworms.app.library.Notes

/** What of yours can be had as a file, and what's said about it. */
enum class FileKind(val label: String, val type: String, private val before: String, private val after: String, val what: String, val saved: String) {
    Data("Download my data", "application/json", "book-worms-", ".json", "your data", "Saved. It holds everything Book Worms has about you."),
    Library("Library for Goodreads (CSV)", "text/csv", "book-worms-library-", ".csv", "your library", "Saved. Goodreads, StoryGraph and Hardcover can import it."),
    ;

    fun name(day: LocalDate) = "$before$day$after"
}

/** One of them. It's made first, so without a connection no empty file is left. */
class SavedFile(private val scope: CoroutineScope, private val notes: Notes, val kind: FileKind, private val make: suspend () -> ByteArray) {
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
        scope.launch {
            try {
                file = make()
                made.value = true
            } catch (e: BackendError) {
                wrong.value = "Couldn't prepare ${kind.what}. ${e.again}"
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
        scope.launch {
            // Android may have closed the app behind its own page, and the file with it.
            val saved = bytes != null && write(bytes)
            busy.value = false
            if (saved) notes.show(kind.saved) else fail("Couldn't save the file. Try again.")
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
internal fun SavedFileRow(model: SavedFile, today: () -> LocalDate) {
    val working by model.working.collectAsStateWithLifecycle()
    val ready by model.ready.collectAsStateWithLifecycle()
    val problem by model.problem.collectAsStateWithLifecycle()
    val phone = LocalContext.current.applicationContext.contentResolver
    val places = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument(model.kind.type)) { place ->
        if (place == null) model.left() else model.save { phone.write(place, it) }
    }
    // Android opens no page for an app that isn't in front.
    LifecycleResumeEffect(ready) {
        if (ready) {
            model.asked()
            try {
                places.launch(model.kind.name(today()))
            } catch (_: ActivityNotFoundException) {
                model.left()
                model.fail("This phone has no app to save a file with.")
            }
        }
        onPauseOrDispose {}
    }
    ActionRow(null, if (working) "Preparing…" else model.kind.label, lead = false, enabled = !working, onClick = model::prepare)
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

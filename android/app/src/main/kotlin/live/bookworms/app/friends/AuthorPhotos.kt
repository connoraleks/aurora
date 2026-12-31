package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FindBackend

/** The photos of favorite authors, kept while the app runs so that a page opened again has them at once. */
class AuthorPhotos(private val backend: FindBackend) : ViewModel() {
    private val found = MutableStateFlow(emptyMap<String, String?>())

    /** By the name asked for. Null is no photo. */
    val known: StateFlow<Map<String, String?>> = found.asStateFlow()

    private val turn = Mutex()

    /** Asks for those it has no answer to yet. Without one there's just no photo. */
    suspend fun look(names: List<String>) = turn.withLock {
        val missing = names.filter { it !in found.value }
        if (missing.isEmpty()) return@withLock
        try {
            val answer = backend.authorPhotos(missing)
            found.update { it + answer }
        } catch (_: BackendError) {
        }
    }
}

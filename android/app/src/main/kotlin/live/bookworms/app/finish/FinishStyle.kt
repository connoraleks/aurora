package live.bookworms.app.finish

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies
import live.bookworms.rules.FinishMoment

/** What you chose to see when you finish a book. It's on your account, and kept on the phone so it's right before the account answers. */
class FinishStyle(private val backend: Backend, private val copies: SavedCopies, private val userId: String) : ViewModel() {
    var now = FinishMoment.Stamp
        private set
    private var answered = false

    init {
        viewModelScope.launch {
            val last = copies.read(userId, COPY, String.serializer())
            if (!answered) now = FinishMoment.of(last)
        }
    }

    suspend fun load() {
        val key = try {
            backend.finishMoment()
        } catch (_: BackendError) {
            return
        }
        answered = true
        now = FinishMoment.of(key)
        copies.write(userId, COPY, String.serializer(), now.key)
    }

    private companion object {
        const val COPY = "finish-moment"
    }
}

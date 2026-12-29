package live.bookworms.app.pick

import androidx.compose.runtime.getValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlin.time.Duration.Companion.hours
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.PickVote
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting

data class VoteNow(
    /** Your latest vote, open or over. */
    val vote: PickVote? = null,
    /** It came, so a missing [vote] means you never asked. */
    val known: Boolean = false,
    val failed: Boolean = false,
) {
    /** The one friends can vote in. */
    val open: PickVote? get() = vote?.takeUnless { it.closed }
}

/** The vote on what you read next, for the page that asks for one and for where Discover offers it. */
class PickVoteModel(private val backend: Backend, private val notes: Notes) : ViewModel() {
    private val now = MutableStateFlow(VoteNow())
    val state: StateFlow<VoteNow> = now.asStateFlow()

    /** False when it couldn't be asked. What was known stays. */
    suspend fun load(): Boolean = try {
        now.value = VoteNow(backend.pickVote(), known = true)
        true
    } catch (_: BackendError) {
        now.update { it.copy(failed = !it.known) }
        false
    }

    /** Puts [books] up, by their ids in the catalog. */
    suspend fun start(books: List<String>, hours: Int): Outcome = change("Couldn't start your vote.", { open?.books?.map { it.id }?.toSet() == books.toSet() }) {
        now.value = VoteNow(backend.startPickVote(books, hours), known = true)
    }

    suspend fun end(code: String): Outcome = change("Couldn't end your vote.", { vote?.code != code || open == null }) { backend.closePickVote(code) }

    suspend fun delete(code: String): Outcome = change("Couldn't delete your vote.", { vote?.code != code }) { backend.deletePickVote(code) }

    /** After an answer that got lost, what's there now says whether it's [done]. It goes on when the page goes away. */
    private suspend fun change(failed: String, done: VoteNow.() -> Boolean, work: suspend () -> Unit): Outcome = viewModelScope.outlasting(notes) {
        try {
            work()
            load()
            Outcome.Saved
        } catch (e: BackendError) {
            if (load() && e.isUnsure && now.value.done()) Outcome.Saved else Outcome.Failed(e.forReader ?: "$failed ${BookActions.reason(e)}")
        }
    }
}

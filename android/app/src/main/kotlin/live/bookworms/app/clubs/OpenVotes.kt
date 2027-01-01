package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.OpenRound
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.discover.found
import live.bookworms.app.library.Adding
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.Suggestion

/** The clubs of yours that take nominations, for a book you come across. */
class OpenVotes(private val backend: Backend, private val adding: Adding, private val me: String, private val notes: Notes) : ViewModel() {
    private val open = MutableStateFlow<List<OpenRound>>(emptyList())
    val rounds: StateFlow<List<OpenRound>> = open.asStateFlow()

    /** Each time a page that offers them comes up. Nobody misses them while they can't be asked. */
    suspend fun load() {
        open.value = try {
            backend.openRounds()
        } catch (_: BackendError) {
            return
        }
    }

    private var busy = false

    /** Puts a book forward there, and says [why] to the club. */
    suspend fun suggest(item: Suggestion, round: OpenRound, why: String): Outcome {
        if (busy) return Outcome.Busy
        busy = true
        return viewModelScope.outlasting(notes) {
            try {
                put(item, round, why).also { if (it == Outcome.Saved) notes.show("Suggested ${item.candidate.title} to ${round.club}.") }
            } finally {
                busy = false
            }
        }
    }

    private suspend fun put(item: Suggestion, round: OpenRound, why: String): Outcome {
        var failed: BackendError
        val bookId = try {
            adding.inCatalog(item.found)
        } catch (e: BackendError) {
            return Outcome.Failed(notNominated(e, null))
        }
        try {
            backend.nominate(round.id, bookId, why)
            return Outcome.Saved
        } catch (e: BackendError) {
            failed = e
        }
        val now = try {
            backend.rounds(round.clubId).find { it.id == round.id }?.let { Looked(backend.roundDetail(it)) } ?: Looked(null)
        } catch (_: BackendError) {
            return Outcome.Failed(notNominated(failed, null))
        }
        load()
        return when {
            failed.isUnsure && now.round?.has(bookId, me) == true -> Outcome.Saved
            now.round == null -> Outcome.Failed(ROUND_CANCELED.unlessOffline(failed))
            else -> Outcome.Failed(notNominated(failed, now.round.round.status))
        }
    }

    /** The round as the database has it, or none. */
    private class Looked(val round: RoundDetail?)
}

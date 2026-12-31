package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Instant
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.MyPage
import live.bookworms.app.data.ProfileChanges
import live.bookworms.app.data.changes
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting

/**
 * Your page as you wrote it, for Customize your page. Each step there is saved by itself, and only what
 * it changed is sent, so what another phone or the website changed since stays.
 */
class YourPage(private val backend: Backend, private val notes: Notes, private val clock: () -> Instant = Instant::now) : ViewModel() {
    private val known = MutableStateFlow<MyPage?>(null)

    /** Null until it was asked. */
    val page: StateFlow<MyPage?> = known.asStateFlow()

    private val saves = MutableStateFlow(0)

    /** How often something of it was saved: whoever shows your page asks for it again. */
    val saved: StateFlow<Int> = saves.asStateFlow()

    private val turn = Mutex()

    /** An answer got lost, and what your page has couldn't be asked since. */
    private var inDoubt = false

    /** Whether it could be asked. While something is still being saved, it's asked after that. */
    suspend fun load(): Boolean = try {
        turn.withLock { ask() }
        true
    } catch (_: BackendError) {
        false
    }

    private suspend fun ask(): MyPage = backend.myPage().also {
        known.value = it
        // What got lost may have been saved.
        if (inDoubt) saves.update { times -> times + 1 }
        inDoubt = false
    }

    /** Your page with this [change], made to what it has by then. */
    suspend fun save(change: (MyPage) -> MyPage): Outcome = viewModelScope.outlasting(notes) {
        turn.withLock {
            // Tidied too, or what another app wrote its own way would count as changed.
            val had = try {
                (known.value?.takeUnless { inDoubt } ?: ask()).tidied()
            } catch (e: BackendError) {
                return@withLock Outcome.Failed(words(e))
            }
            val next = change(had).tidied()
            val row = had.changes(next).keys
            if (row.isNotEmpty()) {
                val at = if (next.status == had.status) had.statusAt else "${clock()}".takeIf { next.status.isNotEmpty() }
                sent({ now -> now.changes(next).keys.none(row::contains) }, { next.copy(status = if (next.status == had.status) it.status else next.status, statusAt = at, top = it.top, genres = it.genres) }) { backend.savePage(had, next) }
                    ?.let { return@withLock Outcome.Failed(words(it)) }
            }
            val books = next.top.map { it.id }
            if (books != had.top.map { it.id }) {
                sent({ now -> now.top.map { it.id } == books }, { it.copy(top = next.top) }) { backend.saveTop(books) }?.let { return@withLock Outcome.Failed(words(it)) }
            }
            if (next.genres != had.genres) {
                sent({ it.genres == next.genres }, { it.copy(genres = next.genres) }) { backend.saveProfile(ProfileChanges(genres = next.genres)) }?.let {
                    return@withLock Outcome.Failed(if (row.isEmpty()) words(it) else "Your authors and series are saved, but your genres aren't. ${if (it.isOffline) BookActions.OFFLINE else "Try again."}")
                }
            }
            Outcome.Saved
        }
    }

    /** Null once it's saved, and your page is as [then] says. When the answer gets lost, what it has now decides whether it's [done]. */
    private suspend fun sent(done: (MyPage) -> Boolean, then: (MyPage) -> MyPage, save: suspend () -> Unit): BackendError? {
        try {
            save()
            known.update { it?.let(then) }
        } catch (e: BackendError) {
            if (!e.isUnsure) return e
            inDoubt = true
            val now = try {
                ask()
            } catch (_: BackendError) {
                return e
            }
            return e.takeUnless { done(now) }
        }
        saves.update { it + 1 }
        return null
    }

    private fun words(e: BackendError) = if (e.isOffline) BookActions.OFFLINE else BookActions.DIDNT_SAVE
}

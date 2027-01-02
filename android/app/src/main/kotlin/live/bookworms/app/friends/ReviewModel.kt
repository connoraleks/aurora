package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.book.reported
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ReportReason

/** A review of the copy [copyId] with what's under it. What may be seen of it, the database says each time. */
class ReviewModel(private val backend: Backend, private val activity: ActivityStore, friends: FriendStore, private val copyId: String) : ViewModel() {
    /** [gone]: there is no such review for you. [old]: the last try to ask failed. [friend]: it's by one of yours. */
    data class Page(val thread: Thread? = null, val gone: Boolean = false, val old: Old? = null, val friend: Boolean = false)

    private val known = MutableStateFlow(Page())
    val page: StateFlow<Page> = combine(known, friends.lists) { now, lists -> 
        val page = now.without(lists?.blocked.orEmpty().mapTo(HashSet()) { it.id })
        page.copy(friend = page.thread?.card?.user?.id.let { by -> lists?.friends.orEmpty().any { it.id == by } })
    }.stateIn(viewModelScope, SharingStarted.Eagerly, Page())

    /** One question at a time, so an older answer never comes in after a newer one. */
    private val turn = Mutex()

    private fun Page.without(blocked: Set<String>): Page = when {
        thread == null || blocked.isEmpty() -> this
        thread.card.user.id in blocked -> Page(gone = true)
        else -> copy(thread = Thread(thread.card.without(blocked), thread.replies.filter { it.author.id !in blocked }, thread.at))
    }

    suspend fun load() = turn.withLock {
        known.value = try {
            val thread = activity.thread(copyId)
            Page(thread, gone = thread == null)
        } catch (e: BackendError) {
            known.value.copy(old = if (e.isOffline) Old.Offline else Old.Failed)
        }
    }

    fun again() {
        viewModelScope.launch { load() }
    }

    suspend fun answer(words: String): Outcome = activity.answer(copyId, words, known.value.thread?.replies.orEmpty().mapTo(HashSet()) { it.id }).also { load() }

    suspend fun remove(id: String): Outcome = activity.removeReply(copyId, id).also { load() }

    suspend fun report(id: String, reason: ReportReason, details: String): Outcome = reported { backend.reportReply(id, reason, details.trim().ifEmpty { null }) }
}

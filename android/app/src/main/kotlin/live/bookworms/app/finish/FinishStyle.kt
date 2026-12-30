package live.bookworms.app.finish

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.library.Notes
import live.bookworms.app.settings.again
import live.bookworms.rules.FinishMoment

/** What you chose to see when you finish a book. It's on your account, and kept on the phone so it's right before the account answers. */
class FinishStyle(private val backend: Backend, private val copies: SavedCopies, private val userId: String, private val notes: Notes) : ViewModel() {
    private val shown = MutableStateFlow(FinishMoment.Stamp)
    val style: StateFlow<FinishMoment> = shown.asStateFlow()
    val now get() = shown.value

    private val sure = MutableStateFlow(false)

    /** Whether your account or the last time said so. Until then it plays the usual one, and isn't called yours. */
    val known: StateFlow<Boolean> = sure.asStateFlow()

    private val felt = MutableStateFlow(true)

    /** The phone buzzes as the stamp lands. That's for this phone only. */
    val buzzes: StateFlow<Boolean> = felt.asStateFlow()

    private val told = MutableStateFlow<String?>(null)

    /** Why the last pick couldn't be saved. Without a page that shows it, a note says so. */
    val problem: StateFlow<String?> = told.asStateFlow()

    /** What the account has, as far as the phone knows. */
    private var saved = FinishMoment.Stamp
    private var saving: Job? = null

    /** Goes up with every change, so an answer from before one is known to be old. */
    private var changes = 0
    private var buzzPicked = false

    init {
        viewModelScope.launch {
            val before = changes
            val last = copies.read(userId, COPY, String.serializer())
            if (changes == before && last != null) known(FinishMoment.of(last))
        }
        viewModelScope.launch {
            val last = copies.read(userId, BUZZ, Boolean.serializer())
            if (!buzzPicked && last != null) felt.value = last
        }
    }

    suspend fun load() {
        val before = changes
        val key = try {
            backend.finishMoment()
        } catch (_: BackendError) {
            return
        }
        if (changes == before) keep(FinishMoment.of(key))
    }

    /** Plays it once, with [today]'s date, and saves it. */
    fun pick(moment: FinishMoment, today: String) {
        if (moment == now) return
        told.value = null
        changes++
        shown.value = moment
        see(today)
        if (saving?.isActive != true) saving = viewModelScope.launch { save() }
    }

    /** Again, or for the first time. */
    fun see(today: String) = notes.play(now, today)

    fun buzz(on: Boolean) {
        buzzPicked = true
        felt.value = on
        viewModelScope.launch { copies.write(userId, BUZZ, Boolean.serializer(), on) }
    }

    /** You left the page, and have seen it. */
    fun left() {
        told.value = null
    }

    /** Until the account has what was picked last. */
    private suspend fun save() {
        while (now != saved) {
            val wanted = now
            try {
                backend.saveFinishMoment(wanted.key)
            } catch (e: BackendError) {
                // It may be saved all the same.
                if (!e.isUnsure || !has(wanted)) {
                    if (now != wanted) continue
                    changes++
                    shown.value = saved
                    if (told.subscriptionCount.value > 0) told.value = "Couldn't save that. Check your connection and pick it again."
                    else notes.show("Couldn't save what plays when you finish a book. ${e.again}")
                    return
                }
            }
            changes++
            saved = wanted
            copies.write(userId, COPY, String.serializer(), wanted.key)
        }
    }

    private suspend fun has(moment: FinishMoment) = try {
        FinishMoment.of(backend.finishMoment()) == moment
    } catch (_: BackendError) {
        false
    }

    private suspend fun keep(moment: FinishMoment) {
        changes++
        known(moment)
        copies.write(userId, COPY, String.serializer(), moment.key)
    }

    private fun known(moment: FinishMoment) {
        saved = moment
        shown.value = moment
        sure.value = true
    }

    private companion object {
        const val COPY = "finish-moment"
        const val BUZZ = "finish-buzz"
    }
}

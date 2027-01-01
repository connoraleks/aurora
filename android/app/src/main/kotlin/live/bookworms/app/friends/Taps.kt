package live.bookworms.app.friends

import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.library.Notes
import live.bookworms.app.library.twice
import live.bookworms.app.library.unlessOffline

/** What came before what: a question that was asked, a change that was saved. A clock can be set back in between, this can't. */
internal object Ticks {
    private val last = AtomicLong()
    fun next(): Long = last.incrementAndGet()
}

/** Something you turned [on], or off. [at]: when it was saved, and until then later than any question. */
internal data class Tapped(val on: Boolean, val at: Long = Long.MAX_VALUE) {
    /** Whether an answer that was asked for [asked] that time doesn't know of it yet. One from after that decides. */
    fun isNewerThan(asked: Long) = asked < at
}

/**
 * Small things a tap turns on and off, like a cheer. They show at once: [lay] gets each of them to lay
 * over what the database says, or null to take it off. Of several taps on one the last is what's saved,
 * and after a no it's as it was before, with [failed] as a note.
 */
internal class Taps<K>(private val scope: CoroutineScope, private val notes: Notes, private val failed: String, private val lay: (K, Tapped?) -> Unit, private val save: suspend (K, Boolean) -> Unit) {
    private val wanted = HashMap<K, Boolean>()
    private val saved = HashMap<K, Tapped>()

    /** While one like it is still on its way this comes after it. */
    fun tap(what: K, on: Boolean) {
        val busy = what in wanted
        wanted[what] = on
        lay(what, Tapped(on))
        if (!busy) scope.launch { settle(what) }
    }

    private suspend fun settle(what: K) {
        while (true) {
            val on = wanted.getValue(what)
            val wrong = try {
                twice { save(what, on) }
                saved[what] = Tapped(on, Ticks.next())
                notes.saved()
                null
            } catch (e: BackendError) {
                e
            }
            if (wanted[what] != on) continue
            wanted -= what
            lay(what, saved[what])
            if (wrong != null) notes.show(failed.unlessOffline(wrong))
            return
        }
    }
}

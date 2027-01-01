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

/** What you picked with a tap: that something is on, or one of several. [at]: when it was saved, and until then later than any question. */
internal data class Tapped<V>(val to: V, val at: Long = Long.MAX_VALUE) {
    /** Whether an answer that was asked for [asked] that time doesn't know of it yet. One from after that decides. */
    fun isNewerThan(asked: Long) = asked < at
}

internal val Tapped<Boolean>.on: Boolean get() = to

/**
 * Small things a tap changes, like a cheer that's on or off. They show at once: [lay] gets each of them to lay
 * over what the database says, or null to take it off. Of several taps on one the last is what's saved,
 * and after a no it's as it was before, with [failed] as a note, or what the error has for the reader.
 */
internal class Taps<K, V>(private val scope: CoroutineScope, private val notes: Notes, private val failed: String, private val lay: (K, Tapped<V>?) -> Unit, private val save: suspend (K, V) -> Unit) {
    private val wanted = HashMap<K, V>()
    private val saved = HashMap<K, Tapped<V>>()

    /** While one like it is still on its way this comes after it. */
    fun tap(what: K, to: V) {
        val busy = what in wanted
        wanted[what] = to
        lay(what, Tapped(to))
        if (!busy) scope.launch { settle(what) }
    }

    private suspend fun settle(what: K) {
        while (true) {
            val to = wanted.getValue(what)
            val wrong = try {
                twice { save(what, to) }
                saved[what] = Tapped(to, Ticks.next())
                notes.saved()
                null
            } catch (e: BackendError) {
                e
            }
            if (wanted[what] != to) continue
            wanted -= what
            lay(what, saved[what])
            if (wrong != null) notes.show(wrong.forReader ?: failed.unlessOffline(wrong))
            return
        }
    }
}

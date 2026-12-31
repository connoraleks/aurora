package live.bookworms.app.friends

import java.util.concurrent.atomic.AtomicLong
import live.bookworms.app.data.Cheered
import live.bookworms.rules.Cheer
import live.bookworms.rules.GivenCheer

/** What came before what: a question that was asked, a change that was saved. A clock can be set back in between, this can't. */
internal object Ticks {
    private val last = AtomicLong()
    fun next(): Long = last.incrementAndGet()
}

/** The [cheer] on one thing. */
data class CheerSpot(val on: Cheered, val cheer: Cheer)

/**
 * The cheers [me] gave and took back here, laid over what the database says: an answer that was
 * asked for before one was saved doesn't know of it yet, and one from after that decides.
 */
class Cheering private constructor(private val me: String, private val given: Map<CheerSpot, Given>) {
    constructor(me: String) : this(me, emptyMap())

    /** [at]: when it was saved, and until then later than any question. */
    internal data class Given(val give: Boolean, val at: Long = Long.MAX_VALUE)

    internal operator fun get(spot: CheerSpot): Given? = given[spot]
    internal fun with(spot: CheerSpot, what: Given?) = Cheering(me, if (what == null) given - spot else given + (spot to what))

    /** The [cheers] on something as they stand, by an answer that was asked for [at] that time. */
    fun over(on: Cheered, cheers: List<GivenCheer>, at: Long): List<GivenCheer> = Cheer.entries.fold(cheers) { all, cheer ->
        val here = given[CheerSpot(on, cheer)]?.takeIf { at < it.at } ?: return@fold all
        val mine = GivenCheer(cheer.key, me)
        if (!here.give) all - mine else if (mine in all) all else all + mine
    }
}

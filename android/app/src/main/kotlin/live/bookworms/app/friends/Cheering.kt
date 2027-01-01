package live.bookworms.app.friends

import live.bookworms.app.data.Cheered
import live.bookworms.rules.Cheer
import live.bookworms.rules.GivenCheer

/** The [cheer] on one thing. */
data class CheerSpot(val on: Cheered, val cheer: Cheer)

/**
 * The cheers [me] gave and took back here, laid over what the database says: an answer that was
 * asked for before one was saved doesn't know of it yet, and one from after that decides.
 */
class Cheering private constructor(private val me: String, private val given: Map<CheerSpot, Tapped<Boolean>>) {
    constructor(me: String) : this(me, emptyMap())

    internal operator fun get(spot: CheerSpot): Tapped<Boolean>? = given[spot]
    internal fun with(spot: CheerSpot, what: Tapped<Boolean>?) = Cheering(me, if (what == null) given - spot else given + (spot to what))

    /** The [cheers] on something as they stand, by an answer that was asked for [at] that time. */
    fun over(on: Cheered, cheers: List<GivenCheer>, at: Long): List<GivenCheer> = Cheer.entries.fold(cheers) { all, cheer ->
        val here = given[CheerSpot(on, cheer)]?.takeIf { it.isNewerThan(at) } ?: return@fold all
        val mine = GivenCheer(cheer.key, me)
        if (!here.on) all - mine else if (mine in all) all else all + mine
    }
}

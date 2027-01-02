package live.bookworms.rules

import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.Serializable

/**
 * When the app may ask somebody to turn on notifications (PushAsk.swift, whose rules are Connor's:
 * ask where alerts are worth having, and never be annoying).
 *
 *  - There is one memory of the answer for every [Place] that can ask, so "Not now" in one is "Not
 *    now" in all of them, and only one of them shows the card at a time. It stays where it was
 *    first seen, but leaves Home for a better place once somebody gets to one.
 *  - Twice at most, ever. The second time is at least two weeks later, and not on Home.
 *  - A card nobody answers goes away by itself after three days of being seen, as a "Not now".
 *
 * Settings keeps its own button, for whoever changes their mind.
 *
 * [noes]: how often it was turned down or left alone until it went away, and [lastNo] the last of
 * those. [place]: where the card stands, once it was seen; on how many [days], and [lastSeen].
 */
@Serializable
data class PushAsk(val noes: Int = 0, val lastNo: String? = null, val place: Place? = null, val days: Int = 0, val lastSeen: String? = null) {
    /** Where the card can stand. In a chat with a friend it's a slim banner. */
    enum class Place { Home, Club, Vote, Chat }

    /** The last time: its way out then says so. */
    val isLast: Boolean get() = noes >= MOST - 1

    fun shows(at: Place, now: Instant, zone: ZoneId): Boolean {
        val ask = settled(now, zone)
        if (ask.noes >= MOST) return false
        ask.place?.let { return it == at || it == Place.Home }
        if (ask.lastNo != null && Duration.between(Instant.parse(ask.lastNo), now) < REST) return false
        return ask.noes == 0 || at != Place.Home
    }

    /** The card came on screen here. */
    fun seen(at: Place, now: Instant, zone: ZoneId): PushAsk {
        if (!shows(at, now, zone)) return this
        val ask = settled(now, zone)
        // Moving on from Home isn't a new card: its days go on counting.
        return if (ask.lastSeen?.let { same(it, now, zone) } == true) ask.copy(place = at) else ask.copy(place = at, days = ask.days + 1, lastSeen = "$now")
    }

    fun notNow(now: Instant): PushAsk = PushAsk(noes + 1, "$now")

    /** With a card that has had its days counted as turned down, on the last day it was seen. */
    private fun settled(now: Instant, zone: ZoneId): PushAsk =
        if (place == null || days < DAYS_UP || lastSeen == null || same(lastSeen, now, zone)) this else notNow(Instant.parse(lastSeen))

    private fun same(one: String, other: Instant, zone: ZoneId) = Instant.parse(one).atZone(zone).toLocalDate() == other.atZone(zone).toLocalDate()

    companion object {
        const val MOST = 2
        const val DAYS_UP = 3
        val REST: Duration = Duration.ofDays(14)
    }
}

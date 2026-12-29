package live.bookworms.rules

import kotlin.math.ceil
import kotlin.math.floor

/**
 * How a percent is rounded for showing, the same as on the website (src/domain/progress.ts) and
 * the iPhone app (ios/Shared/Percent.swift):
 *
 * - a place in a book (how far someone is) rounds DOWN, so 99.6% never reads as 100%;
 * - a place something waits at ("opens when you reach 43%") rounds UP;
 * - an amount (a club's average) rounds to the nearest whole.
 */
object Percent {
    /** Two decimals between 0 and 100, as the database keeps a place. */
    fun clamp(value: Double): Double = if (value.isFinite()) Math.round(value.coerceIn(0.0, 100.0) * 100) / 100.0 else 0.0

    /** The whole percent for a place in a book. */
    fun whole(place: Double): Int = if (place.isFinite()) floor(place.coerceIn(0.0, 100.0)).toInt() else 0

    /** "42%" for a place in a book. */
    fun text(place: Double): String = "${whole(place)}%"

    /** The whole percent to name for something that opens once a reader reaches a place. */
    fun reach(place: Double): Int = if (place.isFinite()) ceil(place.coerceIn(0.0, 100.0)).toInt() else 0

    /** The whole percent for an amount, not a place. Halves round up, as they do in JavaScript. */
    fun amount(amount: Double): Int = if (amount.isFinite()) floor(amount.coerceAtLeast(0.0) + 0.5).toInt() else 0
}

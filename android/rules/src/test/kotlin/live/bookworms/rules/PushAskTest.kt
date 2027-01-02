package live.bookworms.rules

import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.json.Json
import live.bookworms.rules.PushAsk.Place
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** How often somebody can be asked to turn on notifications: twice, whatever they do (PushAskTests on the iPhone). */
class PushAskTest {
    private val utc = ZoneId.of("UTC")
    private fun day(n: Double): Instant = Instant.ofEpochSecond(1_798_000_000).plusSeconds((n * 86_400).toLong())
    private fun PushAsk.seen(at: Place, on: Double) = seen(at, day(on), utc)
    private fun PushAsk.shown(on: Double) = Place.entries.filter { shows(it, day(on), utc) }

    @Test fun `it leaves Home for a better place and keeps its days`() {
        var ask = PushAsk().seen(Place.Home, 0.0)
        assertEquals(Place.entries, ask.shown(0.0))
        ask = ask.seen(Place.Chat, 0.1)
        assertEquals(listOf(Place.Chat), ask.shown(0.1))
        // One card, seen on three days in all.
        ask = ask.seen(Place.Chat, 1.0).seen(Place.Chat, 2.0)
        assertEquals(listOf(Place.Chat), ask.shown(2.1))
        assertEquals(emptyList<Place>(), ask.shown(3.0))
    }

    @Test fun `only one place shows the card`() {
        var ask = PushAsk()
        assertEquals(Place.entries, ask.shown(0.0))
        ask = ask.seen(Place.Club, 0.0)
        assertEquals(listOf(Place.Club), ask.shown(0.0))
        ask = ask.seen(Place.Home, 1.0)
        assertEquals(listOf(Place.Club), ask.shown(1.0))
    }

    @Test fun `not now is not now everywhere for two weeks`() {
        val ask = PushAsk().seen(Place.Home, 0.0).notNow(day(0.0))
        assertEquals(emptyList<Place>(), ask.shown(0.0))
        assertEquals(emptyList<Place>(), ask.shown(13.0))
        // Then once more, where the club is, and never on Home.
        assertEquals(listOf(Place.Club, Place.Vote, Place.Chat), ask.shown(14.0))
        assertTrue(ask.isLast)
    }

    @Test fun `the second no is for good`() {
        val ask = PushAsk().notNow(day(0.0)).seen(Place.Vote, 20.0).notNow(day(20.0))
        assertEquals(emptyList<Place>(), ask.shown(21.0))
        assertEquals(emptyList<Place>(), ask.shown(4000.0))
    }

    @Test fun `a card nobody answers goes away after three days`() {
        var ask = PushAsk().seen(Place.Home, 0.0).seen(Place.Home, 0.1).seen(Place.Home, 1.0).seen(Place.Home, 5.0)
        // Still there later on its third day.
        assertTrue(ask.shows(Place.Home, day(5.1), utc))
        assertEquals(emptyList<Place>(), ask.shown(6.0))
        assertEquals(emptyList<Place>(), ask.shown(18.0))
        assertEquals(listOf(Place.Club, Place.Vote, Place.Chat), ask.shown(19.0))
        ask = ask.seen(Place.Club, 19.0).seen(Place.Club, 20.0).seen(Place.Club, 21.0)
        assertEquals(emptyList<Place>(), ask.shown(22.0))
        assertEquals(emptyList<Place>(), ask.shown(4000.0))
    }

    @Test fun `a day is the phone's own, and a card that isn't shown isn't seen`() {
        val evening = Instant.parse("2026-12-28T03:00:00Z")
        val chicago = ZoneId.of("America/Chicago")
        val ask = PushAsk().seen(Place.Club, evening, chicago).seen(Place.Club, evening + Duration.ofHours(2), chicago)
        assertEquals(1, ask.days)
        assertEquals(2, ask.seen(Place.Club, evening + Duration.ofHours(4), chicago).days)
        assertEquals(ask, ask.seen(Place.Vote, evening, chicago))
    }

    @Test fun `it's the same after the app was closed`() {
        val ask = PushAsk().notNow(day(0.0)).seen(Place.Vote, 20.0)
        assertEquals(ask, Json.decodeFromString<PushAsk>(Json.encodeToString(ask)))
    }
}

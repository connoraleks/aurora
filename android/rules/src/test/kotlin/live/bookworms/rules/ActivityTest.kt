package live.bookworms.rules

import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.double
import org.junit.Test

/** Which line of the feed a day of reading is, as the website and the iPhone say it. */
class ActivityTest {
    @Serializable
    private data class Kept(val index: Int, val gain: Double?)

    @Serializable
    private data class Logs(val logs: List<List<JsonPrimitive>>, val zone: String, val limit: Int = 20)

    private fun List<List<JsonPrimitive>>.logs() = map { (user, book, percent, at) -> Activity.Log(percent.double, at.content, user.contentOrNull, book.contentOrNull) }

    @Test fun `one line for a friend, a book and a day`() =
        replay<Logs, List<Kept>>("activity-days") { asked -> Activity.collapse(asked.logs.logs(), asked.zone, asked.limit).map { Kept(it.index, it.gain) } }

    @Serializable
    private data class Gained(val gain: Double?, val percent: Double)

    @Test fun `how far they came that day`() = replay<Gained, String?>("activity-gain") { Activity.gain(it.gain, it.percent) }

    @Serializable
    private data class Saved(val saves: List<List<JsonPrimitive>>, val zone: String, val limit: Int = 20)

    @Serializable
    private data class Line(val index: Int, val count: Int, val says: String)

    @Test fun `quotes saved in a day are one line`() = replay<Saved, List<Line>>("activity-quotes") { asked ->
        Activity.quotes(asked.saves.map { (user, book, at) -> Activity.Save(at.content, user.contentOrNull, book.contentOrNull) }, asked.zone, asked.limit).map { Line(it.index, it.count, Activity.quoteVerb(it.count)) }
    }

    @Serializable
    private data class Finishes(val logs: List<List<JsonPrimitive>>, val cards: List<List<String>>)

    @Test fun `a finish shows once`() = replay<Finishes, List<Int>>("activity-cards") { asked -> Activity.withoutCards(asked.logs.logs(), asked.cards.map { (user, book) -> user to book }.toSet()) }

    @Serializable
    private data class Noted(val at: String, val now: String)

    @Test fun `when it was written`() = replay<Noted, String>("note-time") { Days.noteTime(Instant.parse(it.at), Instant.parse(it.now), ZoneId.of("UTC")) }
}

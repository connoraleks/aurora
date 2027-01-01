package live.bookworms.rules

import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** A duel between two friends, as the website says it. */
class DuelTest {
    private fun metric(key: String) = DuelMetric.of(key)!!

    @Serializable
    private data class About(val metric: String, @SerialName("length_days") val days: Int?, val book: String?)

    @Test fun `what it's about`() = replay<About, String>("duel-titles") { duel(it.metric, it.days).title(it.book) }

    private fun duel(key: String, days: Int?) = Duel("d", "sam", "ana", metric(key), null, days, DuelStatus.Active, null, null, null, null)

    @Serializable
    private data class Score(val metric: String, val score: Double?)

    @Test fun `a score`() = replay<Score, String>("duel-scores") { metric(it.metric).says(it.score) }

    @Serializable
    private data class Ends(val ends: String, val now: String)

    @Test fun `how long it has`() = replay<Ends, String>("duel-time-left") { Duels.timeLeft(Days.instant(it.ends), Instant.parse(it.now)) }

    @Serializable
    private data class Row(
        val id: String, @SerialName("challenger_id") val challenger: String, @SerialName("opponent_id") val opponent: String, val metric: String, @SerialName("book_id") val book: String?, @SerialName("length_days") val days: Int?,
        val status: String, @SerialName("ends_at") val ends: String?, @SerialName("challenger_score") val theirs: Double?, @SerialName("opponent_score") val answers: Double?, @SerialName("winner_id") val winner: String?,
    )

    @Serializable
    private data class Asked(val duel: Row, val viewer: String, val now: String)

    @Serializable
    private data class Side(val otherId: String, val iChallenged: Boolean, val mine: Double, val theirs: Double?, val outcome: String?, val line: String)

    @Test fun `from one side`() = replay<Asked, Side>("duel-sides") { one ->
        val duel = one.duel.run { Duel(id, challenger, opponent, metric(metric), book, days, DuelStatus.of(status)!!, ends, theirs, answers, winner) }
        duel.side(one.viewer, "Ana", Instant.parse(one.now)).let { Side(duel.otherId(one.viewer), it.iChallenged, it.mine, it.theirs, it.ended?.name?.lowercase(), it.line) }
    }

    /** As the iPhone draws them: a race goes to the end of the book, and otherwise who's ahead has the whole bar. */
    @Test fun `how long the bars are`() {
        fun bars(key: String, mine: Double, theirs: Double?) = duel(key, 7).copy(challengerScore = mine, opponentScore = theirs).let { duel -> duel.side("sam", "Ana", Instant.EPOCH).let { duel.metric.share(it.mine, it) to it.theirs?.let { score -> duel.metric.share(score, it) } } }
        assertEquals(0.5f to 1f, bars("pages", 20.0, 40.0))
        assertEquals(1f to 0.25f, bars("days", 4.0, 1.0))
        assertEquals(0f to 0f, bars("days", 0.0, 0.0))
        assertEquals(0.2f to 0.4f, bars("finish", 20.0, 40.0))
        assertEquals(0.2f to null, bars("finish", 20.0, null))
    }

    @Test fun `what the database says to it, as a sentence`() {
        assertEquals("You already have a duel going with them.", Duels.says("you already have a duel going with them"))
        assertEquals("${"A".repeat(120)}.", Duels.says("A".repeat(120)))
        assertNull(Duels.says(""))
        assertNull(Duels.says("a".repeat(121)))
    }

    @Test fun `one this version doesn't know`() {
        assertNull(DuelMetric.of("chapters"))
        assertNull(DuelStatus.of("declined"))
    }
}

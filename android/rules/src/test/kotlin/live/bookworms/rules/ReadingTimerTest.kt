package live.bookworms.rules

import java.time.Instant
import kotlinx.serialization.Serializable
import org.junit.Test

class ReadingTimerTest {
    @Serializable
    data class Timed(val startedAt: String, val pausedAt: String?, val pausedSeconds: Int, val now: String)

    @Serializable
    data class Answer(val seconds: Int, val minutes: Int?)

    @Test
    fun `times a sitting like the website`() = replay<Timed, Answer>("timer-elapsed") {
        val seconds = ReadingTimer.elapsed(Instant.parse(it.startedAt), it.pausedAt?.let(Instant::parse), it.pausedSeconds, Instant.parse(it.now))
        Answer(seconds, ReadingTimer.minutes(seconds))
    }

    @Serializable
    data class Fill(val minutes: Int?, val note: String)

    @Test
    fun `fills a sitting in, or asks when it ran too long`() =
        replay<Int?, Fill>("timer-fill") { asked -> ReadingTimer.logFill(asked).let { Fill(it.minutes, it.note) } }

    @Test
    fun `uses the website's words`() = replay<String, Map<String, String>>("timer-words") {
        with(ReadingTimer.Words) {
            mapOf("start" to START, "pause" to PAUSE, "resume" to RESUME, "stop" to STOP, "discard" to DISCARD, "paused" to PAUSED, "timeRead" to TIME_READ)
        }
    }
}

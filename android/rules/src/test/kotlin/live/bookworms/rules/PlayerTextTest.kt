package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PlayerTextTest {
    @Serializable
    data class Word(val text: String, val x0: Double, val x1: Double, val height: Double)

    @Test
    fun `puts a row back together like the website`() =
        replay<List<Word>, String>("player-rows") { row -> PlayerText.rowText(row.map { PlayerWord(it.text, it.x0, it.x1, it.height) }) }

    @Serializable
    data class Question(val chapters: String, val text: String)

    @Serializable
    data class Reading(
        val chapterTitle: String?,
        val chapterIndex: Int?,
        val chapterElapsed: Int?,
        val chapterLeft: Int?,
        val bookLeft: Int?,
        val speed: Double?,
    )

    @Serializable
    data class Answer(val chapters: List<ChaptersTest.Merged>, val reading: Reading)

    @Test
    fun `reads a player's screen like the website`() {
        val answers = cases("player-text").iterator()
        replay<Question, Answer>("player-text") { q ->
            val chapters = kotlinx.serialization.json.Json.decodeFromJsonElement(Answer.serializer(), answers.next().second).chapters
            val reading = PlayerText.read(q.text, chapters.map { Chapter(it.index, it.title, it.startPercent, it.endPercent, it.audioStart, it.audioEnd) })
            Answer(chapters, with(reading) { Reading(chapterTitle, chapterIndex, chapterElapsed, chapterLeft, bookLeft, speed) })
        }
    }

    // ChaptersTests on the iPhone.
    @Test
    fun `reads every way Audible writes the time left`() {
        for ((text, seconds) in mapOf("6h 4m left" to 21840, "6h 5s left" to 21605, "6h left" to 21600, "4m 5s left" to 245, "45s left" to 45)) {
            assertEquals(text, seconds, PlayerText.read(text).bookLeft)
        }
        assertNull(PlayerText.read("nothing left").bookLeft)
        assertNull(PlayerText.read("99999999999999h left").bookLeft)
    }

    @Test
    fun `a pause button isn't a chapter`() {
        val bare = Chapters.merge(listOf("I", "II", "30").mapIndexed { i, title -> TextChapter(title, i * 30.0) }, emptyList(), null)
        assertNull(PlayerText.read("K\t30\tII\t30", bare).chapterIndex)
    }
}

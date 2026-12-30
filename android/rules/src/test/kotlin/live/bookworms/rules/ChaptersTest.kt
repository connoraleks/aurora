package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class ChaptersTest {
    @Serializable
    data class Lists(val text: List<TextChapter>, val audio: List<AudioChapter>, val audioSeconds: Double?) {
        fun merged() = Chapters.merge(text, audio, audioSeconds)
    }

    @Serializable
    data class Merged(
        val index: Int,
        val title: String,
        val startPercent: Double,
        val endPercent: Double,
        val audioStart: Double?,
        val audioEnd: Double?,
    )

    @Serializable
    data class Question(
        val ask: String,
        val lists: String,
        val percent: Double = 0.0,
        val seconds: Double = 0.0,
        val total: Double = 0.0,
        val index: Int = 0,
        val fraction: Double = 0.0,
        val elapsed: Double? = null,
        val left: Double? = null,
        val length: Double? = null,
    )

    @Serializable
    data class Placed(val lists: Lists, val place: Double?)

    @Test
    fun `knows the same chapter by its many names`() = replay<String, String>("chapter-keys") { Chapters.key(it) }

    @Test
    fun `calls a chapter named only by its number a chapter`() = replay<List<String>, List<String>>("chapter-names") { Chapters.names(it) }

    @Test
    fun `puts the two lists together like the website`() = replay<Lists, List<Merged>>("chapters") { lists ->
        lists.merged().map { Merged(it.index, it.title, it.startPercent, it.endPercent, it.audioStart, it.audioEnd) }
    }

    @Test
    fun `finds places in chapters like the website`() {
        // The answer carries the lists it was asked about, so a case can be read on its own.
        val lists = cases("chapter-places").iterator()
        replay<Question, Placed>("chapter-places") { q ->
            val asked = kotlinx.serialization.json.Json.decodeFromJsonElement(Placed.serializer(), lists.next().second).lists
            val chapters = asked.merged()
            val place = when (q.ask) {
                "at" -> Chapters.at(chapters, q.percent)?.index?.toDouble()
                "audio" -> Chapters.audioFromPercent(chapters, q.percent, 36000.0).toDouble()
                "fromAudio" -> Chapters.percentFromAudio(chapters, q.seconds, q.total)
                "in" -> Chapters.percentIn(chapters[q.index], q.fraction)
                "time" -> Chapters.percentFromTime(
                    chapters[q.index],
                    q.left?.let { ChapterTime.Left(it) } ?: ChapterTime.Elapsed(q.elapsed ?: 0.0),
                    q.length,
                )
                else -> error(q.ask)
            }
            Placed(asked, place)
        }
    }

    @Test
    fun `takes two lengths for one recording within three percent`() =
        replay<List<Double?>, Boolean>("audio-editions") { (book, mine) -> Chapters.sameEdition(book, mine) }

    @Test
    fun `has no chapters when nothing is known`() {
        assertEquals(emptyList<Chapter>(), Chapters.merge(emptyList(), emptyList(), null))
        assertEquals(null, Chapters.at(emptyList(), 40.0))
    }
}

package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class WordsTest {
    @Serializable
    data class Question(
        val ask: String,
        val n: Int = 0,
        val one: String = "",
        val many: String? = null,
        val name: String = "",
        val items: List<String> = emptyList(),
        val word: String = "",
        val rest: String = "",
    )

    @Test
    fun `says what the website says`() = replay<Question, String>("words") {
        when (it.ask) {
            "formatCount" -> Words.formatCount(it.n)
            "counted" -> if (it.many == null) Words.counted(it.n, it.one) else Words.counted(it.n, it.one, it.many)
            "firstName" -> Words.firstName(it.name)
            "possessive" -> Words.possessive(it.name)
            "listed" -> Words.listed(it.items, it.word)
            "listedShort" -> Words.listedShort(it.items, it.rest)
            else -> error("${it.ask} isn't asked here")
        }
    }

    @Test
    fun `says a rating in stars`() = replay<Int, String>("stars", Words::formatStars)

    @Test
    fun `how much is new`() = assertEquals(listOf("1 new", "99 new", "99+ new"), listOf(1, 99, 100).map(Words::fresh))
}

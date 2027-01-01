package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

/** Cheers, counted and grouped as the website does it. */
class CheersTest {
    @Serializable
    private data class Asked(val rows: List<List<String>>, val me: String?)

    @Serializable
    private data class Counted(val cheer: String, val count: Int, val mine: Boolean)

    @Test fun `counts each kind, and says which are yours`() = replay<Asked, List<Counted>>("cheer-tally") { asked ->
        Cheers.tally(asked.rows.map { (kind, from) -> GivenCheer(kind, from) }, asked.me).map { Counted(it.cheer.key, it.count, it.mine) }
    }

    @Serializable
    private data class Given(val from: String?, val emoji: String, val at: String, val event: Long? = null, val achievement: Long? = null, val copy: String? = null, val shelf: String? = null)

    @Serializable
    private data class Group(val key: String, val at: String, val people: List<String>, val emojis: List<String>)

    @Test fun `one line for each thing cheered`() = replay<List<Given>, List<Group>>("cheer-groups") { given ->
        // Rows without anybody, of another kind, or about nothing don't get as far as here.
        val cheers = given.mapNotNull {
            ReceivedCheer(person(it.from ?: return@mapNotNull null), Cheer.of(it.emoji) ?: return@mapNotNull null, it.at, it.event?.let { id -> CheeredLog(id, 10.0) }, it.copy?.let { id -> CheeredCopy(id) }, it.achievement?.let { id -> CheeredTrophy(id, "critic") }, it.shelf?.let { id -> CheeredShelf(id, "Cozy") }).takeIf { row -> row.key != null }
        }
        Cheers.group(cheers).map { Group(it.key, it.latest.at, it.people.map(Person::id), it.cheers.map(Cheer::key)) }
    }

    private fun person(id: String) = Person(id, id, id.replaceFirstChar { it.uppercase() })

    @Test fun `who cheered`() = replay<List<String>, String>("cheer-names") { Cheers.names(it) }

    @Test fun `where you were`() = replay<Double, String?>("cheer-place") { Cheers.place(it) }

    // The website and the iPhone build these where they show them.
    @Test fun `what they cheered`() {
        val salt = FriendBook("salt", "The Salt Road")
        fun says(log: CheeredLog? = null, copy: CheeredCopy? = null) = ReceivedCheer(person("ana"), Cheer.Clap, "2026-12-30T10:00:00Z", log, copy).subject
        assertEquals("your progress in The Salt Road", says(CheeredLog(1, 99.9, salt)))
        assertEquals("your finish of The Salt Road", says(CheeredLog(1, 100.0, salt)))
        assertEquals("your Doorstopper stamp", ReceivedCheer(person("ana"), Cheer.Clap, "2026-12-30T10:00:00Z", trophy = CheeredTrophy(1, "doorstopper")).subject)
        assertEquals("your reading", says(CheeredLog(1, 100.0)))
        assertEquals("your review of The Salt Road", says(copy = CheeredCopy("c", ReviewPart.Review, salt)))
        assertEquals("your rating of The Salt Road", says(copy = CheeredCopy("c", ReviewPart.Rating, salt)))
        assertEquals("your finish of The Salt Road", says(copy = CheeredCopy("c", ReviewPart.Finish, salt)))
    }

    @Test fun `Home has one line for each thing, with everybody's first name once`() {
        val salt = FriendBook("salt", "The Salt Road")
        fun from(name: String, log: Long) = ReceivedCheer(Person(name, name, name), Cheer.Clap, "2026-12-30T10:00:00Z", CheeredLog(log, 40.0, salt))
        val lines = Cheers.lines(listOf(from("Ana Reyes", 1), from("Leo Park", 2), from("Ana Moss", 3), from("Ana Reyes", 1)).take(4))
        // Two days in one book are one line, as on the iPhone.
        assertEquals(listOf("Ana and Leo" to "your progress in The Salt Road"), lines.map { it.names to it.subject })
    }
}

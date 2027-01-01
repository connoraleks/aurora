package live.bookworms.app.clubs

import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Talk
import live.bookworms.app.library.row
import live.bookworms.rules.Comment
import live.bookworms.rules.Given
import live.bookworms.rules.LastHere
import live.bookworms.rules.Passage
import live.bookworms.rules.Tally

/** One of your clubmates' comments, or yours. */
fun said(id: String, who: String, words: String, anchor: Double, label: String? = null, at: String = "2026-12-30T10:00:00+00:00", to: String? = null, under: String? = null, given: List<Given> = emptyList()) =
    Comment(id, to, under, if (who == "you") ME else who, words, anchor, label, at, author = when (who) { "you" -> Comment.Author("sam", "Sam"); "ana" -> Comment.Author("ana", "Ana Reyes"); else -> Comment.Author("leo", "Leo Park") }, reactions = given)

/** Tidewater talks about The Salt Road, which you're 41 percent into: two open threads, a passage with a comment and emoji, and two comments further on. */
fun FakeBackend.withTalk() = apply {
    withClubs()
    books = books.filter { it.bookId != ROAD.id } + row("The Salt Road", "reading", percent = 41.0, author = "Ines Duarte", id = "salt").let { it.copy(spoilerShield = true, book = it.book.copy(id = ROAD.id)) }
    talks = mapOf("cb-salt" to Talk(
        "cb-salt", "tide", ROAD, pages = 320,
        comments = listOf(
            said("start", "ana", "That first line!", 0.0, given = listOf(Given("love", "leo"), Given("love", ME), Given("wow", "leo"))),
            said("yes", "leo", "I read it three times.", 0.0, at = "2026-12-30T11:00:00+00:00", to = "start"),
            said("map", "you", "The map is wrong, and she knows it.", 24.0, "The Harbor", at = "2026-12-30T12:00:00+00:00"),
            said("salt", "leo", "So that's what the salt is for.", 31.25, "The Harbor", at = "2026-12-31T09:00:00+00:00", under = "p-salt"),
            said("ahead", "ana", "I did not see that coming.", 68.0, "The Ferry", at = "2026-12-31T10:00:00+00:00"),
            said("end", "leo", "What an ending.", 100.0, at = "2026-12-31T11:00:00+00:00"),
        ),
        passages = listOf(Passage("p-salt", "pages", null, "The Harbor", 30.94, 31.25, "2026-12-31T09:00:00+00:00", listOf(Tally("fire", 2, mine = false), Tally("wow", 1, mine = true)))),
    ))
    lastHere = LastHere("2026-12-31T00:00:00+00:00")
    fresh = mapOf("cb-salt" to 3, "cb-Emma" to 2)
}

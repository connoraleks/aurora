package live.bookworms.app.friends

import java.time.Instant
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.FriendLog
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ReaderSummary
import live.bookworms.app.data.ReadingNow
import live.bookworms.app.data.Someone
import live.bookworms.app.data.SuggestedFriend
import live.bookworms.app.data.TheirGoal
import live.bookworms.app.data.TheirReading
import live.bookworms.app.library.row
import live.bookworms.rules.FriendBook
import live.bookworms.rules.NumbersScope
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.Person
import live.bookworms.rules.SuggestionReason

/** Made-up readers. */
fun reader(id: String, name: String, bio: String? = null, takesRequests: Boolean = true, clubs: List<String> = emptyList()) =
    Someone(Person(id, "${id}_reads", name), bio, takesRequests = takesRequests, clubs = clubs)

val SALT = FriendBook("salt", "The Salt Road", "Ines Duarte")
val EMMA = FriendBook("emma", "Emma", "Jane Austen")

val NOON: Instant = Instant.parse("2026-12-31T12:00:00Z")
fun before(minutes: Long) = NOON.minusSeconds(minutes * 60).toString()

/** Ana and Leo are friends, Ines asked you, you asked Tom, Zed is blocked, and Priya is in a club with you. */
fun FakeBackend.withPeople() = apply {
    people = listOf(
        reader("ana", "Ana Reyes", "Mostly sea stories."), reader("leo", "Leo Park"), reader("ines", "Ines Duarte"), reader("tom", "Tom Okafor"), reader("zed", "Zed Moss"),
        reader("priya", "Priya Nair", clubs = listOf("Tidewater")), reader("quiet", "Quiet Quinn", takesRequests = false),
    )
    friendIds = listOf("ana", "leo")
    askedYou = listOf("ines")
    youAsked = listOf("tom")
    blockedIds = listOf("zed")
    suggestedPeople = listOf(SuggestedFriend(people[5].person, SuggestionReason.Club, "Tidewater"))
    readers = listOf(ReadingNow(somebody("leo"), EMMA, before(18), before(1), fromLog = false))
    friendsLogs = listOf(FriendLog("ana", SALT, 62.5, before(120), 1))
    around = mapOf("ana" to before(60))
}

/** Ana lets you see her library: a book open, three read, a comic, and a shelf of favorites. */
fun FakeBackend.anaShows(change: (TheirReading) -> TheirReading = { it }) {
    people = people.map { if (it.person.id == "ana") it.copy(seesShelf = true) else it }
    val books = listOf(
        row("The Salt Road", "reading", 62.0, "Ines Duarte"), row("Emma", "finished", author = "Jane Austen", rating = 9, finished = "2026-03-02"), row("Persuasion", "finished", author = "Jane Austen", rating = 10, finished = "2026-11-20"),
        row("Low Tide", "finished", author = "Tom Hale", finished = "2025-06-01"), row("Saga", "want_to_read", author = "Brian Vaughan").let { it.copy(book = it.book.copy(comicKind = "graphic_novel")) },
    )
    readings = readings + ("ana" to change(
        TheirReading(
            books, listOf(MyShelf("f", "Favorites", "The best of them.", listOf("Persuasion", "Saga"))), summary = ReaderSummary(31, 1_204, 9, 1), goal = TheirGoal("books", 30, 12), year = 2026,
        ),
    ))
    teaser = NumbersTeaser(NumbersScope("year", 2026), 31, listOf(NumbersTeaser.Genre("fantasy", "Fantasy", 9), NumbersTeaser.Genre("romance", "Romance", 6)), NumbersTeaser.Author("Ines Duarte", 4), 4.1)
}

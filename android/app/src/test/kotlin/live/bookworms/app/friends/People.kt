package live.bookworms.app.friends

import java.time.Instant
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.FriendLog
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.QuoteSave
import live.bookworms.app.data.ReaderSummary
import live.bookworms.app.data.ReadingNow
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.data.SharedClub
import live.bookworms.app.data.Someone
import live.bookworms.app.data.SuggestedFriend
import live.bookworms.app.data.TheirGoal
import live.bookworms.app.data.TheirReading
import live.bookworms.app.library.row
import live.bookworms.rules.BookGift
import live.bookworms.rules.Cheer
import live.bookworms.rules.CheeredCopy
import live.bookworms.rules.CheeredLog
import live.bookworms.rules.FriendBook
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.NumbersScope
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.Person
import live.bookworms.rules.ReceivedCheer
import live.bookworms.rules.ReviewPart
import live.bookworms.rules.SuggestionReason
import live.bookworms.rules.Trophy

/** Made-up readers. */
fun reader(id: String, name: String, bio: String? = null, takesRequests: Boolean = true, clubs: List<SharedClub> = emptyList()) =
    Someone(Person(id, "${id}_reads", name), bio, takesRequests = takesRequests, clubs = clubs)

val SALT = FriendBook("salt", "The Salt Road", "Ines Duarte")
val EMMA = FriendBook("emma", "Emma", "Jane Austen")

val NOON: Instant = Instant.parse("2026-12-31T12:00:00Z")
fun before(minutes: Long) = NOON.minusSeconds(minutes * 60).toString()

/** Ana and Leo are friends, Ines asked you, you asked Tom, Zed is blocked, and Priya is in a club with you. */
fun FakeBackend.withPeople() = apply {
    people = listOf(
        reader("ana", "Ana Reyes", "Mostly sea stories."), reader("leo", "Leo Park"), reader("ines", "Ines Duarte"), reader("tom", "Tom Okafor"), reader("zed", "Zed Moss"),
        reader("priya", "Priya Nair", clubs = listOf(SharedClub("tide", "Tidewater"))), reader("quiet", "Quiet Quinn", takesRequests = false),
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

val COPPER = FriendBook("copper", "The Copper Orchard", "Tom Hale")

/** Ana finished one and wrote about it, Leo rated one, Ana saved two quotes, and Leo cheered you on twice. */
fun FakeBackend.withActivity() = apply {
    withPeople()
    val (ana, leo) = listOf("ana", "leo").map(::somebody)
    reviewed = listOf(
        ReviewCard("r-ana", ana, COPPER, "finished", before(60), rating = 9, review = "I read it twice.", finishedOn = "2026-12-31", cheers = listOf(GivenCheer("clap", "leo"))),
        ReviewCard("r-leo", leo, EMMA, "finished", before(60 * 30), rating = 7, finishedOn = "2026-12-30"),
    )
    friendsLogs = listOf(
        FriendLog("ana", COPPER, 100.0, before(61), 9), FriendLog("ana", SALT, 62.5, before(120), 8), FriendLog("ana", SALT, 60.0, before(130), 7), FriendLog("ana", SALT, 50.0, before(60 * 26), 6),
        FriendLog("leo", EMMA, 100.0, before(60 * 31), 5),
    )
    quotesSaved = listOf(QuoteSave("q2", before(90), ana, SALT), QuoteSave("q1", before(95), ana, SALT))
    cheersGot = listOf(ReceivedCheer(leo, Cheer.Fire, before(30), log = CheeredLog(77, 40.0, EMMA)), ReceivedCheer(ana, Cheer.Party, before(60 * 50), copy = CheeredCopy("mine", ReviewPart.Review, SALT)))
}

/** Some of each metal, with and without levels, two of them with a keepsake, and a few still to earn. */
fun stamps(): List<Trophy> {
    fun one(key: String, category: String, steps: List<Int>, value: Double, reached: Int, at: String?) = Trophy(key, category, steps, value = value, levels = (1..reached).toList(), earnedAt = at)
    return listOf(
        one("bookworm", "milestones", listOf(1, 5, 25, 50, 100), 31.0, 3, "2026-12-20T10:00:00Z"), one("page_turner", "milestones", listOf(1_000, 10_000, 50_000), 9_120.0, 1, "2026-03-02T10:00:00Z"), one("on_a_roll", "milestones", listOf(7, 30, 100), 4.0, 0, null),
        one("doorstopper", "range", listOf(1), 1.0, 1, "2026-12-12T10:00:00Z"), one("explorer", "range", listOf(5, 10), 10.0, 2, "2026-11-30T10:00:00Z"), one("time_traveller", "range", listOf(1), 0.0, 0, null),
        one("critic", "social", listOf(1, 10, 50), 3.0, 1, "2026-05-01T10:00:00Z"), one("duelist", "competition", listOf(1, 10), 0.0, 0, null), one("night_owl", "hidden", listOf(1), 1.0, 1, "2026-01-05T10:00:00Z"),
    )
}

/** How a friend's book can be sent to Ana, as the website says it. */
fun giftOf(url: String = "https://bookshop.org/book/9781635577808") =
    BookGift(listOf(BookGift.Choice("bookshop", "Print book", "Bookshop.org", "B", "Your message is printed on the packing slip", url)), "Ana isn't told you looked. You buy from the store.")

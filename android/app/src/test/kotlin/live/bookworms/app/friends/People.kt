package live.bookworms.app.friends

import java.time.Instant
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.FriendLog
import live.bookworms.app.data.ReadingNow
import live.bookworms.app.data.Someone
import live.bookworms.app.data.SuggestedFriend
import live.bookworms.rules.FriendBook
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
    readers = listOf(ReadingNow("leo", EMMA, before(18), before(1), fromLog = false))
    friendsLogs = listOf(FriendLog("ana", SALT, 62.5, before(120)))
    around = mapOf("ana" to before(60))
}

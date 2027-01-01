package live.bookworms.app.friends

import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.rules.BuddyMember
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddyRole
import live.bookworms.rules.BuddySchedule
import live.bookworms.rules.BuddyWeek
import live.bookworms.rules.ScheduleChapter
import live.bookworms.rules.SpaceBook

/** Chapters 1 to [count], all as long. */
fun chaptersOf(count: Int) = List(count) { ScheduleChapter("Chapter ${it + 1}", (it + 1) * 100.0 / count) }

/** Somebody in one, or you. */
fun FakeBackend.buddy(id: String, percent: Double? = 0.0, role: BuddyRole = BuddyRole.Reader, joined: Boolean = true, rating: Int? = null) =
    BuddyMember(if (id == ME) you else somebody(id), joined, role, percent, rating != null, rating)

/** One of a book with these [members]. Your own part in it is read from yours among them. */
fun buddyRead(id: String, book: SpaceBook, vararg members: BuddyMember, starts: String? = null, ends: String? = null, weeks: List<BuddyWeek> = emptyList(), invitedBy: String? = null, ended: Boolean = false): BuddyRead {
    val you = members.single { it.person.id == ME }
    return BuddyRead(id, ended, starts, ends, you.joined, you.role, invitedBy, book, weeks, members.toList())
}

/**
 * You read The Salt Road with Ana, who's ahead, and Leo is invited: four weeks from Monday, December 21, of which
 * the second is on. And Ana asks you into Emma, where Priya is too.
 */
fun FakeBackend.withBuddies() = apply {
    withPeople()
    itIs = NOON
    buddyReads = listOf(
        buddyRead(
            "b-salt", ROADS, buddy(ME, 41.0, BuddyRole.Host), buddy("ana", 62.5), buddy("leo", joined = false),
            starts = "2026-12-21", ends = "2027-01-17", weeks = BuddySchedule.split("2026-12-21", "2027-01-17", chaptersOf(20)),
        ),
        buddyRead("b-emma", EMMAS, buddy(ME, joined = false), buddy("ana", 10.0, BuddyRole.Host), buddy("priya", 35.0), invitedBy = "Ana Reyes"),
    )
}

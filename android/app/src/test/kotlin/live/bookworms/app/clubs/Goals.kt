package live.bookworms.app.clubs

import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.GoalRow
import live.bookworms.app.data.ME
import live.bookworms.rules.ClubGoal
import live.bookworms.rules.Quest

/** What Tidewater reads toward this year, 2026: 60 books, of which three of its four members finished 18. */
val SIXTY = GoalRow(
    2026, ClubGoal.Goal(ClubGoal.Kind.Books, 60, 18, 2026), members = 4, contributors = 3, mine = 4,
    leaders = listOf(GoalRow.Added("ana", 9), GoalRow.Added("leo", 5), GoalRow.Added(ME, 4)),
)

/** Next year's. */
val PAGES = GoalRow(2027, ClubGoal.Goal(ClubGoal.Kind.Pages, 50_000, 0, 2027), members = 4, mine = 0)

internal fun FakeBackend.withGoal(vararg rows: GoalRow = arrayOf(SIXTY)) = apply {
    withClubs()
    goals = mapOf("tide" to rows.toList())
}

/** Two a club is in the middle of. */
internal val UNDERWAY = listOf(
    Quest("q-dec", pages = true, month = "2026-12-01", bookTitle = null, target = 1_200, earned = false, progress = 640, readers = 3, mine = 27),
    Quest("q-road", pages = false, month = null, bookTitle = "The Salt Road", target = 50, earned = false, progress = 1, readers = 3),
)

/** It's on December's, and did November's and the one about Persuasion. */
internal fun FakeBackend.withQuests() = apply {
    quests = mapOf("tide" to listOf(
        Quest("q-dec", pages = true, month = "2026-12-01", bookTitle = null, target = 1_200, earned = false),
        Quest("q-nov", pages = true, month = "2026-11-01", bookTitle = null, target = 900, earned = true),
        Quest("q-half", pages = false, month = null, bookTitle = "Persuasion", target = 50, earned = true),
    ))
}

package live.bookworms.app.clubs

import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.LATELY
import live.bookworms.app.data.ME
import live.bookworms.app.data.Poll
import live.bookworms.app.data.PollOption
import live.bookworms.app.data.PollVote

private fun options(poll: String, vararg labels: String) = labels.mapIndexed { at, label -> PollOption("$poll-$at", label) }

/** What Tidewater asks itself: Ana when to meet, you what to eat, and Leo asked something that's over. You voted in none but the last. */
fun FakeBackend.withPolls() = apply {
    withClubs()
    polls = mapOf("tide" to listOf(
        Poll("p-when", "When should we meet in February?", many = true, options("p-when", "Saturday afternoons", "Sunday evenings", "A weeknight"), listOf(PollVote("p-when-0", "ana"), PollVote("p-when-0", "leo"), PollVote("p-when-1", "leo")), somebody("ana"), "ana"),
        Poll("p-cake", "What should I bring?", many = false, options("p-cake", "Cake", "Cheese"), listOf(PollVote("p-cake-1", "leo")), you, ME),
        Poll("p-old", "Hardcover or paperback?", many = false, options("p-old", "Hardcover", "Paperback"), listOf(PollVote("p-old-1", "ana"), PollVote("p-old-1", ME), PollVote("p-old-0", "leo")), somebody("leo"), "leo", closedAt = LATELY),
    ))
}

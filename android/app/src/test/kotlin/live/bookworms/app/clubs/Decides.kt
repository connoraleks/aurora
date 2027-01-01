package live.bookworms.app.clubs

import live.bookworms.app.data.BroughtList
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.LATELY
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.OthersWishes
import live.bookworms.app.data.Poll
import live.bookworms.app.data.PollOption
import live.bookworms.app.data.PollVote
import live.bookworms.app.data.Wish
import live.bookworms.app.library.row
import live.bookworms.rules.FoundBook
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow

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

private fun wish(id: String, title: String, author: String, vararg by: String, inClub: Boolean = false, nominated: Boolean = false) = Wish("k-$id", SpaceBook("b-$id", title, listOf(author)), by.toList(), inClub, nominated)
private fun wished(id: String, title: String, author: String, reason: String = "") = Suggestion("k-$id", "b-$id", FoundBook(title, authors = listOf(author), bookId = "b-$id", pageCount = 320), reason)

/**
 * Tidewater's wishlists: Ana brought what she wants to read, Leo a shelf of his, and somebody who isn't in
 * the club anymore one too. You have two shelves, and brought [yours]: nothing, if that's null.
 */
fun FakeBackend.withWishes(yours: BroughtList? = null) = apply {
    withClubs()
    books = listOf(row("Piranesi", "want_to_read", author = "Susanna Clarke", id = "piranesi").let { it.copy(book = it.book.copy(id = "b-piranesi")) }, row("Kindred", "want_to_read", id = "kindred"), row("The Salt Road", "reading", id = "road"), row("Emma", "finished", id = "emma"))
    mine = listOf(MyShelf("s-sea", "Sea stories", books = listOf("road", "emma")), MyShelf("s-gift", "For the winter", books = listOf("kindred")))
    brought = mapOf("tide" to listOfNotNull(BroughtList("ana"), BroughtList("leo", "s-leo"), BroughtList("elsewhere"), yours))
    wishes = mapOf("tide" to listOf(
        wish("piranesi", "Piranesi", "Susanna Clarke", "ana", "leo", *listOfNotNull(yours?.userId).toTypedArray(), nominated = true),
        wish("hild", "Hild", "Nicola Griffith", "ana", "leo"), wish("persuasion", "Persuasion", "Jane Austen", "leo", "ana", inClub = true), wish("icebound", "Icebound", "Andrea Pitzer", "leo", "elsewhere"),
    ))
    othersWishes = OthersWishes(
        listOf(
            SuggestionRow("wishes", "You might like these", "From the others' lists, going by what you've read", listOf(wished("matrix", "Matrix", "Lauren Groff", "Because you read Hild"))),
            SuggestionRow("member", "Ana Reyes wants to read", items = listOf(wished("matrix", "Matrix", "Lauren Groff"), wished("circe", "Circe", "Madeline Miller"))),
            SuggestionRow("member", "Leo Park wants to read", "And 1 already in your library", listOf(wished("dune", "Dune", "Frank Herbert"))),
        ),
        privacy = "Everyone in the club sees what's on it, private books aside.",
    )
}

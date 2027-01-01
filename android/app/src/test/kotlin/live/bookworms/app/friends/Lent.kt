package live.bookworms.app.friends

import live.bookworms.app.data.FakeBackend
import live.bookworms.app.library.row
import live.bookworms.rules.Borrowing
import live.bookworms.rules.CopyState
import live.bookworms.rules.FreeToSend
import live.bookworms.rules.FriendCopy
import live.bookworms.rules.Loan
import live.bookworms.rules.LoanRequest
import live.bookworms.rules.MyCopy
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Waiter

val COMET = SpaceBook("book-comet", "The Paper Comet", listOf("Bea Strand"))
val LANTERN = SpaceBook("book-lantern", "Lantern Season", listOf("Odile Marsh"))
val PEAR = SpaceBook("book-pear", "The Clockwork Pear", listOf("Piet Arden"))
val ORCHARD = SpaceBook("book-orchard", "The Glass Orchard", listOf("Ida Renn"))

fun FakeBackend.request(id: String, who: String?, words: String? = null, daysAgo: Long = 2) = LoanRequest(id, who?.let(::somebody), before(daysAgo * 24 * 60), words)
fun FakeBackend.waiter(who: String?, me: Boolean = false, daysAgo: Long = 2) = Waiter(if (me) you else who?.let(::somebody), me, before(daysAgo * 24 * 60))

/**
 * Of yours, The Paper Comet is home and Ana asked for it, and Lantern Season is out with Leo, a third in, until
 * January 9. You have Leo's Clockwork Pear until January 2. Ana would lend The Glass Orchard, and her Salt Road is
 * out with Priya, with you second in line.
 */
fun FakeBackend.withLending() = apply {
    withPeople()
    itIs = NOON
    books = books.filter { it.id !in setOf("comet", "lantern", "pear", "tide") } + listOf(
        row("The Paper Comet", "finished", 100.0, "Bea Strand", id = "comet"), row("Lantern Season", "finished", 100.0, "Odile Marsh", id = "lantern"),
        row("The Clockwork Pear", "reading", 30.0, "Piet Arden", id = "pear"), row("Tide Charts", "finished", 100.0, "Wren Ellis", id = "tide"),
    )
    lending = listOf(
        MyCopy("lantern", LANTERN, true, 28, null, false, Loan("l-lantern", somebody("leo"), "2027-01-09", false, 34.0)),
        MyCopy("comet", COMET, true, 28, "Signed, please keep the jacket on", waiting = listOf(request("r-ana", "ana", "No rush, any time after the holidays"))),
    )
    borrowing = listOf(
        Borrowing("l-pear", true, "leo-pear", somebody("leo"), PEAR, PEAR.id, "2027-01-02", note = "Signed"),
        Borrowing("r-salt", false, "ana-salt", somebody("ana"), ROADS),
    )
    friendsLend = listOf(
        FriendCopy("leo-pear", somebody("leo"), PEAR, CopyState.Out, 28, "2027-01-02", withMe = true),
        FriendCopy("ana-orchard", somebody("ana"), ORCHARD, CopyState.Home, 28),
        FriendCopy("ana-salt", somebody("ana"), ROADS, CopyState.Out, null, "2027-01-06", false, somebody("priya"), 62.0, listOf(waiter(null, daysAgo = 4), waiter(null, me = true)), "r-salt"),
    )
    freeToSend = listOf(FreeToSend(EMMAS, ebook = true, audiobook = true), FreeToSend(SpaceBook("machine", "The Time Machine", listOf("H. G. Wells")), ebook = true, audiobook = false))
}

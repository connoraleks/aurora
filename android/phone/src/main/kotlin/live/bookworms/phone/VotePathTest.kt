package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * A club picks its next book. One who runs it starts a round with what both want and puts one forward, and
 * another puts one forward they looked up. Both rank them, and the second one changes their mind, which decides
 * it. Once voting closes both see what won, and it waits as the club's next. A stranger is handed none of it and can't vote.
 */
@RunWith(AndroidJUnit4::class)
class VotePathTest : PhoneTest() {
    private val runner = reader("running")
    private val voter = reader("ranking")
    private val stranger = reader("stranger")

    @Test fun aClubPicksItsNextBook() {
        val club = clubOfTwo(CLUB, BOOK, runner, voter)
        for (who in listOf(runner, voter)) asks("POST", "rest/v1/club_wishlists", JSONObject(mapOf("club_id" to club)), who)

        signIn(runner)
        toTheVote("None open")
        phone.tap("Start with 1 book")
        phone.fill("Round name (optional)", ROUND)
        phone.closeKeyboard()
        phone.close("Start")
        phone.reaches(By.text("On 2 wishlists"))
        phone.tap(By.desc("Nominate $THEIRS"))
        phone.until("it isn't in the vote") { nominated(club, voter) == listOf(SHARED, THEIRS) }
        phone.reaches(By.text("1 of 2 has nominated. Waiting on $VOTER."), Direction.UP)
        leave()

        signIn(voter)
        toTheVote("Nominations open")
        phone.tap("Nominate a book")
        // It's in nobody's library, and comes from the website's catalog (e2e/outside-world.mjs).
        phone.fill("Search for a book", "salt road")
        phone.tap(FOUND)
        phone.fill("Why this one? (optional)", WHY)
        phone.closeKeyboard()
        // The page under the sheet has a button of that name too.
        phone.tap(By.clickable(true).hasDescendant(By.text("Nominate")).hasAncestor(By.hasDescendant(By.text("Why this one? (optional)"))))
        phone.doesNotSee(By.text("Why this one? (optional)"))
        phone.until("it isn't in the vote") { nominated(club, runner) == listOf(SHARED, THEIRS, FOUND) }
        phone.reaches(By.text("Everyone has nominated."))
        leave()

        signIn(runner)
        toTheVote("Nominations open")
        phone.reaches(By.text("“$WHY”"))
        phone.tap("Open voting")
        phone.sees("Open voting on these 3 books?")
        phone.tap(By.clickable(true).hasDescendant(By.text("Open voting")).hasAncestor(By.hasDescendant(By.text("Cancel"))))
        for ((at, title) in listOf(THEIRS, SHARED, FOUND).withIndex()) phone.tap(By.desc("Put $title in place ${at + 1}"))
        phone.tap("Cast my vote")
        phone.reaches(By.text("Your vote is in"), Direction.UP)
        assertEquals("What they sent", listOf(THEIRS, SHARED, FOUND), ballots(club, runner).single())
        leave()

        signIn(voter)
        toTheVote("Voting is open")
        for ((at, title) in listOf(FOUND, SHARED).withIndex()) phone.tap(By.desc("Put $title in place ${at + 1}"))
        phone.tap("Cast my vote")
        // Only their own: how anybody else voted is nobody's to see.
        phone.until("their vote isn't there") { ballots(club, voter) == listOf(listOf(FOUND, SHARED)) }
        phone.tap("Change my vote")
        phone.tap(By.desc("Move $FOUND"), Direction.UP)
        phone.tap("Move down")
        phone.tap("Save my new order")
        phone.until("their new order isn't there") { ballots(club, voter) == listOf(listOf(SHARED, FOUND)) }
        phone.reaches(By.text("Everyone has voted."))
        val round = all("book_rounds?select=id&club_id=eq.$club", voter).single().getString("id")
        assertRefused("Somebody who doesn't run the club closed it") { asks("POST", "rest/v1/rpc/advance_round", JSONObject(mapOf("p_round" to round, "p_from" to "voting")), voter) }
        val books = all("round_nominations?select=id&round_id=eq.$round", voter).map { it.getString("id") }
        assertRefused("A stranger voted") { asks("POST", "rest/v1/round_ballots", JSONObject(mapOf("round_id" to round, "ranking" to JSONArray(books))), stranger) }
        assertEquals("What a stranger is handed", listOf("[]", "[]", "[]"), listOf("book_rounds?club_id=eq.$club", "round_nominations?round_id=eq.$round", "round_ballots?round_id=eq.$round").map { asks("GET", "rest/v1/$it", reader = stranger).trim() })
        leave()

        signIn(runner)
        toTheVote("Voting is open")
        phone.tap("Close voting")
        phone.sees("Close voting and pick the winner?")
        phone.tap(By.clickable(true).hasDescendant(By.text("Close voting")).hasAncestor(By.hasDescendant(By.text("Cancel"))))
        phone.reaches(By.text("$SHARED won"), Direction.UP)
        phone.reaches(phone.button("Start $SHARED"))
        phone.reaches(By.text("5 points, 1 first place"))
        assertEquals("What's next", listOf(SHARED), all("club_books?select=book:books(title)&status=eq.upcoming&club_id=eq.$club", voter).map { it.getJSONObject("book").getString("title") })
        leave()

        signIn(voter)
        toTheVote("None open")
        phone.reaches(By.text("$SHARED won"))
        phone.reaches(By.text("It's up next"))
        leave()
    }

    /** From Home to the club's vote, which the way there [says] is so far. */
    private fun toTheVote(says: String) {
        phone.tap(By.text("Reading $BOOK"))
        phone.reaches(By.text(says))
        phone.tap("Vote")
        phone.sees("Pick the next book")
    }

    private fun assertRefused(what: String, ask: () -> Unit) = assertTrue(what, runCatching(ask).exceptionOrNull()?.message.orEmpty().contains(Regex(": 40[0-9] ")))

    /** The titles in the club's vote, the first one first. */
    private fun nominated(club: String, seenBy: Reader) =
        all("round_nominations?select=book:books(title),round:book_rounds!inner(club_id)&round.club_id=eq.$club&order=created_at", seenBy).map { it.getJSONObject("book").getString("title") }

    /** Every vote [seenBy] is handed, as titles in their order. */
    private fun ballots(club: String, seenBy: Reader): List<List<String>> {
        val titles = all("round_nominations?select=id,book:books(title),round:book_rounds!inner(club_id)&round.club_id=eq.$club", seenBy).associate { it.getString("id") to it.getJSONObject("book").getString("title") }
        return all("round_ballots?select=ranking,round:book_rounds!inner(club_id)&round.club_id=eq.$club", seenBy).map { its -> its.getJSONArray("ranking").let { order -> List(order.length()) { titles.getValue(order.getString(it)) } } }
    }

    private companion object {
        /** As reader.mjs named them, by their first name as a club does. */
        const val VOTER = "Barnaby"
        const val BOOK = "The Weathervane"
        const val SHARED = "Amber Cartography"
        const val THEIRS = "Nightjar Street"
        const val FOUND = "The Salt Road"
        const val CLUB = "Lantern Row"
        const val ROUND = "February pick"
        const val WHY = "We keep saying we'd read it."
    }
}

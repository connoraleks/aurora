package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextReplacement
import androidx.test.espresso.Espresso
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BroughtList
import live.bookworms.app.data.ME
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.data.VoteRound
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import live.bookworms.rules.FoundBook
import live.bookworms.rules.VoteStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** The page to pick the next book on, while nobody votes yet. */
class VotePageTest : OnVote() {
    private fun nominating(role: ClubRole = ClubRole.Owner) {
        service.withVote(VoteStatus.Nominating)
        role(role)
        open()
        appears("February pick")
    }

    private fun none(role: ClubRole = ClubRole.Owner) {
        service.withVote(VoteStatus.Nominating)
        change { null }
        role(role)
        open()
        appears("Orlando")
    }

    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun write(name: String, words: String) = field(name).performTextReplacement(words)
    private fun tick(title: String) = page.onNode(isToggleable() and hasContentDescription("Vote on $title"))
    private fun search() = appears("Search for a book")
    private fun nominate() = dialog("Nominate")
    private fun more(choice: String) {
        called("More for this round").press()
        page.waitForIdle()
        pick(choice)
    }

    // What's in it

    @Test fun `it says what to do, what's in it, who put it there and why`() {
        nominating()
        for (words in listOf(
            "Nominate, rank, and let the count decide.", "Suggest up to 2 books. Open voting when everyone's had a turn.",
            "Nominated by Ana Reyes", "“Long, but we have all winter”", "On 2 wishlists", "Nominated by Sam Rivers",
            "2 of 4 have nominated. Waiting on Leo and Former.", "1 of 2 used",
        )) assertTrue(words, has(hasText(words)))
        assertFalse("nobody's own", has(hasText("“On 2 wishlists”")))
        called("Step 1 of 3: Nominate")
        button("Nominated by Ana Reyes").press()
        button("Hild").press()
        assertEquals(listOf("person ana_reads", "book b-hild"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `somebody it can't name is a member, and leads nowhere`() {
        service.withVote(VoteStatus.Nominating)
        change { its -> its.copy(nominations = its.nominations.map { if (it.id == "n-hild") it.copy(by = null) else it }) }
        open()
        appears("Nominated by a member")
        assertFalse(has(hasText("Nominated by a member") and hasClickAction()))
        assertFalse(has(says("all winter")))
    }

    @Test fun `an empty one asks for the first`() {
        service.withVote(VoteStatus.Nominating)
        change { it.copy(nominations = emptyList()) }
        open()
        appears("No nominations yet")
        for (words in listOf("Be the first to suggest something.", "Nobody has nominated yet.", "0 of 2 used")) assertTrue(words, has(hasText(words)))
    }

    @Test fun `you take yours out at once, and somebody else's only after a question`() {
        nominating()
        called("Withdraw Circe").press()
        goes("Circe")
        called("Remove Hild").press()
        appears("Remove Hild?")
        assertTrue(has(hasText("Ana Reyes nominated it.")))
        dialog("Cancel").performClick()
        assertEquals(1, asked("withdraw").size)
        called("Remove Matrix").press()
        appears("It's here from the club's wishlists.")
        dialog("Remove").performClick()
        goes("Matrix")
        assertEquals(listOf("withdraw n-circe", "withdraw n-matrix"), asked("withdraw"))
    }

    @Test fun `a member takes out only their own, and opens nothing`() {
        nominating(ClubRole.Member)
        assertTrue(has(hasText("Suggest up to 2 books. Voting starts when Ana opens it.")))
        for (name in listOf("Remove", "Open voting")) assertFalse(name, has(hasText(name)))
        assertFalse(has(hasContentDescription("More for this round")))
        called("Withdraw Circe")
    }

    // Nominating one

    @Test fun `a book of the wishlists goes in with a tap, until yours are used`() {
        nominating()
        appears("Choose from your wishlists")
        called("Nominate Dune").press()
        until { asked("nominate") == listOf("nominate r-feb b-dune On 2 wishlists") }
        appears("You've used your nominations. Withdraw one to choose another.")
        assertTrue(has(hasText("2 of 2 used")))
        assertTrue("they're still there to see", has(hasText("On your wishlists")) && has(hasText("Orlando")))
        for (name in listOf("Nominate Orlando", "Nominate a book")) assertFalse(name, has(says(name)))
    }

    @Test fun `on one list, their name says enough`() {
        nominating()
        assertTrue("nobody knows out of how many", has(hasText("1 list", substring = true)))
        called("Nominate Orlando").press()
        until { asked("nominate") == listOf("nominate r-feb b-orlando null") }
    }

    @Test fun `without any it says how they come here, and where`() {
        service.withVote(VoteStatus.Nominating)
        service.votable = emptyMap()
        open()
        appears("When members bring a list, its books show here.")
        button("Bring your wishlist, and its books show here").press()
        service.withWishes(BroughtList(ME))
        later { model.load() }
        appears("Every book on them is already here or a club book.")
        button("See everyone's wishlists").press()
        assertEquals(listOf("wishlists of tide", "wishlists of tide"), opened)
    }

    @Test fun `any other book goes in with why`() {
        service.found = { if (it == "circe") listOf(FoundBook("Kindred", authors = listOf("Octavia E. Butler"), openLibraryId = "OL9W")) else emptyList() }
        nominating()
        button("Nominate a book").press()
        search()
        field("Search for a book").performTextReplacement("circe")
        appears("Kindred")
        assertEquals("not once you type", 1, page.onAllNodes(hasText("Choose from your wishlists")).fetchSemanticsNodes().size)
        page.onNode(hasText("Kindred") and hasClickAction()).press()
        appears("Why this one? (optional)")
        write("Why this one? (optional)", "x".repeat(501))
        appears("That's 501 characters. This can have 500.")
        nominate().assertIsNotEnabled()
        write("x".repeat(501), "It's short.")
        nominate().press()
        goes("Nominate a book")
        assertEquals("It's short.", there()!!.nominations.last().pitch)
    }

    @Test fun `what you wrote isn't lost by a slip`() {
        nominating()
        button("Nominate a book").press()
        appears("The Salt Road")
        page.onNode(hasText("The Salt Road") and hasClickAction()).press()
        appears("Why this one? (optional)")
        write("Why this one? (optional)", "Again!")
        called("Cancel").press()
        appears("Discard what you wrote?")
        dialog("Keep writing").performClick()
        fails("nominate", broken)
        nominate().press()
        appears("Couldn't nominate that book. Try again.")
        assertTrue(has(hasText("Again!")))
    }

    @Test fun `the wishlists' books come first in it, until you type`() {
        nominating()
        button("Nominate a book").press()
        search()
        assertEquals("under it and in it", 2, page.onAllNodes(hasText("Choose from your wishlists")).fetchSemanticsNodes().size)
        page.onAllNodes(hasContentDescription("Nominate Dune"))[1].press()
        until { asked("nominate") == listOf("nominate r-feb b-dune On 2 wishlists") }
        goes("Search for a book")
    }

    @Test fun `when the round ends under it, it says so and keeps what you wrote`() {
        nominating()
        button("Nominate a book").press()
        appears("The Salt Road")
        page.onNode(hasText("The Salt Road") and hasClickAction()).press()
        appears("Why this one? (optional)")
        write("Why this one? (optional)", "Again!")
        change { null }
        nominate().press()
        appears("That round was canceled.")
        assertTrue(has(hasText("Again!")))
    }

    // Moving it on

    @Test fun `opening the vote asks, and says who hasn't had a turn`() {
        nominating()
        button("Open voting").press()
        appears("Open voting on these 3 books?")
        assertTrue(has(hasText("Leo and Former haven't nominated yet. Nobody can add books while voting is open, but you can go back to nominations.")))
        dialog("Open voting").performClick()
        until { there()?.round?.status == VoteStatus.Voting }
        appears("Close voting")
        called("Step 2, Vote")
        assertFalse("nobody adds any", has(says("from your wishlists")))
    }

    @Test fun `closing it asks with who voted, and going back with what's lost`() {
        open(VoteStatus.Voting, listOf("n-circe"))
        appears("Close voting")
        button("Close voting").press()
        appears("Close voting and pick the winner?")
        assertTrue(has(hasText("2 of 4 have voted. Nobody can vote after this, and the winner becomes one of the club's books.")))
        dialog("Cancel").performClick()
        more("Back to nominations")
        appears("Go back to nominations?")
        assertTrue(has(hasText("The books stay, and everyone can add more. The 2 votes so far are cleared, since the books can change.")))
        dialog("Go back").performClick()
        appears("Open voting")
        assertEquals(listOf("reopenNominations r-feb"), asked("reopen"))
    }

    @Test fun `who you blocked has a vote like everybody`() {
        service.blockedIds += "leo"
        later { store.load() }
        open(VoteStatus.Voting, listOf("n-circe"))
        appears("Close voting")
        button("Close voting").press()
        appears("2 of 4 have voted.")
    }

    @Test fun `a question goes when the round moved on under it`() {
        nominating()
        button("Open voting").press()
        appears("Open voting on these 3 books?")
        // Another admin was first.
        change { it.copy(round = it.round.copy(status = VoteStatus.Voting)) }
        later { model.load() }
        appears("Close voting")
        goes("Open voting on these 3 books?")
        assertEquals(emptyList<String>(), asked("advance"))
        more("Cancel round")
        appears("Cancel this round?")
        change { null }
        later { model.load() }
        goes("Cancel this round?")
        service.votes += "tide" to listOf(RoundDetail(VoteRound("r-new", "March pick", VoteStatus.Nominating, 2), emptyList())) + service.votes.getValue("tide")
        later { model.load() }
        appears("No nominations yet")
        assertFalse("it was about another round", has(hasText("Cancel this round?")))
    }

    @Test fun `canceling it asks`() {
        nominating()
        more("Cancel round")
        appears("Cancel this round?")
        assertTrue(has(hasText("Its nominations and votes are deleted.")))
        dialog("Cancel round").performClick()
        appears("Start a round")
        assertEquals(listOf("cancelRound r-feb"), asked("cancel"))
    }

    @Test fun `while one step is taken there's no other`() {
        nominating()
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("advance")) held.await() }
        button("Open voting").press()
        dialog("Open voting").performClick()
        until { asked("advance").isNotEmpty() }
        called("More for this round").assertIsNotEnabled()
        called("Withdraw Circe").assertIsNotEnabled()
        held.complete(Unit)
        appears("Close voting")
        called("More for this round").assertIsEnabled()
    }

    @Test fun `what fails is said`() {
        nominating()
        fails("advance", broken)
        button("Open voting").press()
        dialog("Open voting").performClick()
        appears("Couldn't move the round on.")
        dialog("OK").performClick()
        role(ClubRole.Member)
        service.before = {}
        more("Cancel round")
        dialog("Cancel round").performClick()
        appears("Only club admins can do that.")
        dialog("OK").performClick()
        goes("Open voting")
    }

    @Test fun `you look back at the books while you vote, and the next step begins at itself`() {
        open(VoteStatus.Voting)
        appears("Tap the books in the order you want them, your favorite first.")
        called("Step 1, Nominate").press()
        appears("These are the 3 books to vote on.")
        assertTrue(has(hasText("Nominated by Ana Reyes")))
        assertEquals(true, called("Step 1, Nominate").fetchSemanticsNode().config.getOrNull(SemanticsProperties.Selected))
        assertFalse("looking changes nothing", has(hasText("Close voting")) || has(hasText("Remove")))
        turn.emulateSavedInstanceStateRestore()
        appears("These are the 3 books to vote on.")
        called("Step 2, Vote").press()
        appears("Close voting")
        called("Step 1, Nominate").press()
        later { model.goBack("r-feb") }
        appears("Open voting")
    }

    // None open

    @Test fun `who runs it starts one with the books on more than one list ticked`() {
        none()
        assertTrue(has(hasText("Pick what to vote on, from your wishlists. Everyone can add more before voting opens.")))
        assertEquals(ToggleableState.On to ToggleableState.Off, listOf("Dune", "Orlando").map { tick(it).fetchSemanticsNode().config[SemanticsProperties.ToggleableState] }.let { it[0] to it[1] })
        tick("Orlando").press()
        button("Start with 2 books").press()
        appears("Round name (optional)")
        write("Round name (optional)", "Spring")
        called("More, Nominations each").press()
        button("Start").press()
        appears("Spring")
        assertEquals(listOf("startRound tide 'Spring' 3 [b-dune, b-orlando]"), asked("startRound"))
        goes("Round name (optional)")
        // What was ticked was for that one.
        later { model.cancel(there()!!.round.id) }
        appears("Start with 1 book")
    }

    @Test fun `or with none, which members can't`() {
        none()
        tick("Dune").press()
        button("Start a round").press()
        appears("Round name (optional)")
        write("Round name (optional)", "x".repeat(121))
        appears("That's 121 characters. This can have 120.")
        button("Start").assertIsNotEnabled()
        write("x".repeat(121), "")
        fails("startRound", broken)
        button("Start").press()
        appears("Couldn't start the round. Try again.")
        called("Cancel").press()
        goes("Round name (optional)")
        button("Choose a book without a vote").press()
        assertEquals(listOf("books of tide"), opened)
    }

    @Test fun `members see what the club wants so far`() {
        none(ClubRole.Member)
        for (words in listOf("No round open", "An admin starts the next one. This is what the club wants to read so far.", "Dune")) assertTrue(words, has(hasText(words)))
        assertFalse(has(isToggleable()) || has(hasText("Choose a book without a vote")))
        service.votable = emptyMap()
        later { model.load() }
        appears("An admin can start the next round.")
    }

    // Around it

    @Test fun `without a connection it says so, and keeps what it had`() {
        service.withVote(VoteStatus.Nominating)
        fails("rounds", lost)
        open()
        appears("You're not connected. Connect to see the vote.")
        assertFalse("nobody knows that none is open", has(hasText("Start a round")))
        service.before = {}
        button("Try again").press()
        appears("February pick")
        fails("rounds", broken)
        later { model.load() }
        appears("this vote")
        assertTrue(has(hasText("February pick")))
    }

    @Test fun `out of the club it says so, and its sheets go`() {
        nominating()
        button("Nominate a book").press()
        search()
        service.clubs = service.clubs.filter { it.id != "tide" }
        service.clubPages = emptyMap()
        later { model.load() }
        appears("Club not found")
        goes("Search for a book")
    }

    @Test fun `Back leaves`() {
        nominating()
        called("Back").press()
        assertEquals(listOf("back"), opened)
    }

    @Test @Config(fontScale = 2f) fun `at the largest text everything still fits a finger`() {
        nominating()
        page.everyTargetIsBigEnough()
        change { null }
        later { model.load() }
        appears("Start with 1 book")
        page.everyTargetIsBigEnough()
        Espresso.onIdle()
    }
}

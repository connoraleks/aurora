package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.performTouchInput
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BroughtList
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.discover.Dismissals
import live.bookworms.app.discover.SeenSuggestions
import live.bookworms.app.discover.SuggestionDoors
import live.bookworms.app.discover.SuggestionParts
import live.bookworms.app.discover.Tastes
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.MyShelves
import live.bookworms.rules.ClubRole
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.VoteStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** The lists a club brings, what they share, and bringing yours. */
class WishlistsPageTest : OnTide() {
    private val shelves by lazy { MyShelves(service, yourBooks.books, { yourBooks.refresh() }, copies, ME, notes) }
    private val adding by lazy { Adding(service, yourBooks, BookActions(service, yourBooks, notes)) }
    private val parts by lazy { SuggestionParts(yourBooks, adding, Dismissals(service, notes), Tastes(service, notes), SeenSuggestions(copies, ME), notes, OpenVotes(service, adding, ME, notes)) }
    private val vote by lazy { VoteModel(service, club, store, copies, "tide", ME, notes) }
    private val model by lazy { WishlistsModel(service, club, store, "tide", ME, parts, shelves) }
    private val suggested = SuggestionDoors({ opened += "book $it" }, { opened += "like ${it.title}" }, { opened += "find" }) { opened += "awards" }

    private fun all(yours: BroughtList? = null, until: String = "Who's in") {
        service.withWishes(yours)
        inRoom { WishlistsPage(model, club, vote, clubDoors, suggested) { opened += "back" } }
        appears(until)
    }

    private fun wish(title: String) = page.onNode(hasClickAction() and hasText(title) and hasText(" of ", substring = true))
    private fun words(title: String) = wish(title).fetchSemanticsNode().config[SemanticsProperties.Text].map { it.text }
    private fun top(words: String) = page.onNode(hasText(words)).fetchSemanticsNode().positionInRoot.y
    private fun menu(name: String) = page.onNode(hasText(name) and hasClickAction() and hasAnyAncestor(isPopup()))

    @Test fun `the books they share say who wants each, and open`() {
        all()
        assertEquals(listOf("1", "Piranesi", "Susanna Clarke", "2 of 2 · Ana Reyes, Leo Park", "Nominated"), words("Piranesi"))
        assertEquals(listOf("2", "Hild", "Nicola Griffith", "2 of 2 · Ana Reyes, Leo Park"), words("Hild"))
        assertEquals("Club book", words("Persuasion").last())
        assertTrue(has(hasText("3 books")))
        wish("Hild").press()
        assertEquals(listOf("book b-hild"), opened)
        page.everyTargetIsBigEnough()
    }

    /** With a round that has Piranesi in it, and Circe of yours. */
    private fun round(status: VoteStatus = VoteStatus.Nominating) {
        val (now, last) = FakeBackend().withVote(status).votes.getValue("tide")
        service.votes = mapOf("tide" to listOf(now.copy(nominations = now.nominations.map { if (it.club) it.copy(book = SpaceBook("b-piranesi", "Piranesi", listOf("Susanna Clarke"))) else it }.filter { it.book.id != "b-hild" }), last))
    }

    @Test fun `who runs it starts a vote with the most wanted`() {
        all()
        appears("Start a vote with the top")
        assertFalse(has(says("Nominate Hild")))
        called("How many books: 5").press()
        pick("3")
        button("Start the vote").press()
        until { notes.now.value?.text == "Added to the vote." }
        assertEquals(listOf("nominateTop tide 3"), asked("nominateTop"))
        appears("From our wishlists: see nominations")
        assertEquals("Nominated", words("Hild").last())
        // None is left to add.
        assertFalse(has(says("the top")))
        button("From our wishlists: see nominations").press()
        assertEquals(listOf("vote of tide"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `while it takes nominations they go in one by one, or the most wanted`() {
        round()
        all()
        appears("Add the top")
        assertEquals("Nominated", words("Piranesi").last())
        called("Nominate Hild").press()
        goes("Nominate Hild")
        assertEquals(listOf("nominate r-feb b-hild On 2 wishlists"), asked("nominate "))
        assertEquals("Nominated", words("Hild").last())
        assertFalse("nothing is left to add", has(says("Add the top")))
        assertTrue(has(hasText("February pick: see nominations")))
    }

    @Test fun `what didn't go in is said`() {
        round()
        all()
        appears("Add the top")
        fails("nominate", broken)
        button("Add").press()
        appears("Couldn't add those books.")
        dialog("OK").press()
        goes("Couldn't add those books.")
        called("Nominate Hild").press()
        appears("Couldn't nominate that book.")
        dialog("OK").press()
        assertTrue(has(says("Nominate Hild")))
    }

    @Test fun `a member nominates, and starts nothing`() {
        all()
        appears("Start a vote")
        role(ClubRole.Member)
        later { model.load() }
        goes("Start a vote")
        round()
        later { vote.look() }
        appears("Nominate Hild")
        assertFalse(has(says("Add the top")))
    }

    @Test fun `once voting is open there's only the way to it`() {
        round(VoteStatus.Voting)
        all()
        appears("Voting is open: rank the books")
        for (words in listOf("the top", "Nominate Hild", "Suggest to")) assertFalse(words, has(says(words)))
        button("Voting is open: rank the books").press()
        assertEquals(listOf("vote of tide"), opened)
    }

    @Test fun `what suits you can go into this club's vote, and no other's`() {
        round()
        service.clubs = service.clubs.map { it.copy(role = ClubRole.Owner) }
        service.votes += "quiet" to listOf(service.votes.getValue("tide").first().let { it.copy(round = it.round.copy(id = "r-quiet")) })
        all()
        appears("Add the top")
        appears("Leo Park wants to read")
        called("More options for Dune").press()
        appears("Suggest to Tidewater")
        assertFalse(has(says("Suggest to Quiet Pages")))
        pick("Suggest to Tidewater")
        until { notes.now.value?.text == "Suggested Dune to Tidewater." }
        assertEquals(listOf("nominate r-feb b-dune From our wishlists"), asked("nominate "))
    }

    @Test fun `a vote that couldn't be asked offers nothing`() {
        fails("rounds", broken)
        all()
        assertTrue(has(hasText("Hild")))
        assertFalse(has(says("the top")) || has(says("Nominate ")))
    }

    @Test fun `a book of yours has its menu when held, another none`() {
        all()
        until { wish("Piranesi").fetchSemanticsNode().config.contains(SemanticsActions.OnLongClick) }
        assertFalse(wish("Hild").fetchSemanticsNode().config.contains(SemanticsActions.OnLongClick))
        wish("Piranesi").performTouchInput { longClick() }
        appears("Remove from library")
    }

    @Test fun `bringing one comes first until you have, and last from then on`() {
        all()
        assertTrue(has(hasText("Pick a list to bring. Everyone in the club sees what's on it, private books aside.")))
        assertTrue(top("Your wishlist") < top("Wanted by more than one of you"))
        assertFalse(has(hasText("Stop bringing it")))
        button("Bring my wishlist").press()
        appears("Want to read (2)")
        // What you've read isn't a wish anymore.
        for (one in listOf("Sea stories (1)", "For the winter (1)")) assertTrue(one, has(hasText(one)))
        pick("Sea stories (1)")
        appears("You're bringing Sea stories.")
        assertEquals(listOf("bringList tide s-sea"), asked("bringList"))
        assertTrue(top("Your wishlist") > top("Wanted by more than one of you"))
        assertTrue(has(hasText("3 of 4")))
        button("Switch list").press()
        appears("Want to read (2)")
        assertEquals(listOf(false, true, false), listOf("Want to read (2)", "Sea stories (1)", "For the winter (1)").map { menu(it).fetchSemanticsNode().config[SemanticsProperties.Selected] })
        pick("Want to read (2)")
        appears("You're bringing Want to read.")
        button("Stop bringing it").press()
        appears("Pick a list to bring.")
        page.everyTargetIsBigEnough()
    }

    @Test fun `while it's being saved nothing looks brought, and there's nothing to tap`() {
        all()
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("bringList")) held.await() }
        button("Bring my wishlist").press()
        appears("Want to read (2)")
        pick("Want to read (2)")
        page.waitForIdle()
        assertTrue(has(says("Pick a list to bring.")))
        button("Bring my wishlist").assertIsNotEnabled()
        held.complete(Unit)
        appears("You're bringing Want to read.")
    }

    @Test fun `what isn't saved is said`() {
        all()
        fails("bringList", broken)
        button("Bring my wishlist").press()
        appears("Want to read (2)")
        pick("Want to read (2)")
        appears("Couldn't share that list with the club.")
        dialog("OK").press()
        goes("Couldn't share that list with the club.")
        assertTrue(has(says("Pick a list to bring.")))
    }

    @Test fun `a shelf you don't have here is a shelf`() {
        all(BroughtList(ME, "s-other"))
        appears("You're bringing a shelf.")
    }

    @Test fun `with nothing in common it says what would help`() {
        service.withWishes()
        service.wishes = emptyMap()
        fun none(words: String) {
            later { model.load() }
            appears(words)
        }
        inRoom { WishlistsPage(model, club, vote, clubDoors, suggested) {} }
        appears("No book is on two lists yet. Bring yours to see what you share.")
        service.brought = mapOf("tide" to listOf(BroughtList("ana"), BroughtList(ME)))
        none("No book is on two lists yet. Tap + on one below and it moves up here.")
        service.brought = mapOf("tide" to listOf(BroughtList("ana")))
        none("Once two or more of you bring a list, the books you have in common show up here.")
        service.brought = emptyMap()
        none("Nobody has brought a list yet.")
    }

    @Test fun `what the others want can be wanted right there`() {
        all(BroughtList(ME))
        appears("Leo Park wants to read")
        assertTrue(has(hasText("And 1 already in your library")))
        called("Want to read Circe").press()
        until { asked("putOnClubWishlist").isNotEmpty() }
        assertEquals(listOf("putOnClubWishlist tide b-circe"), asked("putOnClubWishlist"))
        goes("Want to read Circe")
        appears("On your list")
    }

    @Test fun `why somebody's list isn't there is said`() {
        service.withWishes()
        val note = "Ana's list shows here when they share their reading with you."
        service.othersWishes = service.othersWishes.copy(rows = emptyList(), note = note)
        inRoom { WishlistsPage(model, club, vote, clubDoors, suggested) {} }
        appears(note)
    }

    @Test fun `what the others want not coming leaves the rest there`() {
        fails("othersWishes", broken)
        all()
        appears("Couldn't load what the others want to read")
        assertTrue(has(hasText("Hild")))
        service.before = {}
        button("Try again").press()
        appears("Ana Reyes wants to read")
    }

    @Test fun `who's in leads to their pages`() {
        all()
        assertTrue(has(hasText("2 of 4")))
        page.onNode(hasClickAction() and hasText("Leo Park") and hasText("@leo_reads")).press()
        assertEquals(listOf("person leo_reads"), opened)
    }

    @Test fun `what can't be asked isn't none`() {
        fails("broughtLists", broken)
        all(until = "Couldn't load the wishlists.")
        assertFalse(has(hasText("Nobody has brought a list yet.")))
        assertFalse(has(hasText("Bring my wishlist")))
        service.before = {}
        button("Try again").press()
        appears("Who's in")
        fails("wishesInCommon", broken)
        later { model.load() }
        appears("These may be out of date. Couldn't load these wishlists.")
        assertTrue(has(hasText("Hild")))
    }

    @Test fun `books in common that didn't come aren't none`() {
        fails("wishesInCommon", broken)
        all()
        appears("Couldn't load the books you share.")
        assertFalse(has(says("No book is on two lists yet.")))
    }

    @Test fun `out of the club there's nothing of it`() {
        all()
        service.clubPages -= "tide"
        service.clubs = service.clubs.filter { it.id != "tide" }
        later { model.load() }
        appears("Club not found")
        for (words in listOf("Who's in", "Hild", "Ana Reyes wants to read")) assertFalse(words, has(says(words)))
    }

    @Test @Config(fontScale = 2f) fun `with large text everything can still be tapped`() {
        round()
        all(BroughtList(ME))
        assertEquals(listOf("1", "Piranesi", "Susanna Clarke", "3 of 3 · Ana Reyes, Leo Park, Sam Rivers", "Nominated"), words("Piranesi"))
        appears("Nominate Hild")
        page.everyTargetIsBigEnough()
    }
}

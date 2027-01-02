package live.bookworms.app.friends

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import live.bookworms.app.data.EarnedTrophy
import live.bookworms.app.data.Reply
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.shelves.said
import live.bookworms.app.shelves.withShares
import live.bookworms.app.social.SocialPage
import live.bookworms.app.social.SocialPart
import live.bookworms.rules.Cheer
import live.bookworms.rules.CheeredShelf
import live.bookworms.rules.CheeredTrophy
import live.bookworms.rules.FriendBook
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.ReceivedCheer
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.robolectric.annotation.Config

/** What friends do, as it stands on Social. */
class ActivityCardTest : OnPeople() {
    @Before fun busy() {
        service.withActivity()
        service.askedYou = emptyList()
    }

    private fun show(covers: Boolean = true) = shows { SocialPage(SocialPart.Friends, {}, activity, store, doors, covers, clubs, league, {}, between, buddies, loans, adding, messages, now = { time }) }

    /** The page as it stands with Ana's review [change]d. */
    private fun ana(covers: Boolean = true, change: (ReviewCard) -> ReviewCard) {
        service.reviewed = service.reviewed.map { if (it.id == "r-ana") change(it) else it }
        show(covers)
        to("finished The Copper Orchard").assertExists()
    }

    /** By Leo, one a minute. */
    private fun answered(vararg words: String) {
        service.replies = mapOf("r-ana" to words.mapIndexed { i, it -> Reply("a$i", service.somebody("leo"), it, before(20L - i)) })
    }

    private fun cheers(name: String) = page.onAllNodes(hasClickAction() and hasContentDescription(name)).onFirst().performScrollTo()

    @Test fun `each line says who did what, and when`() {
        show()
        to("Activity").assertIsDisplayed()
        for (words in listOf("Leo cheered your progress in Emma", "finished The Copper Orchard 🎉", "saved 2 quotes from The Salt Road", "is 62% through The Salt Road  +12%", "is 50% through The Salt Road", "finished Emma 🎉", "Ana cheered your review of The Salt Road")) to(words).assertExists()
        assertTrue("where you were when they cheered", has(hasText("🔥 · at 40%") and hasContentDescription("On fire, at 40%")))
        assertTrue(has(hasContentDescription("4.5 stars")))
        assertTrue(has(hasText("Dec 31")))
        assertTrue(has(hasText("Dec 29")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `the name opens the person, the rest the book, and a cheered review its page`() {
        show()
        to("is 62% through").performClick()
        page.onAllNodes(hasClickAction() and hasText("Ana Reyes")).onFirst().performScrollTo().performClick()
        to("Leo cheered your progress").performClick()
        to("Ana cheered your review").performClick()
        assertEquals(listOf("book salt", "person ana_reads", "book emma", "review mine"), opened)
    }

    @Test fun `a trophy a friend earned leads to it, and can be cheered`() {
        service.feats = listOf(EarnedTrophy(5, service.somebody("ana"), "bookworm", 3, 5, yearly = false, before(10)), EarnedTrophy(6, service.somebody("leo"), "goal_getter", 2026, 1, yearly = true, before(12), listOf(GivenCheer("clap", "ana"))))
        show()
        // The cheers under it reach up to its words, so not in the middle of what they reach.
        for (words in listOf("earned Bookworm, Level 3", "earned Goal getter 2026")) to(words).performTouchInput { click(Offset(20f, 20f)) }
        assertEquals(listOf("trophy ana bookworm", "trophy leo goal_getter"), opened)
        cheers("Applause, 1").performClick()
        appears("Applause, 2")
        assertEquals(listOf("cheer trophy 6 clap true"), service.asked.filter { it.startsWith("cheer ") })
        page.everyTargetIsBigEnough()
    }

    private fun shares(change: (SharedShelf) -> SharedShelf = { it }) {
        val busy = service.itIs
        service.withShares()
        service.itIs = busy
        service.reviewed = emptyList()
        service.shelfPages = service.shelfPages.map { if (it.id == "cozy") change(it) else it }
        show()
    }

    @Test fun `a shelf a friend shared leads to its page, and its replies to them`() {
        shares()
        to("shared a shelf").assertExists()
        to("Cozy for beginners").performScrollTo().performTouchInput { click(Offset(20f, 20f)) }
        button("1 reply").performScrollTo().performClick()
        to("No Salt Road?").performScrollTo().performClick()
        assertEquals(listOf("shelf cozy", "shelf cozy at its replies", "shelf cozy at its replies"), opened)
        assertTrue(has(hasText("3 books · you've read 1", substring = true)))
        cheers("Applause, 1").performClick()
        appears("Applause, 2")
        assertEquals(listOf("cheer shelf cozy clap true"), service.asked.filter { it.startsWith("cheer ") })
        page.everyTargetIsBigEnough()
    }

    @Test fun `it says how many more books there are, and covers a friend's swear words`() {
        shares { shelf -> shelf.copy(books = List(300) { SharedShelf.Entry(null, SpaceBook("b$it", "Book $it", emptyList())) }, count = 300, replies = listOf(service.said("a1", service.somebody("leo"), "Holy shit, yes"))) }
        to("shared a shelf").assertExists()
        assertTrue(page.onAllNodes(hasText("+295"), useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty())
        assertTrue("its books are named on its page", !has(hasContentDescription("Book 1", substring = true)))
        assertFalse(has(hasText("shit", substring = true)))
        assertTrue(has(hasText("Holy s•••, yes", substring = true)))
    }

    @Test fun `a shelf of yours they cheered leads to it`() {
        service.cheersGot = listOf(ReceivedCheer(service.somebody("leo"), Cheer.Fire, before(3), shelf = CheeredShelf("rainy", "Rainy days")))
        show()
        to("Leo cheered your shelf Rainy days").performClick()
        assertEquals(listOf("shelf rainy"), opened)
    }

    @Test fun `a trophy of yours they cheered leads to it`() {
        val (ana, leo) = listOf("ana", "leo").map(service::somebody)
        service.cheersGot = listOf(ReceivedCheer(leo, Cheer.Fire, before(3), trophy = CheeredTrophy(9, "doorstopper")), ReceivedCheer(ana, Cheer.Party, before(4), trophy = CheeredTrophy(9, "doorstopper")))
        show()
        to("Leo and Ana cheered your Doorstopper stamp").performClick()
        assertEquals(listOf("trophy yours doorstopper"), opened)
    }

    @Test fun `a cheer says its kind, how many there are and whether it's yours`() {
        ana { it }
        cheers("Applause, 1").assertIsNotSelected().performClick()
        appears("Applause, 2")
        cheers("Applause, 2").assertIsSelected().performClick()
        appears("Applause, 1")
        assertEquals(listOf("cheer review r-ana clap true", "cheer review r-ana clap false"), service.asked.filter { it.startsWith("cheer ") })
    }

    @Test fun `a review shows its words, its moods, and its newest reply, and leads to them all`() {
        answered("First!", "Same here")
        ana { it.copy(moods = listOf("dark", "tense"), pace = "slow") }
        assertTrue(has(hasText("I read it twice.")))
        assertTrue(has(hasText("Dark · tense · slow pace")))
        to("2 replies").performClick()
        to("Same here").performClick()
        assertEquals(listOf("review r-ana", "review r-ana"), opened)
    }

    @Test fun `swear words are covered in the review and in the reply, unless you want them`() {
        answered("Damn, shit indeed")
        ana { it.copy(review = "What a shit ending.") }
        assertFalse(has(says("shit")))
        assertTrue(has(says("What a s••• ending.")))
        assertTrue(has(says("s••• indeed")))
    }

    @Test fun `without the filter they stand as written`() {
        ana(covers = false) { it.copy(review = "What a shit ending.") }
        assertTrue(has(says("What a shit ending.")))
    }

    @Test fun `partway through the same book the words and the replies wait, until you ask`() {
        answered("The sister did it")
        ana { it.copy(myPercent = 40.0) }
        assertTrue(has(says("You're 40% through this one. Ana's review and its replies wait until you finish.")))
        for (hidden in listOf("twice", "sister", "1 reply")) assertFalse(hidden, has(says(hidden)))
        to("Show anyway").performClick()
        appears("I read it twice.")
        to("1 reply").performClick()
        assertEquals("what you asked to see stays shown", listOf("review r-ana shown"), opened)
    }

    @Test fun `a review with spoilers waits for a tap`() {
        ana { it.copy(spoilers = true) }
        assertFalse(has(says("twice")))
        to("Contains spoilers. Show review").performClick()
        appears("I read it twice.")
    }

    @Test fun `what a buddy thought waits until you finish too`() {
        service.reviewed = service.reviewed.filter { it.id == "r-ana" }
        ana { it.copy(waits = true, rating = null, review = null) }
        assertTrue(has(says("You're reading this together. What Ana thought opens when you finish too.")))
        assertFalse(has(says("Reply")))
        assertFalse(has(hasContentDescription("4.5 stars")))
        cheers("Applause, 1").assertExists()
    }

    @Test fun `eight lines, and the others when you ask`() {
        service.reviewed += (1..3).map { ReviewCard("more$it", service.somebody("leo"), FriendBook("b$it", "Book $it", "Somebody"), "finished", before(60L * 24 * 3 + it), finishedOn = "2026-12-28") }
        show()
        to("Show 2 more").performClick()
        to("finished Book 3").assertExists()
        to("Show less").performClick()
        goes("finished Book 3")
        assertTrue(has(says("Show 2 more")))
    }

    @Test fun `quiet only when everything was asked`() {
        service.reviewed = emptyList()
        service.friendsLogs = emptyList()
        service.quotesSaved = emptyList()
        service.cheersGot = emptyList()
        service.before = { if (it == "reviewFeed") throw lost }
        show()
        to("You're not connected. Connect to see what your friends are up to.").assertExists()
        assertFalse(has(says("Quiet for now")))
        service.before = {}
        to("Try again").performClick()
        appears("Quiet for now")
        assertTrue(has(says("When friends log progress, finish or review a book, save a quote or cheer you on, it shows up here.")))
    }

    @Test fun `a part that failed says so over what's there`() {
        service.before = { if (it == "quoteSaves") throw lost }
        show()
        to("is 62% through").assertExists()
        assertTrue(has(says("Some of this may be missing or out of date. You're not connected.")))
    }

    @Test fun `on a narrow phone it stands under what waits for you`() {
        service.askedYou = listOf("ines")
        show()
        appears("For you")
        assertTrue(top("Activity") > top("For you"))
    }

    @Config(qualifiers = "w900dp-h900dp-xhdpi")
    @Test fun `with room it stands beside your friends`() {
        service.askedYou = listOf("ines")
        show()
        appears("For you")
        val (left, right) = listOf("Friends", "Activity").map { page.onNode(isHeading() and hasText(it)).fetchSemanticsNode().boundsInRoot }
        assertTrue(left.right < right.left)
        assertTrue(right.top < top("For you"))
        page.everyTargetIsBigEnough()
    }

    private fun top(heading: String) = to(heading).let { page.onNode(isHeading() and hasText(heading)).fetchSemanticsNode().positionInRoot.y }
}

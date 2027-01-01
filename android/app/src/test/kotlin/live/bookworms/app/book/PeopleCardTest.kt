package live.bookworms.app.book

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import live.bookworms.app.data.Cheered
import live.bookworms.app.data.LastReply
import live.bookworms.app.data.ME
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.EMMA
import live.bookworms.app.friends.OnPeople
import live.bookworms.app.friends.ReviewMoves
import live.bookworms.rules.FinishTime
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.Person
import live.bookworms.rules.Race
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** "With your people" on a book's page. */
class PeopleCardTest : OnPeople() {
    private val reported = mutableListOf<String>()
    private val cheered = mutableListOf<String>()
    private var shares = 0
    private var recommended = 0
    private var open by mutableStateOf(false)

    private fun who(id: String, name: String) = Person(id, "${id}_reads", name)
    private val ana = who("ana", "Ana Reyes")
    private val leo = who("leo", "Leo Park")
    private fun card(person: Person, words: String? = null, rating: Int? = null, change: (ReviewCard) -> ReviewCard = { it }) = change(ReviewCard("r-${person.id}", person, EMMA, "finished", "2026-12-30T10:00:00+00:00", rating, words))
    private fun row(person: Person, line: String = "finished it", card: ReviewCard? = null, status: String = "finished", rating: Int? = card?.rating) = PeopleRows.Row(person, status, line, rating = rating, card = card)

    private fun show(shown: List<PeopleRows.Row> = emptyList(), folded: List<PeopleRows.Row> = emptyList(), mine: ReviewCard? = null, times: List<FinishTime> = emptyList(), clubs: List<PeopleRows.Club> = emptyList()) = show(PeopleRows(mine, shown, folded, times, clubs))

    private fun show(rows: PeopleRows?) {
        val moves = ReviewMoves(ME, covers = true, doors) { on, cheer, give -> cheered += "${(on as Cheered.Review).copyId} ${cheer.key} $give" }
        shows { Column(Modifier.verticalScroll(rememberScrollState())) { PeopleCard(rows, moves, open, PeopleActs({ open = !open }, reported::add, { shares++ }) { recommended++ }, ClubWays(clubDoors, null)) } }
        page.waitForIdle()
    }

    private fun isThere(words: String) = page.onNodeWithText(words).assertExists()
    private fun isGone(words: String) = page.onNodeWithText(words).assertDoesNotExist()

    @Test fun `until it's known it says it's looking`() {
        show(null)
        page.onNodeWithContentDescription("Looking for your people").assertIsDisplayed()
        isGone("None of your friends or clubs have this one yet.")
    }

    private val tide = PeopleRows.Club("tide", "cb-salt", "Tidewater", "is reading this", listOf(Race.Row("ana", 71.4, 10.0), Race.Row(ME, 41.0), Race.Row("zoe", 12.0)), 3, mapOf("ana" to ana))

    @Test fun `a club that meets about it leads there`() {
        show(clubs = listOf(tide.copy(meets = PeopleRows.Meets("m-1", "Meets Thu, Jan 7 · you'll be about 55% in"))))
        isThere("Meets Thu, Jan 7 · you'll be about 55% in")
        page.onNodeWithText("Meeting").performScrollTo().performClick()
        assertEquals(listOf("meeting m-1 of tide"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `a club comes first, with where everyone is and its discussion`() {
        show(shown = listOf(row(leo)), clubs = listOf(tide, PeopleRows.Club("quiet", "cb-q", "Quiet Pages", "read this", emptyList(), 0, emptyMap())))
        page.onNodeWithContentDescription("Ana Reyes 71%, You 41%, A clubmate 12%").assertIsDisplayed()
        isThere("🏃 Ana passed you this week.")
        fun top(words: String) = page.onNodeWithText(words).fetchSemanticsNode().positionInRoot.y
        assertTrue(top("Tidewater is reading this") < top("Quiet Pages read this") && top("Quiet Pages read this") < top("Leo Park finished it"))
        page.onNodeWithText("Tidewater is reading this").performClick()
        page.onNodeWithText("Discussion · 3 new").performClick()
        page.onNodeWithText("Quiet Pages read this").performScrollTo().performClick()
        page.onNodeWithText("Discussion").performScrollTo().performClick()
        assertEquals(listOf("club tide", "talk of tide about cb-salt", "club quiet", "talk of quiet about cb-q"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `somebody nobody can name who passed you is still said`() {
        show(clubs = listOf(tide.copy(race = listOf(Race.Row("zoe", 71.4, 10.0), Race.Row(ME, 41.0)))))
        isThere("🏃 Someone passed you this week.")
    }

    @Test fun `with nobody there's a way to change that`() {
        show()
        isThere("None of your friends or clubs have this one yet.")
        button("Share it").performClick()
        assertEquals(1, shares)
        button("Recommend").performClick()
        assertEquals(1, recommended)
    }

    @Test fun `who, their stars and their words, with cheers and the way to answer`() {
        show(listOf(row(ana, card = card(ana, "Shit, the picnic!", 9) { it.copy(moods = listOf("funny"), pace = "slow", cheers = listOf(GivenCheer("clap", "leo")), replies = 2, last = LastReply("leo", "Leo Park", "Badly done.", "")) })))
        page.onNodeWithContentDescription("4.5 stars").assertExists()
        isThere("Funny · slow pace")
        isThere("S•••, the picnic!")
        button("Ana Reyes finished it").performClick()
        button("2 replies").performScrollTo().performClick()
        called("Applause, 1").performClick()
        button("Report review").performScrollTo().performClick()
        assertEquals(listOf("person ana_reads", "review r-ana"), opened)
        assertEquals(listOf("r-ana clap true"), cheered)
        assertEquals(listOf("ana"), reported)
    }

    @Test fun `stars alone can't be reported`() {
        show(listOf(row(ana, card = card(ana, rating = 9))))
        isGone("Report review")
        button("Reply").assertExists()
    }

    @Test fun `somebody without a word has no cheers under them`() {
        show(listOf(row(leo, "is 40% through", status = "reading")))
        isThere("Leo Park is 40% through")
        isGone("Reply")
    }

    @Test fun `while you're partway through, their words and the replies wait`() {
        show(listOf(row(ana, card = card(ana, "Everybody drowns", 9) { it.copy(spoilers = true, myPercent = 41.8, replies = 1, last = LastReply("leo", "Leo Park", "They do!", "")) })))
        isThere("You're 41% through this one. Ana's review and its replies wait until you finish.")
        isGone("Everybody drowns")
        assertEquals(false, has(says("They do!")))
        button("Show anyway").performClick()
        isGone("Everybody drowns")
        button("Contains spoilers. Show review").performClick()
        isThere("Everybody drowns")
        button("1 reply").performScrollTo().performClick()
        assertEquals("and there it needn't ask again", listOf("review r-ana shown"), opened)
    }

    @Test fun `a buddy's opens when you finish too`() {
        show(listOf(row(ana, card = card(ana) { it.copy(waits = true) })))
        isThere("You're reading this together. What Ana thought opens when you finish too.")
        isGone("Report review")
        isGone("Reply")
    }

    @Test fun `everybody else is one line until you ask`() {
        show(listOf(row(ana, card = card(ana, "Yes"))), listOf(row(leo, "is 40% through", status = "reading"), row(who("mei", "Mei Tanaka"), "just started", status = "reading")))
        isGone("Leo Park is 40% through")
        page.onNodeWithContentDescription("Leo and Mei are reading it").performScrollTo().performClick()
        isThere("Leo Park is 40% through")
        isThere("Mei Tanaka just started")
        page.onNodeWithContentDescription("Leo and Mei are reading it").performClick()
        isGone("Mei Tanaka just started")
    }

    @Test fun `yours has what others gave it, not your words again`() {
        show(mine = card(Person(ME, "sam", "Sam Rivers"), "My own words", 8) { it.copy(moods = listOf("dark"), cheers = listOf(GivenCheer("fire", "leo"), GivenCheer("fire", "ana")), replies = 1, last = LastReply("leo", "Leo Park", "Agreed.", "")) })
        isThere("Your review")
        isGone("My own words")
        isGone("Dark")
        page.onNodeWithContentDescription("On fire, 2").assertExists()
        button("1 reply").performClick()
        assertEquals(listOf("review r-$ME"), opened)
    }

    // Finish times

    private val times = listOf(
        FinishTime("ana", "ana_reads", "Ana Reyes", format = "ebook", place = 1, days = 7), FinishTime(ME, "sam", "Sam Rivers", format = "physical", place = 1, days = 7),
        FinishTime("mei", "mei_reads", "Mei Tanaka", place = 3, days = 1), FinishTime("leo", "leo_reads", "Leo Park", day = 4, percent = 71.9),
    )

    @Test fun `finish times open in place`() {
        show(times = times)
        isGone("Ana Reyes")
        button("Finish times").performClick()
        for (words in listOf("Ana Reyes", "Ebook", "You", "On paper", "1 day", "First day to last day, the same for every format.")) isThere(words)
        isGone("Sam Rivers")
        page.onNode(hasText("Leo is on day 4, at 71%")).performScrollTo().performClick()
        page.onNode(hasContentDescription("Place 3") and hasText("Mei Tanaka")).performScrollTo().performClick()
        assertEquals(listOf("person leo_reads", "person mei_reads"), opened)
    }

    @Test fun `every target takes a finger`() {
        open = true
        show(
            listOf(row(ana, card = card(ana, "Yes", 9) { it.copy(spoilers = true, replies = 1, last = LastReply("leo", "Leo Park", "No.", "")) })), listOf(row(leo, "just started"), row(who("mei", "Mei"), "just started")),
            card(Person(ME, "sam", "Sam Rivers"), rating = 8) { it.copy(replies = 1) }, times,
        )
        page.onNodeWithContentDescription("Leo and Mei have read it").performScrollTo().performClick()
        page.everyTargetIsBigEnough()
    }

    @Config(fontScale = 2f, qualifiers = "w320dp-h700dp-xhdpi")
    @Test fun `with large text the days go under the name`() {
        open = true
        show(times = times)
        val name = page.onNodeWithText("Mei Tanaka", useUnmergedTree = true).performScrollTo().fetchSemanticsNode().boundsInRoot
        val days = page.onNodeWithText("1 day", useUnmergedTree = true).fetchSemanticsNode().boundsInRoot
        assertEquals(name.left, days.left, 1f)
        assertEquals(true, days.top >= name.bottom)
        page.everyTargetIsBigEnough()
    }
}

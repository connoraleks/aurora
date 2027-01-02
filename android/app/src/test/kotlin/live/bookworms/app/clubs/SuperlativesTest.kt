package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubTab
import live.bookworms.rules.HeldTitle
import live.bookworms.rules.Superlative
import live.bookworms.rules.Superlatives
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** The titles a club hands out: on its members, and who holds them. */
class SuperlativesTest : OnTide() {
    private val offer = "Superlatives are off. They hand out a few friendly titles, like Conversation starter and Page turner."

    private fun people() = onClubs { ClubPeople(club, ME, clubDoors) {} }
    private fun page() = onClubs { ClubPage(club, ClubReads(service, yourClubs, club, "tide", notes) { "2026-12-31" }, MeetingsModel(service, club, yourClubs, store, "tide", ME, notes) { time }, yourBooks, ME, clubDoors, { time }) {} }.also {
        appears("Tidewater")
        turnTo(ClubTab.Members)
    }
    private fun top(words: String) = page.onNode(says(words)).fetchSemanticsNode().boundsInRoot.top

    @Test fun `who has one wears it on the club's page, in place of what they are`() {
        service.withTitles()
        page()
        appears("Page turner")
        assertEquals("you and Ana", 2, page.onAllNodes(hasText("Conversation starter")).fetchSemanticsNodes().size)
        for (gone in listOf("Founder", "Admin")) assertFalse(gone, has(hasText(gone)))
    }

    @Test fun `switched off, everybody is what they are`() {
        service.withTitles(TITLES.copy(on = false))
        page()
        appears("Founder")
        assertFalse(has(hasText("Conversation starter")))
    }

    @Test fun `who holds them and what for, each name leading to somebody`() {
        service.withTitles()
        people()
        appears("Superlatives")
        for (words in listOf("Last 90 days", "Conversation starter", "12 comments each", "Page turner", "Read 1,204 pages")) assertTrue(words, has(hasText(words)))
        assertTrue("under the members and over the week", top("@leo_reads") < top("Last 90 days") && top("Read 1,204 pages") < top("This week"))
        for (name in listOf("Ana Reyes", "You", "Leo Park")) page.onNode(hasClickAction() and hasContentDescription(name)).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("person ana_reads", "person sam", "person leo_reads"), opened)
        assertFalse("it's on already", has(says("Superlatives are off")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `a title somebody holds who isn't there anymore goes with them`() {
        service.withTitles(TITLES.copy(titles = TITLES.titles + HeldTitle(Superlative.Finisher, 2, listOf("left")) + HeldTitle(Superlative.Regular, 3, listOf("ana", "elsewhere"))))
        people()
        appears("Page turner")
        assertFalse(has(hasText("Sees books through")))
        assertFalse("not with one of two either", has(hasText("Meeting regular")))
    }

    @Test fun `when all of them went, there are none yet`() {
        service.withTitles(TITLES.copy(titles = listOf(HeldTitle(Superlative.Finisher, 2, listOf("left")))))
        people()
        appears("No titles yet. They show up as the club talks, meets and reads.")
    }

    @Test fun `a small club waits for a third member`() {
        service.withTitles(Superlatives(on = true, members = 2))
        people()
        appears("Titles start once the club has 3 members.")
    }

    @Test fun `while they're off, who runs the club can switch them on`() {
        service.withTitles(Superlatives(members = 4))
        people()
        appears(offer)
        assertFalse(has(hasText("Last 90 days")))
        button("Turn on superlatives").press()
        assertEquals(listOf("switches of tide"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `and a member hears nothing of it`() {
        service.withTitles(Superlatives(members = 4))
        role(ClubRole.Member)
        people()
        appears("Leaderboard")
        assertFalse(has(says("uperlatives")))
    }

    @Test fun `nobody is told about titles that couldn't be asked about, and the page is as it was`() {
        service.withTitles()
        fails("clubSuperlatives", broken)
        people()
        appears("Leaderboard")
        assertFalse(has(says("uperlatives")))
        assertFalse("what's there isn't out of date for it", has(says("out of date")))
        service.before = {}
        later { club.load() }
        appears("Conversation starter")
        fails("clubSuperlatives", BackendError(null, "offline", ""))
        later { club.load() }
        assertTrue("those it had stay", has(hasText("Conversation starter")))
    }

    @Test fun `they aren't kept on the phone`() {
        service.withTitles()
        people()
        appears("Conversation starter")
        fails("", BackendError(null, "offline", ""))
        val next = ClubModel(service, yourClubs, copies, ME, "tide")
        later { next.load() }
        until { next.page.value.club != null }
        assertEquals(null, next.page.value.titles)
    }

    @Test @Config(qualifiers = "w320dp-h891dp-xhdpi", fontScale = 2f) fun `in the largest text on the narrowest phone`() {
        service.withTitles()
        people()
        appears("Conversation starter")
        for (name in listOf("Ana Reyes", "You")) assertTrue(name, has(hasClickAction() and hasContentDescription(name)))
        page.everyTargetIsBigEnough()
    }
}

package live.bookworms.app.clubs

import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.dp
import java.time.ZoneOffset
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.ClubMember
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubTab
import live.bookworms.rules.Person
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.VoteStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** A club's page in its three tabs, and what stands over them. */
class ClubTabsTest : OnClubs() {
    private val model by lazy { ClubModel(service, yourClubs, copies, ME, "tide") { ZoneOffset.UTC } }
    private val reads by lazy { ClubReads(service, yourClubs, model, "tide", notes) { "2026-12-31" } }
    private val meetings by lazy { MeetingsModel(service, model, yourClubs, store, "tide", ME, notes) { time } }

    private fun show() {
        onClubs { ClubPage(model, reads, meetings, yourBooks, ME, clubDoors, { time }) { opened += "back" } }
        appears("Tidewater")
    }

    private fun tide(change: (Club) -> Club) { service.clubPages += "tide" to change(service.clubPages.getValue("tide")) }
    private fun crowd(size: Int) = tide { club -> club.copy(members = club.members + (1..size - club.members.size).map { ClubMember("m$it", ClubRole.Member, "2026-12-20T10:00:00+00:00", Person("m$it", "m$it", "Reader $it")) }) }
    private fun SemanticsNodeInteraction.place(): Rect = fetchSemanticsNode().run { Rect(positionInRoot.x, positionInRoot.y, positionInRoot.x + size.width, positionInRoot.y + size.height) }
    private fun px(dp: Int) = with(page.density) { dp.dp.toPx() }

    @Test fun `the page opens on what the club reads, and each tab has its own`() {
        show()
        assertTrue(has(hasText("Log progress")))
        assertFalse(has(hasText("Books in common")) || has(hasText("Founder")))
        turnTo(ClubTab.Shelf)
        assertTrue(has(hasText("Books in common")))
        assertFalse(has(hasText("Log progress")) || has(hasText("Founder")))
        turnTo(ClubTab.Members)
        assertTrue(has(hasText("Founder")))
        assertFalse(has(hasText("Log progress")) || has(hasText("Books in common")))
        assertTrue("on every tab", has(isHeading() and hasText("Tidewater")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `the one that's open is said to be`() {
        show()
        fun open() = ClubTab.entries.filter { tab(it).fetchSemanticsNode().config[SemanticsProperties.Selected] }
        assertEquals(listOf(ClubTab.Reading), open())
        turnTo(ClubTab.Members)
        assertEquals(listOf(ClubTab.Members), open())
    }

    @Test fun `they stay in sight, and one opened from further down starts at its top`() {
        crowd(60)
        show()
        turnTo(ClubTab.Members)
        val before = tab(ClubTab.Members).place().top
        page.onNode(hasText("All 60 members")).performScrollTo()
        page.waitForIdle()
        val held = tab(ClubTab.Members).place().top
        assertTrue("$held under the round buttons, $before before", held < before && held >= called("Back").place().bottom)
        // With a finger, where it's seen.
        tab(ClubTab.Shelf).performTouchInput { click() }
        appears("Books in common")
        assertEquals("they don't jump", held, tab(ClubTab.Shelf).place().top, 1f)
        val first = page.onNode(hasContentDescription("Tidewater's room")).place().top
        assertTrue("$first", first > tab(ClubTab.Shelf).place().bottom && first < tab(ClubTab.Shelf).place().bottom + px(80))
    }

    @Test fun `nearer the top the page stays where it is`() {
        show()
        val before = page.onNode(isHeading() and hasText("Tidewater")).place()
        turnTo(ClubTab.Shelf)
        assertEquals(before, page.onNode(isHeading() and hasText("Tidewater")).place())
    }

    @Test fun `what waits on Reading is a count on it while another tab is open`() {
        service.fresh = mapOf("cb-salt" to 3, "cb-Emma" to 2)
        service.withVote(VoteStatus.Voting)
        service.withReports()
        show()
        appears("4 reports to look at")
        assertFalse("it's all there already", has(hasContentDescription("Reading, 10 new")))
        turnTo(ClubTab.Shelf)
        assertTrue(has(hasContentDescription("Reading, 10 new")))
        later { model.seen("cb-salt") }
        until { has(hasContentDescription("Reading, 7 new")) }
    }

    @Test fun `with nothing new it's only its name`() {
        show()
        turnTo(ClubTab.Shelf)
        assertFalse(tab(ClubTab.Reading).fetchSemanticsNode().config.contains(SemanticsProperties.ContentDescription))
    }

    @Test fun `it stays on its tab when the phone turns`() {
        show()
        turnTo(ClubTab.Members)
        turn.emulateSavedInstanceStateRestore()
        appears("Founder")
    }

    private val look = ClubLook(Bookplate(PlateFrame.entries.first(), PlateInk.entries.first(), PlateMotif.Feather, "TW"))
    private fun covered(books: Int) = tide { club -> club.copy(look = look, finished = (1..books).map { ClubBook("cb-$it", live.bookworms.rules.SpaceBook("b-$it", "Book $it", emptyList(), "https://covers.example/$it.jpg"), current = false) }) }

    /** How far the emblem starts over the name's first line. */
    private fun hangs() = page.onNode(says("Tidewater's emblem: ")).place().run { page.onNode(isHeading() and hasText("Tidewater")).place().top - top }

    @Test fun `its books run across its top, and its emblem hangs up into them, once they fill a row`() {
        covered(4)
        show()
        val plain = hangs()
        covered(5)
        later { model.load() }
        until { hangs() > plain + px(20) }
        tide { it.copy(look = look.copy(motto = "One more chapter")) }
        later { model.load() }
        appears("One more chapter")
    }

    @Config(qualifiers = "w800dp-h1000dp-xhdpi")
    @Test fun `with room they stand beside its name`() {
        covered(5)
        crowd(60)
        show()
        val name = page.onNode(isHeading() and hasText("Tidewater")).place()
        val tabs = tab(ClubTab.Reading).place()
        assertTrue("$tabs beside $name", tabs.left > name.right && tabs.top < name.bottom + px(40))
        assertTrue(tab(ClubTab.Members).place().right - tabs.left <= px(320))
        turnTo(ClubTab.Members)
        page.onNode(hasText("All 60 members")).performScrollTo()
        page.waitForIdle()
        assertTrue(tab(ClubTab.Members).place().top >= called("Back").place().bottom)
    }

    private fun readable(words: String) {
        val lines = mutableListOf<TextLayoutResult>()
        page.onAllNodes(hasText(words), useUnmergedTree = true).onFirst().performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(lines) }
        assertTrue(words, lines.single().run { lineCount == 1 && !isLineEllipsized(0) && !hasVisualOverflow })
        val letter = lines.single().run { (getLineRight(0) - getLineLeft(0)) / words.length } / px(1)
        assertTrue("A letter of $words is $letter wide", letter >= 6.5f)
    }

    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    @Config(qualifiers = "w288dp-h640dp-xhdpi", fontScale = 2f) // What the edges of a page leave of 320 dp.
    @Test fun `three words that can all be read on the narrowest phone in large type`() {
        service.fresh = mapOf("cb-salt" to 12)
        show()
        turnTo(ClubTab.Shelf)
        until { has(hasContentDescription("Reading, 12 new")) }
        for (tab in ClubTab.entries) readable(tab.label)
        page.everyTargetIsBigEnough()
    }
}

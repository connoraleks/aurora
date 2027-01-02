package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import java.time.ZoneOffset
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.ClubMember
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Person
import live.bookworms.rules.RoomLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** On a club's page: its room, and the books its members have in common. */
class ClubRoomTest : OnClubs() {
    private val model by lazy { ClubModel(service, yourClubs, copies, ME, "tide") { ZoneOffset.UTC } }

    private fun show() = onClubs { ClubPage(model, ClubReads(service, yourClubs, model, "tide", notes) { "2026-12-31" }, MeetingsModel(service, model, yourClubs, store, "tide", ME, notes) { time }, yourBooks, ME, clubDoors, { time }) { opened += "back" } }

    private fun tide(change: (Club) -> Club) {
        service.clubPages += "tide" to change(service.clubPages.getValue("tide"))
    }

    private fun crowd(size: Int) = tide { club -> club.copy(members = club.members + (1..size - club.members.size).map { ClubMember("m$it", ClubRole.Member, "2026-12-20T10:00:00+00:00", Person("m$it", "m$it", "Reader $it")) }) }

    private fun wide(says: String) = called(says).fetchSemanticsNode().size.width.toFloat()
    private fun open(says: String) = called(says).performSemanticsAction(SemanticsActions.OnClick)

    @Test fun `the last book it finished stands there largest, with two more beside it`() {
        show()
        appears("The club finished Persuasion")
        assertTrue(has(isHeading() and hasContentDescription("Tidewater's room")))
        assertTrue("${wide("Persuasion")} and ${wide("Ulysses")}", wide("Persuasion") > 1.4 * wide("Ulysses"))
        assertEquals(wide("Ulysses"), wide("Emma"), 1f)
        for (keepsake in listOf(Keepsake.Candle, Keepsake.Plant)) assertTrue(keepsake.name, has(hasContentDescription(keepsake.says)))
        assertTrue("what the club says of itself", has(hasText("Sea stories, once a month.")))
        open("Ulysses")
        page.onNode(hasText("The club finished Persuasion")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals("the line is about what was said of it", listOf("book b-Ulysses", "talk of tide about cb-Persuasion"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `it's decorated as the club left it`() {
        tide { it.copy(room = RoomLook(ShelfStyle.Oak, listOf(Keepsake.Cat))) }
        show()
        appears("Persuasion")
        assertTrue(has(hasContentDescription(Keepsake.Cat.says)))
        assertFalse(has(hasContentDescription(Keepsake.Plant.says)))
        // The empty end still takes its room, so the books stay in the middle.
        val books = listOf("Persuasion", "Ulysses", "Emma").map { called(it).fetchSemanticsNode() }
        assertEquals(with(page.density) { 411.dp.toPx() } / 2, (books.minOf { it.positionInRoot.x } + books.maxOf { it.positionInRoot.x + it.size.width }) / 2, 3f)
    }

    @Test fun `before the first one there's a place for it`() {
        tide { it.copy(finished = emptyList()) }
        show()
        appears("The first book the club finishes goes here.")
        assertFalse(has(says("The club finished")))
        assertEquals("what they have in common isn't what they read together", 1, page.onAllNodes(hasClickAction() and hasContentDescription("Middlemarch", substring = true)).fetchSemanticsNodes().size)
    }

    @Test fun `its favorite has a place there, however long ago it was`() {
        tide { it.copy(finished = it.finished + ClubBook("cb-first", SpaceBook("b-first", "Silas Marner"), current = false, favorite = true)) }
        show()
        appears("Persuasion")
        assertTrue(has(hasContentDescription("Silas Marner")))
        assertFalse(has(hasContentDescription("Emma")))
    }

    @Test fun `everybody hangs in a frame that leads to them, but who isn't there anymore`() {
        show()
        appears("Persuasion")
        open("Leo Park")
        assertEquals(listOf("person leo_reads"), opened)
        val gone = page.onNode(hasContentDescription("Former member")).fetchSemanticsNode()
        assertFalse(gone.config.contains(SemanticsActions.OnClick))
        assertFalse(has(says("more members")))
    }

    @Test fun `of a crowd five hang there, and the way to the rest`() {
        crowd(100)
        show()
        appears("95 more members")
        assertTrue(has(hasClickAction() and hasContentDescription("Reader 1")))
        assertFalse(has(hasContentDescription("Reader 2")))
        open("95 more members")
        assertEquals(listOf("people of tide"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `the books they have in common, with who read each`() {
        show()
        appears("Books in common")
        val first = "Middlemarch, read by you, Ana Reyes and Leo Park"
        assertTrue(has(hasClickAction() and hasContentDescription(first)))
        assertTrue("whoever's reading you can't see is only counted", has(hasContentDescription("Dune, read by you and Ana Reyes")))
        assertFalse("four, one row", has(says("Beloved")))
        open(first)
        page.onNode(hasText("Three of you have read Middlemarch")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("book b-Middlemarch", "book b-Middlemarch"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `all of them on a tap, and four again on the next`() {
        show()
        appears("All 21")
        button("All 21").performSemanticsAction(SemanticsActions.OnClick)
        appears("Beloved")
        assertTrue(has(hasText("The 6 with the most readers.")))
        button("Show fewer").performSemanticsAction(SemanticsActions.OnClick)
        goes("Beloved")
        assertTrue(has(hasText("All 21")))
    }

    @Test fun `none in common yet`() {
        service.rooms = service.rooms.mapValues { (_, room) -> room.copy(shared = emptyList(), sharedCount = 0) }
        show()
        appears("Nothing yet. Finish a book someone here has read and it shows up here.")
        assertFalse(has(says("Show fewer")) || has(says("All 0")))
    }

    @Test fun `alone in it there's nobody to have one in common with`() {
        tide { it.copy(members = it.members.take(1)) }
        service.rooms = service.rooms.mapValues { (_, room) -> room.copy(shared = emptyList(), sharedCount = 0) }
        show()
        appears("Once someone joins, the books you've both finished show up here.")
    }

    @Test fun `when what they read can't be asked the shelf stands with what the club finished`() {
        service.before = { if (it.startsWith("clubRoom")) throw BackendError(500, "XX000", "no") }
        show()
        appears("The club finished Persuasion")
        assertFalse("nobody knows whether there are any", has(hasText("Books in common")))
    }

    @Test fun `holding one of yours opens its menu`() {
        service.books = listOf(row("Persuasion", "finished", 100.0, id = "persuasion").let { it.copy(book = it.book.copy(id = "b-Persuasion")) })
        show()
        appears("Persuasion")
        until { page.onAllNodes(hasClickAction() and hasContentDescription("Persuasion")).fetchSemanticsNodes().single().config.contains(SemanticsActions.OnLongClick) }
        called("Ulysses").performSemanticsAction(SemanticsActions.OnLongClick)
        pick("Reading now")
        assertEquals("one you don't have goes where you say", "add Ulysses to reading", opened.last())
    }

    @Config(fontScale = 2f)
    @Test fun `with large text everything is still there`() {
        crowd(7)
        show()
        appears("The club finished Persuasion")
        for (words in listOf("2 more members", "All 21", "Three of you have read Middlemarch")) assertTrue(words, has(says(words)))
        page.everyTargetIsBigEnough()
    }

    @Config(qualifiers = "w320dp-h640dp-xhdpi")
    @Test fun `all of it fits on the narrowest phone`() {
        crowd(7)
        show()
        appears("The club finished Persuasion")
        val edges = listOf("Persuasion", "Ulysses", "Emma", "2 more members").map { called(it).fetchSemanticsNode() } + listOf(Keepsake.Candle, Keepsake.Plant).map { page.onNode(hasContentDescription(it.says)).fetchSemanticsNode() }
        val inside = with(page.density) { 0f..320.dp.toPx() }
        for (at in edges) assertTrue("${at.positionInRoot} ${at.size}", at.positionInRoot.x in inside && at.positionInRoot.x + at.size.width in inside && at.size.width > 20)
    }
}

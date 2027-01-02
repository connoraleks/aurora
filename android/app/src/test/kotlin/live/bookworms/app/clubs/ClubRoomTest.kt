package live.bookworms.app.clubs

import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.toSize
import java.time.ZoneOffset
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BroughtList
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.rules.ClubTab
import live.bookworms.rules.Keepsake
import live.bookworms.rules.ReadWhen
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

    private fun show() = onClubs { ClubPage(model, ClubReads(service, yourClubs, model, "tide", notes) { "2026-12-31" }, MeetingsModel(service, model, yourClubs, store, "tide", ME, notes) { time }, yourBooks, ME, clubDoors, { time }) { opened += "back" } }.also {
        appears("Tidewater")
        turnTo(ClubTab.Shelf)
    }

    private fun tide(change: (Club) -> Club) {
        service.clubPages += "tide" to change(service.clubPages.getValue("tide"))
    }

    private fun open(says: String) = called(says).performSemanticsAction(SemanticsActions.OnClick)

    /** Six it finished, the latest first. Nobody remembers when it was the last of them. */
    private fun six() = tide { club ->
        val whens = listOf(ReadWhen(2026, 11), ReadWhen(2026, 9), ReadWhen(2026, 6), ReadWhen(2025, 12), ReadWhen(2024), ReadWhen())
        club.copy(finished = listOf("Persuasion", "Ulysses", "Emma", "Dune", "Beowulf", "Dracula").zip(whens) { title, read -> ClubBook("cb-$title", SpaceBook("b-$title", title), current = false, read = read) })
    }

    private val spoken = listOf("Persuasion, November 2026", "Ulysses, September 2026", "Emma, June 2026", "Dune, December 2025", "Beowulf, 2024", "Dracula")
    private fun place(what: SemanticsMatcher) = page.onNode(what).fetchSemanticsNode().let { Rect(it.positionInRoot, it.size.toSize()) }
    private fun books() = spoken.map { place(hasClickAction() and hasContentDescription(it)) }
    private fun keepsake(one: Keepsake) = place(hasContentDescription(one.says))

    @Test fun `what it read together stands on two boards, the latest first, with a keepsake at each end`() {
        six()
        show()
        appears("Read together")
        assertTrue(has(isHeading() and hasContentDescription("Tidewater's room")))
        val all = books()
        for (row in all.chunked(3)) {
            assertEquals("on one board", 1, row.map { it.bottom }.distinct().size)
            assertTrue("$row", row[0].right < row[1].left && row[1].right < row[2].left)
        }
        assertTrue("under each other", all[0].bottom < all[3].top)
        for (i in 0..2) assertEquals(all[i].left, all[i + 3].left, 1f)
        assertEquals("all as large", 1, all.map { it.width }.distinct().size)
        val (candle, plant) = keepsake(Keepsake.Candle) to keepsake(Keepsake.Plant)
        assertTrue("the first on the upper board", candle.right < all[0].left && candle.bottom < all[3].top)
        assertTrue("the second on the lower one", plant.left > all[5].right && plant.bottom > all[3].top)
        open("Ulysses, September 2026")
        assertEquals(listOf("book b-Ulysses"), opened)
        page.everyTargetIsBigEnough()
    }

    private fun seen(words: String) = page.onAllNodes(hasText(words), useUnmergedTree = true).fetchSemanticsNodes()

    @Test fun `when that was is under each, as far as anyone remembers`() {
        six()
        show()
        appears("Read together")
        for (month in listOf("Nov 2026", "Sep 2026", "Jun 2026", "Dec 2025")) assertEquals(month, 1, seen(month).size)
        assertFalse("the cover says it already", has(hasText("Nov 2026")))
        for ((at, when_) in listOf(0 to "Nov 2026", 3 to "Dec 2025", 4 to "2024")) {
            val cover = books()[at]
            assertTrue("$when_ under $cover", seen(when_).any { it.boundsInRoot.run { top > cover.bottom && top < cover.bottom + 60 && center.x in cover.left..cover.right } })
        }
    }

    @Test fun `where nobody knows when, there's no empty line`() {
        show()
        appears("Read together")
        assertTrue(has(hasClickAction() and hasContentDescription("Persuasion")))
        assertTrue(listOf(" ", "", "null").all { seen(it).isEmpty() })
    }

    @Config(qualifiers = "w800dp-h1000dp-xhdpi")
    @Test fun `with room all six stand on one`() {
        six()
        show()
        appears("Read together")
        val all = books()
        assertEquals(1, all.map { it.bottom }.distinct().size)
        assertTrue(keepsake(Keepsake.Candle).right < all.first().left && keepsake(Keepsake.Plant).left > all.last().right)
    }

    @Test fun `how many that were leads to all of them`() {
        show()
        appears("3 books")
        button("3 books").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("books of tide"), opened)
        page.everyTargetIsBigEnough()
        tide { it.copy(finished = it.finished.take(1)) }
        later { model.load() }
        appears("1 book")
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
        assertFalse(has(says("0 books")))
        assertEquals("what they have in common isn't what they read together", 1, page.onAllNodes(hasClickAction() and hasContentDescription("Middlemarch", substring = true)).fetchSemanticsNodes().size)
    }

    @Test fun `its favorite has a place there, however long ago it was`() {
        six()
        tide { it.copy(finished = it.finished + ClubBook("cb-first", SpaceBook("b-first", "Silas Marner"), current = false, favorite = true, read = ReadWhen(2019, 3))) }
        show()
        appears("Persuasion")
        assertTrue(has(hasClickAction() and hasContentDescription("Silas Marner, March 2019, Club favorite")))
        assertFalse("in the last one's place", has(hasContentDescription("Dracula")))
        assertTrue(has(hasContentDescription("Beowulf, 2024")))
    }

    @Test fun `a club that read together before it came here says since when`() {
        six()
        tide { it.copy(finished = it.finished + ClubBook("cb-first", SpaceBook("b-first", "Silas Marner"), current = false, read = ReadWhen(2019, 3))) }
        show()
        appears("Read together")
        for (number in listOf("7 club books done", "124 books read", "21 in common", "2019 since March")) assertTrue(number, has(hasContentDescription(number)))
        assertFalse(has(says("days together")))
    }

    private fun way(title: String) = page.onNode(hasClickAction() and hasText(title))

    @Test fun `its library and its wishlists are on the way, each with where it stands`() {
        service.withWishes()
        service.libraries = FakeBackend().withLibrary().libraries
        show()
        appears("3 in common")
        assertTrue(has(hasClickAction() and hasText("Club library") and hasText("3 free books")))
        assertTrue(has(hasClickAction() and hasText("Wishlists") and hasText("3 in common")))
        assertTrue("between its numbers and the books", place(hasContentDescription("124 books read")).top < place(hasText("Club library")).top && place(hasText("Wishlists")).top < place(hasText("Books in common")).top)
        way("Club library").performSemanticsAction(SemanticsActions.OnClick)
        way("Wishlists").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("library of tide", "wishlists of tide"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `with nothing there yet they say so`() {
        show()
        appears("Bring yours")
        assertTrue(has(hasText("Club library") and hasText("Free books")) && has(hasText("Wishlists") and hasText("Bring yours")))
        service.brought = mapOf("tide" to listOf(BroughtList("ana")))
        later { model.load() }
        appears("1 list")
    }

    @Test fun `what couldn't be asked of them has no words, and opens all the same`() {
        service.withWishes()
        service.before = { if (listOf("broughtLists", "libraryCount", "clubRoom").any(it::startsWith)) throw BackendError(500, "XX000", "no") }
        show()
        appears("Club library")
        for (title in listOf("Club library", "Wishlists")) assertEquals(listOf(title), way(title).fetchSemanticsNode().config[SemanticsProperties.Text].map { it.text })
        way("Wishlists").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("wishlists of tide"), opened)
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
        appears("Persuasion")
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
    @Test fun `with large text everything is still there, but when that was is only said`() {
        six()
        show()
        appears("Read together")
        for (words in listOf("All 21", "Three of you have read Middlemarch", "6 books", "Club library")) assertTrue(words, has(says(words)))
        assertTrue(has(hasContentDescription(spoken[0])) && seen("Nov 2026").isEmpty())
        page.everyTargetIsBigEnough()
    }

    @Config(qualifiers = "w320dp-h640dp-xhdpi")
    @Test fun `all of it fits on the narrowest phone`() {
        six()
        show()
        appears("Read together")
        val inside = with(page.density) { 0f..320.dp.toPx() }
        for (at in books() + keepsake(Keepsake.Candle) + keepsake(Keepsake.Plant)) assertTrue("$at", at.left in inside && at.right in inside && at.width > 20)
        page.everyTargetIsBigEnough()
    }
}

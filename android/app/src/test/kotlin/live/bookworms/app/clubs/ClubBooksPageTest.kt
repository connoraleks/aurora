package live.bookworms.app.clubs

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.lifecycleScope
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubStage
import live.bookworms.rules.Quest
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** Every book of a club: what it reads now, next, and has read. */
class ClubBooksPageTest : OnClubs() {
    private var id = "tide"
    private val model by lazy { ClubModel(service, yourClubs, copies, ME, id) { ZoneOffset.UTC } }
    private val reads by lazy { ClubReads(service, yourClubs, model, id, notes) { "2026-12-31" } }
    private val studio by lazy { PictureStudio(service, PictureFiles(RuntimeEnvironment.getApplication()), copies, ME) }

    private val showing by lazy { ShowingModel(service, model, id) }

    private val emma = ClubBook("cb-next", SpaceBook("circe", "Circe", listOf("Madeline Miller")), current = false)
    private val dune = ClubBook("cb-dune", SpaceBook("dune", "Dune", listOf("Frank Herbert")), current = false)

    init {
        tide { club -> club.copy(books = listOf(club.books.single().copy(startedAt = "2026-12-19T10:00:00+00:00", finishBy = "2027-01-16"), emma, dune)) }
    }

    private fun tide(change: (Club) -> Club) {
        service.clubPages += "tide" to change(service.clubPages.getValue("tide"))
    }

    private fun show(club: String = "tide") {
        id = club
        onClubs { ClubBooksPage(model, showing, reads, yourBooks, studio, ME, clubDoors, { time }) { opened += "back" } }
    }

    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun heading(words: String) = has(isHeading() and hasText(words))
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun options(title: String, choice: String) {
        called("Options for $title").press()
        pick(choice)
    }

    @Test fun `its quests are at the end of what it reads, also when it reads nothing`() {
        service.quests = mapOf("tide" to listOf(Quest("q-dec", pages = true, month = "2026-12-01", bookTitle = null, target = 1_200, earned = false, progress = 640)))
        show()
        appears("640 of 1,200 pages")
        tide { it.copy(books = emptyList()) }
        later { model.load() }
        appears("No book picked yet")
        appears("640 of 1,200 pages")
    }

    @Test fun `what it reads, since when and until when, and everyone in it`() {
        show()
        appears("Reading since December 19 · 12 days")
        for (card in listOf("Books", "Reading now", "The Salt Road", "Up next", "Finished")) assertTrue(card, heading(card))
        assertTrue(has(hasText("Ines Duarte")))
        assertTrue(has(hasText("January 16 · 16 days left")))
        assertTrue(has(hasContentDescription("Ana Reyes 71%, You 41%, Leo Park 12%")))
        val rows = listOf("Ana Reyes" to "71%", "You" to "41%", "Leo Park" to "12%").map { (name, at) -> page.onNode(hasText(name) and hasText(at)).fetchSemanticsNode().positionInRoot.y }
        assertEquals("furthest first", rows.sorted(), rows)
        page.onNode(hasText("Leo Park") and hasText("12%")).press()
        assertEquals(listOf("person leo_reads"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `what's up next is shared, unless there's a vote on it`() {
        service.withShowing(ClubStage.UpNext)
        show()
        appears("Share")
        assertTrue(has(hasText("Add a book")))
        page.everyTargetIsBigEnough()
        button("Share").press()
        until { asked("picture ClubShowing(clubId=tide, club=Tidewater, upNext=true, code=$SHARED)").isNotEmpty() }
        assertTrue(has(hasText("Or send only the link.")))
        called("Close").press()
        goes("Or send only the link.")
        service.withShowing(ClubStage.Voting)
        page.runOnIdle { page.activity.lifecycleScope.launch { showing.load() } }
        until { !has(hasText("Share")) }
        assertTrue(has(hasText("Add a book")))
    }

    @Test fun `a member who may has only that one`() {
        service.withShowing(ClubStage.UpNext)
        service.membersShare = setOf("tide")
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = ClubRole.Member) else it }
        tide { it.copy(role = ClubRole.Member) }
        show()
        appears("Share")
        assertFalse(has(hasText("Add a book")))
    }

    @Test fun `it goes with the last book that's up next`() {
        service.withShowing(ClubStage.UpNext)
        show()
        appears("Share")
        service.withShowing(ClubStage.UpNext, emptyList())
        tide { it.copy(books = it.books.take(1)) }
        page.runOnIdle { page.activity.lifecycleScope.launch { model.load() } }
        until { !has(hasText("Share")) }
    }

    @Test fun `the question to start one comes up whole, over the tab bar`() {
        onClubs { CompositionLocalProvider(LocalPageRoom provides PaddingValues(bottom = 120.dp)) { ClubBooksPage(model, showing, reads, yourBooks, studio, ME, clubDoors, { time }) {} } }
        appears("Circe")
        options("Circe", "Start reading it now")
        appears("Not yet")
        page.waitForIdle()
        val last = page.onNode(hasText("Not yet") and hasClickAction()).fetchSemanticsNode()
        with(page.density) { assertTrue("it ends at ${(last.positionInRoot.y + last.size.height).toDp()}", (last.positionInRoot.y + last.size.height).toDp() <= 771.dp) }
    }

    @Test fun `each of them opens`() {
        show()
        appears("Persuasion")
        page.onNode(isHeading() and hasText("The Salt Road")).press()
        for (title in listOf("Circe", "Persuasion")) page.onNode(hasText(title) and hasClickAction()).press()
        assertEquals(listOf("book salt", "book circe", "book b-Persuasion"), opened)
        assertTrue(has(hasText("3 books")))
    }

    @Test fun `each book it read or reads has its discussion, those with something new first`() {
        service.fresh = mapOf("cb-salt" to 3, "cb-Emma" to 2)
        show()
        appears("2 new")
        fun top(title: String) = page.onNode(hasText(title) and hasClickAction()).fetchSemanticsNode().positionInRoot.y
        assertTrue(top("Emma") < top("Persuasion") && top("Persuasion") < top("Ulysses"))
        page.onNode(hasText("Discussion") and hasText("3 new")).press()
        called("Discussion for Emma, 2 new").press()
        called("Discussion for Persuasion").press()
        assertEquals(listOf("talk of tide about cb-salt", "talk of tide about cb-Emma", "talk of tide about cb-Persuasion"), opened)
        assertEquals("a book that waits has none yet", 4, page.onAllNodes(hasText("Discussion")).fetchSemanticsNodes().size)
        assertTrue("the last one it finished is still the one to share", has(hasText("Share how we rated Persuasion")))
        later { model.seen("cb-Emma") }
        until { top("Persuasion") < top("Emma") }
        page.everyTargetIsBigEnough()
    }

    @Test fun `a member looks, logs and shares`() {
        tide { it.copy(role = ClubRole.Member) }
        show()
        appears("Circe")
        for (words in listOf("Choose a book", "Mark finished", "Add a book", "Change")) assertFalse(words, has(says(words)))
        assertFalse(has(hasContentDescription("Options for Circe")))
        button("Log progress").press()
        assertEquals(listOf("log salt"), opened)
        called("Share Circe as a picture").press()
        appears("Share as picture")
        until { asked("picture ClubPick").any { "cb-next" in it } }
    }

    @Test fun `a member hears of a day only when there is one`() {
        tide { club -> club.copy(role = ClubRole.Member, books = club.books.map { it.copy(finishBy = null) }) }
        show()
        appears("Circe")
        assertFalse(has(hasText("Finish by")))
    }

    @Test fun `who passed you this week`() {
        service.places = mapOf("cb-salt" to listOf(ClubPlace(ME, 41.0), ClubPlace("ana", 71.4, weekAgo = 20.0), ClubPlace("leo", 12.0)))
        show()
        appears("🏃 Ana passed you this week.")
        service.places = mapOf("cb-salt" to listOf(ClubPlace(ME, 41.0), ClubPlace("ana", 71.4, weekAgo = 20.0), ClubPlace("leo", 52.0, weekAgo = 1.0)))
        later { model.load() }
        appears("🏃 Ana and 1 other passed you this week.")
    }

    @Test fun `nobody began it, which isn't the same as not knowing`() {
        service.places = emptyMap()
        service.books = listOf(row("Emma"))
        show()
        appears("Nobody has logged progress yet.")
    }

    @Test fun `places that can't be asked aren't said to be none`() {
        service.books = listOf(row("Emma"))
        service.before = { if (it.startsWith("clubPlaces")) throw BackendError(500, "XX000", "no") }
        show()
        appears("The Salt Road")
        assertFalse(has(says("Nobody has logged progress")))
        assertFalse(has(hasText("Where everyone is")))
    }

    @Test fun `who finished says so, and one who left leads nowhere`() {
        service.places = mapOf("cb-salt" to listOf(ClubPlace("ana", 100.0, finished = true), ClubPlace("left", 30.0)))
        show()
        appears("Former member")
        page.onNode(hasText("Ana Reyes") and hasText("Finished")).assertExists()
        assertFalse(page.onNode(hasText("Former member") and hasText("30%")).fetchSemanticsNode().config.contains(SemanticsActions.OnClick))
    }

    @Test fun `without a book the way to one comes first`() {
        tide { it.copy(books = emptyList()) }
        show()
        appears("No book picked yet")
        assertTrue(heading("Pick a book"))
        assertTrue(has(hasText("Choose the club's next read, or put a few up next.")) && has(hasText("Nothing lined up. Add a book, or let the club vote on one.")))
        button("Choose a book").press()
        button("Add a book").press()
        assertEquals(listOf("choose for tide now", "choose for tide next"), opened)
        assertFalse(has(hasText("Share as picture")) || has(hasText("Finish by")))
    }

    @Test fun `a club that has read nothing has no card for that`() {
        show("quiet")
        appears("An admin will pick the next read.")
        assertTrue(has(hasText("Nothing lined up yet. The club's vote picks what's next.")))
        assertFalse(heading("Finished"))
        assertFalse(has(hasText("Choose a book")) || has(hasText("Add a book")))
    }

    @Test fun `replacing what it reads asks first`() {
        show()
        appears("Circe")
        val choose = { called("Choose a book: add one up next, or replace the current book").press() }
        choose()
        pick("Add to Up next")
        choose()
        pick("Replace The Salt Road…")
        appears("The book you pick becomes the club's current read, and The Salt Road moves to finished books.")
        assertTrue(has(hasText("Replace The Salt Road?")))
        dialog("Add to Up next instead").performClick()
        choose()
        pick("Replace The Salt Road…")
        appears("Choose a new book")
        dialog("Choose a new book").performClick()
        assertEquals(listOf("choose for tide next", "choose for tide next", "choose for tide now"), opened)
    }

    @Test fun `a question goes once another admin settled it, so no other book pays for its answer`() {
        show()
        appears("Circe")
        fun startsDune() = later {
            tide { club -> club.copy(books = club.books.filter { !it.current }.map { it.copy(current = it.id == "cb-dune") }, finished = club.books.filter(ClubBook::current).map { it.copy(current = false) } + club.finished) }
            model.load()
        }
        val before = service.clubPages
        fun backAgain() = later {
            service.clubPages = before
            model.load()
        }
        for (ask in listOf<Pair<String, () -> Unit>>(
            "Replace The Salt Road?" to {
                called("Choose a book: add one up next, or replace the current book").press()
                pick("Replace The Salt Road…")
            },
            "Mark The Salt Road finished?" to { button("Mark finished").press() },
            "Club finish date" to { called("Change the finish date for The Salt Road").press() },
            "Remove Dune from Up next?" to { options("Dune", "Remove") },
        )) {
            ask.second()
            appears(ask.first)
            startsDune()
            goes(ask.first)
            backAgain()
            appears("Ines Duarte")
            page.waitForIdle()
            assertFalse("it doesn't come back: ${ask.first}", has(hasText(ask.first)))
        }
    }

    @Test fun `it's finished for everyone once that was asked`() {
        show()
        appears("Mark finished")
        button("Mark finished").press()
        appears("It moves to the club's finished books for everyone.")
        assertTrue(asked("finishClubBook").isEmpty())
        dialog("Mark finished").performClick()
        appears("No book picked yet")
        assertEquals(listOf("finishClubBook tide cb-salt"), asked("finishClubBook"))
        assertTrue(has(hasText("4 books")))
    }

    @Test fun `what couldn't be done is said`() {
        service.before = { if (it.startsWith("finishClubBook")) throw BackendError(500, "XX000", "no") }
        show()
        appears("Mark finished")
        button("Mark finished").press()
        appears("It moves to")
        dialog("Mark finished").performClick()
        appears("Couldn't mark it finished.")
        dialog("OK").performClick()
        assertTrue(has(hasText("3 books")))
    }

    @Test fun `one is taken off up next`() {
        show()
        appears("Circe")
        options("Circe", "Remove")
        appears("Remove Circe from Up next?")
        dialog("Remove").performClick()
        goes("Circe")
        assertEquals(listOf("dropClubBook tide cb-next"), asked("dropClubBook"))
        assertTrue(has(hasText("Dune")))
    }

    @Test fun `starting one asks under it, and says what comes of it`() {
        show()
        appears("Circe")
        options("Circe", "Start reading it now")
        appears("Start Circe now?")
        page.onNode(isHeading() and hasText("Start Circe now?")).assertIsFocused()
        assertTrue(has(says("The Salt Road moves to the club's finished books.")) && has(hasText("Everyone in the club gets a note that it started.")))
        fun top(words: String) = page.onNode(says(words)).fetchSemanticsNode().positionInRoot.y
        assertTrue(top("Start Circe now?") < top("Frank Herbert"))
        page.everyTargetIsBigEnough()
        button("Not yet").press()
        goes("Start Circe now?")
        assertTrue(asked("startClubBook").isEmpty())
    }

    @Test fun `it starts with the day that was picked, which a turn keeps`() {
        show()
        appears("Circe")
        options("Circe", "Start reading it now")
        appears("Start Circe now?")
        called("Finish Circe by: Jan 28, 2027").press()
        page.waitForIdle()
        page.onNode(hasClickAction() and hasText("January 20, 2027", substring = true)).performClick()
        button("Set").performClick()
        appears("Finish Circe by: Jan 20, 2027")
        turn.emulateSavedInstanceStateRestore()
        appears("Finish Circe by: Jan 20, 2027")
        button("Start Circe").press()
        goes("Start Circe now?")
        assertEquals(listOf("startClubBook cb-next 2027-01-20"), asked("startClubBook"))
        assertTrue(heading("Circe"))
        assertTrue(has(hasText("January 20 · 20 days left")) && has(hasText("4 books")))
    }

    @Test fun `it can start without a day, once`() {
        show()
        appears("Circe")
        options("Circe", "Start reading it now")
        appears("Start Circe now?")
        button("No date").press()
        goes("Finish Circe by: ")
        called("Set a day to finish Circe by").press()
        appears("Finish Circe by: ")
        button("No date").press()
        goes("Finish Circe by: ")
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("startClubBook")) hold.await() }
        val start = button("Start Circe").fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread { start(); start() }
        page.waitForIdle()
        hold.complete(Unit)
        goes("Start Circe now?")
        assertEquals(listOf("startClubBook cb-next null"), asked("startClubBook"))
    }

    @Test fun `no day before today, and none more than a year out`() {
        show()
        appears("Circe")
        options("Circe", "Start reading it now")
        appears("Start Circe now?")
        called("Finish Circe by: Jan 28, 2027").press()
        page.waitForIdle()
        page.onNode(hasContentDescription("Change to previous month")).performClick()
        page.waitForIdle()
        page.onNode(hasClickAction() and hasText("December 30, 2026", substring = true)).assertIsNotEnabled()
        page.onNode(hasClickAction() and hasText("December 31, 2026", substring = true)).assertIsEnabled()
        repeat(12) {
            page.onNode(hasContentDescription("Change to next month")).performClick()
            page.waitForIdle()
        }
        page.onNode(hasClickAction() and hasText("December 31, 2027", substring = true)).assertIsEnabled()
        page.onNode(hasContentDescription("Change to next month")).performClick()
        page.waitForIdle()
        page.onNode(hasClickAction() and hasText("January 1, 2028", substring = true)).assertIsEnabled()
        page.onNode(hasClickAction() and hasText("January 2, 2028", substring = true)).assertIsNotEnabled()
    }

    @Test fun `a day further out than this phone allows can still be changed`() {
        tide { club -> club.copy(books = club.books.map { it.copy(finishBy = "2029-03-01") }) }
        show()
        appears("Circe")
        called("Change the finish date for The Salt Road").press()
        appears("Finish by: Mar 1, 2029")
        called("Finish by: Mar 1, 2029").performClick()
        page.waitForIdle()
        assertTrue(has(hasText("Set")))
    }

    @Test fun `another admin started something else meanwhile, so nothing is replaced unasked`() {
        show()
        appears("Circe")
        options("Circe", "Start reading it now")
        appears("Start Circe now?")
        tide { club -> club.copy(books = club.books.map { it.copy(current = it.id == "cb-dune") }) }
        button("Start Circe").press()
        appears("The club is reading Dune now.")
        assertTrue(asked("startClubBook").isEmpty())
        dialog("OK").performClick()
        appears("Dune moves to the club's finished books.")
    }

    @Test fun `the day is changed for everyone`() {
        show()
        appears("Circe")
        called("Change the finish date for The Salt Road").press()
        appears("Club finish date")
        assertTrue(has(hasText("The whole club sees this day. Members with the book also see it in their goals.")))
        called("Finish by: Jan 16, 2027").performClick()
        page.waitForIdle()
        page.onNode(hasClickAction() and hasText("January 20, 2027", substring = true)).performClick()
        button("Set").performClick()
        goes("Set")
        turn.emulateSavedInstanceStateRestore()
        appears("Finish by: Jan 20, 2027")
        button("Save").performClick()
        goes("Club finish date")
        assertEquals(listOf("setClubFinishDay cb-salt 2027-01-20"), asked("setClubFinishDay"))
        appears("January 20 · 20 days left")
    }

    @Test fun `a day is set where there was none, and taken away`() {
        tide { club -> club.copy(books = club.books.map { it.copy(finishBy = null) }) }
        show()
        appears("No date set")
        called("Set a date to finish The Salt Road by").press()
        appears("Finish by: Jan 28, 2027")
        assertFalse(has(hasText("Remove the date")))
        button("Save").performClick()
        goes("Club finish date")
        called("Change the finish date for The Salt Road").press()
        appears("Remove the date")
        button("Remove the date").performClick()
        goes("Club finish date")
        assertEquals(listOf("setClubFinishDay cb-salt 2027-01-28", "setClubFinishDay cb-salt null"), asked("setClubFinishDay"))
        appears("No date set")
    }

    @Test fun `a day that didn't save stays in its sheet`() {
        service.before = { if (it.startsWith("setClubFinishDay")) throw lost }
        show()
        appears("Circe")
        called("Change the finish date for The Salt Road").press()
        appears("Club finish date")
        button("Remove the date").performClick()
        appears("You're offline. Check your connection and try again.")
        assertTrue(has(hasText("Club finish date")))
    }

    @Test fun `what it reads, what's next and how it was rated, as pictures`() {
        show()
        appears("Share how we rated Persuasion")
        fun shares(what: String, press: () -> Unit) {
            press()
            until { asked("picture ").any { what in it } }
            page.onNode(hasClickAction() and hasContentDescription("Close") and hasAnyAncestor(isDialog())).performClick()
            until { !has(isDialog()) }
        }
        shares("ClubPick(clubBookId=cb-salt") { button("Share as picture").press() }
        shares("ClubPick(clubBookId=cb-next") { options("Circe", "Share as picture") }
        shares("ClubFinish(clubBookId=cb-Persuasion") { button("Share how we rated Persuasion").press() }
    }

    @Test fun `all twenty it has read are there`() {
        tide { it.copy(finished = (1..20).map { n -> ClubBook("cb-$n", SpaceBook("b$n", "Book number $n"), current = false) }) }
        show()
        appears("Book number 20")
        assertTrue(has(hasText("20 books")))
    }

    @Test fun `before it's loaded, and when it can't be, nothing is said to be missing`() {
        service.before = { if (it.startsWith("club")) throw BackendError(500, "XX000", "no") }
        show()
        appears("Couldn't load this club.")
        assertFalse(has(says("Nothing lined up")) || has(says("No book picked")))
        service.before = {}
        button("Try again").performClick()
        appears("Circe")
    }

    @Test @Config(qualifiers = "w900dp-h1200dp-xhdpi") fun `with the room for it what's next stands beside what's now`() {
        show()
        appears("Circe")
        fun at(words: String) = page.onNode(isHeading() and hasText(words)).fetchSemanticsNode().positionInRoot
        assertTrue(at("Up next").x > at("Reading now").x + 400)
        assertEquals(at("Reading now").y, at("Up next").y, 30f)
        assertEquals(at("Finished").x, at("Up next").x, 1f)
    }

    @Test @Config(fontScale = 2f, qualifiers = "w320dp-h600dp-xhdpi") fun `at the largest text on a small phone it's all still there`() {
        show()
        appears("Circe")
        options("Circe", "Start reading it now")
        appears("Start Circe now?")
        for (words in listOf("Mark finished", "Share as picture", "No date", "Not yet", "Share how we rated Persuasion")) assertTrue(words, page.onNode(hasText(words)).fetchSemanticsNode().size.width > 0)
        page.onNode(hasText("Ana Reyes") and hasText("71%")).assertExists()
        page.everyTargetIsBigEnough()
        assertTrue(page.onNode(hasText("The Salt Road") and isHeading()).fetchSemanticsNode().config.contains(SemanticsProperties.Heading))
    }
}

package live.bookworms.app.friends

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.auth.keyboard
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.GuestbookNote
import live.bookworms.app.data.ME
import live.bookworms.app.data.Someone
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.rules.Bookplate
import live.bookworms.rules.PagePanels
import live.bookworms.rules.Panel
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.ProfileSpace
import live.bookworms.rules.Prompt
import live.bookworms.rules.PromptAnswer
import live.bookworms.rules.ReportReason
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The notes friends leave on a page. */
class GuestbookTest : OnPeople() {
    private var left = 0
    private var landed by mutableStateOf(false)
    private val studio by lazy { PictureStudio(service, PictureFiles(page.activity), copies, ME) }
    private val photos by lazy { AuthorPhotos(service) }
    private var name = "ana_reads"
    private val model by lazy { PersonModel(service, store, copies, ME, name, { ZoneOffset.UTC }) { time } }
    private val ways = PersonDoors(book = {}, stack = { _, _, _ -> }, numbers = {}, finished = { _, _ -> }, author = {}, trophies = {}, person = { opened += "person $it" }, club = { opened += "club $it" }, shelf = {}, message = {})
    private val plate = Bookplate(PlateFrame.Round, PlateInk.Navy, PlateMotif.Cat)

    private fun note(id: String, words: String, by: String?, minutes: Long = 60, plate: Bookplate? = null) =
        GuestbookNote(id, words, before(minutes), by?.let { if (it == ME) service.you else service.somebody(it) }, plate)

    private fun signed(vararg notes: GuestbookNote, on: String = "ana") {
        service.guestbooks = mapOf(on to notes.toList())
    }

    private fun change(id: String, change: (Someone) -> Someone) {
        service.people = service.people.map { if (it.person.id == id) change(it) else it }
    }

    private fun show(id: String = "ana", covers: Boolean = true) {
        name = "${id}_reads"
        runBlocking { store.load(force = true) }
        shows { PersonPage(model, store, photos, quotes, studio, ways, covers, { null }, { left++ }) { opened += "back" } }
        appears("@$name")
    }

    /** Opened by "Sign guestbook", from wherever they were held. */
    private fun lands() {
        runBlocking { store.load(force = true) }
        shows { PersonPage(model, store, photos, quotes, studio, ways, true, { null }, {}, land = Panel.Guestbook.takeIf { !landed }, landed = { landed = true }) {} }
    }

    private fun showsYours() {
        name = service.you.username
        val own = OwnPage(worn = false, toTop = 0, again = {}, privacy = {}, goals = {}, stats = {}, themeBook = {}, moves, change = {})
        shows { PersonPage(model, store, photos, quotes, studio, ways, true, { null }, {}, own, back = null) }
    }

    private val box get() = page.onNode(hasSetTextAction() and hasText("Sign Ana's guestbook"))
    private fun tap(words: String) = to(words).performSemanticsAction(SemanticsActions.OnClick)
    private fun said(question: String) = service.asked.filter { it.startsWith(question) }
    private fun write(words: String) {
        to("Sign Ana's guestbook")
        box.performTextInput(words)
    }

    @Test fun `a friend signs, and the note is there once the database has it`() {
        show()
        to("Ana's guestbook")
        page.onNode(isHeading() and hasText("Ana's guestbook")).assertExists()
        to("Post note").assertIsNotEnabled()
        to("0/280")
        to("No notes yet. Be the first.")
        write(" Read Emma! ")
        to("12/280")
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("guestbook")) hold.await() }
        tap("Post note")
        until { said("signGuestbook").isNotEmpty() }
        assertFalse("not before it's sure", has(hasText("Just now", substring = true)))
        hold.complete(Unit)
        appears("Just now")
        to("Read Emma!")
        assertEquals(listOf("signGuestbook ana Read Emma!"), said("signGuestbook"))
        to("0/280")
        nowhere(hasText("No notes yet. Be the first."))
    }

    @Test fun `more than 280 letters are pointed out, and none is cut`() {
        show()
        write("a".repeat(300))
        to("300/280")
        assertTrue(has(hasText("That's 300 characters. This can have 280.")))
        to("Post note").assertIsNotEnabled()
    }

    @Test fun `without a connection the words stay, and twice at once is one note`() {
        show()
        write("Read Emma!")
        service.before = { if (it.startsWith("signGuestbook")) throw lost }
        tap("Post note")
        appears("You're offline.")
        assertTrue(has(hasText("Read Emma!")))
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("signGuestbook")) hold.await() }
        val press = to("Post note").fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread {
            repeat(2) { assertTrue(press()) }
        }
        hold.complete(Unit)
        until { service.guestbooks["ana"].orEmpty().isNotEmpty() }
        page.waitForIdle()
        assertEquals(1, service.guestbooks.getValue("ana").size)
    }

    private fun back() = page.runOnIdle { page.activity.onBackPressedDispatcher.onBackPressed() }

    @Test fun `leaving with words in the box asks first, and not once you aren't friends anymore`() {
        show()
        write("Read Emma!")
        back()
        appears("Discard what you wrote?")
        dialog("Keep writing").performClick()
        assertFalse("back" in opened)
        called("Back").performClick()
        dialog("Discard").performClick()
        page.waitForIdle()
        assertEquals(listOf("back"), opened)
        service.friendIds = listOf("leo")
        runBlocking { store.load(force = true) }
        until { page.onAllNodes(hasSetTextAction()).fetchSemanticsNodes().isEmpty() }
        called("Back").performClick()
        page.waitForIdle()
        assertEquals("nothing to keep", listOf("back", "back"), opened)
    }

    @Test fun `somebody who isn't a friend reads, and can't sign`() {
        change("priya") { it.copy(seesShelf = true) }
        signed(note("n1", "Hello!", "leo"), on = "priya")
        show("priya")
        to("Hello!")
        assertFalse(has(hasSetTextAction()))
        to("Leo Park's page").performClick()
        assertEquals(listOf("person leo_reads"), opened)
    }

    @Test fun `and sees nothing when there's nothing`() {
        change("priya") { it.copy(seesShelf = true) }
        show("priya")
        until { "guestbook priya" in service.asked }
        nowhere(hasText("Priya's guestbook"))
    }

    @Test fun `your own page says what it's for`() {
        showsYours()
        to("Your guestbook")
        to("Friends can leave you notes here: a rec, a hello, a “you HAVE to read this.”")
        assertFalse(has(hasSetTextAction()))
    }

    @Test fun `on your page each note has a menu, and holding it opens it too`() {
        signed(note("n1", "Hello!", "leo"), note("n2", "Hi!", "ana"), on = ME)
        showsYours()
        tap("More for Leo Park's note")
        pick("Report")
        appears("Report note")
        page.onAllNodes(hasClickAction() and hasContentDescription("Cancel")).onFirst().performClick()
        to("Hi!").performTouchInput { longClick() }
        pick("Remove")
        appears("Remove this note?")
        page.onNode(hasText("It's deleted for good.")).assertIsDisplayed()
        assertTrue(said("removeNote").isEmpty())
        dialog("Remove").performClick()
        until { service.guestbooks.getValue(ME).map { it.id } == listOf("n1") }
        goes("Hi!")
        signed(note("n1", "Hello!", "leo"), note("n3", "Hey!", "ana"), on = ME)
        runBlocking { model.load() }
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("removeNote")) hold.await() }
        tap("More for Leo Park's note")
        pick("Remove")
        dialog("Remove").performClick()
        until { said("removeNote n1").isNotEmpty() }
        tap("More for Ana Reyes' note")
        page.onNode(hasClickAction() and hasText("Remove")).assertIsNotEnabled()
        hold.complete(Unit)
        goes("Hello!")
        page.onNode(hasClickAction() and hasText("Remove")).assertIsEnabled()
        page.everyTargetIsBigEnough()
    }

    @Test fun `your own note can be removed, anybody else's reported`() {
        change("ana") { it.copy(seesShelf = true) }
        signed(note("n1", "Oops", ME), note("n2", "Hello!", "leo"))
        show()
        tap("Report")
        appears("Report note")
        page.onNode(hasText(ReportReason.entries.first().label)).performClick()
        page.onNode(hasClickAction() and hasText("Send report")).performSemanticsAction(SemanticsActions.OnClick)
        until { said("reportNote n2").isNotEmpty() }
        appears("Reported. Thanks.")
        page.onAllNodes(hasClickAction() and hasContentDescription("Cancel")).onFirst().performClick()
        service.before = { if (it.startsWith("removeNote")) throw BackendError(500, "XX000", "no") }
        tap("Remove")
        dialog("Remove").performClick()
        appears("Couldn't remove that note.")
        page.everyTargetIsBigEnough()
        dialog("OK").performClick()
        to("Oops")
    }

    @Test fun `a bookplate signs, in the picture's place or small beside the name`() {
        change("ana") { it.copy(seesShelf = true) }
        change("leo") { it.copy(person = it.person.copy(avatarUrl = "https://pictures.example/leo/photo.jpg")) }
        signed(note("n1", "Hello!", "leo", plate = plate), note("n2", "Hi!", "ines", plate = plate), note("n3", "Hey!", "tom"))
        show()
        to("Hey!")
        val plates = page.onAllNodes(hasContentDescription("bookplate", substring = true), useUnmergedTree = true)
        plates.fetchSemanticsNodes().single().let { assertTrue("$it", it.size.width in 40..50) }
        page.onNode(hasContentDescription("Leo Park's bookplate", substring = true)).assertExists()
        assertTrue("the drawing leads to them as a picture would", has(hasClickAction() and hasContentDescription("Ines Duarte's page")))
    }

    @Test fun `somebody who isn't here anymore is Someone, and leads nowhere`() {
        change("ana") { it.copy(seesShelf = true) }
        signed(note("n1", "Hello!", null))
        show()
        to("Hello!")
        assertTrue(has(hasText("Someone")))
        assertFalse(has(hasContentDescription("Someone's page")))
    }

    @Test fun `swear words are covered`() {
        change("ana") { it.copy(seesShelf = true) }
        signed(note("n1", "This shit is good", "leo"))
        show()
        to("is good")
        assertFalse(has(hasText("shit", substring = true)))
    }

    @Test fun `notes that couldn't be asked aren't called none, and can still be left`() {
        service.before = { if (it.startsWith("guestbook")) throw lost }
        show()
        to("Couldn't load the notes.")
        assertFalse(has(hasText("No notes yet", substring = true)))
        assertTrue(has(hasSetTextAction()))
    }

    @Test fun `a guestbook they hid isn't there`() {
        change("ana") { it.copy(space = ProfileSpace(panels = PagePanels(hidden = listOf(Panel.Guestbook)))) }
        show()
        until { "guestbook ana" in service.asked }
        nowhere(hasText("Ana's guestbook"))
    }

    @Test fun `it opens at the guestbook, once all above it is there`() {
        change("ana") { it.copy(seesShelf = true) }
        service.anaShows()
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("reading")) hold.await() }
        lands()
        appears("@ana_reads")
        assertFalse(landed)
        hold.complete(Unit)
        until { landed }
        page.onNode(isHeading() and hasText("Ana's guestbook")).assertIsDisplayed()
        assertTrue(has(hasText("Post note")))
        to("@ana_reads").assertIsDisplayed()
    }

    @Test fun `also where they put it, before their bookcase`() {
        change("ana") { it.copy(seesShelf = true, space = ProfileSpace(panels = PagePanels(order = listOf(Panel.Favorites, Panel.Prompts, Panel.Guestbook, Panel.Bookcase)), prompts = List(3) { n -> PromptAnswer(Prompt.entries[n], "Answer ".repeat(60)) })) }
        service.anaShows()
        lands()
        until { landed }
        page.onNode(isHeading() and hasText("Ana's guestbook")).assertIsDisplayed()
    }

    @Test fun `it opens at its top when they hid it`() {
        change("ana") { it.copy(space = ProfileSpace(panels = PagePanels(hidden = listOf(Panel.Guestbook)))) }
        lands()
        until { landed }
        page.onNode(hasText("@ana_reads")).assertIsDisplayed()
    }

    @Test fun `whoever scrolls meanwhile stays where they are`() {
        service.anaShows()
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("guestbook")) hold.await() }
        lands()
        to("The Salt Road")
        val at = { page.onAllNodes(says("The Salt Road")).onFirst().getUnclippedBoundsInRoot().top }
        val before = at()
        hold.complete(Unit)
        until { landed }
        assertEquals(before, at())
    }

    @Test fun `the box and its button stay above the keyboard while you write`() {
        change("ana") { it.copy(seesShelf = true) }
        service.anaShows()
        signed(*Array(6) { note("n$it", "Hello!", "leo") })
        show()
        to("Sign Ana's guestbook")
        box.performClick()
        page.keyboard(400)
        page.waitForIdle()
        val end = page.onNode(hasClickAction() and hasText("Post note")).getUnclippedBoundsInRoot().bottom
        assertTrue("it ends at $end", end <= 491.dp)
    }
}

package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.assertHasNoClickAction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.data.SharedClub
import live.bookworms.app.data.Someone
import live.bookworms.app.data.TheirBookcase
import live.bookworms.app.data.TheirReading
import live.bookworms.app.design.Theme
import live.bookworms.app.design.dress
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Layout
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.rules.Bookplate
import live.bookworms.rules.Mode
import live.bookworms.rules.PagePanels
import live.bookworms.rules.PageStatus
import live.bookworms.rules.PageTheme
import live.bookworms.rules.Panel
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.ProfileSpace
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Trophy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PersonPageTest : OnPeople() {
    private var left = 0
    private val studio by lazy { PictureStudio(service, PictureFiles(page.activity), copies, ME) }
    private val photos by lazy { AuthorPhotos(service) }
    private val models = mutableMapOf<String, PersonModel>()

    /** It stays when the phone turns, as in the app. */
    private fun model(username: String) = models.getOrPut(username) { PersonModel(service, store, copies, ME, username, { ZoneOffset.UTC }) { time } }
    private val ways = PersonDoors(
        book = { opened += "book $it" }, stack = { ref, kind, layout -> opened += "stack $ref $kind $layout" }, numbers = { opened += "numbers $it" }, finished = { reader, scope -> opened += "finished ${reader?.id} $scope" },
        author = { opened += "author $it" }, trophies = { opened += "trophies ${it?.id}" }, person = { opened += "person $it" }, club = { opened += "club $it" }, shelf = { opened += "shelf $it" }, message = { opened += "write to ${it.id}" },
    )
    private fun show(id: String) = shows { PersonPage(model("${id}_reads"), store, photos, quotes, studio, ways, true, { null }, { left++ }, duel = { opened += "duel ${it.id}" }) { opened += "back" } }
    private fun kept(id: String) = runBlocking { copies.read(ME, FriendStore.pageOf("${id}_reads"), PageCopy.serializer()) }
    private fun keeps(id: String, copy: PageCopy) = runBlocking { copies.write(ME, FriendStore.pageOf("${id}_reads"), PageCopy.serializer(), copy) }
    private fun more(name: String) {
        called("More").performClick()
        pick(name)
    }

    @Test fun `it says who they are, and which clubs you share`() {
        service.people = service.people.map { if (it.person.id == "ana") it.copy(clubs = listOf(SharedClub("tide", "Tidewater"), SharedClub("owls", "Night Owls"))) else it }
        show("ana")
        appears("Mostly sea stories.")
        page.onNode(isHeading() and hasText("Ana Reyes")).assertIsDisplayed()
        page.onNode(hasText("@ana_reads")).assertIsDisplayed()
        page.onNode(hasText("You're both in")).assertIsDisplayed()
        page.everyTargetIsBigEnough()
        button("Night Owls").performClick()
        assertEquals(listOf("club owls"), opened)
    }

    private fun space(change: (Someone) -> Someone) {
        service.people = service.people.map { if (it.person.id == "ana") change(it) else it }
    }

    /** How words are drawn, by where the page has them first. */
    private fun style(words: String): TextStyle {
        val drawn = mutableListOf<TextLayoutResult>()
        page.onAllNodes(hasText(words)).onFirst().performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(drawn) }
        return drawn.single().layoutInput.style
    }

    @Test fun `their page wears their theme, and what you ask of it yours`() {
        service.anaShows()
        space { it.copy(space = ProfileSpace(theme = PageTheme(accent = "rose", font = "mono"))) }
        show("ana")
        appears("Mostly sea stories.")
        assertEquals(FontFamily.Monospace, style("Ana Reyes").fontFamily)
        to("Filter and view").performClick()
        appears("Show as")
        assertEquals(Theme.serif, style("Filter and view").fontFamily)
        assertEquals(dress(null, Mode.Night).card.ink, style("Filter and view").color)
    }

    @Test fun `their status is one stop, with its age, and its swear words covered`() {
        space { it.copy(space = ProfileSpace(status = PageStatus("Ch. 32, do not fucking talk to me", before(60 * 30), pinned = false))) }
        show("ana")
        appears("Status: ")
        page.onNode(hasContentDescription("Status: Ch. 32, do not f•••••• talk to me. Set yesterday")).assertIsDisplayed()
        assertFalse(has(says("fucking")))
    }

    private fun left(what: SemanticsMatcher) = page.onNode(what).getUnclippedBoundsInRoot().left

    @Test fun `a bookplate stands where their picture would, and never beside a photo`() {
        val plate = hasContentDescription("Ana Reyes's bookplate: cat, initials A R")
        space { it.copy(bookplate = Bookplate(PlateFrame.Round, PlateInk.Navy, PlateMotif.Cat, "AR")) }
        show("ana")
        appears("@ana_reads")
        page.onNode(plate).assertIsDisplayed()
        fun pictured(file: String) {
            space { it.copy(person = it.person.copy(avatarUrl = "https://pictures.example/ana/$file")) }
            page.runOnIdle { models.getValue("ana_reads").again() }
        }
        pictured("7.jpg")
        until { !has(plate) }
        // The same one as a file is for lists. Here it's drawn, large.
        pictured("bookplate-7.png")
        until { has(plate) }
        // On covers too.
        space { it.copy(space = ProfileSpace(topBooks = (1..5).map { n -> SpaceBook("b$n", "Book $n", coverUrl = "https://covers.example/$n.jpg") })) }
        page.runOnIdle { models.getValue("ana_reads").again() }
        until { left(isHeading() and hasText("Ana Reyes")) == left(hasText("Mostly sea stories.")) }
        assertTrue(has(plate))
    }

    /** With covers enough they run behind the top of the card, and the picture stands on them, over the name. */
    @Test fun `five covers make a banner, and four don't`() {
        val books = (1..5).map { SpaceBook("b$it", "Book $it", coverUrl = "https://covers.example/$it.jpg") }
        space { it.copy(space = ProfileSpace(topBooks = books.take(4))) }
        show("ana")
        appears("@ana_reads")
        val name = isHeading() and hasText("Ana Reyes")
        assertTrue(left(name) > left(hasText("Mostly sea stories.")) + 70.dp)
        space { it.copy(space = ProfileSpace(topBooks = books)) }
        page.runOnIdle { models.getValue("ana_reads").again() }
        until { left(name) == left(hasText("Mostly sea stories.")) }
        assertFalse("They're only for looks.", has(hasContentDescription("Book 1")))
        // Hidden, they aren't behind the name either.
        space { it.copy(space = ProfileSpace(topBooks = books, panels = PagePanels(hidden = listOf(Panel.TopBooks)))) }
        page.runOnIdle { models.getValue("ana_reads").again() }
        until { left(name) > left(hasText("Mostly sea stories.")) + 70.dp }
    }

    @Test fun `somebody new can be asked, and the request taken back`() {
        show("priya")
        appears("Add friend")
        button("Add friend").performClick()
        appears("Cancel request")
        until { "addFriend priya" in service.asked }
        until { runCatching { button("Cancel request").assertIsEnabled() }.isSuccess }
        button("Cancel request").performClick()
        appears("Add friend")
        assertEquals(emptyList<String>(), service.youAsked - "tom")
    }

    @Test fun `a request that's still on its way can't be taken back yet`() {
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addFriend")) hold.await() }
        show("priya")
        appears("Add friend")
        button("Add friend").performClick()
        appears("Cancel request")
        button("Cancel request").assertIsNotEnabled()
        hold.complete(Unit)
        until { runCatching { button("Cancel request").assertIsEnabled() }.isSuccess }
    }

    @Test fun `somebody who takes no requests can't be asked`() {
        show("quiet")
        appears("@quiet_reads")
        page.waitForIdle()
        assertFalse(has(hasText("Add friend")))
    }

    @Test fun `after you accept, what they let you see is asked again`() {
        show("ines")
        appears("Accept request")
        page.onNode(hasText("Decline")).assertIsDisplayed()
        service.people = service.people.map { if (it.person.id == "ines") it.copy(bio = "Now you see this.") else it }
        button("Accept request").performClick()
        appears("Now you see this.")
        assertFalse(has(hasText("Decline")))
        assertTrue("ines" in service.friendIds)
    }

    @Test fun `a request can be turned down`() {
        show("ines")
        appears("Decline")
        button("Decline").performClick()
        appears("Add friend")
        assertFalse("ines" in service.askedYou)
    }

    @Test fun `ending a friendship asks first`() {
        show("ana")
        appears("Mostly sea stories.")
        more("Unfriend")
        appears("Unfriend Ana Reyes?")
        page.onNode(hasText("They aren't told, and you can add them again later.")).assertIsDisplayed()
        dialog("Cancel").performClick()
        goes("Unfriend Ana Reyes?")
        assertTrue("ana" in service.friendIds)
        more("Unfriend")
        dialog("Unfriend").performClick()
        appears("Add friend")
        assertFalse("ana" in service.friendIds)
    }

    @Test fun `only a friend can be unfriended`() {
        show("priya")
        appears("Add friend")
        called("More").performClick()
        appears("Report")
        assertFalse(has(hasText("Unfriend")))
    }

    @Test fun `blocking asks first, and then the page and its copy go`() {
        show("ana")
        appears("Mostly sea stories.")
        until { kept("ana") != null }
        more("Block")
        appears("You won't see each other anywhere in Book Worms, and any friendship ends. They aren't told.")
        dialog("Block").performClick()
        until { left == 1 }
        assertEquals(listOf("ana", "zed"), service.blockedIds)
        until { kept("ana") == null }
    }

    @Test fun `a block you said yes to while they're still being accepted isn't lost`() {
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("acceptFriend")) hold.await() }
        show("ines")
        appears("Accept request")
        button("Accept request").performClick()
        until { service.asked.any { it.startsWith("acceptFriend") } }
        more("Block")
        dialog("Block").performClick()
        goes("Block Ines Duarte?")
        hold.complete(Unit)
        until { left == 1 }
        assertTrue("ines" in service.blockedIds)
        assertFalse("ines" in service.friendIds)
    }

    @Test fun `a block that didn't save leaves the page, and says so`() {
        show("ana")
        appears("Mostly sea stories.")
        service.before = { if (it.startsWith("block ")) throw lost }
        more("Block")
        dialog("Block").performClick()
        appears("You're offline.")
        assertEquals(0, left)
        dialog("OK").performClick()
        page.onNode(hasText("Ana Reyes")).assertIsDisplayed()
    }

    @Test fun `somebody can be reported`() {
        show("ana")
        appears("Mostly sea stories.")
        more("Report")
        appears("Report Ana Reyes")
        page.onNode(hasText("Spam") and hasClickAction()).performClick()
        button("Send report").performScrollTo().performClick()
        appears("Reported. Thanks.")
        assertTrue(service.asked.any { it.startsWith("report ana spam") })
    }

    @Test fun `nobody by that name leaves no copy`() {
        keeps("gone", PageCopy(reader("gone", "Gone Girl")))
        show("gone")
        appears("Profile not found")
        page.onNode(hasText("They may have changed their username.")).assertIsDisplayed()
        assertFalse(has(hasText("Gone Girl")))
        assertFalse(has(says("More")))
        until { kept("gone") == null }
    }

    @Test fun `without a connection the last copy shows, and says so`() {
        keeps("ana", PageCopy(service.people[0]))
        service.before = { throw lost }
        show("ana")
        appears("Mostly sea stories.")
        appears("These may be out of date. You're not connected.")
    }

    @Test fun `without a connection or a copy it can be tried again`() {
        service.before = { throw lost }
        show("ana")
        appears("You're not connected. Connect to see this page.")
        service.before = {}
        button("Try again").performClick()
        appears("Mostly sea stories.")
    }

    @Test fun `a change that failed is put back and told`() {
        show("priya")
        appears("Add friend")
        service.before = { if (it.startsWith("addFriend")) throw BackendError(500, "500", "no") }
        button("Add friend").performClick()
        appears("That didn't save.")
        dialog("OK").performClick()
        page.onNode(hasText("Add friend")).assertIsDisplayed()
        assertTrue(BookActions.DIDNT_SAVE.startsWith("That didn't save."))
    }

    @Test fun `an open question stays when the phone turns`() {
        show("ana")
        appears("Mostly sea stories.")
        more("Block")
        appears("Block Ana Reyes?")
        turn.emulateSavedInstanceStateRestore()
        appears("Block Ana Reyes?")
        assertNull(service.asked.find { it.startsWith("block ") })
    }

    @Test fun `your reading match is for a friend whose library you see`() {
        service.anaShows()
        show("ana")
        appears("Ana's bookcase")
        button("Reading match").performClick()
        until { service.asked.any { it.startsWith("picture Match(friendId=ana, named=false)") } }
        appears("Show our first names")
        turn.emulateSavedInstanceStateRestore()
        appears("Show our first names")
        called("Close").performClick()
        goes("Show our first names")
    }

    @Test fun `a friend who keeps their library has no reading match, but can be challenged`() {
        show("ana")
        appears("isn't shared with you.")
        assertFalse(has(hasText("Reading match")))
        called("Challenge to a duel").assert(hasText("Duel")).performClick()
        assertEquals(listOf("duel ana"), opened)
    }

    @Test fun `a friend can be written to`() {
        show("ana")
        appears("isn't shared with you.")
        button("Message").performClick()
        assertEquals(listOf("write to ana"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `who sees their library too has both, one under the other when they don't fit`() {
        service.anaShows()
        show("ana")
        appears("Ana's bookcase")
        button("Message").assertExists()
        called("Challenge to a duel").assertExists()
        button("Reading match").assertExists()
    }

    @Test fun `somebody who isn't a friend has no reading match, also when you see their library`() {
        service.anaShows()
        service.friendIds = listOf("leo")
        show("ana")
        appears("Add friend")
        appears("Ana's bookcase")
        assertFalse(has(hasText("Reading match")) || has(hasText("Duel")) || has(hasText("Message")))
    }

    // What they read

    @Test fun `it says how much they've read, and each number opens its books`() {
        service.anaShows()
        show("ana")
        appears("1,204")
        page.onNode(hasContentDescription("1,204 books read")).performClick()
        page.onNode(hasContentDescription("31 this year")).performClick()
        page.onNode(hasContentDescription("1 reading now")).performClick()
        assertEquals(listOf("finished ana all", "finished ana 2026", "stack null null List"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `a zero isn't said, and with their dates hidden this year isn't a door`() {
        service.anaShows { it.copy(books = it.books.filter { row -> row.status != "reading" }, bookcase = it.bookcase.copy(showDates = false)) }
        show("ana")
        appears("31 this year")
        assertFalse(has(says("reading now")))
        page.onNode(hasContentDescription("31 this year")).assertHasNoClickAction()
        page.onNode(hasContentDescription("1,204 books read")).assertHasClickAction()
    }

    @Test fun `their goal, their streak and what they read most`() {
        service.anaShows()
        show("ana")
        appears("12 of 30 books toward their 2026 goal")
        page.onNode(hasContentDescription("9 day streak")).assertExists()
        page.onNode(hasContentDescription("1 day this week")).assertExists()
        appears("Reads most in 2026")
        page.onNode(hasContentDescription("Most read author: Ines Duarte")).assertExists()
        to("Ana's books in numbers").performClick()
        assertEquals(listOf("numbers NumbersReader(id=ana, firstName=Ana)"), opened)
    }

    @Test fun `how many trophies they've earned leads to them`() {
        service.anaShows()
        service.boards = mapOf("ana" to listOf(Trophy("critic", "social", listOf(1, 10), value = 1.0, levels = listOf(1), earnedAt = before(60))))
        show("ana")
        appears("1 trophy")
        page.onNode(hasContentDescription("1 trophy")).assert(SemanticsMatcher("says where it leads") { it.config[SemanticsActions.OnClick].label == "open the trophies" }).performClick()
        assertEquals(listOf("trophies ana"), opened)
    }

    @Test fun `numbers that couldn't be asked say nothing`() {
        service.anaShows()
        service.before = { if (it.startsWith("numbersTeaser")) throw lost }
        show("ana")
        appears("12 of 30 books")
        page.waitForIdle()
        assertFalse(has(says("in numbers")))
        assertFalse(has(says("out of date")))
    }

    @Test fun `their bookcase, and a tap opens the book`() {
        service.anaShows()
        show("ana")
        appears("Ana's bookcase")
        to("Reading now")
        to("Emma").performClick()
        assertEquals(listOf("book book-Emma"), opened)
    }

    @Test fun `a library that isn't shared says so and is never asked for`() {
        service.anaShows()
        service.people = service.people.map { if (it.person.id == "ana") it.copy(seesShelf = false) else it }
        show("ana")
        appears("Ana Reyes' library isn't shared with you.")
        assertFalse(has(says("books read")))
        assertFalse(service.asked.any { it.startsWith("reading ana") || it.startsWith("numbersTeaser") })
    }

    @Test fun `an empty library says so`() {
        service.anaShows { TheirReading() }
        service.teaser = null
        show("ana")
        appears("Nothing in the library yet.")
        assertFalse(has(hasText("Reading") and isHeading()))
    }

    @Test fun `what they don't share anymore goes from the page and the copy`() {
        service.anaShows()
        show("ana")
        appears("Ana's bookcase")
        until { kept("ana")?.numbers != null }
        service.people = service.people.map { if (it.person.id == "ana") it.copy(seesShelf = false) else it }
        runBlocking { model("ana_reads").load() }
        appears("Ana Reyes' library isn't shared with you.")
        assertFalse(has(says("Emma")))
        assertFalse(has(says("in numbers")))
        until { kept("ana")?.reading == null }
        assertNull(kept("ana")!!.numbers)
    }

    @Test fun `books that couldn't be loaded can be tried again`() {
        service.anaShows()
        service.before = { if (it.startsWith("reading ana")) throw BackendError(500, "500", "no") }
        show("ana")
        appears("Couldn't load Ana's library.")
        assertFalse(has(says("Nothing in the library yet.")))
        service.before = {}
        button("Try again").performClick()
        appears("books read")
    }

    @Test fun `one of their shelves, their comics alone, and the way back`() {
        service.anaShows()
        show("ana")
        appears("Ana's bookcase")
        to("Shelf").performClick()
        pick("Favorites (2)")
        to("The best of them.")
        assertFalse(has(hasText("Reading now")))
        to("Filter and view").performClick()
        page.onNode(hasText("Comics") and hasClickAction()).performClick()
        page.onNode(hasText("Title") and hasClickAction()).performScrollTo().performClick()
        called("Close").performClick()
        to("Comics: 1 book")
        button("Clear").performScrollTo().performClick()
        goes("Comics: 1 book")
        turn.emulateSavedInstanceStateRestore()
        to("The best of them.")
        to("Shelf").performClick()
        pick("Open this shelf's page")
        assertEquals(listOf("shelf f"), opened)
        page.runOnUiThread { page.activity.onBackPressedDispatcher.onBackPressed() }
        goes("The best of them.")
        assertEquals(listOf("shelf f"), opened)
    }

    @Test fun `how it's grouped is theirs to choose, how it shows is yours`() {
        service.anaShows { it.copy(books = it.books.filter { row -> row.book.comicKind == null }, bookcase = TheirBookcase(arrange = "year")) }
        show("ana")
        to("Read in 2026")
        // It may stand under the tab bar.
        to("View").performSemanticsAction(SemanticsActions.OnClick)
        page.onNode(hasText("Grouped by year read")).assertExists()
        assertFalse(has(hasText("Type")))
        page.onNode(hasText("List") and hasClickAction()).performClick()
        called("Close").performClick()
        until { model("ana_reads").view.value?.layout == Layout.List }
    }

    @Test fun `a shelf you folded is folded the next time too`() {
        service.anaShows()
        show("ana")
        to("Reading now").performClick()
        until { kept("ana")?.folded == listOf("reading") }
        models.clear()
        turn.emulateSavedInstanceStateRestore()
        appears("Ana's bookcase")
        until { model("ana_reads").view.value?.sections?.any { it.folded && it.key == "reading" } == true }
    }
}

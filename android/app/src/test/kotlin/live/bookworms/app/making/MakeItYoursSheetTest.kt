package live.bookworms.app.making

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import java.time.LocalDate
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Look
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.MyPage
import live.bookworms.app.data.SavedTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.finish.FinishOverlay
import live.bookworms.app.finish.FinishStyle
import live.bookworms.app.friends.OnYourPage
import live.bookworms.app.home.HomeCards
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Layout
import live.bookworms.app.library.LibraryModel
import live.bookworms.app.library.TagStore
import live.bookworms.app.library.row
import live.bookworms.app.settings.PictureChooser
import live.bookworms.rules.FoundBook
import live.bookworms.rules.MakeItYoursStep
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.ThemeChoices
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

private const val YOUR_OWN = "Add your own"
private const val FIND = "Search for a book you love"

/** The six steps of Make it yours, each pick saved as it's made. */
class MakeItYoursSheetTest : OnYourPage() {
    private val making by lazy { MakeItYours(your, parts.dress, looks) }
    private val library by lazy { LibraryModel(service, shelf, TagStore(service, copies, ME), MutableStateFlow(null), MutableStateFlow(null), copies, ME) }
    private val me = MutableStateFlow<Me?>(Me("Sam Reed", "sam"))
    private val with by lazy {
        MakingParts(parts, library, HomeCards(service, copies, ME, notes), FinishStyle(service, copies, ME, notes), PictureChooser(ME, notes, { service.bookplate }, picture), me) { LocalDate.parse("2026-12-31") }
    }
    private var up by mutableStateOf(true)

    init {
        service.profile = service.profile.copy(genres = listOf("Fantasy"))
        service.books = listOf(row("Emma", updated = "2026-12-01T10:00:00Z"), row("Dune", updated = "2026-12-20T10:00:00Z"))
        service.found = { listOf(FoundBook("Saga", authors = listOf("Brian Vaughan"), openLibraryId = "OL1W")) }
        service.look = Look("night", "cover", 80)
    }

    private fun top(vararg titles: String) {
        service.myPage = MyPage(top = titles.map { SpaceBook("book-$it", it, listOf("Ana Writer")) })
    }

    private fun starts(first: MakeItYoursStep = MakeItYoursStep.Genres, byItself: Boolean = false, there: String = first.title) {
        shows {
            // The page under it has its own.
            FinishOverlay(notes, buzzes = false)
            if (up) MakeItYoursSheet(making, with, byItself, first) { up = false }
        }
        appears(there)
    }

    private fun on(step: MakeItYoursStep) = until { has(isHeading() and hasText(step.title)) }
    private fun closes() = until { !up }
    private fun chip(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun settled() {
        until { !making.waits }
        page.waitForIdle()
    }

    // From step to step

    @Test fun `it goes through six steps, and back`() {
        starts()
        appears("Step 1 of 6")
        assertFalse(has(hasText("Back")))
        for (step in MakeItYoursStep.entries.drop(1)) {
            tap("Next")
            on(step)
            appears("Step ${step.ordinal + 1} of 6")
            assertTrue(has(hasText(step.detail)))
            page.everyTargetIsBigEnough()
        }
        assertFalse(has(hasText("Next")))
        tap("Back")
        on(MakeItYoursStep.Bookcase)
        tap("Next")
        tap("Finish")
        closes()
        assertEquals("nothing was picked", emptyList<String>(), sent)
    }

    @Test fun `only when it opened by itself it says why, and only once`() {
        starts(byItself = true)
        assertTrue(has(hasText(MakeItYoursStep.INTRO)))
        tap("Next")
        on(MakeItYoursStep.Books)
        assertFalse(has(hasText(MakeItYoursStep.INTRO)))
    }

    @Test fun `asked for, it starts with the step`() {
        starts()
        assertFalse(has(hasText(MakeItYoursStep.INTRO)))
    }

    @Test @Config(qualifiers = "w411dp-h500dp-xhdpi") fun `each step starts at its top`() {
        starts(MakeItYoursStep.Picture)
        page.onNode(hasClickAction() and hasContentDescription("Mushroom house on", substring = true)).performScrollTo()
        tap("Next")
        on(MakeItYoursStep.Bookcase)
        page.onNode(isHeading() and hasText(MakeItYoursStep.Bookcase.title)).assertIsDisplayed()
    }

    @Test fun `turning the phone stays on the step, with what's picked`() {
        starts()
        tap("Next")
        on(MakeItYoursStep.Books)
        tap("Next")
        on(MakeItYoursStep.Theme)
        tap("Paper")
        turn.emulateSavedInstanceStateRestore()
        on(MakeItYoursStep.Theme)
        chip("Paper").assertIsSelected()
    }

    // Saving

    @Test fun `a genre is saved a moment after the tap`() {
        starts()
        chip("Fantasy").assertIsSelected()
        tap("Horror")
        settled()
        assertEquals(listOf("saveProfile genres=Fantasy+Horror"), sent)
    }

    @Test fun `one you typed counts when you go on, added or not`() {
        starts()
        write(YOUR_OWN, "Solarpunk")
        tap("Next")
        on(MakeItYoursStep.Books)
        settled()
        assertEquals(listOf("saveProfile genres=Fantasy+Solarpunk"), sent)
        tap("Back")
        chip("Solarpunk").assertIsSelected()
        assertTrue(has(hasSetTextAction() and hasText(YOUR_OWN)))
        assertFalse(has(hasSetTextAction() and hasText("Solarpunk", substring = true)))
    }

    @Test fun `closing it right after a pick saves that first`() {
        starts()
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("save")) slow.await() }
        tap("Horror")
        called("Close").performClick()
        until { sent.isNotEmpty() }
        assertTrue(up)
        slow.complete(Unit)
        closes()
        assertEquals(listOf("saveProfile genres=Fantasy+Horror"), sent)
    }

    @Test fun `Finish saves what you typed, once`() {
        starts(MakeItYoursStep.More)
        making.change { it.copy(genres = listOf("Horror")) }
        val press = button("Finish").fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread { repeat(2) { press() } }
        closes()
        assertEquals(listOf("saveProfile genres=Horror"), sent)
    }

    @Test fun `leaving the app saves without waiting`() {
        starts()
        page.mainClock.autoAdvance = false
        tap("Horror")
        page.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        assertEquals(listOf("saveProfile genres=Fantasy+Horror"), sent)
    }

    @Test fun `what can't be saved keeps it open and says why, until it's saved or you discard it`() {
        starts()
        service.before = { if (it.startsWith("save")) throw BackendError(null, "offline", "") }
        tap("Horror")
        called("Close").performClick()
        appears(BookActions.OFFLINE)
        assertTrue(up)
        chip("Horror").assertIsSelected()
        page.everyTargetIsBigEnough()
        called("Close").performClick()
        appears("Save your changes?")
        dialog("Keep editing").performClick()
        goes("Save your changes?")
        service.before = {}
        tap("Try again")
        goes(BookActions.OFFLINE)
        assertEquals(listOf("Fantasy", "Horror"), service.profile.genres)
        called("Close").performClick()
        closes()
    }

    @Test fun `discarding goes back to what your account has`() {
        starts()
        service.before = { if (it.startsWith("save")) throw BackendError(null, "offline", "") }
        tap("Horror")
        appears(BookActions.OFFLINE)
        called("Close").performClick()
        appears("Save your changes?")
        dialog("Discard").performClick()
        closes()
        assertEquals(listOf("Fantasy"), making.picks.value?.genres)
        assertNull(making.wrong.value)
    }

    @Test fun `without your choices there's nothing to pick, and it can be asked again`() {
        service.before = { if (it == "bookcase") throw BackendError(null, "offline", "") }
        starts(there = "Couldn't load your choices. Check your connection and try again.")
        assertFalse(has(hasText("Next")))
        service.before = {}
        tap("Try again")
        on(MakeItYoursStep.Genres)
        appears("Next")
    }

    // Favorite books

    @Test fun `a favorite is found and taken off again`() {
        top("Emma")
        starts(MakeItYoursStep.Books)
        assertEquals("the next place alone is told", 1, page.onAllNodes(hasContentDescription("Add a book")).fetchSemanticsNodes().size)
        called("Add a book").performClick()
        appears("Favorites, 1 of 8")
        called("Add Dune").performClick()
        appears("Favorites, 2 of 8")
        page.onAllNodes(hasContentDescription("Close")).onLast().performClick()
        goes(FIND)
        settled()
        assertEquals(listOf("saveTop book-Emma, book-Dune"), sent)
        called("Remove Emma").performClick()
        settled()
        assertEquals("saveTop book-Dune", sent.last())
        assertTrue("nothing goes in the library", service.asked.none { it.startsWith("shelve ") })
    }

    @Test fun `with eight there's no place left`() {
        top(*(1..8).map { "Book $it" }.toTypedArray())
        starts(MakeItYoursStep.Books)
        appears("That's all eight. Tap one to swap it out.")
        assertFalse(has(hasText("Find a book") or hasContentDescription("Add a book")))
        page.everyTargetIsBigEnough()
        called("Remove Book 3").performClick()
        appears("Find a book")
    }

    @Test fun `a found one still comes after the finder closed and the phone turned, and closing waits for it`() {
        starts(MakeItYoursStep.Books)
        tap("Find a book")
        appears("In your library")
        write(FIND, "saga")
        until { has(hasContentDescription("Add Saga")) }
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addToCatalog")) slow.await() }
        called("Add Saga").performClick()
        until { service.asked.any { it.startsWith("addToCatalog") } }
        page.onAllNodes(hasContentDescription("Close")).onLast().performClick()
        appears("Adding Saga")
        turn.emulateSavedInstanceStateRestore()
        appears("Adding Saga")
        called("Close").performClick()
        page.waitForIdle()
        assertTrue(up)
        slow.complete(Unit)
        closes()
        assertEquals("saveTop cat-Saga", sent.last())
    }

    @Test fun `one that can't be added says so before it closes`() {
        starts(MakeItYoursStep.Books)
        tap("Find a book")
        appears("In your library")
        write(FIND, "saga")
        until { has(hasContentDescription("Add Saga")) }
        val slow = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("addToCatalog")) {
                slow.await()
                throw lost
            }
        }
        called("Add Saga").performClick()
        until { service.asked.any { it.startsWith("addToCatalog") } }
        page.onAllNodes(hasContentDescription("Close")).onLast().performClick()
        goes(FIND)
        called("Close").performClick()
        slow.complete(Unit)
        until { has(hasText("You're offline.") and hasAnyAncestor(isDialog())) }
        assertTrue(up)
        dialog("OK").performClick()
        called("Close").performClick()
        closes()
    }

    // The theme

    @Test fun `Night or Paper and a ready-made theme are saved, each its own columns`() {
        starts(MakeItYoursStep.Theme)
        tap("Paper")
        settled()
        assertEquals(listOf("""saveLook {"theme":"paper"}"""), sent)
        tap("Old library")
        settled()
        assertEquals(ThemeChoices.ready.first { it.label == "Old library" }, ThemeChoices.ready(service.worn.theme))
    }

    @Test fun `colors of your own have their rows, and are there again after a ready-made theme`() {
        starts(MakeItYoursStep.Theme)
        assertFalse(has(hasText("Backdrop") and hasClickAction()))
        tap("Your own")
        tap("Backdrop")
        page.onNode(hasContentDescription("Red") and hasClickAction()).performScrollTo().performClick()
        page.onAllNodes(hasContentDescription("Close")).onLast().performClick()
        settled()
        assertEquals("#e53935", service.worn.theme.backdropColor)
        tap("Old library")
        assertFalse(has(hasText("Backdrop") and hasClickAction()))
        tap("Your own")
        settled()
        assertEquals("#e53935", service.worn.theme.backdropColor)
    }

    @Test fun `a theme that's only for your page says so`() {
        service.theme = SavedTheme("rain", "sky", "sans", appWide = false)
        starts(MakeItYoursStep.Theme)
        appears(MakeItYoursStep.THEME_ON_PAGE_ONLY)
        assertFalse(has(hasText(MakeItYoursStep.Theme.detail)))
    }

    // Your picture

    @Test fun `a drawing opens the sheet with it picked, and nothing is saved by the tap`() {
        starts(MakeItYoursStep.Picture)
        appears("Add a picture")
        page.onNode(hasClickAction() and hasContentDescription("Fox on", substring = true)).performScrollTo().performClick()
        appears("Pictures")
        until { has(isSelected() and hasContentDescription("Fox")) }
        assertTrue(service.asked.none { it.startsWith("setAvatar") })
        button("Save").assertIsEnabled().performClick()
        goes("Pictures")
        assertTrue(service.asked.single { it.startsWith("setAvatar") }.startsWith("setAvatar ready-fox-"))
    }

    @Test fun `with a picture it can be changed`() {
        me.value = Me("Sam Reed", "sam", "https://pictures.example/me/a.png")
        starts(MakeItYoursStep.Picture)
        tap("Change picture")
        appears("Pictures")
    }

    // The bookcase

    @Test fun `what it's made of is saved, and covers or spines is for this phone`() {
        starts(MakeItYoursStep.Bookcase)
        tap("Walnut")
        settled()
        assertEquals(ShelfStyle.Walnut, service.built.style)
        assertEquals(1, sent.size)
        tap("Spines")
        until { library.layout.value == Layout.Spines }
        button("Spines").assertIsSelected()
        assertEquals(1, sent.size)
    }

    // The rest

    @Test fun `the rest opens over it, once what you picked is saved`() {
        starts(MakeItYoursStep.More)
        for ((row, there) in listOf("Your page" to "Customize your page", "Keepsakes" to "Bookcase look", "Home" to "Arrange Home", "When you finish a book" to "Celebrate with")) {
            making.change { it.copy(genres = it.genres + "Genre $row") }
            page.onNode(hasClickAction() and hasText(row)).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
            appears(there)
            assertFalse(making.waits)
            page.onAllNodes(hasContentDescription("Close") or hasContentDescription("Cancel")).onLast().performClick()
            goes(there)
        }
        assertEquals(4, sent.size)
    }

    @Test fun `nothing opens over what couldn't be saved`() {
        starts(MakeItYoursStep.More)
        service.before = { if (it.startsWith("save")) throw BackendError(null, "offline", "") }
        making.change { it.copy(genres = listOf("Horror")) }
        page.onNode(hasClickAction() and hasText("Home")).performClick()
        appears(BookActions.OFFLINE)
        assertFalse(has(hasText("Arrange Home")))
    }

    @Test fun `what plays when you finish a book shows over the sheet it's picked in`() {
        starts(MakeItYoursStep.More)
        page.onNode(hasClickAction() and hasText("When you finish a book")).performClick()
        appears("See it again")
        page.mainClock.autoAdvance = false
        tap("See it again")
        var most = 0
        var high = 0
        repeat(40) {
            page.mainClock.advanceTimeBy(50)
            val stamps = page.onAllNodes(hasTestTag("stamp")).fetchSemanticsNodes()
            most = maxOf(most, stamps.size)
            high = maxOf(high, stamps.maxOfOrNull { it.size.height } ?: 0)
        }
        assertEquals(1, most)
        assertEquals("all of it", with(page.density) { 184.dp.roundToPx() }, high)
    }
}

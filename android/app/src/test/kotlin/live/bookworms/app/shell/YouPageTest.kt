package live.bookworms.app.shell

import android.os.Looper
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import java.time.Duration
import java.time.LocalDateTime
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.AccountSettings
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.MyPage
import live.bookworms.app.data.PageQuote
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.data.SavedTheme
import live.bookworms.app.data.TheirBookcase
import live.bookworms.app.data.TheirGoal
import live.bookworms.app.data.TheirQuotes
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.OnPeople
import live.bookworms.app.friends.anaShows
import live.bookworms.app.library.Layout
import live.bookworms.app.library.row
import live.bookworms.rules.Favorites
import live.bookworms.rules.FeaturedReview
import live.bookworms.rules.FeaturedShelf
import live.bookworms.rules.Moment
import live.bookworms.rules.NumbersChart
import live.bookworms.rules.NumbersScope
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.PagePanels
import live.bookworms.rules.PageTheme
import live.bookworms.rules.Panel
import live.bookworms.rules.PortraitNumber
import live.bookworms.rules.ReaderPortrait
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.ThemeBook
import live.bookworms.rules.Trophy
import live.bookworms.rules.Unlock
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.GraphicsMode

/** The You tab: your own page, as others see it. */
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class YouPageTest : OnPeople() {
    private val places = Places().apply { select(Tab.You) }
    private val themes by lazy { AppThemeStore(service, copies) }

    init {
        service.me = Me("Sam Reed", "sam")
        service.books = listOf(row("Emma", "reading", 40.0, "Jane Austen"), row("Dune", "finished", author = "Frank Herbert", rating = 9, finished = "2026-03-02"), row("Saga", "want_to_read"))
    }

    private fun show(first: String = "@sam") {
        shows { MainScreen(service, copies, Account(ME, "sam@example.com"), places, { LocalDateTime.of(2026, 12, 31, 19, 0) }, themes) {} }
        appears(first)
    }

    private fun heading(words: String) = isHeading() and hasText(words)
    private fun opened() = places.stack(Tab.You).drop(1)

    @Test fun `it's your page as others see it, with your settings and nothing for a friend`() {
        show()
        page.onNode(heading("Sam Reed")).assertIsDisplayed()
        page.onNode(hasContentDescription("Settings")).assertIsDisplayed()
        for (words in listOf("More", "Add friend", "Reading match", "Back")) assertFalse(words, has(hasText(words) or hasContentDescription(words)))
        page.everyTargetIsBigEnough()
        called("Settings").performClick()
        assertEquals(listOf(SettingsKey), opened())
    }

    @Test fun `what isn't on it yet stays away until it can be put there`() {
        show()
        to("Your bookcase")
        to("Your quotes")
        for (words in listOf("Theme book", "Featured review", "Guestbook", "Change")) nowhere(hasText(words))
    }

    private fun trophy(key: String, category: String, earned: String?, pinned: Boolean = false) =
        Trophy(key, category, listOf(1, 5), value = if (earned == null) 0.0 else 1.0, levels = if (earned == null) emptyList() else listOf(1), earnedAt = earned, pinned = pinned)

    @Test fun `your achievements stand on it, and one you pin comes to the front`() {
        service.boards = mapOf(ME to listOf(
            trophy("bookworm", "milestones", "2026-12-20T10:00:00Z"), trophy("critic", "social", "2026-12-19T10:00:00Z"), trophy("explorer", "range", "2026-12-18T10:00:00Z"),
            trophy("cheerleader", "social", "2026-01-02T10:00:00Z"), trophy("duelist", "competition", null),
        ))
        show()
        page.onNode(says("4 trophies")).assertExists()
        to("4 earned")
        assertFalse(has(says("Cheerleader")))
        to("See all achievements").performSemanticsAction(SemanticsActions.OnClick)
        to("Win a duel")
        to("Cheerleader").performSemanticsAction(SemanticsActions.OnClick)
        until { has(hasText("Pin to front")) }
        button("Pin to front").performClick()
        until { !has(hasText("Pin to front")) }
        until { runCatching { page.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasContentDescription("Cheerleader, ", substring = true)) }.isSuccess }
    }

    @Test fun `their number leads to all of them, and a pin there shows on your page`() {
        service.boards = mapOf(ME to listOf(trophy("critic", "social", "2026-12-19T10:00:00Z")))
        show()
        page.onNode(hasContentDescription("1 trophy")).performClick()
        assertEquals(listOf(TrophiesKey()), opened())
        appears("Your trophies")
        page.onNode(hasClickAction() and hasText("Critic")).performSemanticsAction(SemanticsActions.OnClick)
        until { has(hasText("Pin to front")) }
        button("Pin to front").performClick()
        until { !has(hasText("Pin to front")) }
        page.onNode(hasClickAction() and hasText("Critic")).performSemanticsAction(SemanticsActions.OnClick)
        until { has(hasText("Unpin")) }
    }

    @Test fun `what you've earned since shows as the app opens, and your page has it`() {
        service.boards = mapOf(ME to listOf(trophy("critic", "social", null)))
        show()
        to("Log some reading to earn your first stamp.")
        service.boards = mapOf(ME to listOf(trophy("critic", "social", "2026-12-19T10:00:00Z")))
        service.unseen = listOf(Unlock("critic", 1, 2, yearly = false, threshold = 1))
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(300))
        appears("ACHIEVEMENT UNLOCKED")
        page.mainClock.advanceTimeBy(500)
        button("Nice").performClick()
        goes("ACHIEVEMENT UNLOCKED")
        to("1 earned")
    }

    @Test fun `without an answer there's no panel of them`() {
        service.before = { if (it.startsWith("trophies")) throw lost }
        show()
        to("Your quotes")
        nowhere(hasText("Achievements"))
    }

    // What leads to Customize your page

    /** What was picked for each part of your page. */
    private fun picked() {
        val emma = SpaceBook("emma", "Emma")
        service.themeBook = GlowBook("emma", "Emma", null)
        service.profile = service.profile.copy(genres = listOf("Fantasy"))
        service.myPage = MyPage(top = listOf(emma), reviewId = "r", shelfId = "f")
        service.yourSpace = service.yourSpace.copy(
            themeBook = ThemeBook(emma, null), topBooks = listOf(emma), favorites = Favorites(authors = listOf("Jane Austen")),
            review = FeaturedReview(emma, 9, "Badly done, and so well.", spoilers = false), shelf = FeaturedShelf("f", "Beach", null, 1, listOf(emma)),
        )
    }

    private fun titled(words: String) = heading(words) and hasAnyAncestor(isDialog())

    /** The step a button leads to, which closes onto the page again. */
    private fun leads(button: String, step: String) {
        to(button).performSemanticsAction(SemanticsActions.OnClick)
        until { has(titled(step)) }
        page.onNode(hasContentDescription("Cancel") and hasAnyAncestor(isDialog())).performClick()
        until { !has(titled(step)) }
        assertEquals(emptyList<Any>(), opened())
    }

    @Test fun `all of it can be changed from its top`() {
        show()
        called("Customize your page").performClick()
        assertEquals(listOf(CustomizeKey), opened())
        appears("Arrange your page")
        page.runOnIdle { places.back() }
        appears("@sam")
    }

    @Test fun `a Top 8 and favorites you have yet to pick say what they're for`() {
        show()
        to("Your eight all-time favorite books, in your order, right at the top of your page.")
        page.everyTargetIsBigEnough()
        leads("Pick your Top 8", "Top 8")
        to("The authors, series and genres you love. You can also answer a few questions, feature a review or a shelf, and put it all in your own order.")
        page.everyTargetIsBigEnough()
        leads("Add favorites", "Favorites")
    }

    @Test fun `what you picked leads to where it's changed`() {
        picked()
        show()
        for ((button, step) in listOf("Change your theme book" to "Theme and colors", "Change your Top 8" to "Top 8", "Change favorites" to "Favorites", "Change featured review" to "Featured", "Change featured shelf" to "Featured")) {
            to(button)
            page.everyTargetIsBigEnough()
            leads(button, step)
        }
        assertFalse(has(says("Your eight all-time favorite books")))
    }

    @Test fun `the theme book is changed right where it stands among your theme`() {
        picked()
        show()
        to("Change your theme book").performClick()
        until { runCatching { page.onNode(hasSetTextAction() and hasText("A line about it")).assertIsDisplayed() }.isSuccess }
    }

    @Test fun `what you hid stays away here too`() {
        service.yourSpace = service.yourSpace.copy(panels = PagePanels(hidden = listOf(Panel.TopBooks, Panel.Favorites)))
        show()
        to("Your quotes")
        nowhere(says("Top 8"))
        nowhere(says("Favorites"))
        nowhere(says("Add favorites"))
    }

    @Test fun `what you saved is there right after`() {
        show()
        to("Pick your Top 8").performSemanticsAction(SemanticsActions.OnClick)
        appears("Add a book")
        button("Add a book").performSemanticsAction(SemanticsActions.OnClick)
        appears("In your library")
        called("Add Emma").performClick()
        appears("Favorites, 1 of 8")
        page.onAllNodes(hasContentDescription("Close") and hasAnyAncestor(isDialog())).onLast().performClick()
        until { !has(says("Favorites, 1 of 8")) }
        button("Save").performClick()
        until { !has(titled("Top 8")) }
        to("Number 1: Emma")
        called("Change your Top 8").assertExists()
    }

    @Test fun `a theme book you took off is gone right after, though the rest of the theme can't be saved`() {
        picked()
        show()
        service.before = { if (it.startsWith("saveLook")) throw BackendError(500, "XX000", "no") }
        to("Change your theme book").performClick()
        appears("A line about it")
        button("Remove").performSemanticsAction(SemanticsActions.OnClick)
        page.onNode(hasClickAction() and hasText("Paper")).performSemanticsAction(SemanticsActions.OnClick)
        button("Save").performClick()
        appears("Your theme is saved, but Night or Paper and the glow aren't.")
        page.onNode(hasContentDescription("Cancel") and hasAnyAncestor(isDialog())).performClick()
        dialog("Discard").performClick()
        until { !has(titled("Theme and colors")) }
        until { !has(says("Change your theme book")) }
        to("Your bookcase")
        nowhere(says("Theme book"))
    }

    @Test fun `a look you gave your bookcase is asked for again too`() {
        show()
        to("How others see it").performSemanticsAction(SemanticsActions.OnClick)
        appears("Bookcase look")
        page.onNode(hasClickAction() and hasText("Bookcase look")).performSemanticsAction(SemanticsActions.OnClick)
        appears("Oak")
        page.onNode(hasClickAction() and hasText("White")).performSemanticsAction(SemanticsActions.OnClick)
        val before = service.asked.size
        page.onAllNodes(hasClickAction() and hasText("Save")).onLast().performClick()
        until { service.asked.drop(before).any { it.startsWith("saveShelfLook") } }
        until { service.asked.drop(before).any { it.startsWith("someone sam") } }
    }

    @Test fun `your library card opens from your page`() {
        show()
        page.onNode(hasClickAction() and hasText("Library card")).performSemanticsAction(SemanticsActions.OnClick)
        appears("Side of the card")
        until { service.asked.any { it.startsWith("picture ${Moment.LibraryCard("sam")}") } }
        page.onNode(hasClickAction() and hasContentDescription("Close")).performClick()
        until { !has(says("Show my name")) }
    }

    @Test fun `the page your card leads to opens to anyone there too`() {
        service.settings = AccountSettings()
        show()
        page.onNode(hasClickAction() and hasText("Library card")).performSemanticsAction(SemanticsActions.OnClick)
        val switch = hasClickAction() and hasText("Let anyone open my page")
        until { has(switch) }
        page.onNode(switch).assertIsOff().performSemanticsAction(SemanticsActions.OnClick)
        until { service.settings?.publicPage == true }
        page.onNode(switch).assertIsOn()
        service.before = { if (it.startsWith("saveSetting")) throw BackendError(null, "offline", "") }
        page.onNode(switch).performSemanticsAction(SemanticsActions.OnClick)
        appears("Couldn't save who can open your page.")
        page.onNode(switch).assertIsOn()
    }

    @Test fun `none of it is on somebody else's page`() {
        service.anaShows { it }
        places.open(PersonKey("ana_reads"))
        show("@ana_reads")
        for (words in listOf("Customize", "Library card", "Change", "Pick your Top 8", "Add favorites", "Your eight all-time")) nowhere(says(words))
    }

    @Test fun `a shelf you picked with nothing on it says how to fill it`() {
        service.yourSpace = service.yourSpace.copy(shelf = FeaturedShelf("f", "Beach", null, 0, emptyList()))
        show()
        to("This shelf is empty. Add books to it in your Library.")
    }

    @Test fun `this year's books are yours to open, whether others see the dates or not`() {
        service.yourReading = { it.copy(bookcase = TheirBookcase(showDates = false)) }
        show()
        appears("3 this year")
        page.onNode(hasContentDescription("3 this year")).performClick()
        assertEquals(1, opened().size)
    }

    @Test fun `your Top 8 is called yours`() {
        service.yourSpace = service.yourSpace.copy(topBooks = listOf(SpaceBook("dune", "Dune")))
        show()
        to("Your Top 8")
    }

    @Test fun `a review you picked isn't yours to report`() {
        service.yourSpace = service.yourSpace.copy(review = FeaturedReview(SpaceBook("emma", "Emma"), 9, "Badly done, and so well.", spoilers = false))
        show()
        to("Badly done, and so well.")
        assertFalse(has(says("Report review")))
    }

    @Test fun `how your books stand there is said to be yours`() {
        service.yourReading = { it.copy(bookcase = TheirBookcase(arrange = "shelves")) }
        show()
        to("Change who can see it")
        to("View").performSemanticsAction(SemanticsActions.OnClick)
        appears("Grouped by your shelves")
    }

    @Test fun `your bookcase says who it's for, and leads to who that is`() {
        show()
        to("This is what people who can see your library see.")
        assertFalse(has(says("without when you read each book")))
        // The tabs float over it.
        to("Change who can see it").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf(PrivacyKey), opened())
        until { page.onAllNodes(heading("Privacy")).fetchSemanticsNodes().isNotEmpty() }
        until { runCatching { page.onNode(heading("Privacy")).assertIsDisplayed() }.isSuccess }
        page.onNode(hasText("Who can see my reading", substring = true)).assertIsDisplayed()
    }

    @Test fun `and that they don't see your dates when you hide them`() {
        service.yourReading = { it.copy(bookcase = TheirBookcase(showDates = false)) }
        show()
        to("This is what people who can see your library see, without when you read each book.")
    }

    @Test fun `your goal and your numbers, with the way to all of them`() {
        service.yourReading = { it.copy(goal = TheirGoal("books", 30, 12), year = 2026) }
        service.teaser = NumbersTeaser(NumbersScope("year", 2026), 31, listOf(NumbersTeaser.Genre("fantasy", "Fantasy", 9)), null, 4.1)
        show()
        to("12 of 30 books toward your 2026 goal")
        page.everyTargetIsBigEnough()
        to("Goals").performClick()
        assertEquals(listOf(GoalsKey), opened())
        page.runOnIdle { places.back() }
        to("All stats").performClick()
        assertEquals(listOf(StatsKey), opened())
        page.runOnIdle { places.back() }
        to("Your books in numbers").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf(NumbersKey()), opened())
        assertTrue(service.asked.none { it == "numbersTeaser of $ME" })
    }

    @Test fun `your numbers open your own books`() {
        show()
        to("31 books read").performClick()
        assertEquals(listOf(NumbersBooksKey("all", NumbersChart.ALL)), opened())
        page.runOnIdle { places.back() }
        to("1 reading now").performClick()
        assertEquals(listOf(TheirStackKey("sam", layout = Layout.List)), opened())
    }

    private val portrait = ReaderPortrait(true, "Night-owl fantasy reader", numbers = listOf(PortraitNumber("27", "in the last year")), datesHidden = true)

    @Test fun `your portrait can be shared, and says what only you see`() {
        service.yourReading = { it.copy(portrait = portrait) }
        show()
        to("Night-owl fantasy reader")
        to("${ReaderPortrait.CAPTION} ${ReaderPortrait.DATES_HIDDEN}")
        page.everyTargetIsBigEnough()
        to("Share as picture").performClick()
        until { service.asked.any { it.startsWith("picture") } }
        assertTrue(service.asked.single { it.startsWith("picture") }, "Portrait" in service.asked.single { it.startsWith("picture") })
    }

    @Test fun `before there's enough for one it says what it takes`() {
        service.yourReading = { it.copy(portrait = ReaderPortrait(headline = "")) }
        show()
        to(ReaderPortrait.EMPTY)
        assertFalse(has(hasContentDescription("Share as picture")))
    }

    @Test fun `somebody else's has neither`() {
        service.anaShows { it.copy(portrait = portrait) }
        places.open(PersonKey("ana_reads"))
        show("@ana_reads")
        to("Night-owl fantasy reader")
        to(ReaderPortrait.CAPTION)
        assertFalse(has(says(ReaderPortrait.DATES_HIDDEN)))
        assertFalse(has(hasContentDescription("Share as picture")))
    }

    @Test fun `a book you change there stands where it belongs`() {
        show()
        to("Saga").performSemanticsAction(SemanticsActions.OnLongClick)
        pick("Reading now")
        until { service.asked.any { it.startsWith("setStatus") } }
        to("2 reading now")
    }

    @Test fun `a name, a book and a quote changed elsewhere are there when you come back`() {
        show()
        page.runOnIdle { places.select(Tab.Home) }
        service.me = Me("Sam R", "sam")
        service.books += row("Persuasion", "want_to_read", author = "Jane Austen")
        service.yourReading = { it.copy(quotes = TheirQuotes(listOf(PageQuote(SavedQuote("q", ME, "Onward.", mine = true), SpaceBook("emma", "Emma"))), 1)) }
        page.waitForIdle()
        page.runOnIdle { places.select(Tab.You) }
        until { has(heading("Sam R")) }
        to("Persuasion")
        to("“Onward.”")
    }

    @Test fun `a new username leads to the same page`() {
        show()
        service.me = Me("Sam Reed", "sam_reads")
        page.runOnIdle { places.select(Tab.Home) }
        page.waitForIdle()
        val late = CompletableDeferred<Unit>()
        service.before = { if (it == "me") late.await() }
        val before = service.asked.size
        page.runOnIdle { places.select(Tab.You) }
        until { "someone sam" in service.asked.drop(before) }
        page.waitForIdle()
        assertFalse(has(says("Profile not found")))
        late.complete(Unit)
        appears("@sam_reads")
    }

    @Test fun `until your name is known it shows your email, and the way to your settings`() {
        val late = CompletableDeferred<Unit>()
        service.before = { if (it == "me") late.await() }
        show("sam@example.com")
        page.onNode(hasContentDescription("Settings")).assertIsDisplayed()
        late.complete(Unit)
        appears("@sam")
        goes("sam@example.com")
    }

    @Test fun `without a connection it's what this phone last saw`() {
        var account by mutableStateOf(Account(ME, "sam@example.com"))
        shows { key(account) { MainScreen(service, copies, account, places, { LocalDateTime.of(2026, 12, 31, 19, 0) }, themes) {} } }
        to("Emma")
        service.before = { throw lost }
        page.runOnIdle { account = Account(ME, "sam@example.com") }
        appears("These may be out of date. You're not connected.")
        page.onNode(heading("Sam Reed")).assertIsDisplayed()
        page.onNode(hasContentDescription("Settings")).assertIsDisplayed()
        to("Emma")
    }

    @Test fun `and with nothing seen yet it says so, and asks again`() {
        service.before = { throw lost }
        show("You're not connected. Connect to see your page.")
        page.onNode(hasText("sam@example.com")).assertIsDisplayed()
        service.before = {}
        button("Try again").performClick()
        appears("@sam")
    }

    // Its colors

    /** Beside the page's top edge, where no words are. */
    private fun top(): Int {
        page.waitForIdle()
        return page.onRoot().captureToImage().asAndroidBitmap().let { it.getPixel(it.width / 2, 3) }
    }

    private fun wearing(appWide: Boolean) {
        val theme = PageTheme(backdrop = "custom", backdropColor = "#2F6F4F")
        service.yourSpace = service.yourSpace.copy(theme = theme)
        service.theme = SavedTheme(backdrop = "custom", backdropColor = "#2F6F4F", appWide = appWide)
        runBlocking { themes.refresh(ME) }
    }

    @Test fun `a theme only on your page colors it, and nothing else`() {
        wearing(appWide = false)
        show()
        val yours = top()
        page.runOnIdle { places.select(Tab.Social) }
        page.waitForIdle()
        val social = top()
        assertTrue("$yours $social", yours != social)
        page.runOnIdle { places.select(Tab.You); places.open(StatsKey) }
        page.waitForIdle()
        assertEquals(social, top())
    }

    @Test fun `one the app wears already isn't put on twice`() {
        wearing(appWide = true)
        show()
        // Nothing dresses the app itself in this test.
        val yours = top()
        page.runOnIdle { places.select(Tab.Social) }
        page.waitForIdle()
        assertEquals(top(), yours)
    }

    @Test fun `a second tap goes to its top`() {
        service.books = (1..40).map { row("Book $it", "want_to_read") }
        show()
        to("Your quotes")
        page.waitForIdle()
        page.runOnIdle { places.select(Tab.You) }
        until { page.onAllNodes(hasScrollToNodeAction()).onFirst().fetchSemanticsNode().config[SemanticsProperties.VerticalScrollAxisRange].value() == 0f }
        page.onNode(hasText("@sam")).assertIsDisplayed()
    }
}

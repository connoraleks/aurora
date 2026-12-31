package live.bookworms.app.friends

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.GuestbookNote
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.MyPage
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.design.picture
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.search.SearchModel
import live.bookworms.app.settings.MyPicture
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.app.theme.ThemeModel
import live.bookworms.rules.Bookplate
import live.bookworms.rules.Favorites
import live.bookworms.rules.FeaturedReview
import live.bookworms.rules.FeaturedShelf
import live.bookworms.rules.GroupBy
import live.bookworms.rules.Keepsake
import live.bookworms.rules.PagePanels
import live.bookworms.rules.PageStatus
import live.bookworms.rules.Panel
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.ProfileBookcase
import live.bookworms.rules.Prompt
import live.bookworms.rules.PromptAnswer
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.ThemeBook
import live.bookworms.rules.Trophy
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** The You tab with what leads to Customize your page, and its steps. */
@RunWith(RobolectricTestRunner::class)
class YourPagePictures {
    private val titles = listOf("The Salt Road", "Emma", "Persuasion", "Low Tide", "The Copper Orchard", "Night Boats", "Paper Boats", "The Lantern Keeper")
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPeople().apply {
        me = Me("Sam Reed", "sam")
        books = titles.mapIndexed { i, title -> row(title, if (i < 2) "reading" else "finished", if (i < 2) 40.0 + i else 0.0, if (i % 2 == 0) "Ines Duarte" else "Jane Austen", rating = if (i < 2) null else 7 + i % 4, finished = if (i < 2) null else "2026-0$i-10").copy(review = "I read it twice, and the orchard is the best character in it.".takeIf { i in 2..4 }) }
        found = { listOf() }
    }
    private val copies = copiesHere()
    private val notes = Notes()
    private val shelf by lazy { ShelfModel(service, copies, ME) }
    private val mine by lazy { MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, notes) }
    private val parts by lazy { PageParts(YourPage(service, notes, MyPicture(service, { byteArrayOf(1) }, { byteArrayOf(2) }) { _, _ -> }) { NOON }, ThemeModel(service, AppThemeStore(service, copies), ME, notes), ShelfLooks(service, copies, ME, notes), shelf, mine, SearchModel(service, copies, ME), service::addToCatalog, notes) { NOON } }

    /** What was picked for each part of the page. */
    private fun picked() {
        val books = titles.map { title -> SpaceBook("book-$title", title, listOf("Ines Duarte")) }
        service.themeBook = GlowBook("book-Emma", "Emma", null)
        service.profile = service.profile.copy(genres = listOf("Fantasy", "Mystery"))
        service.myPage = MyPage(
            "Ch. 32, do not talk to me", "${before(60 * 30)}", top = books.take(5), favorites = Favorites(listOf("Jane Austen", "Tom Hale"), listOf("Discworld")),
            answers = listOf(PromptAnswer(Prompt.ComfortRead, "Persuasion, every October"), PromptAnswer(Prompt.Snack, "Toast, over the sink")), reviewId = titles[2], shelfId = "f", panels = PagePanels(hidden = listOf(Panel.Quotes)),
        )
        service.mine = listOf(MyShelf("f", "Beach", books = titles.take(4)), MyShelf("s", "Cozy", books = titles.takeLast(2)))
        service.yourSpace = service.yourSpace.copy(
            status = PageStatus("Ch. 32, do not talk to me", before(60 * 30), pinned = false), themeBook = ThemeBook(books[1], "It smells of rain and old paper."), topBooks = books.take(5), favorites = service.myPage.favorites, prompts = service.myPage.answers,
            review = FeaturedReview(books[1], 9, "Badly done, and so well.", spoilers = false), shelf = FeaturedShelf("f", "Beach", "Sand between the pages.", 9, books.take(4)), panels = service.myPage.panels,
        )
    }

    private fun says(words: String) = hasText(words, substring = true) or hasContentDescription(words, substring = true)

    /** The top of the page is there before what's further down is asked, so the bookcase has to have come too. */
    @OptIn(ExperimentalTestApi::class)
    private fun you(name: String, until: String, to: String? = null, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = says(until), then = {
        val page = onAllNodes(hasScrollToNodeAction()).onFirst()
        waitUntil(timeoutMillis = 5_000) { waitForIdle(); runCatching { page.performScrollToNode(says("How others see it")) }.isSuccess }
        page.performScrollToIndex(0)
        if (to != null) page.performScrollToNode(says(to))
        then()
    }) {
        MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply { select(Tab.You) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    @Test fun `your page with nothing picked yet`() = you("you-new", "right at the top of your page.")

    @Test fun `your page with everything on it`() {
        picked()
        you("you-customize", "Change your theme book")
    }

    @Test fun `your page with a bookplate, on covers and without`() {
        service.bookplate = Bookplate(PlateFrame.Plate, PlateInk.Teal, PlateMotif.Moon, "SR")
        you("you-bookplate", "right at the top of your page.")
        picked()
        service.yourSpace = service.yourSpace.copy(topBooks = service.yourSpace.topBooks.map { it.copy(coverUrl = "https://covers.example/${it.id}.jpg") })
        you("you-bookplate-covers", "Change your theme book")
    }

    @Test fun `the review and the shelf you picked`() {
        picked()
        you("you-featured", "Change your theme book", "Change featured shelf")
    }

    /** Some of each metal, with and without levels, one of them with a keepsake, and a few still to earn. */
    private fun earned() {
        fun one(key: String, category: String, steps: List<Int>, value: Double, reached: Int, at: String?) = Trophy(key, category, steps, value = value, levels = (1..reached).toList(), earnedAt = at)
        service.earned = Keepsake.entries.take(3)
        service.boards = mapOf(ME to listOf(
            one("bookworm", "milestones", listOf(1, 5, 25, 50, 100), 31.0, 3, "2026-12-20T10:00:00Z"), one("page_turner", "milestones", listOf(1_000, 10_000, 50_000), 9_120.0, 1, "2026-03-02T10:00:00Z"), one("on_a_roll", "milestones", listOf(7, 30, 100), 4.0, 0, null),
            one("doorstopper", "range", listOf(1), 1.0, 1, "2026-12-12T10:00:00Z"), one("explorer", "range", listOf(5, 10), 10.0, 2, "2026-11-30T10:00:00Z"), one("time_traveller", "range", listOf(1), 0.0, 0, null),
            one("critic", "social", listOf(1, 10, 50), 3.0, 1, "2026-05-01T10:00:00Z"), one("duelist", "competition", listOf(1, 10), 0.0, 0, null), one("night_owl", "hidden", listOf(1), 1.0, 1, "2026-01-05T10:00:00Z"),
        ))
    }

    @Test fun `what you earned, and all there is to earn`() {
        earned()
        you("you-achievements", "right at the top of your page.", "6 earned")
        you("you-achievements-all", "right at the top of your page.", "See all achievements") {
            onNode(hasText("See all achievements")).performSemanticsAction(SemanticsActions.OnClick)
            onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(says("Achievements"))
        }
    }

    @Test fun `one of them up close`() {
        earned()
        val all = service.boards.getValue(ME)
        picture("you-achievement", until = hasText("Set it out")) { TrophySheet(all.first(), all, TrophyMoves(Trophies(service, notes), parts.looks, notes::show)) {} }
        picture("person-achievement", until = hasText("Comes with a keepsake", substring = true)) { TrophySheet(all[3], all, null) {} }
    }

    @Test fun `what friends wrote in your guestbook`() {
        picked()
        you("you-guestbook-empty", "Change your theme book", "Friends can leave you notes here")
        service.guestbooks = mapOf(ME to listOf(
            GuestbookNote("n1", "You HAVE to read The Copper Orchard next. Bring tissues.", before(12), service.somebody("leo"), Bookplate(PlateFrame.Round, PlateInk.Navy, PlateMotif.Cat, "LP")),
            GuestbookNote("n2", "Thanks for the loan!", before(60 * 26), service.somebody("ana"), null),
        ))
        you("you-guestbook", "Change your theme book", "Thanks for the loan!")
    }

    @OptIn(ExperimentalTestApi::class)
    private fun step(name: String, step: PageStep, until: SemanticsMatcher, then: ComposeUiTest.() -> Unit = {}) = picture("customize-$name", until = until, then = then) {
        Ready()
        PageSteps(step, parts) {}
    }

    /** What the app has already when you get here. */
    @Composable
    private fun Ready() = LaunchedEffect(Unit) {
        shelf.refresh()
        mine.load()
        parts.looks.load()
        parts.dress.load()
    }

    @Test fun `all of it in one list`() {
        picked()
        picture("customize", until = hasText("4 picked", substring = true) or hasText("5 picked", substring = true)) {
            Ready()
            CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { CustomizePage(parts, {}) {} }
        }
    }

    @Test fun `the status line`() {
        picked()
        step("status", PageStep.Status, hasText("/80", substring = true))
    }

    @Test fun `a first bookplate`() = step("bookplate-new", PageStep.Bookplate, hasText("Make a bookplate"))

    @Test fun `your bookplate`() {
        service.bookplate = Bookplate(PlateFrame.Seal, PlateInk.Navy, PlateMotif.Cat, "SR")
        step("bookplate", PageStep.Bookplate, hasText("Shape"))
    }

    @Test fun `your bookplate, further down`() {
        service.bookplate = Bookplate(PlateFrame.Plate, PlateInk.Oxblood, null, "SR")
        step("bookplate-initials", PageStep.Bookplate, hasText("Initials")) { onNode(hasText("Remove bookplate")).performScrollTo() }
    }

    @Test fun `the Top 8`() {
        picked()
        step("top", PageStep.Top, hasContentDescription("Move Emma"))
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun `finding a book for it`() {
        picked()
        step("top-find", PageStep.Top, hasText("Add a book")) {
            onNode(hasClickAction() and hasText("Add a book")).performSemanticsAction(SemanticsActions.OnClick)
            waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(hasText("In your library")).fetchSemanticsNodes().isNotEmpty() }
        }
    }

    @Test fun `favorites`() {
        picked()
        step("favorites", PageStep.Favorites, says("Tom Hale"))
    }

    @Test fun `questions`() {
        picked()
        step("questions", PageStep.Questions, says("Persuasion, every October"))
    }

    @Test fun `a review and a shelf to show`() {
        picked()
        step("featured", PageStep.Featured, hasText("Featured"))
    }

    @Test fun `the order it stands in`() {
        picked()
        step("arrange", PageStep.Arrange, says("Move Theme book"))
    }

    @Test fun `how others see your bookcase`() {
        service.pageBookcase = ProfileBookcase(GroupBy.Author)
        picture("customize-others", until = hasText("Pinned first")) {
            val model = remember { PersonModel(service, FriendStore(service, copies, ME, notes) { NOON }, copies, ME, "sam") { NOON } }
            LaunchedEffect(model) { model.load() }
            OthersSee(model, {}) {}
        }
    }
}

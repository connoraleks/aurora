package live.bookworms.app.friends

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertHasNoClickAction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import java.time.ZoneOffset
import live.bookworms.app.data.ME
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.TheirReading
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.app.library.pretendMenu
import live.bookworms.app.library.row
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.rules.Favorites
import live.bookworms.rules.FeaturedReview
import live.bookworms.rules.FeaturedShelf
import live.bookworms.rules.Format
import live.bookworms.rules.FormatShare
import live.bookworms.rules.PagePanels
import live.bookworms.rules.Panel
import live.bookworms.rules.PortraitLine
import live.bookworms.rules.PortraitNumber
import live.bookworms.rules.ProfileSpace
import live.bookworms.rules.Prompt
import live.bookworms.rules.PromptAnswer
import live.bookworms.rules.PublicPage
import live.bookworms.rules.ReaderPortrait
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.ThemeBook
import live.bookworms.rules.Trophy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** What stands on somebody's page between their name and their bookcase. */
class PagePanelsTest : OnPeople() {
    private val studio by lazy { PictureStudio(service, PictureFiles(page.activity), copies, ME) }
    private val model by lazy { PersonModel(service, store, copies, ME, "ana_reads", { ZoneOffset.UTC }) { time } }
    private val photos by lazy { AuthorPhotos(service) }
    private val ways = PersonDoors(
        book = { opened += "book $it" }, stack = { ref, kind, layout -> opened += "stack $ref $kind $layout" }, numbers = {}, finished = { _, _ -> }, author = { opened += "author $it" }, trophies = {}, person = {}, club = { opened += "club $it" }, shelf = { opened += "shelf $it" }, message = { opened += "write to ${it.id}" },
    )
    private var yours: Map<String, ShelfRow> = emptyMap()

    /** Ana's page, with this on it. */
    private fun show(space: ProfileSpace, shares: Boolean = true, genres: List<String> = emptyList(), open: PublicPage? = null, reading: (TheirReading) -> TheirReading = { it }) {
        service.anaShows(reading)
        service.people = service.people.map { if (it.person.id == "ana") it.copy(space = space.copy(showsBooks = shares), seesShelf = shares, genres = genres, open = open) else it }
        shows {
            CompositionLocalProvider(LocalBookMenu provides pretendMenu { opened += it }) {
                PersonPage(model, store, photos, quotes, studio, ways, true, { yours[it] }, {}) {}
            }
        }
        appears("Mostly sea stories.")
    }

    private fun top(what: SemanticsMatcher) = page.onAllNodes(what).onFirst().getUnclippedBoundsInRoot().top
    private fun left(what: SemanticsMatcher) = page.onAllNodes(what).onFirst().getUnclippedBoundsInRoot().left
    private fun heading(words: String) = isHeading() and hasText(words)

    /** Every heading, top to bottom, however far down the page. */
    private fun headings(vararg all: String): List<String> = all.associateWith { words ->
        page.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(isHeading() and says(words))
        page.onAllNodes(hasScrollToNodeAction()).onFirst().fetchSemanticsNode().config[SemanticsProperties.VerticalScrollAxisRange].value() + top(isHeading() and says(words)).value
    }.entries.sortedBy { it.value }.map { it.key }

    private val dune = SpaceBook("dune", "Dune", listOf("Frank Herbert"))
    private val emma = SpaceBook("book-Emma", "Emma", listOf("Jane Austen"))
    private val portrait = ReaderPortrait(
        true, "Night-owl fantasy reader", listOf(FormatShare(Format.Physical, 60), FormatShare(Format.Audiobook, 40)), listOf(PortraitNumber("27", "in the last year"), PortraitNumber("310", "pages a book")),
        listOf(PortraitLine("When", "Mostly late at night")), datesHidden = true,
    )

    @Test fun `it all stands in their order, and what they hid stays away`() {
        val space = ProfileSpace(
            topBooks = listOf(dune), themeBook = ThemeBook(emma, null), favorites = Favorites(listOf("Jane Austen")), prompts = listOf(PromptAnswer(Prompt.Snack, "Toast")),
            panels = PagePanels(listOf(Panel.Bookcase, Panel.Favorites, Panel.TopBooks) + (Panel.entries - setOf(Panel.Bookcase, Panel.Favorites, Panel.TopBooks)), hidden = listOf(Panel.ThemeBook, Panel.Reading)),
        )
        show(space)
        until { runCatching { headings("Ana's bookcase", "Favorites", "Ana's Top 8") }.getOrNull() == listOf("Ana's bookcase", "Favorites", "Ana's Top 8") }
        to("Toast")
        assertFalse(has(says("Theme book")))
        assertFalse(has(heading("Reading")))
    }

    private val worm = Trophy("bookworm", "milestones", listOf(1, 5), value = 1.0, levels = listOf(1), earnedAt = "2026-12-20T10:00:00Z")

    @Test fun `what they earned stands on it, and each opens up close`() {
        service.boards = mapOf("ana" to listOf(worm, Trophy("critic", "social", listOf(1), value = 0.0)))
        show(ProfileSpace())
        page.onNode(says("1 trophy")).assertExists()
        to("1 earned")
        assertFalse(has(hasText("Critic")))
        page.onNode(hasContentDescription("Bookworm, Finish your first book")).performSemanticsAction(SemanticsActions.OnClick)
        until { has(hasText("Earned December 20, 2026")) }
        assertFalse(has(hasText("Pin to front")))
        // While it's open they close their library.
        service.people = service.people.map { if (it.person.id == "ana") it.copy(seesShelf = false) else it }
        page.runOnIdle { model.again() }
        until { !has(hasText("Earned December 20, 2026")) }
        nowhere(hasText("Achievements"))
    }

    @Test fun `a panel with nothing in it isn't there`() {
        show(ProfileSpace())
        to("Ana's bookcase")
        for (words in listOf("Top 8", "Theme book", "Favorites", "FEATURED REVIEW", "Reader portrait", "Nothing on this shelf")) nowhere(says(words))
    }

    @Test fun `their Top 8, each by its place, and a tap opens the book`() {
        show(ProfileSpace(topBooks = listOf(dune, emma)))
        to("Ana's Top 8")
        page.onNode(hasContentDescription("Number 2: Emma")).assertIsDisplayed()
        to("Number 1: Dune").performClick()
        assertEquals(listOf("book dune"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `a cover that's held has the menu of your own copy, or what gets you one`() {
        yours = mapOf("dune" to row("Dune", id = "mine"))
        show(ProfileSpace(topBooks = listOf(dune, emma)))
        to("Number 1: Dune").performSemanticsAction(SemanticsActions.OnLongClick)
        pick("Log progress")
        assertEquals(listOf("log mine"), opened)
        page.onNode(hasContentDescription("Number 2: Emma")).performSemanticsAction(SemanticsActions.OnLongClick)
        pick("Want to read")
        assertEquals("one you don't have comes in from there", "add Emma to want_to_read", opened.last())
    }

    @Test fun `the book that sums them up, and why`() {
        show(ProfileSpace(themeBook = ThemeBook(dune, "Sand gets fucking everywhere.")))
        to("Theme book: Dune by Frank Herbert. “Sand gets f•••••• everywhere.”").performClick()
        assertEquals(listOf("book dune"), opened)
    }

    @Test fun `favorites with their books, and names without`() {
        service.photos = mapOf("Jane Austen" to "https://covers.example/jane.jpg")
        show(ProfileSpace(favorites = Favorites(listOf("Jane Austen", "Ursula Le Guin", "Poe"), listOf("Discworld"))), genres = listOf("Fantasy", "History"))
        to("Jane Austen, 2 read").performClick()
        to("Ursula Le Guin").performClick()
        assertEquals(listOf("author Jane Austen", "author Ursula Le Guin"), opened)
        page.onNode(hasText("ALSO")).assertExists()
        page.onNode(hasContentDescription("Series: Discworld")).assertExists()
        page.onNode(hasContentDescription("Favorite genres: Fantasy, History")).assertExists()
        assertTrue(service.asked.contains("authorPhotos Jane Austen"))
        page.everyTargetIsBigEnough()
    }

    private val tide = { reading: TheirReading -> reading.copy(books = reading.books + (1..2).map { row("Tide $it", "want_to_read", author = "Ines Duarte").let { row -> row.copy(ownSeriesName = "The Tide", ownSeriesPosition = it.toDouble()) } }) }

    @Test fun `a favorite series leads to its books`() {
        show(ProfileSpace(favorites = Favorites(series = listOf("The Tide"))), reading = tide)
        to("Series: The Tide, 2 in library").performClick()
        assertEquals(1, opened.size)
        assertTrue(opened[0], opened[0].startsWith("stack OfSeries(") && opened[0].endsWith("null Covers"))
    }

    @Test fun `and to nothing while their bookcase is hidden`() {
        show(ProfileSpace(favorites = Favorites(series = listOf("The Tide")), panels = PagePanels(hidden = listOf(Panel.Bookcase))), reading = tide)
        to("2 in library").assertHasNoClickAction()
        assertFalse(has(says("Ana's bookcase")))
    }

    private val answers = ProfileSpace(prompts = listOf(PromptAnswer(Prompt.Snack, "Toast"), PromptAnswer(Prompt.Gift, "Emma, every fucking time")))

    @Test fun `their answers stand one under another`() {
        show(answers)
        to("Emma, every f•••••• time")
        page.onNode(hasText("MY READING SNACK")).assertExists()
        assertTrue(top(says("every f")) > top(says("Toast")))
        assertEquals(left(says("Toast")), left(says("every f")))
    }

    @Test @Config(qualifiers = "w800dp-h891dp-xhdpi") fun `and beside each other where there's room`() {
        show(answers)
        to("Toast")
        assertEquals(top(says("Toast")), top(says("every f")))
        assertTrue(left(says("every f")) > left(says("Toast")) + 200.dp)
    }

    @Test fun `a review with a spoiler waits to be opened`() {
        val long = "He dies at sea. " + "And then some more happens. ".repeat(40)
        show(ProfileSpace(review = FeaturedReview(dune, 9, long, spoilers = true)))
        to("FEATURED REVIEW")
        assertTrue(has(hasContentDescription("4.5 stars", substring = true)))
        assertFalse(has(says("He dies at sea.")))
        assertFalse(has(says("Read the full review")))
        to("Contains spoilers. Show review").performClick()
        to("He dies at sea.")
        to("Read the full review").performClick()
        assertEquals(listOf("book dune"), opened)
        to("Report review").performClick()
        appears("Report Ana Reyes")
    }

    @Test fun `a short one stands in full, with its swear words covered`() {
        show(ProfileSpace(review = FeaturedReview(dune, null, "So fucking good.", spoilers = false)))
        to("So f•••••• good.")
        assertFalse(has(says("Read the full review")))
        assertFalse(has(says("Contains spoilers")))
    }

    private val best = FeaturedShelf("f", "Favorites", "The best of them.", 14, listOf(dune, emma))

    @Test fun `a shelf they picked opens in their bookcase`() {
        show(ProfileSpace(shelf = best, panels = PagePanels(listOf(Panel.Bookcase) + (Panel.entries - Panel.Bookcase))))
        to("Dune")
        page.onNode(hasText("The best of them.")).assertExists()
        to("See all 14").performClick()
        until { has(heading("Ana's bookcase")) && has(hasContentDescription("Shelf", substring = true)) && top(heading("Ana's bookcase")) < 140.dp }
        // Which books that are is worked out beside the page, so the page can be there first.
        until { model.view.value?.shelf?.id == "f" }
    }

    @Test fun `without their bookcase it's only to look at`() {
        show(ProfileSpace(shelf = best.copy(books = emptyList(), count = 0, description = null), panels = PagePanels(hidden = listOf(Panel.Bookcase))))
        to("Nothing on this shelf yet.")
        assertFalse(has(says("See all")))
    }

    @Test fun `their portrait says what it draws`() {
        show(ProfileSpace(), reading = { it.copy(portrait = portrait) })
        to("Night-owl fantasy reader")
        page.onNode(isHeading() and hasContentDescription("Reader portrait")).assertExists()
        page.onNode(hasContentDescription("Format: Paper 60%, Audiobook 40%")).assertExists()
        page.onNode(hasContentDescription("27 in the last year")).assertExists()
        page.onNode(hasContentDescription("When: Mostly late at night")).assertExists()
        page.onNode(hasText(ReaderPortrait.CAPTION)).assertExists()
        assertFalse("Only they hear about that.", has(says("Only you see")))
        assertFalse(has(says("Share as picture")))
    }

    @Test fun `with too little to say there's no portrait`() {
        show(ProfileSpace(), reading = { it.copy(portrait = portrait.copy(ready = false)) })
        to("Ana's bookcase")
        nowhere(says("Reader portrait"))
        nowhere(says(ReaderPortrait.EMPTY))
    }

    @Test fun `what anybody may see stands in for a library that isn't shared`() {
        show(ProfileSpace(), shares = false, open = PublicPage("Ana Reyes", listOf(dune), listOf(PublicPage.Reading(emma, 62)), listOf(PublicPage.Finished(SpaceBook("tide", "Low Tide"), 7))))
        to("Reading now")
        to("Emma").performClick()
        assertTrue(has(says("62%")))
        to("Number 1: Dune").performClick()
        to("Latest books")
        to("Low Tide, 3.5 stars").performClick()
        assertEquals(listOf("book book-Emma", "book dune", "book tide"), opened)
        assertFalse(has(says("isn't shared with you")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `also when there's nothing on it yet`() {
        show(ProfileSpace(), shares = false, open = PublicPage("Ana Reyes"))
        to("Ana hasn't added any books yet.")
    }
}

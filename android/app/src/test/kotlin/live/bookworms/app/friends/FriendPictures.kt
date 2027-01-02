package live.bookworms.app.friends

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.unit.dp
import java.time.LocalDateTime
import java.time.ZoneId
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.EarnedTrophy
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.GuestbookNote
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.PageQuote
import live.bookworms.app.data.Reply
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.data.Session
import live.bookworms.app.data.SharedClub
import live.bookworms.app.data.TheirBookcase
import live.bookworms.app.data.TheirQuotes
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.messages.MessageDoors
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.share.ReadingMatchSheet
import live.bookworms.app.share.png
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.app.shell.TheirStackKey
import live.bookworms.app.stats.NumbersDoors
import live.bookworms.app.stats.NumbersModel
import live.bookworms.app.stats.NumbersPage
import live.bookworms.rules.Bookplate
import live.bookworms.rules.Favorites
import live.bookworms.rules.FeaturedReview
import live.bookworms.rules.FeaturedShelf
import live.bookworms.rules.Format
import live.bookworms.rules.FormatShare
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.PageStatus
import live.bookworms.rules.PageTheme
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.PortraitLine
import live.bookworms.rules.PortraitNumber
import live.bookworms.rules.ProfileSpace
import live.bookworms.rules.Prompt
import live.bookworms.rules.PromptAnswer
import live.bookworms.rules.PublicPage
import live.bookworms.rules.ReaderPortrait
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.ThemeBook
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@RunWith(RobolectricTestRunner::class)
class FriendPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPeople().apply { me = Me("Sam Reed", "sam") }
    private val copies = copiesHere()
    private val store = FriendStore(service, copies, ME, Notes()) { NOON }
    private val doors = PeopleDoors(person = {}, book = {}, people = {}, review = { _, _ -> }, guestbook = {}, trophy = { _, _ -> }, buddyRead = {}, lending = LendingDoors({}, {}, {}, {}), shelf = { _, _ -> }, messages = MessageDoors({}, {}))

    private val nowhere = PersonDoors({}, { _, _, _ -> }, {}, { _, _ -> }, {}, {}, {}, {}, {}, {})

    private val studio by lazy { PictureStudio(service, PictureFiles(RuntimeEnvironment.getApplication()), copies, ME) }

    private val quotes by lazy { QuotesOnPage(service, ShelfModel(service, copies, ME), Notes()) }

    private fun somebody(id: String) = PersonModel(service, store, copies, ME, "${id}_reads") { NOON }.also { opened = it }
    private lateinit var opened: PersonModel

    /** The top of a page is there before what's further down is asked. */
    @OptIn(ExperimentalTestApi::class)
    private fun ComposeUiTest.wholePage() = waitUntil(timeoutMillis = 5_000) { waitForIdle(); opened.settled.value }

    @Test fun `the Friends page, in the app`() = picture("social-friends", until = hasText("Ines Duarte")) {
        MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply { select(Tab.Social) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    /** Ana and Leo were busy, Leo earned something, and Ana's review got an answer. */
    private fun busy() {
        service.withActivity()
        service.feats = listOf(EarnedTrophy(5, service.somebody("leo"), "bookworm", 3, 5, yearly = false, before(100), listOf(GivenCheer("party", "ana"))))
        service.askedYou = emptyList()
        service.reviewed = service.reviewed.map { if (it.id == "r-ana") it.copy(review = "I read it twice. The orchard is the best character in it, and I'd have stayed another hundred pages.", moods = listOf("reflective", "tense"), pace = "slow", cheers = it.cheers + GivenCheer("fire", ME)) else it.copy(myPercent = 40.0) }
        service.replies = mapOf("r-ana" to listOf(Reply("a1", service.somebody("leo"), "Borrowing yours, then.", before(20))))
    }

    @Test fun `what friends do, in the app`() {
        busy()
        picture("social-activity", until = hasText("I read it twice", substring = true), then = {
            onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasText("Activity"))
            onNode(hasScrollToNodeAction() and hasAnyDescendant(hasText("Activity"))).performTouchInput { swipeUp(startY = height * 0.8f, endY = height * 0.35f, durationMillis = 800) }
        }) { MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply { select(Tab.Social) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {} }
    }

    private fun review(id: String, activity: ActivityStore = ActivityStore(service, store, copies, ME, Notes()) { NOON }) = @Composable {
        Roomy { ReviewPage(ReviewModel(service, activity, store, id), activity, asked = false, covers = true, doors, now = { NOON }) {} }
    }

    @Test fun `a review and what others said to it`() {
        busy()
        service.replies = mapOf("r-ana" to listOf(
            Reply("a1", service.somebody("leo"), "Borrowing yours, then.", before(20)), Reply("a2", service.somebody("ana"), "It's by the door. Bring back the last one you borrowed first, please.", before(12)), Reply("a3", service.you, "Next on my list.", before(0)),
        ))
        picture("friend-review", until = hasText("Borrowing yours", substring = true), content = review("r-ana"))
    }

    @Test fun `and under yours`() {
        service.reviewed = listOf(ReviewCard("mine", service.you, SALT, "finished", before(60 * 50), rating = 8, review = "Slow, and then not at all.", finishedOn = "2026-12-29"))
        service.replies = mapOf("mine" to listOf(Reply("b1", service.somebody("ana"), "You were right about the ending.", before(5))))
        picture("friend-review-yours", until = hasText("You were right", substring = true), content = review("mine"))
    }

    @Test fun `the list of people`() =
        picture("people", until = hasText("Priya Nair")) { PeoplePage(store, PeopleModel(service), "sam", doors, find = false, now = { NOON }) {} }

    @OptIn(ExperimentalTestApi::class)
    @Test fun `people in Search`() = picture("search-people", until = hasText("Add another way"), then = {
        onNode(hasClickAction() and hasText("People")).performScrollTo().performClick()
        onNode(hasSetTextAction()).performTextInput("an")
        waitUntil(timeoutMillis = 5_000) { mainClock.advanceTimeBy(100); waitForIdle(); onAllNodes(hasText("Priya Nair")).fetchSemanticsNodes().isNotEmpty() }
    }) {
        service.people = service.people.map { if (it.person.id == "priya") it.copy(person = it.person.copy(displayName = "Priya Nair", username = "an_owl")) else if (it.person.id == "ines") it.copy(person = it.person.copy(displayName = "Ines Moran")) else it }
        MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply { select(Tab.Search) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    /** As far from the edges as in the app. */
    @Composable
    private fun Roomy(content: @Composable () -> Unit) = CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp), content = content)

    @Test fun `somebody who asked you`() {
        service.people = service.people.map { if (it.person.id == "ines") it.copy(bio = "Slow reader of long books. Mostly sea stories and anything with a map in the front.", clubs = listOf(SharedClub("tide", "Tidewater"), SharedClub("owls", "Night Owls"))) else it }
        picture("person-asks", until = hasText("Accept request")) { Roomy { PersonPage(somebody("ines"), store, AuthorPhotos(service), quotes, studio, nowhere, true, { null }, {}) {} } }
    }

    @Test fun `nobody by that name`() = picture("person-gone", until = hasText("Profile not found")) { Roomy { PersonPage(somebody("gone"), store, AuthorPhotos(service), quotes, studio, nowhere, true, { null }, {}) {} } }

    /** Ana, who keeps her books by year on walnut, with a cat among them. */
    private fun ana() = service.anaShows { it.copy(bookcase = TheirBookcase(arrange = "year", shelf = "walnut", back = "wood", keepsakes = JsonArray(listOf(JsonPrimitive("cat"))))) }

    @Test fun `a friend who shows their library`() {
        ana()
        picture("person", until = hasText("Reads most in 2026")) { Roomy { PersonPage(somebody("ana"), store, AuthorPhotos(service), quotes, studio, nowhere, true, { null }, {}) {} } }
    }

    /** In a theme of their own, with their books behind their name. */
    @Test fun `a friend's page as they dressed it`() {
        ana()
        val books = listOf("The Salt Road", "Emma", "Persuasion", "Low Tide", "The Copper Orchard", "Night Boats").mapIndexed { i, title -> SpaceBook("b$i", title, listOf("Jane Austen"), "https://covers.example/$i.jpg") }
        service.people = service.people.map {
            if (it.person.id == "ana") it.copy(space = ProfileSpace(
                status = PageStatus("Ch. 32, do not talk to me", before(60 * 30), pinned = false), theme = PageTheme(backdrop = "library", accent = "rose", font = "mono"), showsBooks = true, topBooks = books,
            )) else it
        }
        picture("person-dressed", until = hasContentDescription("Ch. 32, do not talk to me", substring = true), then = { wholePage() }) { Roomy { PersonPage(somebody("ana"), store, AuthorPhotos(service), quotes, studio, nowhere, true, { null }, {}) {} } }
    }

    /** Everything Ana put on her page. */
    private fun full(shows: Boolean = true) {
        service.anaShows {
            it.copy(books = it.books + (1..4).map { n -> row("The Tide, book $n", if (n < 3) "finished" else "want_to_read", author = "Ines Duarte", finished = "2026-0$n-10".takeIf { n < 3 }).let { row -> row.copy(ownSeriesName = "The Tide", ownSeriesPosition = n.toDouble()) } }, portrait = ReaderPortrait(
                true, "Night-owl fantasy reader", listOf(FormatShare(Format.Physical, 55), FormatShare(Format.Audiobook, 30), FormatShare(Format.Ebook, 14)),
                listOf(PortraitNumber("27", "in the last year"), PortraitNumber("350", "pages a book"), PortraitNumber("9", "days a book"), PortraitNumber("4", "series finished")),
                listOf(PortraitLine("Top genres", "Fantasy, Mystery, Romance"), PortraitLine("When", "Mostly late at night, weekends most of all")),
            ))
        }
        val books = listOf("The Salt Road", "Emma", "Persuasion", "Low Tide", "The Copper Orchard", "Night Boats", "Paper Boats", "The Lantern Keeper").mapIndexed { i, title -> SpaceBook("b$i", title, listOf(if (i % 2 == 0) "Ines Duarte" else "Jane Austen")) }
        val space = ProfileSpace(
            theme = PageTheme(accent = "sage"), showsBooks = shows, topBooks = books, themeBook = ThemeBook(books[4], "It smells of rain and old paper."), favorites = Favorites(listOf("Jane Austen", "Ines Duarte", "Tom Hale", "Ursula Le Guin"), listOf("The Tide", "Discworld")),
            prompts = listOf(PromptAnswer(Prompt.ComfortRead, "Persuasion, every October"), PromptAnswer(Prompt.Snack, "Toast, over the sink"), PromptAnswer(Prompt.HotTake, "The map in the front should be on every page.")),
            review = FeaturedReview(books[1], 9, "I read it twice. The orchard is the best character in it, and I'd have stayed another hundred pages. ".repeat(8), spoilers = false),
            shelf = FeaturedShelf("f", "Favorites", "The best of them.", 14, books.take(6)),
        )
        service.people = service.people.map { if (it.person.id == "ana") it.copy(space = space, genres = listOf("Fantasy", "Historical fiction", "Mystery"), seesShelf = shows) else it }
    }

    private fun panel(name: String, words: String) = picture("person-$name", until = hasText("Theme book", ignoreCase = true, substring = true) or hasContentDescription("Theme book", substring = true), then = {
        wholePage()
        onNode(hasScrollToNodeAction()).performScrollToNode(hasText(words, substring = true) or hasContentDescription(words, substring = true))
    }) { Roomy { PersonPage(somebody("ana"), store, AuthorPhotos(service), quotes, studio, nowhere, true, { null }, {}) {} } }

    @Test fun `their Top 8 and their favorites`() {
        full()
        panel("favorites", "Favorite genres: ")
    }

    @Test fun `their answers and their portrait`() {
        full()
        panel("portrait", ReaderPortrait.CAPTION)
    }

    @Test fun `the review and the shelf they picked`() {
        full()
        panel("featured", "Ana's bookcase")
    }

    @Test fun `the lines they saved`() {
        full()
        val (salt, emma) = listOf(SpaceBook("salt", "The Salt Road", listOf("Ines Duarte")), SpaceBook("emma", "Emma", listOf("Jane Austen")))
        service.readings += "ana" to service.readings.getValue("ana").copy(quotes = TheirQuotes(listOf(
            PageQuote(SavedQuote("q1", "ana", "The road was salt all the way down, and nobody who walked it ever came home thirsty for anything else.", "Read this one out loud.", 62.0, "The Long Flat", pinned = true), salt),
            PageQuote(SavedQuote("q2", "ana", "Hush.", covered = true), SpaceBook("late", "What the Lighthouse Keeper's Daughter Knew")), PageQuote(SavedQuote("q3", "ana", "It was badly done, indeed!", percent = 72.0), emma),
        ), 8, 2))
        panel("quotes", "more on their books' pages.")
    }

    /** Three ways to be there: a picture with a bookplate beside the name, a bookplate as the picture, and neither. */
    @Test fun `the guestbook, with the box to sign it`() {
        full()
        val plate = Bookplate(PlateFrame.Round, PlateInk.Navy, PlateMotif.Cat, "LP")
        service.guestbooks = mapOf("ana" to listOf(
            GuestbookNote("n1", "You HAVE to read The Copper Orchard next. Bring tissues.", before(12), service.somebody("leo").copy(avatarUrl = "https://pictures.example/leo/photo.jpg"), plate),
            GuestbookNote("n2", "Thanks for the loan! It's back on your shelf, with one more coffee ring.", before(60 * 26), service.somebody("tom"), Bookplate(PlateFrame.Seal, PlateInk.Teal, PlateMotif.Moon)),
            GuestbookNote("n3", "Hello from the other coast.", before(60 * 24 * 9), service.you, null),
        ))
        panel("guestbook", "Hello from the other coast.")
    }

    @Test fun `what anybody may see of them`() {
        full(shows = false)
        service.people = service.people.map {
            if (it.person.id == "ana") it.copy(space = ProfileSpace(), open = PublicPage(
                "Ana Reyes", it.space.topBooks, listOf(PublicPage.Reading(it.space.topBooks[2], 62)), it.space.topBooks.take(6).mapIndexed { i, book -> PublicPage.Finished(book, if (i == 1) null else 10 - i) },
            )) else it
        }
        picture("person-public", until = hasText("Reading now"), then = { onNode(hasScrollToNodeAction()).performScrollToNode(hasContentDescription("Night Boats, 2.5 stars")) }) {
            Roomy { PersonPage(somebody("ana"), store, AuthorPhotos(service), quotes, studio, nowhere, true, { null }, {}) {} }
        }
    }

    @Test fun `their bookcase`() {
        ana()
        picture("person-bookcase", until = hasText("Reads most in 2026"), then = {
            onNode(hasScrollToNodeAction()).performScrollToNode(hasText("Want to read"))
        }) { Roomy { PersonPage(somebody("ana"), store, AuthorPhotos(service), quotes, studio, nowhere, true, { null }, {}) {} } }
    }

    @Test fun `your reading match with them`() {
        service.drawn = png(0xFF1C1A22.toInt())
        picture("person-match", until = hasText("Save to your photos")) { ReadingMatchSheet("ana", studio) {} }
    }

    @Test fun `a stack of theirs`() {
        service.anaShows { it.copy(bookcase = TheirBookcase(shelf = "walnut", back = "wood"), stacks = mapOf("s" to "Rainy days"), books = it.books.map { row -> if (row.status == "finished") row.copy(stackId = "s") else row }) }
        val key = TheirStackKey("ana_reads", stackId = "s")
        picture("person-stack", until = hasContentDescription("Low Tide", substring = true)) { Roomy { TheirStackPage(key, somebody("ana"), { null }, {}) {} } }
    }

    @Test fun `their books in numbers`() {
        val ana = NumbersReader("ana", "Ana")
        picture("person-numbers", until = hasText("Ratings")) { Roomy { NumbersPage(NumbersModel(service).of(ana), ShelfModel(service, copies, ME), NumbersDoors({}, {}, {}), ana) {} } }
    }

    @Test fun `a library that isn't shared`() = picture("person-hidden", until = hasText("Ana Reyes' library isn't shared with you.")) { Roomy { PersonPage(somebody("ana"), store, AuthorPhotos(service), quotes, studio, nowhere, true, { null }, {}) {} } }
}

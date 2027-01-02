package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.ClubBooksKey
import live.bookworms.app.shell.ClubKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.rules.FoundBook
import live.bookworms.rules.ReadWhen
import live.bookworms.rules.SharedBook
import live.bookworms.rules.SpaceBook
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What a club reads, as who looks after it sees it. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class ClubBookPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withClubs().apply {
        me = Me("Sam Reed", "sam")
        fresh = mapOf("cb-salt" to 3, "cb-Emma" to 2)
        books = listOf(row("The Salt Road", "reading", 41.0, "Ines Duarte", id = "salt").let { it.copy(book = it.book.copy(id = ROAD.id)) }, row("Emma", "want_to_read", author = "Jane Austen"))
        clubPages = clubPages.mapValues { (_, club) ->
            club.copy(books = listOf(
                club.books.single().copy(startedAt = "2026-12-19T10:00:00+00:00", finishBy = "2027-01-16"), ClubBook("cb-circe", SpaceBook("circe", "Circe", listOf("Madeline Miller")), current = false),
                ClubBook("cb-dune", SpaceBook("dune", "Dune", listOf("Frank Herbert")), current = false, finishBy = "2027-02-20"),
            ))
        }
        found = { listOf(
            FoundBook("Piranesi", authors = listOf("Susanna Clarke"), publishedYear = 2020, pageCount = 272, openLibraryId = "OL1W", knownReaders = 2), FoundBook("The Prisons", authors = listOf("Giovanni Battista Piranesi"), publishedYear = 1973, googleBooksId = "g2"),
        ) }
    }

    private fun books(name: String, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText("Reading since", substring = true), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(ClubKey("tide")); open(ClubBooksKey("tide")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    private fun ComposeUiTest.comes(words: String) = waitUntil(timeoutMillis = 5_000) { mainClock.advanceTimeBy(100); waitForIdle(); onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty() }

    private fun ComposeUiTest.looked() {
        onNode(hasClickAction() and hasText("Add a book")).performSemanticsAction(SemanticsActions.OnClick)
        comes("In your library")
        onNode(hasSetTextAction()).performTextInput("piranesi")
        comes("Susanna Clarke")
    }

    @Test fun `all of them`() = books("club-books")

    @Test fun `and the quests it's on`() {
        service.quests = mapOf("tide" to UNDERWAY)
        books("club-books-quests")
    }

    @Test fun `starting the next`() = books("club-books-start") {
        onNode(hasContentDescription("Options for Circe")).performSemanticsAction(SemanticsActions.OnClick)
        comes("Start reading it now")
        onNode(hasText("Start reading it now")).performSemanticsAction(SemanticsActions.OnClick)
        comes("Not yet")
    }

    @Test fun `finding another`() = books("club-book-find") { looked() }

    @Test fun `and where it goes`() = books("club-book-choose") {
        looked()
        onNode(hasClickAction() and hasText("Piranesi")).performSemanticsAction(SemanticsActions.OnClick)
        comes("Choose for the club")
        onNode(hasText("Reading now") and hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
        comes("moves to finished books")
    }

    private fun ComposeUiTest.press(says: String) = onAllNodes(hasClickAction() and (hasText(says) or hasContentDescription(says))).onFirst().performSemanticsAction(SemanticsActions.OnClick)

    /** With when it read each, as far as anyone remembers. */
    private fun remembered() {
        service.clubPages = service.clubPages.mapValues { (_, club) ->
            club.copy(finished = club.finished.mapIndexed { i, it -> it.copy(favorite = i == 0, read = listOf(ReadWhen(2024, 3), ReadWhen(1998)).getOrElse(i) { ReadWhen() }) })
        }
    }

    @Test fun `what it has read, and when`() {
        remembered()
        books("club-books-past") { onNode(hasText("Share how we rated", substring = true)).performScrollTo() }
    }

    @Test fun `what there is to say of one of them`() {
        remembered()
        books("club-shelf-book") {
            press("Change Persuasion")
            comes("Take off the shelf")
        }
    }

    /** From the club's own page. */
    private fun past(name: String, then: ComposeUiTest.() -> Unit = {}) {
        service.rooms = service.rooms.mapValues { (_, room) -> room.copy(shared = listOf("Middlemarch" to "George Eliot", "Rebecca" to "Daphne du Maurier", "The Left Hand of Darkness" to "Ursula K. Le Guin").mapIndexed { i, (title, author) -> SharedBook(SpaceBook("s$i", title, listOf(author)), List(4 - i) { "r$it" }) }) }
        picture(name, until = hasText("Tidewater"), then = {
            onNode(isSelectable() and hasText("Shelf")).performSemanticsAction(SemanticsActions.OnClick)
            comes("Add past books")
            press("Add past books")
            comes("Was it as a club?")
            then()
        }) {
            MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(ClubKey("tide")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
        }
    }

    @Test fun `what it may have read before`() = past("club-past-ideas")

    @Test fun `some of it picked`() = past("club-past-books") {
        press("Pick Middlemarch")
        comes("Add 1 book")
        press("Year, Middlemarch: Not sure")
        comes("2026")
        press("2026")
        comes("Just the year")
        press("Pick Rebecca")
        comes("Add 2 books")
    }
}

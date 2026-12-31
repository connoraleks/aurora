package live.bookworms.app.news

import androidx.compose.runtime.remember
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import java.io.File
import java.time.LocalDateTime
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.Session
import live.bookworms.app.data.WhatsNew
import live.bookworms.app.data.copiesHere
import live.bookworms.app.data.copiesIn
import live.bookworms.app.design.picture
import live.bookworms.app.friends.reader
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.NewsKey
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.SettingsKey
import live.bookworms.app.stats.someStats
import live.bookworms.rules.AppVersions
import live.bookworms.rules.ClubRole
import live.bookworms.rules.NewsAction
import live.bookworms.rules.NewsItem
import live.bookworms.rules.NewsRelease
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class NewsPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        me = Me("Sam Reed", "sam")
        people = listOf(reader("ana", "Ana Reyes"))
        friendIds = listOf("ana")
        clubs = listOf(MyClub("thursday", "Thursday Night Readers", ClubRole.Member, 4))
        books = listOf(row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison"), row("The Quiet Tide", "want_to_read", author = "Ines Moreau"))
        stats = someStats
    }
    private val copies = copiesHere()
    private fun phone() = ThisPhone(copiesIn(File(RuntimeEnvironment.getApplication().cacheDir, "phone")), "1.0", null)

    private val latest = NewsRelease(
        "2026-12-29", "2026-12-29T12:00:00Z",
        listOf(
            NewsItem("One search for everything", "Search finds your books, new ones, people, series and places in the app, all from one box.", "search", NewsAction("Open Search", "search"), headline = true),
            NewsItem("Your books in numbers", "See your genres, moods and pages by year, under Stats.", "chart", NewsAction("Open Stats", "stats"), headline = true),
            NewsItem("Tag your books", "On a book's page, tap Add tag. Your tags are yours alone.", "list", NewsAction("Open Library", "library")),
            NewsItem("Bring your books with you", "Import from Goodreads, StoryGraph, Hardcover or Audible.", "download", NewsAction("Import your library", "import")),
            NewsItem("Home the way you like it", "Tap Arrange Home at the end of Home.", "sparkles"),
            NewsItem("Log in one tap", "Finished a chapter? Tap it.", "check"),
            NewsItem("A quicker timer", "Start it from any book.", "bolt"), NewsItem("Stacks", "Keep a series together.", "book"), NewsItem("Goals", "Books, pages or days.", "star"),
        ),
    )
    private val before = NewsRelease("2026-12-12", "2026-12-12T12:00:00Z", listOf(NewsItem("Save a line you love", "On a book's page, tap Save a quote.", "book")))

    private fun draw(name: String, shown: SemanticsMatcher, page: OpenedPage? = null, then: ComposeUiTest.() -> Unit = {}) {
        val phone = phone()
        picture(name, until = shown, then = then) {
            MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { page?.let(::open) } }, { LocalDateTime.of(2026, 12, 30, 19, 0) }, phone = phone) {}
        }
    }

    @Test fun `what's new`() {
        service.news = WhatsNew(listOf(latest))
        // Each of the pictures is of somebody who wasn't told yet.
        draw("news-sheet", hasText("One search for everything")) { File(RuntimeEnvironment.getApplication().cacheDir, "phone").deleteRecursively() }
    }

    @Test fun `all of what's new`() {
        service.news = WhatsNew(listOf(latest, before))
        runBlocking { phone().sawNews(latest.id) }
        draw("news-page", hasText("One search for everything"), NewsKey)
    }

    @Test fun `a newer version on Home and in Settings`() {
        service.newest = AppVersions.Latest("1.1", "0.9", "https://play.example/app")
        draw("update-home", hasText("Book Worms 1.1 is out"))
        draw("update-settings", hasText("Book Worms 1.1 is out"), SettingsKey) {
            val down = onNode(isHeading() and hasText("About")).fetchSemanticsNode().positionInRoot.y - with(density) { 80.dp.toPx() }
            onNode(hasScrollAction() and !hasSetTextAction()).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, down) }
        }
    }

    @Test fun `a copy that's too old`() {
        service.newest = AppVersions.Latest("1.2", "1.1", "https://play.example/app")
        draw("update-too-old", hasText("Time to update Book Worms"))
    }
}

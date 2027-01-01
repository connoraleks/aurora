package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.LibraryKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What a club has on its shelves, and a book of it. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class LibraryPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        withLibrary()
        me = Me("Sam Reed", "sam")
    }

    private val had = service.libraries

    private fun library(name: String, until: String, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText(until), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(LibraryKey("tide")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    private fun ComposeUiTest.opens(tile: String, until: String) {
        onNode(hasClickAction() and hasContentDescription(tile, substring = true)).performSemanticsAction(SemanticsActions.OnClick)
        waitUntil(timeoutMillis = 5_000) { onAllNodes(hasText(until)).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun `its books`() = library("club-library", "The club is reading")

    @Test fun `on thin boards with names`() {
        service.built = ShelfLook(ShelfStyle.Oak, ShelfBack.Wood, ShelfEdge.Names)
        library("club-library-names", "The club is reading")
    }

    @Test fun `with nothing in it`() {
        service.libraries = emptyMap()
        service.clubPages = service.clubPages.mapValues { (_, it) -> it.copy(books = emptyList()) }
        library("club-library-empty", "No book picked yet")
    }

    @Test fun `one it reads`() = library("club-library-read", "The club is reading") { opens("The Tidal Clock", "You need a copy") }

    @Test fun `a free one`() {
        service.clubPages = service.clubPages.mapValues { (_, it) -> it.copy(books = emptyList()) }
        library("club-library-free", "No book picked yet") {
            onNode(hasContentDescription("Moby-Dick", substring = true)).performScrollTo()
            opens("Moby-Dick", "In the club")
        }
    }

    @Test fun `adding one`() = library("club-library-add", "The club is reading") {
        opens("Add a free book", "Try one of these")
        opens("Add Frankenstein", "In the library")
        // The next size starts without it.
        service.libraries = had
    }
}

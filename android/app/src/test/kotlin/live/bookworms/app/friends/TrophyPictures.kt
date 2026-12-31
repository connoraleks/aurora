package live.bookworms.app.friends

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.hasText
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.library.Notes
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.app.shell.TrophiesKey
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Unlock
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** The Trophies page, the card when you earn one, and what a friend earned among what friends do. */
@RunWith(RobolectricTestRunner::class)
class TrophyPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withActivity().apply {
        me = Me("Sam Reed", "sam")
        boards = mapOf(ME to stamps(), "ana" to stamps())
        earned = Keepsake.entries.take(3)
    }
    private val copies = copiesHere()
    private val notes = Notes()

    @Composable
    private fun Main(places: Places) = MainScreen(service, copies, Account(ME, "sam@example.com"), places, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}

    @Test fun `all of yours, and a friend's with one on top`() {
        service.anaShows()
        picture("trophies-page", until = hasText("6 earned")) { Main(Places().apply { open(TrophiesKey()) }) }
        picture("trophies-page-ana", until = hasText("6 earned")) { Main(Places().apply { open(TrophiesKey(NumbersReader("ana", "Ana"), "doorstopper")) }) }
    }

    /** Over your own page. */
    private fun card(name: String, says: String, card: Trophies.Card) = picture(name, until = hasText(says)) {
        Main(Places().apply { select(Tab.You) })
        TrophyCard(card) {}
    }

    private fun unlock(key: String, level: Int, of: Int, takes: Int, backfilled: Boolean = false) = Unlock(key, level, of, yearly = false, takes, backfilled)

    @Test fun `the card when you earn one, and for all you had before`() {
        card("trophy-card", "Doorstopper", Trophies.Card.One(unlock("doorstopper", 1, 1, 1), more = false))
        card("trophy-card-all", "You've earned 5 achievements", Trophies.Card.Summary(listOf(unlock("bookworm", 3, 5, 25, true), unlock("page_turner", 1, 3, 1_000, true), unlock("explorer", 2, 2, 10, true), unlock("critic", 1, 3, 1, true), unlock("night_owl", 1, 1, 1, true))))
    }
}

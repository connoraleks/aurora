package live.bookworms.app.home

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.unit.dp
import java.time.LocalDateTime
import java.time.ZoneOffset
import live.bookworms.app.clubs.OnClubs
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.goals.Goals
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.notifications.NewsHere
import live.bookworms.app.notifications.NotificationStore
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.stats.someStats
import live.bookworms.rules.AppPlace

/** Home with your clubs, in the book one of them reads. */
abstract class OnHome : OnClubs() {
    protected lateinit var home: HomeCards

    init {
        service.stats = someStats
        service.readers = emptyList()
    }

    protected val waiting by lazy { NotificationStore(service, store, copies, ME, notes) { time } }
    protected val went = mutableListOf<AppPlace>()

    protected fun show(ready: String = "Your clubs") {
        val actions = BookActions(service, yourBooks, notes) { "2026-12-31" }
        val start = GettingStarted(service, store, yourClubs, copies, ME, notes)
        home = HomeCards(service, copies, ME, notes)
        later { home.load() }
        onClubs {
            CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) {
                HomeScreen(
                    yourBooks, Me("Sam Reed", "sam"), home, actions, service::chapters, start, yearGoals(service, yourBooks, copies, notes), {}, {}, {}, {}, HomeFriends(activity, doors, {}, league, { opened += "last week" }) { time }, clubs, CardClubs(service, ME), AlmostThere(service, copies, ME), {}, 0, { LocalDateTime.ofInstant(time, ZoneOffset.UTC) }, next = {}, whatsNew = NewsHere(waiting, covers = true, { went += it }) { opened += "all the news" },
                ) { opened += it }
            }
        }
        until { home.known.value }
        appears(ready)
    }
}

/** What sets the year's goal, for the card on Home that asks for one. */
internal fun yearGoals(service: FakeBackend, books: ShelfModel, copies: SavedCopies, notes: Notes) = Goals(service, books, MyShelves(service, books.books, { books.refresh() }, copies, ME, notes), notes)

package live.bookworms.app.home

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.unit.dp
import java.time.LocalDateTime
import live.bookworms.app.clubs.OnClubs
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.library.BookActions
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.stats.someStats

/** Home with your clubs, in the book one of them reads. */
abstract class OnHome : OnClubs() {
    protected lateinit var home: HomeCards

    init {
        service.stats = someStats
        service.readers = emptyList()
    }

    protected fun show(ready: String = "Your clubs") {
        val actions = BookActions(service, yourBooks, notes) { "2026-12-31" }
        val start = GettingStarted(service, store, yourClubs, copies, ME, notes)
        home = HomeCards(service, copies, ME, notes)
        later { home.load() }
        onClubs {
            CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) {
                HomeScreen(
                    yourBooks, Me("Sam Reed", "sam"), home, actions, service::chapters, start, {}, {}, {}, {}, HomeFriends(activity, doors, {}) { time }, clubs, CardClubs(service, ME), AlmostThere(service, copies, ME), {}, 0, { LocalDateTime.of(2026, 12, 31, 12, 0) }, next = {},
                ) { opened += it }
            }
        }
        until { home.known.value }
        appears(ready)
    }
}

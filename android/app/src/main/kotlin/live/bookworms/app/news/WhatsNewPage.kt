package live.bookworms.app.news

import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.GoalsKey
import live.bookworms.app.shell.ImportKey
import live.bookworms.app.shell.LeagueKey
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.SettingsKey
import live.bookworms.app.shell.StatsKey
import live.bookworms.app.shell.SubPage
import live.bookworms.app.shell.Tab

/** Everything that came out, the newest day first (WhatsNewListView on the iPhone). */
@Composable
internal fun WhatsNewPage(model: NewsModel, door: (to: String) -> (() -> Unit)?, back: () -> Unit) = SubPage(back, "What's new") {
    val list by model.list.collectAsStateWithLifecycle()
    LaunchedEffect(model) { model.load() }
    when (val now = list) {
        NewsList.Loading -> WhenSlow { Waiting("Loading what's new") }
        NewsList.Failed -> EmptyNote("Couldn't load what's new. Check your connection and try again.") { PillButton("Try again", model::load, Modifier.widthIn(min = 160.dp)) }
        is NewsList.Days -> {
            if (now.days.isEmpty()) EmptyNote("Nothing new yet.")
            for (day in now.days) TitledCard(day.label) { NewsItems(day.items, door) }
        }
    }
}

/** Where a button in What's new leads (WHATS_NEW_TARGETS on the website), [making] to Make it yours. Null for what Android doesn't have yet, or doesn't know. */
internal fun Places.newsDoor(to: String, making: () -> Unit): (() -> Unit)? = when (to) {
    "make-it-yours" -> making
    "home" -> ({ select(Tab.Home) })
    "library" -> ::tagged
    "discover" -> ::discover
    "import" -> ({ open(ImportKey) })
    "find-book" -> ({ find() })
    "search" -> ({ select(Tab.Search) })
    "friends" -> ::friends
    "clubs" -> ::clubs
    "messages" -> ::messages
    "stats" -> ({ open(StatsKey) })
    "goals" -> ({ open(GoalsKey) })
    "league" -> ({ open(LeagueKey()) })
    "settings" -> ({ open(SettingsKey) })
    else -> null
}

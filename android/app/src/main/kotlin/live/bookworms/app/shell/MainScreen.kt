package live.bookworms.app.shell

import androidx.compose.animation.ContentTransform
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.union
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.runtime.NavKey
import androidx.navigation3.runtime.rememberDecoratedNavEntries
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigation3.ui.NavDisplay
import live.bookworms.app.data.Backend
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.page
import live.bookworms.app.library.LibraryScreen
import live.bookworms.app.library.ShelfModel

/** From this wide the tabs stand at the side: an open foldable, a tablet, a phone on its side. */
private val Wide = 600.dp

/** The app once you're in: the open tab's pages, and the tabs floating over them. */
@Composable
fun MainScreen(backend: Backend, copies: SavedCopies, account: Account, places: Places, signOut: () -> Unit) {
    val wide = LocalWindowInfo.current.containerDpSize.width >= Wide
    val bars = WindowInsets.systemBars.union(WindowInsets.displayCutout).asPaddingValues()
    val direction = LocalLayoutDirection.current
    val start = bars.calculateStartPadding(direction)
    val end = bars.calculateEndPadding(direction)
    val room = PaddingValues(
        start = start + if (wide) 14.dp + RailWidth + 20.dp else 20.dp,
        top = bars.calculateTopPadding(),
        end = end + if (wide) 28.dp else 20.dp,
        bottom = bars.calculateBottomPadding() + if (wide) 0.dp else BarHeight + 6.dp,
    )
    Box(Modifier.page()) {
        CompositionLocalProvider(LocalPageRoom provides room) {
            Pages(places) { tab ->
                when (tab) {
                    Tab.Home -> ComingPage("Home", "What you're reading, your streak and your friends' news will be here.")
                    Tab.Library -> LibraryScreen(viewModel(account) { ShelfModel(backend, copies, account.userId) }, places.toTop)
                    Tab.Social -> ComingPage("Social", "Your friends, clubs and messages will be here.")
                    Tab.Search -> ComingPage("Search", "Finding books, people and clubs will be here.")
                    Tab.You -> YouPage(viewModel(account) { YouModel(backend, copies, account.userId) }, account.email, signOut)
                }
            }
        }
        if (wide) {
            TabRail(places.tab, places::select, Modifier.align(Alignment.CenterStart).fillMaxHeight().padding(bars).padding(start = 14.dp, top = 4.dp, bottom = 4.dp))
        } else {
            TabBar(places.tab, places::select, Modifier.align(Alignment.BottomCenter).padding(start = start + 16.dp, end = end + 16.dp, bottom = bars.calculateBottomPadding() + 6.dp))
        }
    }
}

/**
 * The open tab's pages lie on Home's, because that's where Back leads. So a swipe back shows Home
 * under the page before it's let go.
 */
@Composable
private fun Pages(places: Places, first: @Composable (Tab) -> Unit) {
    val opened = Tab.entries.associateWith { tab ->
        rememberDecoratedNavEntries(places.stack(tab), listOf(rememberSaveableStateHolderNavEntryDecorator())) { key ->
            when (key) {
                is FirstPage -> NavEntry(key, metadata = betweenTabs) { first(key.tab) }
                else -> error("No page for $key")
            }
        }
    }
    val home = opened.getValue(Tab.Home)
    NavDisplay<NavKey>(if (places.tab == Tab.Home) home else home.take(1) + opened.getValue(places.tab), onBack = { places.back() })
}

/** From tab to tab one page fades into the other. Nothing slides, because neither lies behind the other. */
private val betweenTabs: Map<String, Any> = run {
    val fade = ContentTransform(fadeIn(tween(150)), fadeOut(tween(150)))
    NavDisplay.transitionSpec { fade } + NavDisplay.popTransitionSpec { fade }
}

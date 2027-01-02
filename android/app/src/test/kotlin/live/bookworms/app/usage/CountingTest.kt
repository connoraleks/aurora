package live.bookworms.app.usage

import androidx.activity.ComponentActivity
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.lifecycle.Lifecycle
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.Notice
import live.bookworms.app.design.Problem
import live.bookworms.app.shell.AcknowledgementsKey
import live.bookworms.app.shell.AudibleKey
import live.bookworms.app.shell.AuthorKey
import live.bookworms.app.shell.AwardKey
import live.bookworms.app.shell.AwardsKey
import live.bookworms.app.shell.BookKey
import live.bookworms.app.shell.BookSeriesKey
import live.bookworms.app.shell.ChaptersKey
import live.bookworms.app.shell.ClubGoalKey
import live.bookworms.app.shell.ClubGoalsKey
import live.bookworms.app.shell.BorrowKey
import live.bookworms.app.shell.LeagueKey
import live.bookworms.app.shell.LendingKey
import live.bookworms.app.shell.CreditsKey
import live.bookworms.app.shell.CustomizeKey
import live.bookworms.app.shell.DiscoverKey
import live.bookworms.app.shell.FirstPage
import live.bookworms.app.shell.GenresKey
import live.bookworms.app.shell.GoalsKey
import live.bookworms.app.shell.HistoryKey
import live.bookworms.app.shell.ImportKey
import live.bookworms.app.shell.MoreLikeKey
import live.bookworms.app.shell.NewsKey
import live.bookworms.app.shell.NoticeKey
import live.bookworms.app.shell.NumbersBooksKey
import live.bookworms.app.shell.NumbersKey
import live.bookworms.app.shell.PeopleKey
import live.bookworms.app.shell.PersonKey
import live.bookworms.app.shell.PickVoteKey
import live.bookworms.app.shell.ReviewKey
import live.bookworms.app.shell.SeriesKey
import live.bookworms.app.shell.SeriesStackKey
import live.bookworms.app.shell.SettingsKey
import live.bookworms.app.shell.StackKey
import live.bookworms.app.shell.StatsKey
import live.bookworms.app.shell.Tab
import live.bookworms.app.shell.TheirStackKey
import live.bookworms.app.shell.ShelfKey
import live.bookworms.app.shell.screenOf
import live.bookworms.app.social.SocialPart
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.NumbersChart
import live.bookworms.rules.Screen
import live.bookworms.rules.SearchKind
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class CountingTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()
    private val counted = Counted(Screen.Other)

    @Test fun `each page goes by the iPhone's name for it, and one it doesn't count by none`() {
        assertEquals(
            listOf(Screen.Home, Screen.Library, Screen.Friends, Screen.Profile, Screen.Search),
            Tab.entries.map { screenOf(FirstPage(it), discovering = false) },
        )
        assertEquals("your messages don't count until they're there", listOf(Screen.Clubs, null), listOf(SocialPart.Clubs, SocialPart.Messages).map { screenOf(FirstPage(Tab.Social), social = it) })
        assertEquals("Discover is the Library's other half", Screen.Discover, screenOf(FirstPage(Tab.Library), discovering = true))
        assertEquals("and only the Library's", Screen.Home, screenOf(FirstPage(Tab.Home), discovering = true))
        for ((key, screen) in listOf(
            BookKey("b") to Screen.Book, AuthorKey("Jane Austen") to Screen.Author, DiscoverKey("fantasy") to Screen.Discover, MoreLikeKey("Emma", emptyList()) to Screen.Discover,
            BookSeriesKey("Dune") to Screen.Series, SeriesKey(ComicSeries("33", "Saga (2012)", kind = "issue")) to Screen.Series, AwardsKey to Screen.Awards, AwardKey("hugo", "Hugo Award") to Screen.Awards,
            ImportKey to Screen.Import, StatsKey to Screen.Stats, HistoryKey() to Screen.ReadingHistory, GoalsKey to Screen.Goals, NumbersKey() to Screen.BooksInNumbers,
            NumbersBooksKey("all", NumbersChart.entries.first()) to Screen.BooksInNumbers, SettingsKey to Screen.Settings, CustomizeKey to Screen.CustomizePage, ReviewKey("r") to Screen.Review, ShelfKey("s") to Screen.Shelf, ShelfKey("s", atReplies = true) to Screen.Shelf, NewsKey to Screen.WhatsNew, AcknowledgementsKey to Screen.Acknowledgements, PickVoteKey to Screen.HelpMePick,
            PeopleKey() to Screen.People, PersonKey("ana_reads") to Screen.Profile, TheirStackKey("ana_reads") to null,
            ClubGoalKey("tide") to Screen.ClubGoal, ClubGoalKey("tide", 2027) to Screen.ClubGoal, ClubGoalsKey to Screen.ClubGoal, LeagueKey() to Screen.League, LeagueKey(lastWeek = true) to Screen.League, LendingKey to Screen.LendingShelf, BorrowKey("c") to Screen.LendingShelf,
            ChaptersKey("b") to null, StackKey("s") to null, SeriesStackKey("Dune") to null, GenresKey to null, CreditsKey to null, NoticeKey("Kotlin") to null, AudibleKey to null,
        )) assertEquals("$key", screen, screenOf(key, discovering = true))
    }

    @Test fun `a page counts when it comes on, and again when you're back in the app`() {
        var on by mutableStateOf<Screen?>(Screen.Home)
        page.setContent { CompositionLocalProvider(LocalCounts provides counted) { CountScreen(on) } }
        page.waitForIdle()
        assertEquals(listOf(Screen.Home), counted.screens)
        on = Screen.Book
        page.waitForIdle()
        on = null
        page.waitForIdle()
        assertEquals("one without a name keeps the name before", Screen.Book, counted.screen)
        on = Screen.Stats
        page.waitForIdle()
        page.activityRule.scenario.moveToState(Lifecycle.State.STARTED).moveToState(Lifecycle.State.RESUMED)
        page.waitForIdle()
        assertEquals(listOf(Screen.Home, Screen.Book, Screen.Stats, Screen.Stats), counted.screens)
    }

    @Test fun `a sheet has the name while it's open, and gives it back`() {
        var open by mutableStateOf(true)
        page.setContent {
            CompositionLocalProvider(LocalCounts provides counted) {
                CountScreen(Screen.Settings)
                if (open) CountSheet(Screen.SendFeedback)
            }
        }
        page.waitForIdle()
        assertEquals(Screen.SendFeedback, counted.screen)
        page.activityRule.scenario.moveToState(Lifecycle.State.STARTED).moveToState(Lifecycle.State.RESUMED)
        page.waitForIdle()
        assertEquals("also back in the app", Screen.SendFeedback, counted.screen)
        open = false
        page.waitForIdle()
        assertEquals(Screen.Settings, counted.screen)
    }

    @Test fun `a sheet with the name of its page is still that page`() {
        var open by mutableStateOf(false)
        page.setContent {
            CompositionLocalProvider(LocalCounts provides counted) {
                CountScreen(Screen.CustomizePage)
                if (open) CountSheet(Screen.CustomizePage)
            }
        }
        page.waitForIdle()
        open = true
        page.waitForIdle()
        open = false
        page.waitForIdle()
        assertEquals(listOf(Screen.CustomizePage), counted.screens)
    }

    @Test fun `a search that stays empty for two seconds counts, once a visit`() {
        var empty by mutableStateOf(true)
        page.mainClock.autoAdvance = false
        page.setContent { CompositionLocalProvider(LocalCounts provides counted) { CountEmpty(SearchKind.Comic, empty) } }
        fun turn(to: Boolean, ms: Long) {
            page.runOnIdle { empty = to }
            page.waitForIdle()
            page.mainClock.advanceTimeByFrame()
            page.mainClock.advanceTimeBy(ms)
        }
        turn(true, 1_500)
        turn(false, 1_000)
        turn(true, 1_500)
        assertEquals("half-typed words don't", emptyList<String>(), counted.signals)
        page.mainClock.advanceTimeBy(700)
        assertEquals(listOf("Search.noResults · comic"), counted.signals)
        turn(false, 100)
        turn(true, 5_000)
        assertEquals(1, counted.signals.size)
    }

    @Test fun `turning the phone doesn't count an empty search again`() {
        val turned = StateRestorationTester(page)
        page.mainClock.autoAdvance = false
        turned.setContent { CompositionLocalProvider(LocalCounts provides counted) { CountEmpty(SearchKind.Book, true) } }
        page.waitForIdle()
        page.mainClock.advanceTimeBy(2_500)
        assertEquals(1, counted.signals.size)
        page.mainClock.autoAdvance = true
        turned.emulateSavedInstanceStateRestore()
        page.waitForIdle()
        page.mainClock.advanceTimeBy(2_500)
        assertEquals(1, counted.signals.size)
    }

    @Test fun `a problem that's shown counts with its page, and without its words`() {
        counted.screen = Screen.Book
        page.setContent { CompositionLocalProvider(LocalCounts provides counted) { BookWormsTheme { Problem("Couldn't add Emma. Try again.") {} } } }
        page.waitForIdle()
        assertEquals(listOf("Error.shown · Book"), counted.signals)
    }

    @Test fun `what's only good to know is no problem`() {
        page.setContent { CompositionLocalProvider(LocalCounts provides counted) { BookWormsTheme { Notice("Where suggestions come from. Your books.") {} } } }
        page.waitForIdle()
        assertEquals(emptyList<String>(), counted.signals)
    }
}

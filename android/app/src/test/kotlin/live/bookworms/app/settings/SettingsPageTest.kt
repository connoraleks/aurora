package live.bookworms.app.settings

import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.width
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.AccountSettings
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.shell.SettingsKey
import live.bookworms.app.shell.Tab
import live.bookworms.rules.Screen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

class SettingsPageTest : OnSettings() {
    private val offline = BackendError(null, "offline", "")

    @Test fun `every tab leads here, and Back leads there again`() {
        show()
        for (tab in Tab.entries) {
            if (places.tab != tab) page.runOnIdle { places.select(tab) }
            until { page.onAllNodes(hasContentDescription("Settings")).fetchSemanticsNodes().size == 1 }
            called("Settings").performClick()
            appears("Who can see my reading")
            assertEquals(tab, places.tab)
            called("Back").performClick()
            goes("Who can see my reading")
        }
    }

    @Test fun `each question says its answer, and what that means`() {
        service.settings = AccountSettings(shelfVisibility = "friends", friendRequestsFrom = "clubmates", messagesFrom = "nobody", defaultFormat = "audiobook", progressUnit = "percent", iconSize = "large", showReadingNow = false)
        open()
        for ((question, answer) in listOf(
            "Icon size" to "Large", "I usually read" to "Audiobook", "Log progress in" to "Percent",
            "Who can see my reading" to "Friends only", "Friend requests and club invites from" to "People in my clubs", "Who can message me" to "No one",
        )) button(question).performScrollTo().assertTextContains(answer)
        page.onNode(hasText("Only friends see your library. Clubmates won't see your progress.")).performScrollTo().assertIsDisplayed()
        button("Show when I'm reading").performScrollTo().assertIsOff()
        button("Picked for you each week").performScrollTo().assertIsOn()
        button("Filter strong language").performScrollTo().assertIsOn()
        button("Spoiler shield on new books").performScrollTo().assertIsOn()
        page.onAllNodes(hasText("Couldn't", substring = true)).assertCountEquals(0)
    }

    private val league get() = button("Join the weekly friend league")

    @Test fun `the league is joined and left here too, once it's known whether you're in it`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("league")) answer.await() }
        open()
        page.waitForIdle()
        league.assertDoesNotExist()
        answer.complete(Unit)
        appears("Join the weekly friend league")
        league.performScrollTo().assertIsOff()
        page.onNode(hasText("In the league, friends who have joined see your pages, days read and finishes for the week, and you see theirs. If your reading is set to Only me, they won't see you.")).assertExists()
        assertTrue(button("Show when I'm reading").getUnclippedBoundsInRoot().top < league.getUnclippedBoundsInRoot().top && league.getUnclippedBoundsInRoot().top < button("Picked for you each week").getUnclippedBoundsInRoot().top)
        tap("Join the weekly friend league")
        until { service.leagueJoined }
        league.assertIsOn()
        tap("Join the weekly friend league")
        until { !service.leagueJoined }
        league.assertIsOff()
        assertEquals(listOf("joinLeague true", "joinLeague false"), service.asked.filter { it.startsWith("join") })
    }

    @Test fun `it shows what you chose at once, and goes back when that can't be saved`() {
        open()
        appears("Join the weekly friend league")
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("joinLeague")) {
                answer.await()
                throw BackendError(null, "offline", "")
            }
        }
        tap("Join the weekly friend league")
        page.waitForIdle()
        league.assertIsOn()
        tap("Join the weekly friend league")
        league.assertIsOn()
        answer.complete(Unit)
        appears(BookActions.OFFLINE)
        league.assertIsOff()
        assertEquals(1, service.asked.count { it.startsWith("joinLeague") })
    }

    @Test fun `who leaves before it couldn't be saved is told by a note`() {
        open()
        appears("Join the weekly friend league")
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("joinLeague")) {
                answer.await()
                throw BackendError(500, "XX000", "no")
            }
        }
        tap("Join the weekly friend league")
        called("Back").performClick()
        goes("Join the weekly friend league")
        answer.complete(Unit)
        appears(BookActions.DIDNT_SAVE)
    }

    @Test fun `Theme and colors opens over Settings, and its row says what's on`() {
        open()
        button("Theme and colors").performScrollTo().assertTextContains("Night")
        tap("Theme and colors")
        appears("Ready-made themes")
        page.onNode(hasText("Paper") and hasClickAction()).performScrollTo().performClick()
        page.onNode(hasText("Old library") and hasClickAction()).performScrollTo().performClick()
        button("Save").performClick()
        goes("Ready-made themes")
        button("Theme and colors").assertTextContains("Paper, Old library")
        assertEquals(2, sent.size)
    }

    @Test fun `a pick from the list is saved, and the line under it follows`() {
        open()
        tap("Who can see my reading")
        pick("Only me")
        button("Who can see my reading").assertTextContains("Only me")
        appears("Your library and progress stay private, even from your clubs.")
        until { sent == listOf("saveSetting shelf_visibility only_me") }
    }

    @Test fun `a switch is saved with a tap`() {
        open()
        tap("Filter strong language")
        button("Filter strong language").assertIsOff()
        tap("I usually read")
        pick("Ebook")
        tap("I usually read")
        pick("A mix")
        until { sent.size == 3 }
        assertEquals(listOf("saveProfile filter=false", "saveSetting default_format ebook", "saveSetting default_format null"), sent)
    }

    private val opens = "Let anyone open my page"

    @Test fun `your page opens to anyone with a switch, but not while your reading is yours alone`() {
        service.settings = AccountSettings()
        open()
        button(opens).assertIsOff().assertTextContains("They never see private books, reviews, quotes, dates or friends.", substring = true)
        tap(opens)
        button(opens).assertIsOn()
        until { sent == listOf("saveSetting public_page true") }
        tap("Who can see my reading")
        pick("Only me")
        button(opens).assertIsOff().assertIsNotEnabled().assertTextContains("Your reading is set to Only me, so your page stays closed to everyone else.")
        tap("Who can see my reading")
        pick("Friends only")
        // What you chose before stands again, and nothing else was sent for it.
        button(opens).assertIsOn()
        until { sent.size == 3 }
        assertEquals(listOf("saveSetting shelf_visibility only_me", "saveSetting shelf_visibility friends"), sent.drop(1))
    }

    @Test fun `when that can't be saved it's off again, and says so under it`() {
        service.settings = AccountSettings()
        service.before = { if (it.startsWith("save")) throw offline }
        open()
        tap(opens)
        appears("Couldn't save who can open your page. You're offline. Check your connection and try again.")
        button(opens).assertIsOff()
    }

    @Test fun `what couldn't be saved goes back, and says so there`() {
        service.before = { if (it.startsWith("save")) throw offline }
        open()
        tap("Who can message me")
        pick("No one")
        appears("Couldn't save who can message you. You're offline. Check your connection and try again.")
        button("Who can message me").assertTextContains("Friends")
        page.runOnIdle { places.back() }
        goes("Who can message me")
        page.runOnIdle { places.open(SettingsKey) }
        appears("Who can message me")
        page.onAllNodes(hasText("Couldn't save", substring = true)).assertCountEquals(0)
    }

    @Test fun `without a connection it makes nothing up, and tries again`() {
        service.before = { throw offline }
        places.open(SettingsKey)
        show()
        appears("You're not connected. Connect to see your settings.")
        page.onAllNodes(hasText("Who can see my reading")).assertCountEquals(0)
        service.before = {}
        tap("Try again")
        appears("Who can see my reading")
        page.onAllNodes(hasText("not connected", substring = true)).assertCountEquals(0)
    }

    @Test fun `from last time they may be old, and it says that`() {
        val model = SettingsModel(service, copies, ME, Notes()).apply { load() }
        until { model.now.value != null }
        service.before = { throw BackendError(500, "down", "") }
        open()
        appears("These may be out of date. Couldn't load your settings.")
    }

    @Test fun `large icons make the round buttons bigger at once`() {
        open()
        val was = called("Back").getUnclippedBoundsInRoot().width
        tap("Icon size")
        pick("Large")
        until { called("Back").getUnclippedBoundsInRoot().width > was }
        assertEquals(54.dp, called("Back").getUnclippedBoundsInRoot().width)
        assertTrue(was < 54.dp)
    }

    @Test fun `what plays when you finish a book is picked here, and plays once`() {
        service.moment = "confetti"
        open()
        button("Celebrate with").performScrollTo().assertTextContains("Confetti")
        tap("Celebrate with")
        pick("Nothing")
        appears("The book moves to Read, and that's all.")
        until { service.moment == "none" }
        page.onAllNodes(hasText("See it again")).assertCountEquals(0)
        page.onAllNodes(hasText("Buzz as it lands")).assertCountEquals(0)
        page.onNode(hasText("Saved to your account, so the website matches.")).performScrollTo().assertIsDisplayed()
        service.before = { if (it.startsWith("save")) throw offline }
        tap("Celebrate with")
        pick("A quiet stamp")
        appears("Couldn't save that. Check your connection and pick it again.")
        button("Celebrate with").assertTextContains("Nothing")
    }

    @Test fun `what plays isn't guessed, and is asked again with the rest`() {
        service.moment = "confetti"
        service.before = { if (it == "finishMoment") throw offline }
        open()
        page.onAllNodes(hasText("Celebrate with")).assertCountEquals(0)
        page.runOnIdle { places.back() }
        goes("Who can see my reading")
        service.before = {}
        page.runOnIdle { places.open(SettingsKey) }
        appears("Celebrate with")
        button("Celebrate with").performScrollTo().assertTextContains("Confetti")
    }

    @Test fun `its cards come in the iPhone's order`() {
        open()
        appears("Celebrate with")
        val cards = listOf("Profile", "Appearance", "Finishing a book", "Reading", "Privacy", "Account", "Help improve Book Worms", "About")
        assertEquals(cards, cards.sortedBy { heading(it).getUnclippedBoundsInRoot().top.value })
    }

    @Test fun `bringing books in is one tap away`() {
        open()
        tap("Import from Goodreads and more")
        appears("Import books")
    }

    @Test @Config(qualifiers = "w320dp-h568dp-xhdpi")
    fun `everything to tap is big enough, also with the largest text`() {
        RuntimeEnvironment.setFontScale(2f)
        open()
        page.everyTargetIsBigEnough()
    }

    // Usage stats and crash reports

    private val stats = "Share anonymous usage stats and crash reports"

    @Test fun `one switch stops stats and crash reports, at once`() {
        open()
        button(stats).performScrollTo().assertIsOn()
        page.onNode(hasText("Never your name, books, clubs or anything you type. This switch covers the website and the app.", substring = true)).performScrollTo().assertIsDisplayed()
        obeyed.clear()
        tap(stats)
        button(stats).assertIsOff()
        until { sent == listOf("saveSetting share_usage_stats false") }
        assertEquals(listOf(false), obeyed)
    }

    @Test fun `when that can't be saved it says so there, and they go on`() {
        open()
        obeyed.clear()
        service.before = { if (it.startsWith("save")) throw offline }
        tap(stats)
        appears("Couldn't save your choice about usage stats.")
        button(stats).assertIsOn()
        assertEquals(listOf(false, true), obeyed)
    }

    @Test fun `without your settings there's no switch to show`() {
        service.before = { if (it == "settings") throw offline }
        places.open(SettingsKey)
        show()
        appears("You're not connected. Connect to see your settings.")
        page.onNode(hasText("Help improve Book Worms")).performScrollTo().assertIsDisplayed()
        page.onAllNodes(hasText(stats)).assertCountEquals(0)
    }

    @Test fun `each page that comes on counts, and the theme sheet by its own name`() {
        open()
        assertEquals(listOf(Screen.Home, Screen.Settings).filter { it in counted.screens }, counted.screens.distinct())
        assertEquals(Screen.Settings, counted.screen)
        tap("Theme and colors")
        appears("Ready-made themes")
        assertEquals(Screen.CustomizePage, counted.screen)
        called("Cancel").performClick()
        goes("Ready-made themes")
        assertEquals(Screen.Settings, counted.screen)
        tap("What's new")
        until { counted.screen == Screen.WhatsNew }
    }
}

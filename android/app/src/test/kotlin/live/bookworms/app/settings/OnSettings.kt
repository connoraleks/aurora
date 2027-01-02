package live.bookworms.app.settings

import androidx.activity.ComponentActivity
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import java.time.LocalDateTime
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.PretendGallery
import live.bookworms.app.push.Alerts
import live.bookworms.app.push.LocalAlerts
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.SettingsKey
import live.bookworms.app.usage.Counted
import live.bookworms.app.usage.LocalCounts
import org.junit.Rule
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The app with Settings open. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
abstract class OnSettings {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    protected val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        me = Me("Sam Reed", "sam")
        profile = profile.copy(username = "sam", displayName = "Sam Reed")
    }
    protected val copies = copiesHere()
    protected val places = Places()
    protected val turn = StateRestorationTester(page)
    protected val gallery = PretendGallery()
    protected var signedOut = 0
    private val account = Account(ME, "sam@example.com")

    /** What was counted, and what the switch for that said. */
    protected val counted = Counted()
    protected val obeyed = mutableListOf<Boolean>()

    /** What Android and Google say about alerts here. Null in a copy of the app without push. */
    protected var alerts: Alerts? = null

    protected fun show() = turn.setContent {
        CompositionLocalProvider(LocalCounts provides counted, LocalAlerts provides alerts) { gallery.Here { BookWormsTheme { MainScreen(service, copies, account, places, { LocalDateTime.of(2026, 12, 30, 19, 0) }, obey = obeyed::add) { signedOut++ } } } }
    }

    protected fun open() {
        places.open(SettingsKey)
        show()
        appears("Who can see my reading")
    }

    protected fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    protected fun appears(words: String) = until { page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty() }
    protected fun goes(words: String) = until { page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isEmpty() }
    protected fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    protected fun button(name: String): SemanticsNodeInteraction = page.onNode(hasClickAction() and hasText(name))
    protected fun called(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    /** As TalkBack does it, because a row that was scrolled to can lie under the tabs. */
    protected fun tap(name: String) = button(name).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)

    /** From the menu that is open. */
    protected fun pick(name: String) = page.onNode(hasText(name) and hasClickAction() and hasAnyAncestor(isPopup())).performClick()

    /** In the question that is open. */
    protected fun dialog(name: String) = page.onNode(hasText(name) and hasClickAction() and hasAnyAncestor(isDialog()))
    protected val sent get() = service.asked.filter { it.startsWith("save") }
}

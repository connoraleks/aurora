package live.bookworms.app.shell

import android.content.Context
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ApplicationProvider
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.Look
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesIn
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.design.Shown
import live.bookworms.app.push.AlertTray
import live.bookworms.app.push.Alerts
import live.bookworms.app.push.PretendLine
import live.bookworms.app.push.PretendSays
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app shows, from the moment it starts to the moment somebody signs out. */
@RunWith(RobolectricTestRunner::class)
class PhaseTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend(Session.Loading)
    private val root by lazy { File(folder.root, "copies") }
    private val copies by lazy { copiesIn(root) }
    private val themes by lazy { AppThemeStore(service, copies) }
    private val picturesGoneIn = mutableListOf<Phase>()
    private val app: AppModel by lazy { main.kept(AppModel(service, themes, copies, forgetPictures = { picturesGoneIn += app.phase.value })) }

    private inline fun <reified P : Phase> comesTo(model: AppModel = app): P = runBlocking { withTimeout(5_000) { model.phase.first { it is P } as P } }
    private fun open(model: AppModel = app) = comesTo<Phase.SignedIn>(model).also { assertFalse(it.needsSetup) }
    private fun until(what: () -> Boolean) = runBlocking { withTimeout(5_000) { while (!what()) kotlinx.coroutines.delay(5) } }

    // Opening

    @Test fun `while the phone is read, nothing shows, and no sign-in`() {
        assertEquals(Phase.Loading, app.phase.value)
        service.session.value = Session.SignedOut()
        comesTo<Phase.SignedOut>()
    }

    @Test fun `it still waits while it asks if you're set up`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it == "isOnboarded") answer.await() }
        app
        service.signedInAs()
        until { "isOnboarded" in service.asked }
        assertEquals(Phase.Loading, app.phase.value)
        answer.complete(Unit)
        open()
    }

    @Test fun `signed in and set up opens the app`() {
        app
        service.signedInAs()
        assertEquals(ME to "sam@example.com", open().account.run { userId to email })
    }

    @Test fun `the usage stats hear who's in before a page shows, and when nobody is`() {
        val heard = mutableListOf<Pair<String?, Phase>>()
        lateinit var model: AppModel
        model = main.kept(AppModel(service, themes, copies, tell = { heard += it?.userId to if (heard.isEmpty()) Phase.Loading else model.phase.value }))
        service.signedInAs()
        open(model)
        service.session.value = Session.SignedOut()
        comesTo<Phase.SignedOut>(model)
        assertEquals(listOf(ME to Phase.Loading, null to Phase.Loading), heard)
    }

    @Test fun `your look from last time is there before the first screen`() {
        service.look = Look(theme = "paper")
        app
        service.signedInAs()
        open()
        until { themes.shown.value.look.theme == "paper" && root.walk().any { it.name == "look.json" } }

        val slow = FakeBackend(Session.SignedIn(ME, null, true)).apply { before = { if (it == "look") CompletableDeferred<Unit>().await() } }
        val again = AppThemeStore(slow, copies)
        open(main.kept(AppModel(slow, again, copies)))
        assertEquals("paper", again.shown.value.look.theme)
    }

    // Setting up

    @Test fun `not set up shows Welcome, and then the app`() {
        service.onboarded = false
        app
        service.signedInAs()
        val before = comesTo<Phase.SignedIn>()
        assertTrue(before.needsSetup)
        app.setUp()
        val after = app.phase.value as Phase.SignedIn
        assertFalse(after.needsSetup)
        assertSame(before.account, after.account)
    }

    @Test fun `once set up, it isn't asked again`() {
        app
        service.signedInAs()
        open()
        val next = FakeBackend(Session.SignedIn(ME, null, true)).apply { onboarded = false }
        until { root.walk().any { it.name == "onboarded.json" } }
        open(main.kept(AppModel(next, AppThemeStore(next, copies), copies)))
        assertFalse("isOnboarded" in next.asked)
    }

    @Test fun `when it can't be asked the app opens, and it asks again next time`() {
        service.before = { if (it == "isOnboarded") throw BackendError(null, "", "") }
        app
        service.signedInAs()
        open()
        val next = FakeBackend(Session.SignedIn(ME, null, true)).apply { onboarded = false }
        assertTrue(comesTo<Phase.SignedIn>(main.kept(AppModel(next, AppThemeStore(next, copies), copies))).needsSetup)
    }

    @Test fun `adding a password doesn't start it over`() {
        app
        service.signedInAs()
        val before = open()
        service.session.value = Session.SignedIn(ME, "sam@example.com", hasPassword = true)
        assertSame(before, app.phase.value)
        assertEquals(1, service.asked.count { it == "isOnboarded" })
    }

    // Leaving

    class Held : ViewModel() {
        var cleared = false
        override fun onCleared() { cleared = true }
    }

    private fun leaves(how: () -> Unit) {
        service.look = Look(theme = "paper")
        app
        service.signedInAs()
        val account = open().account
        until { themes.shown.value.look.theme == "paper" && root.walk().any { it.name == "look.json" } }
        val held = ViewModelProvider.create(account.viewModelStore, ViewModelProvider.NewInstanceFactory())[Held::class.java]
        app.places.select(Tab.Library)

        how()

        // At the very moment sign-in may be drawn, all of it is gone.
        comesTo<Phase.SignedOut>()
        assertEquals(Shown(), themes.shown.value)
        assertEquals(Tab.Home, app.places.tab)
        assertTrue(held.cleared)
        // Covers say what you read. They go too, while nothing is drawn that could load them again.
        assertEquals(listOf<Phase>(Phase.Loading), picturesGoneIn)
        assertEquals(listOf<File>(), root.walk().filter { it.isFile }.toList())
    }

    @Test fun `signing out clears what's saved, the look, the place and every screen's own`() = leaves { app.signOut() }

    @Test fun `signing out takes this phone off your list while the database still listens`() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val line = PretendLine()
        val alerts = Alerts(line, PretendSays(allows = true), context.getSharedPreferences("alerts", Context.MODE_PRIVATE), { service }, this, "0.1 (1)", AlertTray(context))
        val model = main.kept(AppModel(service, themes, copies, alerts = alerts))
        service.signedInAs()
        open(model)
        until { alerts.whose() == ME to line.number }
        model.signOut()
        comesTo<Phase.SignedOut>(model)
        until { "hangUp" in line.asked }
        assertEquals(listOf("registerPhone", "unregisterPhone", "signOut"), service.asked.map { it.substringBefore(' ') }.filter { "Phone" in it || it == "signOut" })
    }

    @Test fun `also without a connection`() = leaves {
        service.before = { if (it == "signOut") throw BackendError(null, "", "") }
        app.signOut()
    }

    @Test fun `also when the service ended it`() = leaves { service.session.value = Session.SignedOut(ended = true) }

    @Test fun `somebody else signing in gets nothing of the last one's`() {
        app
        service.signedInAs()
        val before = open().account
        app.places.select(Tab.You)
        service.signedInAs("22222222-2222-4222-8222-222222222222")
        until { (app.phase.value as? Phase.SignedIn)?.account?.userId?.startsWith("2222") == true }
        assertNotSame(before, (app.phase.value as Phase.SignedIn).account)
        assertEquals(Tab.Home, app.places.tab)
    }

    @Test fun `the tab comes back after the phone closed the app`() {
        val kept = SavedStateHandle()
        val first = main.kept(AppModel(service, themes, copies, kept))
        service.signedInAs()
        open(first)
        first.places.select(Tab.Social)
        val saved = SavedStateHandle.createHandle(kept.savedStateProvider().saveState(), null)
        val second = main.kept(AppModel(service, themes, copies, saved))
        open(second)
        assertEquals(Tab.Social, second.places.tab)
    }

    // A link into the app

    private val book = "https://bookworms.live/books/33333333-3333-4333-8333-333333333333"
    private val bookPage = BookKey("33333333-3333-4333-8333-333333333333")
    private fun AppModel.at() = places.tab to places.stack(places.tab).last()

    @Test fun `a link opens at once when you're in, and leaves the other tabs as they were`() {
        app
        service.signedInAs()
        open()
        app.places.select(Tab.Library)
        app.places.open(BookKey("mine"))
        assertTrue(app.follow(book))
        assertEquals(Tab.Home to bookPage, app.at())
        assertEquals(BookKey("mine"), app.places.stack(Tab.Library).last())
    }

    @Test fun `it waits while the app finds out who you are, and until you've signed in`() {
        app.follow(book)
        service.session.value = Session.SignedOut()
        comesTo<Phase.SignedOut>()
        assertEquals(Tab.Home to FirstPage(Tab.Home), app.at())
        service.signedInAs()
        open()
        until { app.at() == Tab.Home to bookPage }
    }

    @Test fun `and until you've set up`() {
        service.onboarded = false
        app
        service.signedInAs()
        comesTo<Phase.SignedIn>()
        app.follow(book)
        assertEquals(FirstPage(Tab.Home), app.at().second)
        app.setUp()
        assertEquals(bookPage, app.at().second)
    }

    @Test fun `the last of two is the one that opens`() {
        app.follow(book)
        app.follow("https://bookworms.live/people/ana_reads")
        service.signedInAs()
        open()
        until { app.at().second == PersonKey("ana_reads") }
        assertEquals(2, app.places.stack(Tab.Home).size)
    }

    @Test fun `it still waits after the phone closed the app, and is followed once`() {
        fun SavedStateHandle.saved() = SavedStateHandle.createHandle(savedStateProvider().saveState(), null)
        val kept = SavedStateHandle()
        main.kept(AppModel(service, themes, copies, kept)).follow(book)
        val again = kept.saved()
        val second = main.kept(AppModel(service, themes, copies, again))
        service.signedInAs()
        open(second)
        until { second.at().second == bookPage }
        second.places.back()
        val third = main.kept(AppModel(service, themes, copies, again.saved()))
        open(third)
        runBlocking { kotlinx.coroutines.delay(50) }
        assertEquals(FirstPage(Tab.Home), third.at().second)
    }

    @Test fun `an address the app has no page for isn't followed`() {
        service.signedInAs()
        open()
        for (address in listOf("https://bookworms.live/books/add", "https://bookworms.live/people/Ana%20Reyes", "https://bookworms.example/books/33333333-3333-4333-8333-333333333333", "aurora://auth-callback?code=abc")) assertFalse(address, app.follow(address))
        assertEquals(FirstPage(Tab.Home), app.at().second)
    }

    @Test fun `nobody signed in leaves no copies behind either`() {
        runBlocking { copies.write(ME, "library", Int.serializer(), 1) }
        app
        service.session.value = Session.SignedOut()
        comesTo<Phase.SignedOut>()
        assertNull(runBlocking { copies.read(ME, "library", Int.serializer()) })
    }
}

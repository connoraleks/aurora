package live.bookworms.app.usage

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import live.bookworms.app.data.ME
import live.bookworms.rules.Screen
import live.bookworms.rules.Signal
import live.bookworms.rules.Usage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

private const val SOMEBODY_ELSE = "00000000-0000-4000-8000-0000000000ff"

/** When something is counted and sent, and when it isn't. */
@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
class UsageStatsTest {
    private val post = PretendPost()
    private val store = ApplicationProvider.getApplicationContext<Context>().getSharedPreferences("usage", Context.MODE_PRIVATE)

    /** What the account says, or null when it can't be asked. */
    private var account: suspend () -> Boolean? = { true }
    private var asked = 0
    private var now = Instant.parse("2026-12-31T12:00:00Z")
    private val switched = mutableListOf<Boolean?>()
    private val screens = mutableListOf<Pair<Screen, String>>()
    private val followers = object : Follows {
        override fun switched(on: Boolean?) = Unit.also { switched += on }
        override fun on(screen: Screen, layout: String) = Unit.also { screens += screen to layout }
    }

    private fun open() = UsageStats(
        store, post, TestScope(UnconfinedTestDispatcher()), Usage.Facts("1.2", "7", "Google Pixel 9", "16"), { Usage.Now("phone", "night", "L") }, test = true,
        ask = { asked++; account() }, follows = followers, now = { now }, zone = { ZoneOffset.UTC },
    )

    private val stats by lazy { open() }

    /** What was sent, request by request: each signal's type and page. */
    private fun sent() = post.bodies.map { body ->
        Json.parseToJsonElement(body).jsonArray.map { one ->
            one.jsonObject.run { getValue("type").jsonPrimitive.content + (getValue("payload").jsonObject["Screen.name"]?.let { " ${it.jsonPrimitive.content}" } ?: "") }
        }
    }

    @Test fun `somebody who's in is counted, by a hash`() {
        stats.entered(ME, now)
        stats.on(Screen.Home)
        assertEquals(listOf(listOf("Screen.viewed Home")), sent())
        assertEquals(Usage.URL, post.sent.single().first)
        assertTrue(Usage.hash(ME) in post.bodies.single())
        assertFalse(ME in post.bodies.single())
        assertTrue("first day" in post.bodies.single())
    }

    @Test fun `nobody is counted signed out`() {
        stats.on(Screen.SignIn)
        stats.count(Signal.errorShown(Screen.SignIn))
        assertEquals(emptyList<Any>(), sent())
        stats.entered(ME, null)
        assertEquals("nor afterwards", emptyList<Any>(), sent())
        assertEquals(Screen.SignIn, stats.screen)
    }

    @Test fun `nothing goes out before the account says whether it may`() {
        val answer = CompletableDeferred<Boolean?>()
        account = { answer.await() }
        stats.entered(ME, null)
        stats.on(Screen.Home)
        stats.count(Signal.FeedbackSent)
        assertEquals(emptyList<Any>(), sent())
        answer.complete(true)
        assertEquals("all in one request", listOf(listOf("Screen.viewed Home", "Feedback.sent")), sent())
    }

    @Test fun `switched off on the website, nothing goes out at all`() {
        val answer = CompletableDeferred<Boolean?>()
        account = { answer.await() }
        stats.entered(ME, null)
        stats.on(Screen.Home)
        answer.complete(false)
        stats.on(Screen.Library)
        stats.count(Signal.FeedbackSent)
        stats.switched(true)
        assertEquals("nor once it's on again", emptyList<Any>(), sent())
        assertEquals(listOf(null, false, true), switched)
    }

    @Test fun `the switch is obeyed at once, whatever the account was going to say`() {
        val answer = CompletableDeferred<Boolean?>()
        account = { answer.await() }
        stats.entered(ME, null)
        stats.on(Screen.Home)
        stats.switched(false)
        answer.complete(true)
        stats.count(Signal.FeedbackSent)
        assertEquals(emptyList<Any>(), sent())
    }

    @Test fun `back in the app, nothing goes out before the account was heard again`() {
        stats.entered(ME, null)
        stats.on(Screen.Home)
        // It was switched off on the website meanwhile.
        stats.reopened()
        stats.on(Screen.Library)
        stats.count(Signal.FeedbackSent)
        assertEquals(1, sent().size)
        assertEquals("Settings is read as the app comes back, so it isn't asked for twice", 1, asked)
        stats.switched(false)
        stats.switched(true)
        assertEquals(1, sent().size)
        assertEquals(listOf(null, true, null, false, true), switched)
    }

    @Test fun `back in the app with the switch still on, what waited goes`() {
        stats.entered(ME, null)
        stats.reopened()
        stats.on(Screen.Home)
        assertEquals(emptyList<Any>(), sent())
        stats.switched(true)
        assertEquals(listOf(listOf("Screen.viewed Home")), sent())
    }

    @Test fun `back in the app and nothing heard, it asks by itself after a while`() {
        stats.entered(ME, null)
        stats.reopened()
        stats.on(Screen.Home)
        now += java.time.Duration.ofMinutes(1)
        stats.on(Screen.Library)
        assertEquals(2, asked)
        assertEquals(listOf(listOf("Screen.viewed Home", "Screen.viewed Library")), sent())
    }

    @Test fun `back in the app with it off, it stays off`() {
        account = { false }
        stats.entered(ME, null)
        stats.reopened()
        stats.on(Screen.Home)
        stats.switched(true)
        assertEquals(emptyList<Any>(), sent())
    }

    @Test fun `back in the app with nobody in, nothing changes`() {
        stats.reopened()
        assertEquals(emptyList<Any>(), switched)
    }

    @Test fun `the phone keeps no more of the hash than it needs`() {
        stats.entered(ME, null)
        stats.on(Screen.Home)
        assertFalse(store.all.values.any { Usage.hash(ME) in it.toString() })
    }

    @Test fun `when the account can't be asked it asks again, but not each time`() {
        account = { null }
        stats.entered(ME, null)
        stats.on(Screen.Home)
        stats.on(Screen.Library)
        assertEquals(1, asked)
        assertEquals(emptyList<Any>(), sent())
        now += java.time.Duration.ofMinutes(1)
        account = { true }
        stats.on(Screen.Goals)
        assertEquals(listOf(listOf("Screen.viewed Home", "Screen.viewed Library", "Screen.viewed Goals")), sent())
    }

    @Test fun `without a connection the last twenty wait`() {
        stats.entered(ME, null)
        post.offline = true
        stats.count(Signal.FeedbackSent)
        repeat(20) { stats.count(Signal.errorShown(Screen.Home)) }
        assertEquals(emptyList<Any>(), sent())
        post.offline = false
        stats.count(Signal.Onboarded)
        assertEquals(listOf(List(19) { "Error.shown Home" } + "Onboarding.finished"), sent())
        stats.count(Signal.FeedbackSent)
        assertEquals("and go once", listOf("Feedback.sent"), sent().last())
    }

    @Test fun `what's counted while something is on its way goes next`() {
        stats.entered(ME, null)
        val answer = CompletableDeferred<Unit>()
        post.wait = answer
        stats.count(Signal.FeedbackSent)
        stats.count(Signal.FeedbackSent)
        stats.count(Signal.Onboarded)
        answer.complete(Unit)
        assertEquals(listOf(listOf("Feedback.sent"), listOf("Feedback.sent", "Onboarding.finished")), sent())
    }

    @Test fun `what waited for one person is never sent as the next one`() {
        account = { null }
        stats.entered(ME, null)
        stats.on(Screen.Home)
        account = { true }
        stats.entered(SOMEBODY_ELSE, null)
        assertEquals(emptyList<Any>(), sent())
        stats.on(Screen.Home)
        assertTrue(Usage.hash(SOMEBODY_ELSE) in post.bodies.single())
    }

    @Test fun `what waited goes when they sign out`() {
        account = { null }
        stats.entered(ME, null)
        stats.on(Screen.Home)
        stats.left()
        stats.switched(true)
        stats.count(Signal.FeedbackSent)
        assertEquals(emptyList<Any>(), sent())
    }

    @Test fun `a page counts once a day, also when the app is opened again`() {
        stats.entered(ME, null)
        stats.on(Screen.Home)
        stats.on(Screen.Library)
        stats.on(Screen.Home)
        val again = open()
        again.entered(ME, null)
        again.on(Screen.Home)
        assertEquals(2, sent().size)
        now += java.time.Duration.ofDays(2)
        again.on(Screen.Home)
        again.on(Screen.Home)
        assertEquals(listOf("Screen.viewed Home"), sent().last())
        assertEquals(3, sent().size)
    }

    @Test fun `the store's reviewers don't count, but their switch still does`() {
        // Its id isn't known here, only its hash.
        val reviewer = UsageStats(store, post, TestScope(UnconfinedTestDispatcher()), Usage.Facts("1.2", "7", "Google Pixel 9", "16"), { Usage.Now("phone", "night", "L") }, test = true,
            ask = { true }, follows = followers, now = { now }, zone = { ZoneOffset.UTC }, hash = { Usage.EXCLUDED.first() })
        reviewer.entered(ME, null)
        reviewer.on(Screen.Home)
        assertEquals(emptyList<Any>(), sent())
        assertEquals(listOf(null, true), switched)
    }

    @Test fun `only somebody new makes the switch unknown`() {
        stats.entered(ME, null)
        open().entered(ME, null)
        assertEquals(listOf(null, true, true), switched)
        open().run { left(); entered(ME, null) }
        assertEquals("signed out, the phone forgot who it was", listOf(null, true, true, null, true), switched)
    }

    @Test fun `the page and layout are passed on, also signed out`() {
        stats.on(Screen.SignIn)
        stats.entered(ME, null)
        stats.on(Screen.Home)
        assertEquals(listOf(Screen.SignIn to "phone", Screen.Home to "phone"), screens)
    }
}

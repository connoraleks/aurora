package live.bookworms.app.auth

import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.UsernameTaken
import live.bookworms.app.usage.Counted
import live.bookworms.rules.HeardFrom
import live.bookworms.rules.ReadyPicture
import live.bookworms.rules.Screen
import live.bookworms.rules.StarterPicture
import live.bookworms.rules.Usernames
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

private const val NOW = 1_798_502_400_000

@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
class WelcomeModelTest {
    private val service = FakeBackend(Session.SignedIn(ME, "jane.doe92@example.com", hasPassword = false)).apply {
        me = Me("jane.doe92", "jane_doe92")
        onboarded = false
    }
    private val drawn = mutableListOf<ReadyPicture>()
    private var drawing: suspend (ReadyPicture) -> ByteArray = { byteArrayOf(1) }
    private val model by lazy { WelcomeModel(service, ME, "jane.doe92@example.com", draw = { drawn += it; drawing(it) }, now = { NOW }, counts = counted) }
    private val counted = Counted(Screen.Welcome)
    private val shown get() = model.state.value
    private val starter = StarterPicture.of(ME)
    private val file = "ready-${starter.picture}-${starter.color}-$NOW.png"

    @Before fun start() = Dispatchers.setMain(UnconfinedTestDispatcher())
    @After fun stop() = Dispatchers.resetMain()

    private fun failing(start: String, answer: Exception = BackendError(500, "", "")) {
        service.before = { if (it.startsWith(start)) throw answer }
    }

    private fun type(name: String, username: String) {
        model.name.setTextAndPlaceCursorAtEnd(name)
        model.username.setTextAndPlaceCursorAtEnd(username)
    }

    private fun saves() = service.asked.filter { it != "me" }

    // Opening

    @Test fun `a name copied from the address starts empty`() {
        assertEquals("" to "jane_doe92", model.name.text.toString() to model.username.text.toString())
        assertTrue(shown.loaded)
    }

    @Test fun `a real name is kept`() {
        service.me = Me("Jane Doe", "jane_doe92")
        assertEquals("Jane Doe", model.name.text.toString())
    }

    @Test fun `your starter shows until you have a picture`() {
        assertEquals(starter, shown.starter)
        assertNull(shown.pictureUrl)
    }

    @Test fun `a picture you have shows`() {
        service.me = Me("Jane Doe", "jane", "https://pictures.example/jane.png")
        assertEquals("https://pictures.example/jane.png", shown.pictureUrl)
    }

    @Test fun `what was typed while it was loading stays`() {
        val answer = CompletableDeferred<Unit>()
        service.me = Me("Jane Doe", "jane_doe92")
        service.before = { if (it == "me") answer.await() }
        assertFalse(shown.loaded)
        model.name.setTextAndPlaceCursorAtEnd("Janey")
        answer.complete(Unit)
        assertEquals("Janey" to "jane_doe92", model.name.text.toString() to model.username.text.toString())
    }

    @Test fun `it can't be saved before it's loaded`() {
        service.before = { if (it == "me") CompletableDeferred<Unit>().await() }
        type("Jane Doe", "jane")
        model.save()
        assertEquals(listOf<String>(), saves())
    }

    @Test fun `without an answer you can still fill it in`() {
        failing("me", BackendError(null, "", ""))
        assertTrue(shown.loaded)
        assertEquals("", model.username.text.toString())
        assertNull(shown.error)
    }

    // Saving

    @Test fun `it saves the name and username, trimmed and in small letters`() {
        type("  Jane Doe ", " Jane_D ")
        model.save()
        assertEquals("completeProfile jane_d, Jane Doe", saves().first())
        assertTrue(shown.done)
        assertEquals(listOf("Onboarding.finished"), counted.signals)
        assertFalse(shown.saving)
    }

    @Test fun `each thing to change is said, and nothing is saved`() {
        for ((name, username) in listOf("" to "jane", "a".repeat(61) to "jane", "Jane" to "jo", "Jane" to "jane doe")) {
            type(name, username)
            model.save()
            assertEquals(Usernames.problem(name, username), shown.error)
        }
        assertEquals(listOf<String>(), saves())
        assertFalse(shown.done)
    }

    @Test fun `a taken username is said in the iPhone's words, and what was typed stays`() {
        failing("completeProfile", UsernameTaken())
        type("Jane Doe", "sam")
        model.choose(HeardFrom.Friend)
        model.save()
        assertEquals("That username is taken.", shown.error)
        assertEquals("Jane Doe" to "sam", model.name.text.toString() to model.username.text.toString())
        assertEquals(HeardFrom.Friend, shown.heardFrom)
        assertFalse(shown.done || shown.saving)
        assertEquals(1, saves().size)
        assertEquals(emptyList<String>(), counted.signals)
    }

    @Test fun `anything else says to try again, and trying again works`() {
        failing("completeProfile", BackendError(null, "", ""))
        type("Jane Doe", "jane")
        model.save()
        assertEquals("Couldn't save your profile. Try again.", shown.error)
        service.before = {}
        model.save()
        assertNull(shown.error)
        assertTrue(shown.done)
    }

    @Test fun `two taps save once`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("completeProfile")) answer.await() }
        type("Jane Doe", "jane")
        model.save()
        assertTrue(shown.saving)
        model.save()
        answer.complete(Unit)
        assertEquals(1, saves().count { it.startsWith("completeProfile") })
    }

    // The two that may fail

    @Test fun `the starter becomes your picture`() {
        type("Jane Doe", "jane")
        model.save()
        assertEquals(listOf("completeProfile jane, Jane Doe", "setAvatar $file"), saves())
        assertEquals(listOf(starter), drawn)
    }

    @Test fun `a picture you have is left alone`() {
        service.me = Me("Jane Doe", "jane", "https://pictures.example/jane.png")
        model.save()
        assertEquals(listOf("completeProfile jane, Jane Doe"), saves())
    }

    @Test fun `when it couldn't load, it looks for a picture before replacing it`() {
        failing("me", BackendError(null, "", ""))
        assertTrue(shown.loaded)
        service.before = {}
        service.me = Me("Jane Doe", "jane", "https://pictures.example/jane.png")
        type("Jane Doe", "jane")
        model.save()
        assertEquals(listOf("completeProfile jane, Jane Doe"), saves())
        assertTrue(shown.done)
    }

    @Test fun `your answer is saved, and only when you gave one`() {
        type("Jane Doe", "jane")
        model.choose(HeardFrom.Reddit)
        model.save()
        assertEquals("saveHeardFrom reddit", saves().last())
    }

    @Test fun `tapping the chosen answer again clears it`() {
        model.choose(HeardFrom.Reddit)
        model.choose(HeardFrom.Search)
        assertEquals(HeardFrom.Search, shown.heardFrom)
        model.choose(HeardFrom.Search)
        assertNull(shown.heardFrom)
    }

    @Test fun `neither failing holds you up`() {
        for (part in listOf("setAvatar", "saveHeardFrom")) {
            failing(part)
            val model = WelcomeModel(service, ME, null, draw = { byteArrayOf(1) }, now = { NOW })
            model.name.setTextAndPlaceCursorAtEnd("Jane Doe")
            model.choose(HeardFrom.Friend)
            model.save()
            assertTrue(part, model.state.value.done)
            assertNull(part, model.state.value.error)
            assertTrue(part, "saveHeardFrom friend" in service.asked)
        }
    }

    @Test fun `a picture that can't be drawn doesn't either`() {
        drawing = { throw IllegalStateException("no room") }
        type("Jane Doe", "jane")
        model.save()
        assertTrue(shown.done)
        assertEquals(listOf("completeProfile jane, Jane Doe"), saves())
    }
}

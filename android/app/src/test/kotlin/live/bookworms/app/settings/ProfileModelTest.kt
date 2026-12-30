package live.bookworms.app.settings

import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Profile
import live.bookworms.app.data.UsernameTaken
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ProfileModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply { profile = Profile("sam", "Sam", "Slow burns", genres = listOf("Mystery", "Poetry")) }
    private val notes = Notes()
    private val told = mutableListOf<Profile>()
    private val settings by lazy { main.kept(SettingsModel(service, copiesIn(File(folder.root, "copies")), ME, notes)) }
    private val model by lazy { main.kept(ProfileModel(service, settings, notes, told::add)) }
    private val sent get() = service.asked.filter { it.startsWith("save") }
    private val offline = BackendError(null, "offline", "")

    private fun opened() = model.also { settings.load() }

    private fun TextFieldState.type(words: String) {
        setTextAndPlaceCursorAtEnd(words)
        model.typed()
    }

    private val fields get() = listOf(model.name, model.username, model.bio).map { it.text.toString() }

    /** Somebody is on the page. */
    private fun watching(work: suspend () -> Unit) = runBlocking {
        val page = CoroutineScope(Dispatchers.Unconfined)
        page.launch { model.problem.collect {} }
        try {
            work()
        } finally {
            page.cancel()
        }
    }

    @Test fun `it fills in what's known, and nothing is unsaved`() {
        opened()
        assertEquals(listOf("Sam", "sam", "Slow burns"), fields)
        assertEquals(listOf("Mystery", "Poetry"), model.genres.value)
        model.typed()
        main.after(5_000)
        assertEquals(listOf<String>(), sent)
        assertFalse(model.waits)
    }

    @Test fun `your name and bio save once you stop typing, in one go`() {
        opened()
        model.name.type("Sam R")
        main.after(600)
        model.bio.type("Slow burns and short stories")
        main.after(600)
        assertEquals("still typing", listOf<String>(), sent)
        main.after(200)
        assertEquals(listOf("saveProfile name=Sam R, bio=Slow burns and short stories"), sent)
        assertEquals("Sam R", told.single().displayName)
        assertEquals("Sam R", settings.now.value?.profile?.displayName)
        main.after(5_000)
        assertEquals("once", 1, sent.size)
    }

    @Test fun `an emptied bio is taken away, and spaces around words are nothing`() {
        opened()
        model.bio.type("  ")
        model.name.type(" Sam ")
        main.after(700)
        assertEquals(listOf("saveProfile bio="), sent)
    }

    @Test fun `a name can't be empty, and says so`() {
        opened()
        model.name.type("")
        main.after(700)
        assertEquals("Add a name.", model.problem.value)
        assertEquals(listOf<String>(), sent)
        model.name.type("S")
        assertNull(model.problem.value)
        model.name.type("")
        model.left()
        assertEquals("the one you had comes back when you leave", "Sam", model.name.text.toString())
        assertNull(model.problem.value)
    }

    @Test fun `what's typed when you leave is saved at once`() {
        opened()
        model.name.type("Sam R")
        model.left()
        assertEquals(listOf("saveProfile name=Sam R"), sent)
        main.after(5_000)
        assertEquals(1, sent.size)
    }

    @Test fun `a new username waits for Save, and what you typed with it`() = runBlocking {
        opened()
        model.username.type("sam_reads")
        model.name.type("Sam R")
        assertTrue(model.waits)
        main.after(5_000)
        model.left()
        assertEquals(listOf<String>(), sent)
        assertEquals(Outcome.Saved, model.save())
        assertEquals(listOf("saveProfile username=sam_reads, name=Sam R"), sent)
        assertFalse(model.waits)
        assertEquals("sam_reads", told.last().username)
    }

    @Test fun `with your own username again the rest saves by itself`() {
        opened()
        model.username.type("sam_reads")
        model.name.type("Sam R")
        main.after(5_000)
        model.username.type("sam")
        main.after(700)
        assertEquals(listOf("saveProfile name=Sam R"), sent)
        assertFalse(model.waits)
    }

    @Test fun `genres save alone, and trying them again leaves a new username where it is`() = watching {
        opened()
        model.username.type("sam_r")
        model.name.type("Sam R")
        assertFalse("nothing to try again there", model.genresWait)
        service.before = { throw offline }
        model.pick("Horror")
        main.after(400)
        assertTrue(model.genresWait)
        service.before = {}
        assertEquals(Outcome.Saved, model.saveGenres())
        assertEquals("saveProfile genres=Mystery+Poetry+Horror", sent.last())
        assertFalse(model.genresWait)
        assertTrue("the username still waits", model.waits)
    }

    @Test fun `capitals and spaces are no other username`() = runBlocking {
        opened()
        model.username.type(" SAM ")
        assertFalse(model.waits)
        model.username.type("Sam_Reads ")
        model.save()
        assertEquals(listOf("saveProfile username=sam_reads"), sent)
        assertEquals("sam_reads", model.username.text.toString())
    }

    @Test fun `a username that can't be, or that somebody has`() = watching {
        opened()
        model.username.type("sr")
        assertEquals(Outcome.Failed("Use 3 to 24 lowercase letters, numbers or underscores for your username."), model.save())
        assertEquals(listOf<String>(), sent)
        model.username.type("ana")
        service.before = { if (it.startsWith("save")) throw UsernameTaken() }
        assertEquals(Outcome.Failed("That username is taken."), model.save())
        assertEquals("That username is taken.", model.problem.value)
        assertTrue("it stays to be changed", model.waits)
        assertEquals("ana", model.username.text.toString())
        model.username.type("anab")
        assertNull(model.problem.value)
    }

    @Test fun `what couldn't be saved stays, with Save to try again`() = watching {
        opened()
        service.before = { throw offline }
        model.bio.type("New")
        main.after(700)
        assertEquals("Couldn't save your profile. Tap Save to try again.", model.problem.value)
        assertTrue(model.waits)
        assertEquals("New", model.bio.text.toString())
        service.before = {}
        assertEquals(Outcome.Saved, model.save())
        assertEquals("New", service.profile.bio)
        assertNull(model.problem.value)
        assertFalse(model.waits)
    }

    @Test fun `with the page gone a note says it, and it's still there when you come back`() {
        opened()
        service.before = { throw offline }
        model.bio.type("New")
        model.left()
        assertEquals("Couldn't save your profile. Open Settings to try again.", notes.now.value?.text)
        settings.load()
        assertEquals("New", model.bio.text.toString())
        assertTrue(model.waits)
    }

    @Test fun `when the answer got lost it asks`() = watching {
        opened()
        service.after = { throw offline }
        model.name.type("Sam R")
        main.after(700)
        assertEquals("profile", service.asked.last())
        assertNull(model.problem.value)
        assertFalse(model.waits)
        assertEquals("Sam R", told.single().displayName)
    }

    @Test fun `an answer that comes while you type changes only what you didn't touch`() {
        opened()
        model.name.type("Sam R")
        service.profile = service.profile.copy(displayName = "Samuel", bio = "From the website")
        settings.load()
        assertEquals(listOf("Sam R", "sam", "From the website"), fields)
        main.after(700)
        assertEquals(listOf("saveProfile name=Sam R"), sent)
    }

    @Test fun `what you type while it saves is saved after`() {
        opened()
        val answered = CompletableDeferred<Unit>()
        service.before = { answered.await() }
        model.name.type("Sam R")
        main.after(700)
        model.name.type("Sam Reed")
        main.after(700)
        answered.complete(Unit)
        assertEquals(listOf("saveProfile name=Sam R", "saveProfile name=Sam Reed"), sent)
        assertEquals("Sam Reed", model.name.text.toString())
    }

    @Test fun `genres save a moment after the last tap`() {
        opened()
        model.pick("Horror")
        assertEquals(listOf("Mystery", "Poetry", "Horror"), model.genres.value)
        model.pick("Poetry")
        main.after(400)
        assertEquals(listOf("saveProfile genres=Mystery+Horror"), sent)
        assertEquals(listOf("Mystery", "Horror"), settings.now.value?.profile?.genres)
    }

    @Test fun `one of your own, once, and never too many`() {
        service.profile = service.profile.copy(genres = (1..10).map { "Genre $it" })
        opened()
        assertTrue(model.add("  cozy   mystery "))
        assertTrue(model.add("Cozy Mystery"))
        assertEquals(11, model.genres.value?.size)
        assertEquals("Cozy mystery", model.genres.value?.last())
        assertFalse(model.add("  "))
        model.pick("Horror")
        assertFalse("twelve is the most", model.add("Poetry"))
        model.pick("Poetry")
        assertEquals(12, model.genres.value?.size)
        model.pick("Genre 1")
        assertEquals(11, model.genres.value?.size)
    }

    @Test fun `genres that couldn't be saved stay, and say so`() = watching {
        opened()
        service.before = { throw offline }
        model.pick("Horror")
        main.after(400)
        assertEquals("Couldn't save your genres. Tap Save to try again.", model.problem.value)
        assertEquals(listOf("Mystery", "Poetry", "Horror"), model.genres.value)
        assertTrue(model.waits)
    }

    @Test fun `the page coming up again leaves the words, and going back to your own name takes them away`() = watching {
        opened()
        model.username.type("ana")
        service.before = { if (it.startsWith("save")) throw UsernameTaken() }
        model.save()
        model.typed()
        main.after(5_000)
        assertEquals("That username is taken.", model.problem.value)
        model.username.type("sam")
        assertNull(model.problem.value)
        main.after(700)
        assertFalse(model.waits)
    }

    @Test fun `throwing it away brings back what's saved`() {
        opened()
        model.username.type("other")
        model.bio.type("Other")
        model.discard()
        assertEquals(listOf("Sam", "sam", "Slow burns"), fields)
        main.after(5_000)
        assertEquals(listOf<String>(), sent)
        assertFalse(model.waits)
    }

    @Test fun `what was typed comes back after Android closed the app`() {
        opened()
        model.username.type("other")
        val kept = model.kept()
        val again = main.kept(ProfileModel(service, settings, notes, {}))
        again.back(kept)
        assertEquals("other", again.username.text.toString())
        assertTrue(again.waits)
        assertEquals("Sam", again.name.text.toString())
    }

    @Test fun `two taps on Save are one`() = runBlocking {
        opened()
        val answered = CompletableDeferred<Unit>()
        service.before = { answered.await() }
        model.username.type("other")
        val first = CoroutineScope(Dispatchers.Unconfined).launch { model.save() }
        assertEquals(Outcome.Busy, model.save())
        answered.complete(Unit)
        first.join()
        assertEquals(1, sent.size)
    }
}

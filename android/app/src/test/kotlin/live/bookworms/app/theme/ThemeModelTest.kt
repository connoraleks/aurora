package live.bookworms.app.theme

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.Look
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyTheme
import live.bookworms.app.data.SavedTheme
import live.bookworms.app.data.copiesIn
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.rules.PageTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ThemeModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val emma = GlowBook("emma", "Emma")
    private val service = FakeBackend().apply {
        theme = SavedTheme("rain", "sky", "sans")
        look = Look("night", "calm", 60)
        themeBook = emma
        themeNote = "Every winter"
        glow = listOf(GlowBook("one", "One"), emma)
    }
    private val themes by lazy { AppThemeStore(service, copiesIn(File(folder.root, "copies"))) }
    private val notes = Notes()
    private val model by lazy { main.kept(ThemeModel(service, themes, ME, notes)) }
    private val sent get() = service.asked.filter { it.startsWith("save") }
    private val offline = BackendError(null, "offline", "")

    private suspend fun opened(): MyTheme = model.load()!!

    private fun MyTheme.sunset() = worn.copy(theme = worn.theme.copy(backdrop = "sunset"))

    @Test fun `loading it dresses the app, its own book first`() = runBlocking {
        val mine = opened()
        assertEquals(mine.worn, model.account.value)
        assertEquals("rain", themes.shown.value.theme?.backdrop)
        assertEquals(Look("night", "calm", 60), themes.shown.value.look)
        assertEquals(listOf("emma", "one"), themes.shown.value.glow.map { it.id })
    }

    @Test fun `what can't be loaded is nothing, and the app stays as it is`() = runBlocking {
        opened()
        val before = themes.shown.value
        service.before = { throw offline }
        assertNull(model.load())
        assertEquals(before, themes.shown.value)
    }

    @Test fun `saving dresses the app at once, and an older answer doesn't undress it`() = runBlocking {
        val mine = opened()
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it == "look") answer.await() }
        val slow = launch { themes.refresh(ME) }
        yield()
        assertEquals(Outcome.Saved, model.save(mine, mine.sunset().copy(look = Look("paper", "calm", 60))))
        answer.complete(Unit)
        slow.join()
        assertEquals("sunset", themes.shown.value.theme?.backdrop)
        assertEquals("paper", themes.shown.value.look.theme)
        assertEquals(listOf("""saveTheme {"backdrop":"sunset","backdrop_color":null}""", """saveLook {"theme":"paper"}"""), sent)
        assertEquals("sunset", model.account.value?.theme?.backdrop)
    }

    @Test fun `offline nothing changes, and it says so`() = runBlocking {
        val mine = opened()
        val before = themes.shown.value
        service.before = { throw offline }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.save(mine, mine.sunset()))
        assertEquals(before, themes.shown.value)
        assertEquals(mine.worn, model.account.value)
        service.before = { throw BackendError(403, "42501", "no") }
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), model.save(mine, mine.sunset()))
    }

    @Test fun `your page saved and Night or Paper not, only that's left to save`() = runBlocking {
        val mine = opened()
        val to = mine.sunset().copy(look = Look("paper", "calm", 60))
        service.before = { if (it.startsWith("saveLook")) throw BackendError(500, "XX000", "no") }
        assertEquals(Outcome.Failed("Your theme is saved, but Night or Paper and the glow aren't. Try again."), model.save(mine, to))
        assertEquals("sunset", themes.shown.value.theme?.backdrop)
        assertEquals("night", themes.shown.value.look.theme)
        assertEquals(mine.sunset(), model.account.value)
        service.before = {}
        service.asked.clear()
        assertEquals(Outcome.Saved, model.save(mine, to))
        assertEquals(listOf("""saveLook {"theme":"paper"}"""), sent)
        assertEquals("paper", themes.shown.value.look.theme)
    }

    @Test fun `an answer that got lost, though it was saved, is saved`() = runBlocking {
        val mine = opened()
        service.after = { if (it.startsWith("save")) throw offline }
        val to = mine.sunset().copy(look = Look("paper", "calm", 60))
        assertEquals(Outcome.Saved, model.save(mine, to))
        assertEquals(to, model.account.value)
        assertEquals("sunset", themes.shown.value.theme?.backdrop)
        assertEquals(2, sent.size)
    }

    @Test fun `when nobody can say whether it was saved, it's asked before the next`() = runBlocking {
        val mine = opened()
        service.after = { if (it.startsWith("save")) throw offline }
        service.before = { if (it == "myTheme" && sent.isNotEmpty()) throw offline }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.save(mine, mine.sunset()))
        service.after = {}
        // Still nobody to ask.
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.save(mine, mine.worn))
        service.before = {}
        assertEquals(Outcome.Saved, model.save(mine, mine.worn))
        assertEquals("rain", service.theme?.backdrop)
    }

    @Test fun `opened again while it still saves, it shows what's saved`() = runBlocking {
        val mine = opened()
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("saveTheme")) gate.await() }
        val saving = async { model.save(mine, mine.sunset().copy(look = Look("paper", "calm", 60))) }
        yield()
        val again = async { model.load() }
        yield()
        gate.complete(Unit)
        assertEquals(Outcome.Saved, saving.await())
        assertEquals("sunset" to "paper", again.await()?.worn?.run { theme.backdrop to look?.theme })
        assertEquals("sunset" to "paper", themes.shown.value.run { theme?.backdrop to look.theme })
    }

    @Test fun `Night or Paper isn't saved while nobody knows what it was`() = runBlocking {
        val mine = opened()
        val to = mine.worn.copy(look = Look("paper", "calm", 60))
        service.before = { if (it.startsWith("save") || it == "myTheme") throw offline }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.save(mine, to))
        service.before = { if (it == "look") throw offline }
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), model.save(mine, to))
        service.before = {}
        assertEquals(Outcome.Saved, model.save(mine, to))
        assertEquals("paper", service.look.theme)
        assertEquals("paper", themes.shown.value.look.theme)
    }

    @Test fun `Night or Paper that couldn't be loaded isn't sent, and stays on the app`() = runBlocking {
        themes.refresh(ME)
        service.before = { if (it == "look") throw offline }
        val mine = opened()
        assertNull(mine.worn.look)
        assertEquals(Look("night", "calm", 60), themes.shown.value.look)
        assertEquals(Outcome.Saved, model.save(mine, mine.sunset()))
        assertEquals(listOf("""saveTheme {"backdrop":"sunset","backdrop_color":null}"""), sent)
        assertEquals(Look("night", "calm", 60), themes.shown.value.look)
    }

    @Test fun `after Android closed the app, it saves against what you had`() = runBlocking {
        val mine = MyTheme(service.worn, top = service.glow)
        assertEquals(Outcome.Saved, model.save(mine, mine.sunset()))
        assertEquals(listOf("""saveTheme {"backdrop":"sunset","backdrop_color":null}"""), sent)
    }

    @Test fun `kept to your page, the app has its own look`() = runBlocking {
        val mine = opened()
        assertEquals(Outcome.Saved, model.save(mine, mine.worn.copy(appWide = false)))
        assertNull(themes.shown.value.theme)
        assertEquals(PageTheme("rain", "sky", "sans"), model.account.value?.theme)
    }

    @Test fun `a new book leads the glow`() = runBlocking {
        val mine = opened()
        val dune = GlowBook("dune", "Dune")
        assertEquals(Outcome.Saved, model.save(mine, mine.worn.copy(book = dune, note = " Sand  everywhere ")))
        assertEquals(listOf("dune", "one", "emma"), themes.shown.value.glow.map { it.id })
        assertEquals("Sand everywhere", model.account.value?.note)
        assertEquals(dune to "Sand everywhere", service.themeBook to service.themeNote)
    }
}

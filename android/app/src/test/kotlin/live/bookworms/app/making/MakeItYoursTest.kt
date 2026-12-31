package live.bookworms.app.making

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.Look
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyPage
import live.bookworms.app.data.copiesIn
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.friends.YourPage
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.settings.MyPicture
import live.bookworms.app.theme.ThemeModel
import live.bookworms.rules.FoundBook
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What you pick in Make it yours, and how it gets to your account. */
class MakeItYoursTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val emma = SpaceBook("emma", "Emma")
    private val circe = SpaceBook("circe", "Circe")
    private val service = FakeBackend().apply {
        myPage = MyPage("Rereading Emma", "2026-12-30T10:00:00Z", top = listOf(emma))
        profile = profile.copy(genres = listOf("Fantasy"))
        look = Look("night", "calm", 60)
        catalog += listOf(emma, circe).associate { it.id to FoundBook(it.title) }
    }
    private val notes = Notes()
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val your by lazy { main.kept(YourPage(service, notes, MyPicture(service, { byteArrayOf(1) }, { byteArrayOf(2) }, { 5 }) { _, _ -> })) }
    private val themes by lazy { AppThemeStore(service, copies) }
    private val dress by lazy { main.kept(ThemeModel(service, themes, ME, notes)) }
    private val looks by lazy { main.kept(ShelfLooks(service, copies, ME, notes)) }
    private val making by lazy { main.kept(MakeItYours(your, dress, looks)) }
    private val sent get() = service.asked.filter { it.startsWith("save") }
    private val now get() = making.picks.value!!
    private val offline = BackendError(null, "offline", "")

    private suspend fun ready() {
        assertTrue(making.load())
        service.asked.clear()
    }

    private fun rain() = making.change { it.copy(worn = it.worn.copy(theme = it.worn.theme.copy(backdrop = "rain"))) }
    private fun genres(vararg to: String) = making.change { it.copy(genres = to.toList()) }

    @Test fun `a theme picked after your Top 8 glows with the books you have now`() = runBlocking {
        ready()
        making.change { it.copy(top = listOf(circe)) }
        assertTrue(making.save())
        making.change { it.copy(worn = it.worn.copy(theme = it.worn.theme.copy(backdrop = "rain", accent = "cover"))) }
        assertTrue(making.save())
        assertEquals(listOf("Circe"), themes.shown.value.glow.map { it.title })
    }

    @Test fun `there's nothing to pick from until all of it is known`() = runBlocking {
        service.before = { if (it == "bookcase") throw offline }
        assertFalse(making.load())
        assertNull(making.picks.value)
        genres("Horror")
        service.before = {}
        assertTrue(making.load())
        assertEquals(listOf("Fantasy"), now.genres)
        assertEquals(listOf(emma), now.top)
        assertEquals("night", now.worn.look?.theme)
        assertEquals(ShelfLook(), now.shelf)
    }

    @Test fun `a pick shows at once, and goes a moment after the last one`() = runBlocking {
        ready()
        genres("Fantasy", "Horror")
        main.after(400)
        genres("Fantasy", "Horror", "Poetry")
        assertEquals(listOf("Fantasy", "Horror", "Poetry"), now.genres)
        main.after(400)
        assertEquals(emptyList<String>(), sent)
        main.after(200)
        assertEquals(listOf("saveProfile genres=Fantasy+Horror+Poetry"), sent)
        assertEquals(listOf("Fantasy", "Horror", "Poetry"), your.page.value?.genres)
        assertEquals(now.genres, your.page.value?.genres)
    }

    @Test fun `each part is saved by itself, and only what changed`() = runBlocking {
        ready()
        genres("Horror")
        rain()
        making.change { it.copy(top = it.top + circe, shelf = it.shelf.copy(style = ShelfStyle.Oak, edge = ShelfEdge.Thin)) }
        making.change { it.copy(worn = it.worn.copy(look = it.worn.look?.copy(theme = "paper"))) }
        assertTrue(making.save())
        assertEquals(listOf("saveTop", "saveProfile", "saveTheme", "saveLook", "saveShelfLook"), sent.map { it.substringBefore(' ') })
        assertEquals("saveTop emma, circe", sent.first())
        assertEquals("rain", service.theme?.backdrop)
        assertEquals("paper", service.look?.theme)
        assertEquals("the status is as it was", "Rereading Emma", service.myPage.status)
        service.asked.clear()
        main.after(600)
        assertTrue(making.save())
        assertEquals("nothing is sent twice", emptyList<String>(), sent)
    }

    @Test fun `what you pick while it's being saved is saved after it`() = runBlocking {
        ready()
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("save")) gate.await() }
        genres("Horror")
        val first = async { making.save() }
        while (sent.isEmpty()) yield()
        genres("Horror", "Poetry")
        assertEquals(listOf("Horror", "Poetry"), now.genres)
        val closing = async { making.save() }
        yield()
        gate.complete(Unit)
        assertTrue(first.await())
        assertTrue(closing.await())
        assertEquals(listOf("saveProfile genres=Horror", "saveProfile genres=Horror+Poetry"), sent)
        assertEquals(listOf("Horror", "Poetry"), now.genres)
    }

    @Test fun `back to what you had while the first is on its way ends there`() = runBlocking {
        ready()
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("save")) gate.await() }
        genres("Horror")
        val first = async { making.save() }
        while (sent.isEmpty()) yield()
        genres("Fantasy")
        gate.complete(Unit)
        first.await()
        assertTrue(making.save())
        assertEquals(listOf("Fantasy"), service.profile.genres)
        assertEquals(listOf("Fantasy"), now.genres)
    }

    @Test fun `one that can't be saved stays picked and says why, and the rest is saved`() = runBlocking {
        ready()
        service.before = { if (it.startsWith("saveProfile")) throw offline }
        genres("Horror")
        rain()
        assertFalse(making.save())
        assertEquals(BookActions.OFFLINE, making.wrong.value)
        assertEquals("rain", service.theme?.backdrop)
        assertEquals(listOf("Horror"), now.genres)
        assertTrue(making.waits)
        service.before = {}
        service.asked.clear()
        assertTrue(making.save())
        assertNull(making.wrong.value)
        assertFalse(making.waits)
        assertEquals(listOf("saveProfile genres=Horror"), sent)
    }

    @Test fun `dropped, it's as your account has it`() = runBlocking {
        ready()
        service.before = { if (it.startsWith("save")) throw offline }
        genres("Horror")
        assertFalse(making.save())
        making.drop()
        assertEquals(listOf("Fantasy"), now.genres)
        assertNull(making.wrong.value)
        service.before = {}
        service.asked.clear()
        assertTrue(making.save())
        assertEquals(emptyList<String>(), sent)
    }

    @Test fun `leaving the app doesn't wait out the pause`() = runBlocking {
        ready()
        making.saveNow()
        assertEquals("nothing to save", emptyList<String>(), sent)
        genres("Horror")
        making.saveNow()
        main.after(0)
        assertEquals(listOf("saveProfile genres=Horror"), sent)
    }

    @Test fun `what's changed over it shows here too`() = runBlocking {
        ready()
        rain()
        your.save { it.copy(top = listOf(circe)) }
        looks.save(ShelfLook(ShelfStyle.Walnut))
        assertEquals(listOf(circe), now.top)
        assertEquals(ShelfStyle.Walnut, now.shelf.style)
        assertEquals("rain", now.worn.theme.backdrop)
        assertEquals(Outcome.Saved, your.save { it.copy(genres = emptyList()) })
        assertEquals(emptyList<String>(), now.genres)
    }
}

package live.bookworms.app.friends

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import org.junit.Assert.assertEquals
import org.junit.Test

/** The photos of favorite authors, for as long as the app runs. */
class AuthorPhotosTest {
    private val service = FakeBackend().apply { photos = mapOf("Jane Austen" to "https://a/j.jpg", "Ines Duarte" to null) }
    private val authors = AuthorPhotos(service)
    private val asked get() = service.asked.filter { it.startsWith("authorPhotos") }

    @Test fun `each is asked for once, also one without a photo`() = runBlocking {
        authors.look(listOf("Jane Austen", "Ines Duarte"))
        authors.look(listOf("Ines Duarte", "Jane Austen"))
        assertEquals(listOf("authorPhotos Jane Austen, Ines Duarte"), asked)
        assertEquals(mapOf("Jane Austen" to "https://a/j.jpg", "Ines Duarte" to null), authors.known.value)
        authors.look(emptyList())
        assertEquals(1, asked.size)
    }

    @Test fun `one the website didn't answer about is asked again, the others not`() = runBlocking {
        authors.look(listOf("Jane Austen", "Tom Hale"))
        assertEquals(setOf("Jane Austen"), authors.known.value.keys)
        service.photos += "Tom Hale" to "https://a/t.jpg"
        authors.look(listOf("Jane Austen", "Tom Hale"))
        assertEquals("authorPhotos Tom Hale", asked.last())
        assertEquals("https://a/t.jpg", authors.known.value["Tom Hale"])
    }

    @Test fun `offline there's no photo, and nothing breaks`() = runBlocking {
        service.before = { throw BackendError(null, "offline", "") }
        authors.look(listOf("Jane Austen"))
        assertEquals(emptyMap<String, String?>(), authors.known.value)
    }

    @Test fun `two pages asking at once ask once`() = runBlocking {
        val hold = CompletableDeferred<Unit>()
        service.before = { hold.await() }
        repeat(2) { launch { authors.look(listOf("Jane Austen")) } }
        yield()
        hold.complete(Unit)
        yield()
        assertEquals(1, asked.size)
    }
}

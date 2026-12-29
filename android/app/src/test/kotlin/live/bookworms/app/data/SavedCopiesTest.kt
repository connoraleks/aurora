package live.bookworms.app.data

import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SavedCopiesTest {
    @get:Rule val folder = TemporaryFolder()

    private val words = ListSerializer(String.serializer())
    private val copies by lazy { SavedCopies(folder.root.resolve("copies")) }
    private fun files() = folder.root.walk().filter { it.isFile }.toList()

    @Test fun `it reads back what was written, also after the app was closed`() = runTest {
        copies.write("u1", "shelf", words, listOf("Piranesi"))
        assertEquals(listOf("Piranesi"), copies.read("u1", "shelf", words))
        assertEquals(listOf("Piranesi"), SavedCopies(folder.root.resolve("copies")).read("u1", "shelf", words))
    }

    @Test fun `of saves made one right after the other, the last one stays`() = runTest {
        repeat(200) { round ->
            coroutineScope { for (nr in 1..5) launch { copies.write("u1", "searches", words, listOf("$round, $nr")) } }
            assertEquals(listOf("$round, 5"), copies.read("u1", "searches", words))
        }
    }

    @Test fun `nobody waits for a save longer than the disk does, however busy the screen is`() {
        val screen = Executors.newSingleThreadExecutor()
        val done = CountDownLatch(1)
        try {
            runBlocking {
                launch(screen.asCoroutineDispatcher()) {
                    launch { copies.write("u1", "shelf", words, listOf("Piranesi")) }
                    launch { done.await() } // The screen has no time for the save's end.
                }
                val read = withContext(Dispatchers.IO) { delay(100); withTimeoutOrNull(2_000) { copies.read("u1", "shelf", words) } }
                done.countDown()
                assertEquals(listOf("Piranesi"), read)
            }
        } finally {
            screen.shutdown()
        }
    }

    @Test fun `one person's copy is never given to another`() = runTest {
        copies.write("u1", "shelf", words, listOf("Piranesi"))
        assertNull(copies.read("u2", "shelf", words))
    }

    @Test fun `a broken file, or one from another version, reads as nothing`() = runTest {
        copies.write("u1", "shelf", words, listOf("Piranesi"))
        files().single().writeText("""{"what":""")
        assertNull(copies.read("u1", "shelf", words))
        files().single().writeText("""{"books":1}""")
        assertNull(copies.read("u1", "shelf", words))
    }

    @Test fun `clearing leaves no file, whoever's it was`() = runTest {
        copies.write("u1", "shelf", words, listOf("a"))
        copies.write("u2", "look", words, listOf("b"))
        copies.clear()
        assertEquals(emptyList<Any>(), files())
        assertNull(copies.read("u1", "shelf", words))
    }

    @Test fun `an id can't point outside the folder`() = runTest {
        copies.write("../../u1", "shelf", words, listOf("a"))
        assertEquals(listOf("a"), copies.read("../../u1", "shelf", words))
        copies.clear()
        assertEquals(emptyList<Any>(), files())
    }
}

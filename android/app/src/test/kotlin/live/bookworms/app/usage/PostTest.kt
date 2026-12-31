package live.bookworms.app.usage

import java.io.File
import java.net.InetAddress
import java.net.ServerSocket
import kotlin.concurrent.thread
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** The real way out, to a server on this computer. */
@RunWith(RobolectricTestRunner::class)
class PostTest {
    private val server = ServerSocket(0, 5, InetAddress.getByName("127.0.0.1"))
    private val url = "http://127.0.0.1:${server.localPort}/api/42/envelope/?sentry_key=a"

    /** Answers once with [status], and gives back what it was sent. */
    private fun sends(status: String, body: String): Pair<Boolean, String> {
        var asked = ""
        val answering = thread {
            server.accept().use { line ->
                val from = line.getInputStream().bufferedReader()
                val head = generateSequence { from.readLine() }.takeWhile { it.isNotEmpty() }.toList()
                val length = head.first { it.startsWith("Content-Length", ignoreCase = true) }.substringAfter(": ").toInt()
                asked = (head + String(CharArray(length).also { from.read(it) })).joinToString("\n")
                line.getOutputStream().write("HTTP/1.1 $status\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
            }
        }
        val answered = runBlocking { WebPost.send(url, "application/x-sentry-envelope", body) }
        answering.join(5_000)
        return answered to asked
    }

    @Test fun `sends the body as it is, and says nothing of the phone`() {
        val (answered, asked) = sends("200 OK", "{\"a\":1}")
        assertTrue(answered)
        assertTrue(asked, asked.startsWith("POST /api/42/envelope/?sentry_key=a HTTP/1.1"))
        assertTrue(asked, "Content-Type: application/x-sentry-envelope" in asked && asked.endsWith("\n{\"a\":1}"))
        assertEquals(asked, listOf("BookWorms"), asked.lines().filter { it.startsWith("User-Agent") }.map { it.substringAfter(": ") })
    }

    @Test fun `a no is an answer, and no connection isn't`() {
        assertTrue(sends("429 Too Many Requests", "{}").first)
        server.close()
        assertFalse(runBlocking { WebPost.send(url, "application/json", "[]") })
    }

    @Test fun `whatever goes wrong on the way, the app goes on`() {
        assertFalse(runBlocking { WebPost.send("http://127.0.0.1:99999/", "application/json", "[]") })
    }

    @Test fun `only this folder sends anything of this kind`() {
        val sends = Regex("WebPost|Usage\\.URL|Usage\\.batch|CrashReport\\.envelope|telemetrydeck\\.com|sentry\\.io")
        val where = File("src/main/kotlin").walk().filter { it.isFile && sends.containsMatchIn(it.readText()) }.map { it.toRelativeString(File("src/main/kotlin/live/bookworms/app")) }.toSet()
        assertEquals("BookWorms.kt puts them together", setOf("BookWorms.kt", "usage/Post.kt", "usage/UsageStats.kt", "usage/CrashReports.kt"), where)
    }
}

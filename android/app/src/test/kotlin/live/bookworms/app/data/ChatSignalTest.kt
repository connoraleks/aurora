@file:OptIn(ExperimentalCoroutinesApi::class, SupabaseInternal::class)

package live.bookworms.app.data

import io.github.jan.supabase.annotations.SupabaseInternal
import io.github.jan.supabase.realtime.RealtimeMessage
import io.github.jan.supabase.realtime.RealtimeProtocolVersion
import io.github.jan.supabase.realtime.websocket.RealtimeWebsocket
import io.github.jan.supabase.realtime.websocket.RealtimeWebsocketFactory
import io.ktor.websocket.Frame
import java.util.Base64
import java.util.concurrent.atomic.AtomicInteger
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.shadows.ShadowLog

private const val CHAT = "c0000000-0000-4000-8000-000000000001"

/** Hearing that a chat has news, and that it isn't to be relied on. */
@RunWith(RobolectricTestRunner::class)
class ChatSignalTest {
    private class PretendLine(val fails: Boolean = false) : Line {
        override val stands = MutableStateFlow(false)
        override val news = MutableSharedFlow<String?>()
        var opened = 0
        var closed = 0
        var renewed = 0
        var stillYours = true

        override suspend fun open() {
            opened++
            if (fails) error("no way through")
        }

        override suspend fun renew(): Boolean {
            renewed++
            return stillYours
        }

        override suspend fun close() {
            closed++
        }
    }

    private val lines = mutableListOf<PretendLine>()
    private val heard = mutableListOf<String?>()

    private fun TestScope.listen(signal: ChatSignal = ChatSignal { PretendLine().also { lines += it } }) = backgroundScope.launch { signal.heard().collect { heard += it } }.also { runCurrent() }

    @Test fun `once the line stands anything may have changed, and then it names the chat`() = runTest {
        listen()
        assertEquals(emptyList<String?>(), heard)
        lines.single().stands.value = true
        runCurrent()
        assertEquals(listOf<String?>(null), heard)
        lines.single().news.emit(CHAT)
        runCurrent()
        assertEquals(listOf(null, CHAT), heard)
    }

    @Test fun `while it doesn't stand it says so every half minute, on a new line each time`() = runTest {
        listen()
        advanceTimeBy(30.seconds)
        runCurrent()
        assertEquals(listOf<String?>(null), heard)
        assertEquals(listOf(1, 0), lines.map { it.closed })
        assertEquals(listOf(1, 1), lines.map { it.opened })
        advanceTimeBy(30.seconds)
        runCurrent()
        assertEquals(listOf<String?>(null, null), heard)
        assertEquals(3, lines.size)
    }

    @Test fun `a line that stands is kept, and renewed`() = runTest {
        listen()
        lines.single().stands.value = true
        advanceTimeBy(91.seconds)
        assertEquals(listOf<String?>(null), heard)
        assertEquals(3, lines.single().renewed)
        assertEquals(0, lines.single().closed)
    }

    @Test fun `one that broke, or is no longer yours, makes room for a new one`() = runTest {
        listen()
        lines.single().stands.value = true
        runCurrent()
        lines.single().stands.value = false
        advanceTimeBy(30.seconds)
        runCurrent()
        assertEquals(listOf<String?>(null, null), heard)
        lines.last().stands.value = true
        lines.last().stillYours = false
        advanceTimeBy(30.seconds)
        runCurrent()
        assertEquals(listOf(1, 1, 0), lines.map { it.closed })
    }

    @Test fun `a line that can't be opened is tried again`() = runTest {
        listen(ChatSignal { PretendLine(fails = lines.isEmpty()).also { lines += it } })
        advanceTimeBy(30.seconds)
        runCurrent()
        assertEquals(2, lines.size)
        lines.last().stands.value = true
        runCurrent()
        assertEquals(listOf<String?>(null, null), heard)
    }

    @Test fun `without anybody signed in it waits`() = runTest {
        var known = false
        listen(ChatSignal { if (known) PretendLine().also { lines += it } else null })
        known = true
        assertEquals(0, lines.size)
        advanceTimeBy(30.seconds)
        runCurrent()
        assertEquals(1, lines.single().opened)
    }

    @Test fun `nobody listens anymore`() = runTest {
        val listening = listen()
        lines.single().stands.value = true
        runCurrent()
        listening.cancel()
        runCurrent()
        assertEquals(1, lines.single().closed)
    }

    // The library's side

    /** The service's end of a web socket. */
    private class Socket : RealtimeWebsocket {
        val sent = mutableListOf<RealtimeMessage>()
        val coming = Channel<Frame>(Channel.UNLIMITED)
        private val ref = AtomicInteger()
        @Volatile var gone = false
        override val hasIncomingMessages get() = !gone
        override fun makeRef() = "${ref.getAndIncrement()}"
        override suspend fun receive(): Frame = coming.receive()
        override suspend fun send(data: ByteArray) = Unit
        override suspend fun blockUntilDisconnect() = awaitCancellation()

        override suspend fun send(message: RealtimeMessage, vsn: RealtimeProtocolVersion) {
            synchronized(sent) { sent += message }
            if (message.event == "phx_join") says("""["${message.joinRef}","${message.ref}","${message.topic}","phx_reply",{"status":"ok","response":{"postgres_changes":[]}}]""")
        }

        fun says(words: String) {
            coming.trySend(Frame.Text(words))
        }

        override fun disconnect() {
            gone = true
        }

        fun told(event: String) = synchronized(sent) { sent.filter { it.event == event } }
    }

    private val socket = Socket()
    private val asked = mutableListOf<String>()
    private val sockets = object : RealtimeWebsocketFactory {
        override suspend fun create(url: String): RealtimeWebsocket = socket.also { synchronized(asked) { asked += url } }
    }
    private var token: String? = token("one")

    private fun token(name: String): String {
        fun part(words: String) = Base64.getUrlEncoder().withoutPadding().encodeToString(words.toByteArray())
        return "${part("""{"alg":"HS256","typ":"JWT"}""")}.${part("""{"sub":"$name","exp":4102444800}""")}.${part("signed")}"
    }

    private fun line() = SupabaseLine("https://made-up.supabase.co", "sb_publishable_made_up", PretendService().engine, ME, sockets) { token }

    private suspend fun until(done: () -> Boolean) = withTimeout(5_000) { while (!done()) kotlinx.coroutines.delay(10) }

    @Test fun `it joins your own inbox, as you, and reads what comes`() = runBlocking {
        val line = line()
        val news = mutableListOf<String?>()
        val listening = launch { line.news.collect { synchronized(news) { news += it } } }
        withTimeout(5_000) {
            line.open()
            line.stands.first { it }
        }
        assertTrue(asked.single(), asked.single().startsWith("wss://made-up.supabase.co/realtime/v1/websocket"))
        val join = socket.told("phx_join").single()
        assertEquals("realtime:inbox:$ME", join.topic)
        assertEquals(JsonPrimitive(token), join.payload["access_token"])
        assertEquals(JsonPrimitive(true), join.payload["config"]!!.jsonObject["private"])
        fun tell(payload: String) = socket.says("""[null,null,"realtime:inbox:$ME","broadcast",{"type":"broadcast","event":"chat","payload":$payload}]""")
        tell("""{"conversation":"$CHAT","id":"x"}""")
        tell("""{"payload":{"conversation":"${CHAT.uppercase()}"}}""")
        tell("""{"conversation":"../../clubs"}""")
        tell("""{"conversation":{"a":1}}""")
        until { synchronized(news) { news.size == 4 } }
        assertEquals(listOf(CHAT, CHAT, null, null), news)
        listening.cancel()
        line.close()
        assertTrue(socket.gone)
        assertEquals("nothing of it is in the phone's log", emptyList<String>(), ShadowLog.getLogs().map { "${it.tag} ${it.msg}" }.filter { ME in it || "upabase" in it || CHAT in it })
    }

    @Test fun `a new sign-in goes to the line, and the same one doesn't`() = runBlocking {
        val line = line()
        withTimeout(5_000) { line.open(); line.stands.first { it } }
        assertTrue(line.renew())
        assertEquals(0, socket.told("access_token").size)
        token = token("two")
        assertTrue(line.renew())
        until { socket.told("access_token").size == 1 }
        assertEquals(JsonPrimitive(token), socket.told("access_token").single().payload["access_token"])
        token = null
        assertFalse(line.renew())
        line.close()
    }
}

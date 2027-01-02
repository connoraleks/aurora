@file:OptIn(SupabaseInternal::class)

package live.bookworms.app.data

import io.github.jan.supabase.annotations.SupabaseInternal
import io.github.jan.supabase.createSupabaseClient
import io.github.jan.supabase.logging.LogLevel
import io.github.jan.supabase.realtime.Realtime
import io.github.jan.supabase.realtime.RealtimeChannel
import io.github.jan.supabase.realtime.broadcast.BroadcastPayload
import io.github.jan.supabase.realtime.channel
import io.github.jan.supabase.realtime.realtime
import io.github.jan.supabase.realtime.websocket.RealtimeWebsocketFactory
import io.ktor.client.engine.HttpClientEngine
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.rules.WebLink

/** One live connection, for as long as it holds. */
internal interface Line {
    /** Whether news would arrive right now. */
    val stands: Flow<Boolean>

    /** The chat that has some, or null when it doesn't say which. */
    val news: Flow<String?>

    suspend fun open()

    /** Passes on a sign-in that was renewed. False when it's no longer yours. */
    suspend fun renew(): Boolean

    suspend fun close()
}

/**
 * Tells that a chat has news, and never what: whoever hears it asks. So nothing depends on it, and while there is no
 * connection it only says every half minute that something may have changed (ChatInbox in
 * ios/Aurora/Services/ChatAPI.swift). [connect] is null while nobody is signed in.
 */
internal class ChatSignal(private val connect: suspend () -> Line?) {
    /** The chat with news, or null for any of them. */
    fun heard(): Flow<String?> = channelFlow {
        while (true) {
            val line = connect()
            if (line == null) {
                delay(EVERY)
                continue
            }
            try {
                val hearing = launch { line.news.collect { send(it) } }
                val standing = launch { line.stands.collect { if (it) send(null) } }
                val opening = launch {
                    try {
                        line.open()
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        // It doesn't stand then, and the next look makes another.
                    }
                }
                do delay(EVERY) while (line.stands.first() && line.renew())
                listOf(hearing, standing, opening).forEach { it.cancel() }
            } finally {
                withContext(NonCancellable) { line.close() }
            }
            send(null)
        }
    }

    companion object {
        /** As often as the website and the iPhone app ask while nothing tells them. */
        val EVERY = 30.seconds
    }
}

/**
 * Your own inbox at the service ("Hear about your own messages" in the database): only you may listen to it. It has
 * a client to itself, because the library's connection keeps trying for as long as its client lives. [token] is your
 * sign-in as it is now, or null when that's no longer you.
 */
internal class SupabaseLine(address: String, key: String, engine: HttpClientEngine, me: String, sockets: RealtimeWebsocketFactory? = null, private val token: suspend () -> String?) : Line {
    private var last: String? = null
    private val client = createSupabaseClient(address, key) {
        httpEngine = engine
        // The library's own log names addresses and what came.
        defaultLogLevel = LogLevel.NONE
        install(Realtime) {
            accessToken = { token().also { last = it } }
            websocketFactory = sockets
        }
    }
    private val channel = client.channel("inbox:$me") { isPrivate = true }

    /** Filled from before the line is open: the library's own flow starts listening only a moment after somebody asks for it. */
    private val inbox = Channel<String?>(Channel.UNLIMITED).also { into ->
        channel.callbackManager.addBroadcastCallback("chat") { into.trySend((it.payload as? BroadcastPayload.Json)?.value?.let(::conversation)) }
    }

    override val stands: Flow<Boolean> = channel.status.map { it == RealtimeChannel.Status.SUBSCRIBED }
    override val news: Flow<String?> = inbox.receiveAsFlow()

    override suspend fun open() = channel.subscribe()

    override suspend fun renew(): Boolean {
        val now = token() ?: return false
        if (now != last) {
            last = now
            client.realtime.setAuth(now)
        }
        return true
    }

    override suspend fun close() = client.close()

    /** The signal's own words can sit one level deeper. */
    private fun conversation(payload: JsonElement): String? {
        val words = (payload as? JsonObject)?.let { it["payload"] as? JsonObject ?: it }
        return (words?.get("conversation") as? JsonPrimitive)?.takeIf { it.isString }?.content?.let(WebLink::idOf)
    }
}

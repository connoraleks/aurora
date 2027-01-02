@file:OptIn(SupabaseExperimental::class)

package live.bookworms.app.data

import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.annotations.SupabaseExperimental
import io.github.jan.supabase.auth.Auth
import io.github.jan.supabase.auth.FlowType
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.exception.AuthRestException
import io.github.jan.supabase.createSupabaseClient
import io.github.jan.supabase.exceptions.RestException
import io.github.jan.supabase.logging.LogLevel
import io.github.jan.supabase.postgrest.Postgrest
import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.storage.Storage
import io.github.jan.supabase.storage.resumable.MemoryResumableCache
import io.ktor.client.engine.HttpClientEngine
import java.io.File
import java.io.IOException
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.jsonArray
import live.bookworms.app.auth.Keys
import live.bookworms.app.auth.SealedFile
import live.bookworms.app.auth.SealedSession
import live.bookworms.app.auth.SealedVerifier

/**
 * The way to the service that every question goes through: who asks, what comes back when it goes
 * wrong, and how rows are read. [folder] holds the sealed sign-in. [fault] hears the kind and code
 * of what's broken, and of nothing else that goes wrong.
 */
internal class SupabaseDoor(private val url: String, private val key: String, folder: File, keys: Keys, private val engine: HttpClientEngine, followsTheApp: Boolean, private val fault: (type: String, code: String) -> Unit) {
    val json = Json { ignoreUnknownKeys = true; coerceInputValues = true }
    val saved = SealedSession(SealedFile(File(folder, "session"), keys))
    val verifier = SealedVerifier(SealedFile(File(folder, "browser"), keys))

    /** As the person signed in, and never as nobody: a question without a sign-in fails. */
    val client: SupabaseClient = createSupabaseClient(url, key) {
        httpEngine = engine
        // The library's own log names addresses and errors. Nothing personal goes to a log.
        defaultLogLevel = LogLevel.NONE
        requestTimeout = 15.seconds
        install(Auth) {
            flowType = FlowType.PKCE
            scheme = SCHEME
            host = HOST
            sessionManager = saved
            codeVerifierCache = verifier
            enableLifecycleCallbacks = followsTheApp
        }
        install(Postgrest) { requireValidSession = true }
        install(Storage) {
            requireValidSession = true
            // Pictures are small and go up in one piece, so nothing about them is noted on disk.
            resumable { cache = MemoryResumableCache() }
        }
    }

    /** For the one question asked before anybody is signed in. */
    val nobody: SupabaseClient = createSupabaseClient(url, key) {
        httpEngine = engine
        defaultLogLevel = LogLevel.NONE
        requestTimeout = 15.seconds
        install(Postgrest)
    }

    fun rows(answer: String): JsonArray = json.parseToJsonElement(answer).jsonArray

    /** One row this version can't read is left out, and the others stay. */
    inline fun <reified T> orNothing(row: JsonElement): T? = runCatching { json.decodeFromJsonElement<T>(row) }.getOrNull()

    /** The rows this version can read. When that's none of them, something is wrong, and it isn't "nothing there". */
    inline fun <reified T> readable(rows: JsonArray): List<T> {
        val read = rows.mapNotNull { orNothing<T>(it) }
        if (read.isEmpty() && rows.isNotEmpty()) throw unreadable("rows", "No row could be read")
        return read
    }

    fun unreadable(type: String, words: String): BackendError {
        fault(type, "unreadable")
        return BackendError(200, "unreadable", words)
    }

    /** The rows a change answers with say what was changed. None is the database's no: you may not, or it isn't there. */
    fun found(answer: String) {
        if (rows(answer).isEmpty()) throw notYours()
    }

    fun notYours() = BackendError(403, ClubCareBackend.NOT_YOURS, "It isn't yours to change, or it isn't there")

    /** One of the database's functions. They check for themselves that what you change is yours. */
    suspend fun call(name: String, params: JsonObject = JsonObject(emptyMap())): String = client.postgrest.rpc(name, params).data

    suspend fun call(name: String, vararg params: Pair<String, JsonElement>): String = call(name, JsonObject(mapOf(*params)))

    /**
     * Until it's known who is signed in, but only for so long. When the sign-in is about to run out
     * and there's no connection, the library tries for minutes before it says anything.
     */
    suspend fun settled() {
        withTimeoutOrNull(5.seconds) { client.auth.awaitInitialization() }
    }

    /** A live connection for whoever is signed in, or null for nobody. It ends with their sign-in. */
    suspend fun line(): Line? {
        settled()
        val me = client.auth.currentSessionOrNull()?.user?.id ?: return null
        return SupabaseLine(url, key, engine, me) { client.auth.currentSessionOrNull()?.takeIf { it.user?.id == me }?.accessToken }
    }

    /** Asks as the person signed in, once that is known. */
    suspend fun <T> signedIn(work: suspend (me: String) -> T): T = asked {
        settled()
        val now = client.auth.currentSessionOrNull()?.user?.id ?: throw BackendError(null, "no_session", "The sign-in couldn't be renewed yet")
        work(now)
    }

    /** Whatever goes wrong in [work], as one of the app's own errors. */
    suspend fun <T> asked(work: suspend () -> T): T = try {
        work()
    } catch (e: CancellationException) {
        throw e
    } catch (e: BackendError) {
        throw e
    } catch (e: UsernameTaken) {
        throw e
    } catch (e: PostgrestRestException) {
        fault("PostgrestError", e.code ?: "none")
        throw BackendError(e.statusCode, e.code.orEmpty(), e.error)
    } catch (e: RestException) {
        // A wrong code or password is no fault of ours.
        if (e !is AuthRestException) fault(e.javaClass.simpleName, "${e.statusCode}")
        throw BackendError(e.statusCode, e.error, e.description.orEmpty())
    } catch (e: IOException) {
        throw BackendError(null, "offline", "No answer")
    } catch (e: io.github.jan.supabase.auth.exception.SessionRequiredException) {
        throw BackendError(null, "no_session", "The sign-in couldn't be renewed yet")
    } catch (e: io.github.jan.supabase.auth.exception.TokenExpiredException) {
        throw BackendError(null, "no_session", "The sign-in couldn't be renewed yet")
    } catch (e: Exception) {
        // An answer this version can't read.
        throw unreadable(e.javaClass.simpleName, "The answer couldn't be read")
    }

    companion object {
        const val SCHEME = "aurora"
        const val HOST = "auth-callback"
    }
}

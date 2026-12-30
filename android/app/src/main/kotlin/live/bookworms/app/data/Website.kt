package live.bookworms.app.data

import android.os.LocaleList
import io.github.jan.supabase.auth.auth
import io.ktor.client.HttpClient
import io.ktor.client.engine.HttpClientEngine
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.plugins.timeout
import io.ktor.client.request.header
import io.ktor.client.request.parameter
import io.ktor.client.request.request
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsBytes
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpMethod
import io.ktor.http.content.ByteArrayContent
import io.ktor.http.isSuccess
import kotlin.time.Duration
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.BuildConfig

/** Up to three of the phone's languages, best first. */
internal fun phoneLanguages(): String = LocaleList.getDefault().let { all -> (0 until minOf(all.size(), 3)).joinToString(", ") { all[it].toLanguageTag() } }

/**
 * The website's own answers, for what it works out or looks up for both apps. It is asked as the
 * person signed in, and is never sent the project's key.
 */
internal class Website(private val door: SupabaseDoor, engine: HttpClientEngine, private val languages: () -> String) {
    private val client = HttpClient(engine) {
        // A sign-in isn't carried on to wherever a redirect points.
        followRedirects = false
        // The first look at a book waits for other libraries to answer.
        install(HttpTimeout) {
            connectTimeoutMillis = 15_000
            requestTimeoutMillis = 60_000
        }
    }

    /** Null when the website says there's no such thing. */
    suspend fun find(path: String, vararg query: Pair<String, String>): JsonElement? = try {
        ask(HttpMethod.Get, path, query).json()
    } catch (e: BackendError) {
        if (e.status == 404) null else throw e
    }

    /** [within] is how long an answer is worth waiting for, when that isn't the usual minute. */
    suspend fun get(path: String, vararg query: Pair<String, String>, within: Duration? = null): JsonElement = ask(HttpMethod.Get, path, query, within = within).json()

    /** A file, as it is. */
    suspend fun file(path: String): ByteArray = ask(HttpMethod.Get, path, emptyArray()).let { door.asked { it.bodyAsBytes() } }

    suspend fun post(path: String, body: JsonObject, within: Duration? = null): JsonElement =
        ask(HttpMethod.Post, path, emptyArray(), body.toString().encodeToByteArray(), ContentType.Application.Json, within).json()

    /** A picture it draws from what [body] says. */
    suspend fun picture(path: String, body: JsonObject): ByteArray =
        ask(HttpMethod.Post, path, emptyArray(), body.toString().encodeToByteArray(), ContentType.Application.Json).let { door.asked { it.bodyAsBytes() } }

    /** A file, as it is. */
    suspend fun post(path: String, file: ByteArray, vararg query: Pair<String, String>, within: Duration? = null): JsonElement =
        ask(HttpMethod.Post, path, query, file, ContentType.Application.OctetStream, within).json()

    private suspend fun ask(
        method: HttpMethod, path: String, query: Array<out Pair<String, String>>, body: ByteArray? = null, type: ContentType? = null, within: Duration? = null,
    ): HttpResponse = door.signedIn {
        suspend fun once() = client.request("${BuildConfig.WEBSITE}/api/v1/$path") {
            this.method = method
            query.forEach { (name, value) -> parameter(name, value) }
            header(HttpHeaders.Authorization, "Bearer ${token()}")
            header(HttpHeaders.AcceptLanguage, languages())
            if (within != null) timeout { requestTimeoutMillis = within.inWholeMilliseconds }
            if (body != null) setBody(ByteArrayContent(body, type))
        }
        var answer = once()
        if (answer.status.value == 401) {
            // The sign-in ran out on the way, or was ended elsewhere: once more with a new one.
            door.client.auth.refreshCurrentSession()
            answer = once()
        }
        if (!answer.status.isSuccess()) throw refused(answer)
        answer
    }

    private suspend fun HttpResponse.json(): JsonElement = door.asked { door.json.parseToJsonElement(bodyAsText()) }

    private fun token() = door.client.auth.currentAccessTokenOrNull() ?: throw BackendError(null, "no_session", "The sign-in couldn't be renewed yet")

    /** A sentence is for the reader; "not_found", "bad request" and the like are for the app. */
    private suspend fun refused(answer: HttpResponse): BackendError {
        val said = runCatching { door.json.parseToJsonElement(answer.bodyAsText()) as JsonObject }.getOrNull()
        // Some answers have the sentence beside the word for the app, others in its place.
        val words = (said?.get("message") ?: said?.get("error")) as? JsonPrimitive
        return BackendError(answer.status.value, "website", "The website said ${answer.status.value}", forReader = words?.content?.takeIf { ' ' in it && it.first().isUpperCase() })
    }
}

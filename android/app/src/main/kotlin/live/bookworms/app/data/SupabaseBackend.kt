@file:OptIn(SupabaseExperimental::class)

package live.bookworms.app.data

import android.net.Uri
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.annotations.SupabaseExperimental
import io.github.jan.supabase.auth.Auth
import io.github.jan.supabase.auth.FlowType
import io.github.jan.supabase.auth.OtpType
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.providers.Apple
import io.github.jan.supabase.auth.providers.Google
import io.github.jan.supabase.auth.providers.builtin.Email
import io.github.jan.supabase.auth.providers.builtin.OTP
import io.github.jan.supabase.auth.status.SessionStatus
import io.github.jan.supabase.auth.user.UserSession
import io.github.jan.supabase.createSupabaseClient
import io.github.jan.supabase.exceptions.RestException
import io.github.jan.supabase.logging.LogLevel
import io.github.jan.supabase.postgrest.Postgrest
import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import io.github.jan.supabase.storage.Storage
import io.github.jan.supabase.storage.resumable.MemoryResumableCache
import io.github.jan.supabase.storage.storage
import io.ktor.client.engine.HttpClientEngine
import io.ktor.client.engine.okhttp.OkHttp
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import java.io.File
import java.io.IOException
import java.time.Instant
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import live.bookworms.app.auth.Keys
import live.bookworms.app.auth.SealedFile
import live.bookworms.app.auth.SealedSession
import live.bookworms.app.auth.SealedVerifier
import live.bookworms.app.auth.Stored
import live.bookworms.rules.HeardFrom
import live.bookworms.rules.Reads

/**
 * The only file that knows Supabase's library. Every question runs under the same row-level
 * security as the website's and the iPhone app's.
 *
 * [folder] holds the sealed sign-in. [open] shows an address in the browser. [followsTheApp] stops
 * renewing the sign-in while the app is in the background.
 */
class SupabaseBackend(
    private val url: String,
    private val key: String,
    folder: File,
    keys: Keys,
    engine: HttpClientEngine = OkHttp.create(),
    private val open: (String) -> Unit,
    followsTheApp: Boolean = true,
) : Backend {
    private val json = Json { ignoreUnknownKeys = true; coerceInputValues = true }
    private val saved = SealedSession(SealedFile(File(folder, "session"), keys))
    private val verifier = SealedVerifier(SealedFile(File(folder, "browser"), keys))

    /** As the person signed in, and never as nobody: a question without a sign-in fails. */
    private val client: SupabaseClient = createSupabaseClient(url, key) {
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
    private val nobody: SupabaseClient = createSupabaseClient(url, key) {
        httpEngine = engine
        defaultLogLevel = LogLevel.NONE
        requestTimeout = 15.seconds
        install(Postgrest)
    }

    /** For what goes on when the screen that asked for it is gone. */
    private val background = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    /** The person signed out themselves, so the service didn't end it. True until the next sign-in. */
    @Volatile private var left = false

    override val session: StateFlow<Session> = combine(client.auth.sessionStatus, saved.stored) { status, stored ->
        when {
            status is SessionStatus.Authenticated -> status.session.shown()
            status is SessionStatus.NotAuthenticated -> Session.SignedOut(ended = status.isSignOut && !left)
            // Not asked yet, asking again, or no connection to ask: you are who the phone says.
            stored is Stored.Session -> stored.session.shown()
            // Not read yet, or just thrown away: which of the two ways out it was comes next.
            else -> Session.Loading
        }
    }.stateIn(background, SharingStarted.Eagerly, Session.Loading)

    private fun UserSession.shown(): Session {
        val user = user ?: return Session.SignedOut()
        return Session.SignedIn(user.id, user.email, user.userMetadata?.get("has_password")?.jsonPrimitive?.booleanOrNull == true)
    }

    // Signing in

    override suspend fun signInMethod(email: String): SignInMethod = asked {
        val method = nobody.postgrest.rpc("sign_in_method", buildJsonObject { put("p_email", email) }).data
        if (method.trim() == "\"password\"") SignInMethod.Password else SignInMethod.Code
    }

    override suspend fun signIn(email: String, password: String) = asked {
        client.auth.signInWith(Email) {
            this.email = email
            this.password = password
        }
        left = false
    }

    override suspend fun sendCode(email: String) = asked {
        client.auth.signInWith(OTP) {
            this.email = email
            createUser = true
        }
    }

    override suspend fun verify(email: String, code: String) = asked {
        client.auth.verifyEmailOtp(OtpType.Email.EMAIL, email = email, token = code)
        left = false
    }

    override suspend fun setPassword(password: String) = asked {
        client.auth.updateUser {
            this.password = password
            data { put("has_password", true) }
        }
        Unit
    }

    override suspend fun providers(): Providers = asked {
        val answer = nobody.httpClient.get("$url/auth/v1/settings") { header("apikey", key) }
        val external = (json.parseToJsonElement(answer.bodyAsText()) as? JsonObject)?.get("external") as? JsonObject
        fun on(name: String) = (external?.get(name))?.jsonPrimitive?.booleanOrNull == true
        Providers(apple = on("apple"), google = on("google"))
    }

    override suspend fun openProvider(provider: Provider) = asked {
        verifier.deleteCodeVerifier()
        val page = client.auth.getOAuthUrl(if (provider == Provider.Apple) Apple else Google, redirectUrl = "$SCHEME://$HOST")
        // The library writes the secret for the way back on its own time. Android may close the app
        // as soon as the browser is in front, so it has to be on disk first.
        withTimeoutOrNull(5.seconds) { verifier.awaitSaved() } ?: throw BackendError(200, "not_saved", "The phone couldn't keep the sign-in's secret")
        open(page)
    }

    override suspend fun returned(link: Uri) = asked {
        if (link.scheme != SCHEME || link.host != HOST) return@asked
        settled()
        if (session.value is Session.SignedIn) return@asked
        // The service puts an error after ? or after #.
        val parts = Uri.parse("$SCHEME://$HOST?" + listOfNotNull(link.encodedQuery, link.encodedFragment).joinToString("&"))
        val refused = parts.getQueryParameter("error") ?: parts.getQueryParameter("error_code")
        if (refused != null) {
            verifier.deleteCodeVerifier()
            throw BackendError(400, if (refused == "access_denied") BackendError.CANCELED else refused, "The browser came back with $refused")
        }
        val code = parts.getQueryParameter("code") ?: return@asked
        if (verifier.loadCodeVerifier() == null) throw BackendError(400, "no_verifier", "This phone didn't ask for that sign-in")
        client.auth.exchangeCodeForSession(code)
        left = false
    }

    override suspend fun signOut() {
        left = true
        val token = (saved.stored.value as? Stored.Session)?.session?.accessToken
        // The phone forgets first, and all the way: after this nothing can bring the sign-in back.
        withContext(NonCancellable) {
            client.auth.stopAutoRefreshForCurrentSession()
            client.auth.clearSession()
        }
        if (token != null) background.launch { giveUp(token) }
    }

    /** Tells the service this sign-in is over, only this phone's, as on the website. Without a connection it just runs out. */
    private suspend fun giveUp(token: String) {
        try {
            nobody.httpClient.post("$url/auth/v1/logout?scope=local") {
                header("apikey", key)
                header(HttpHeaders.Authorization, "Bearer $token")
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
        }
    }

    // Your profile

    override suspend fun isOnboarded(): Boolean = signedIn { me ->
        val rows = rows(client.from("profiles").select(Columns.raw("onboarded_at")) { filter { eq("id", me) } }.data)
        val row = rows.firstOrNull() as? JsonObject ?: throw BackendError(404, "no_profile", "No profile")
        row["onboarded_at"]?.jsonPrimitive?.let { it.isString } == true
    }

    override suspend fun me(): Me? = signedIn { me ->
        rows(client.from("profiles").select(Columns.raw("display_name, username, avatar_url")) { filter { eq("id", me) } }.data).firstOrNull()?.let { json.decodeFromJsonElement<Me>(it) }
    }

    override suspend fun completeProfile(username: String, displayName: String) = signedIn { me ->
        val profile = buildJsonObject {
            put("username", username)
            put("display_name", displayName)
            put("onboarded_at", Instant.now().toString())
        }
        try {
            client.from("profiles").update(profile) { filter { eq("id", me) } }
        } catch (e: PostgrestRestException) {
            throw if (e.code == "23505") UsernameTaken() else e
        }
        Unit
    }

    override suspend fun saveHeardFrom(answer: HeardFrom) = signedIn { me ->
        val row = buildJsonObject {
            put("user_id", me)
            put("heard_from", answer.key)
            put("answered_at", Instant.now().toString())
        }
        client.from("signup_answers").upsert(row) { onConflict = "user_id" }
        Unit
    }

    override suspend fun setAvatar(name: String, png: ByteArray) = signedIn { me ->
        val pictures = client.storage.from("avatars")
        pictures.upload("$me/$name", png) { contentType = ContentType.Image.PNG }
        val address = pictures.publicUrl("$me/$name")
        client.from("profiles").update(buildJsonObject { put("avatar_url", address) }) { filter { eq("id", me) } }
        // An older file left behind bothers nobody.
        try {
            val older = pictures.list(me).map { it.name }.filter { it != name }
            if (older.isNotEmpty()) pictures.delete(older.map { "$me/$it" })
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
        }
    }

    // Your books and theme

    override suspend fun library(): List<ShelfRow> = signedIn { me ->
        val columns = Columns.raw("${Reads.MY_SHELF_COLUMNS}, book:books(${Reads.SHELF_BOOK_COLUMNS})")
        val answer = client.from("user_books").select(columns) {
            filter { eq("user_id", me) }
            order("updated_at", Order.DESCENDING)
        }
        val rows = rows(answer.data)
        val books = rows.mapNotNull<_, ShelfRow>(::orNothing)
        if (books.isEmpty() && rows.isNotEmpty()) throw BackendError(200, "unreadable", "No book could be read")
        books
    }

    override suspend fun look(): Look = signedIn { me ->
        rows(client.from("user_settings").select(Columns.raw(Reads.SETTINGS_COLUMNS)) { filter { eq("user_id", me) } }.data)
            .firstOrNull()?.let { json.decodeFromJsonElement<Look>(it) } ?: Look()
    }

    override suspend fun pageTheme(): SavedTheme? = signedIn { me ->
        rows(client.from("profile_pages").select(Columns.raw(Reads.PAGE_THEME_COLUMNS)) { filter { eq("user_id", me) } }.data)
            .firstOrNull()?.let { json.decodeFromJsonElement<SavedTheme>(it) }
    }

    override suspend fun glowBooks(userId: String): List<GlowBook> = signedIn {
        val space = json.parseToJsonElement(client.postgrest.rpc("profile_space", buildJsonObject { put("p_user", userId) }).data) as? JsonObject
        val top = (space?.get("top_books") as? JsonArray).orEmpty().mapNotNull { orNothing<GlowBook>(it) }
        (listOfNotNull(space?.get("theme_book")?.let { orNothing<GlowBook>(it) }) + top).distinctBy { it.id }
    }

    private fun rows(answer: String): JsonArray = json.parseToJsonElement(answer).jsonArray

    /** One row this version can't read is left out, and the others stay. */
    private inline fun <reified T> orNothing(row: JsonElement): T? = runCatching { json.decodeFromJsonElement<T>(row) }.getOrNull()

    /**
     * Until it's known who is signed in, but only for so long. When the sign-in is about to run out
     * and there's no connection, the library tries for minutes before it says anything.
     */
    private suspend fun settled() {
        withTimeoutOrNull(5.seconds) { client.auth.awaitInitialization() }
    }

    /** Asks as the person signed in, once that is known. */
    private suspend fun <T> signedIn(work: suspend (me: String) -> T): T = asked {
        settled()
        val now = client.auth.currentSessionOrNull()?.user?.id ?: throw BackendError(null, "no_session", "The sign-in couldn't be renewed yet")
        work(now)
    }

    /** Whatever goes wrong in [work], as one of the app's own errors. */
    private suspend fun <T> asked(work: suspend () -> T): T = try {
        work()
    } catch (e: CancellationException) {
        throw e
    } catch (e: BackendError) {
        throw e
    } catch (e: UsernameTaken) {
        throw e
    } catch (e: PostgrestRestException) {
        throw BackendError(e.statusCode, e.code.orEmpty(), e.error)
    } catch (e: RestException) {
        throw BackendError(e.statusCode, e.error, e.description.orEmpty())
    } catch (e: IOException) {
        throw BackendError(null, "offline", "No answer")
    } catch (e: io.github.jan.supabase.auth.exception.SessionRequiredException) {
        throw BackendError(null, "no_session", "The sign-in couldn't be renewed yet")
    } catch (e: io.github.jan.supabase.auth.exception.TokenExpiredException) {
        throw BackendError(null, "no_session", "The sign-in couldn't be renewed yet")
    } catch (e: Exception) {
        // An answer this version can't read.
        throw BackendError(200, "unreadable", "The answer couldn't be read")
    }

    private companion object {
        const val SCHEME = "aurora"
        const val HOST = "auth-callback"
    }
}

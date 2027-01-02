@file:OptIn(SupabaseExperimental::class)

package live.bookworms.app.data

import android.net.Uri
import io.github.jan.supabase.annotations.SupabaseExperimental
import io.github.jan.supabase.auth.OtpType
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.providers.Apple
import io.github.jan.supabase.auth.providers.Google
import io.github.jan.supabase.auth.providers.builtin.Email
import io.github.jan.supabase.auth.providers.builtin.OTP
import io.github.jan.supabase.auth.status.SessionStatus
import io.github.jan.supabase.auth.user.UserSession
import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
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
import java.time.Instant
import kotlin.time.Duration.Companion.seconds
import kotlin.time.toJavaInstant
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
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import live.bookworms.app.auth.Keys
import live.bookworms.app.auth.Stored
import live.bookworms.rules.HeardFrom
import live.bookworms.rules.Reads

/**
 * The service, through Supabase's library: signing in and your profile here, books in
 * [SupabaseBooks], finding them in [SupabaseFinding], your library as a whole in
 * [SupabaseLibrary], the shelves you make in [SupabaseShelves], your numbers in [SupabaseStats],
 * your settings in [SupabaseAccount], your look in [SupabaseTheme], what's new in the app in
 * [SupabaseNews] and for you in [SupabaseNotifications], other readers in [SupabasePeople], what
 * they do in [SupabaseActivity] and achievements in [SupabaseTrophies].
 * Only the Supabase files know that library. Every question runs under the same row-level security as
 * the website's and the iPhone app's.
 */
class SupabaseBackend private constructor(private val door: SupabaseDoor, website: Website, private val url: String, private val key: String, private val open: (String) -> Unit) :
    Backend, BookBackend by SupabaseBooks(door, website), FindBackend by SupabaseFinding(door, website),
    LibraryBackend by SupabaseLibrary(door, website), ShelvesBackend by SupabaseShelves(door), StacksBackend by SupabaseStacks(door, website),
    StatsBackend by SupabaseStats(door, website), GoalsBackend by SupabaseGoals(door), PicturesBackend by SupabasePictures(door, website), QuotesBackend by SupabaseQuotes(door),
    AccountBackend by SupabaseAccount(door, website), ThemeBackend by SupabaseTheme(door), NewsBackend by SupabaseNews(door, website), PeopleBackend by SupabasePeople(door),
    ActivityBackend by SupabaseActivity(door), TrophyBackend by SupabaseTrophies(door), MyPageBackend by SupabaseMyPage(door), ClubsBackend by SupabaseClubs(door), ClubCareBackend by SupabaseClubCare(door), ClubBooksBackend by SupabaseClubBooks(door), DiscussionBackend by SupabaseDiscussion(door), MeetingsBackend by SupabaseMeetings(door),
    PollsBackend by SupabasePolls(door), WishlistsBackend by SupabaseWishlists(door, website), RoundsBackend by SupabaseRounds(door),
    ClubLibraryBackend by SupabaseClubLibrary(door, website), ClubGoalsBackend by SupabaseClubGoals(door), LeagueBackend by SupabaseLeague(door), FriendNotesBackend by SupabaseFriendNotes(door),
    BuddyReadsBackend by SupabaseBuddyReads(door),
    LendingBackend by SupabaseLending(door), SharedShelvesBackend by SupabaseSharedShelves(door),
    NotificationsBackend by SupabaseNotifications(door), ChatBackend by SupabaseChat(door) {

    /**
     * [folder] holds the sealed sign-in. [open] shows an address in the browser. [languages] are the
     * phone's, best first, as a browser would send them. [followsTheApp] stops renewing the sign-in
     * while the app is in the background. [fault] hears of what's broken (SupabaseDoor).
     */
    constructor(
        url: String,
        key: String,
        folder: File,
        keys: Keys,
        engine: HttpClientEngine = OkHttp.create(),
        open: (String) -> Unit,
        languages: () -> String = ::phoneLanguages,
        followsTheApp: Boolean = true,
        fault: (type: String, code: String) -> Unit = { _, _ -> },
    ) : this(SupabaseDoor(url, key, folder, keys, engine, followsTheApp, fault), engine, url, key, open, languages)

    private constructor(door: SupabaseDoor, engine: HttpClientEngine, url: String, key: String, open: (String) -> Unit, languages: () -> String) :
        this(door, Website(door, engine, languages), url, key, open)

    private val client = door.client
    private val nobody = door.nobody
    private val saved = door.saved
    private val verifier = door.verifier
    private val json = door.json

    /** For what goes on when the screen that asked for it is gone. */
    private val background = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    override val session: StateFlow<Session> = combine(client.auth.sessionStatus, saved.stored) { status, stored ->
        when {
            stored == Stored.Left -> Session.SignedOut(ended = false)
            status is SessionStatus.Authenticated -> status.session.shown()
            // Not asked yet, asking again, or no connection to ask: you are who the phone says.
            stored is Stored.Session -> stored.session.shown()
            status is SessionStatus.NotAuthenticated -> Session.SignedOut(ended = status.isSignOut)
            // Not read yet, or just thrown away: which of the two ways out it was comes next.
            else -> Session.Loading
        }
    }.stateIn(background, SharingStarted.Eagerly, Session.Loading)

    private fun UserSession.shown(): Session {
        val user = user ?: return Session.SignedOut()
        return Session.SignedIn(user.id, user.email, user.userMetadata?.get("has_password")?.jsonPrimitive?.booleanOrNull == true, user.createdAt?.toJavaInstant())
    }

    // Signing in

    override suspend fun signInMethod(email: String): SignInMethod = door.asked {
        val method = nobody.postgrest.rpc("sign_in_method", buildJsonObject { put("p_email", email) }).data
        if (method.trim() == "\"password\"") SignInMethod.Password else SignInMethod.Code
    }

    // Each of these waits until the phone has read what it kept, or that could end after it and undo it.

    override suspend fun signIn(email: String, password: String) = door.asked {
        door.settled()
        saved.signsIn()
        client.auth.signInWith(Email) {
            this.email = email
            this.password = password
        }
    }

    override suspend fun sendCode(email: String) = door.asked {
        client.auth.signInWith(OTP) {
            this.email = email
            createUser = true
        }
    }

    override suspend fun verify(email: String, code: String) = door.asked {
        door.settled()
        saved.signsIn()
        client.auth.verifyEmailOtp(OtpType.Email.EMAIL, email = email, token = code)
        Unit
    }

    override suspend fun setPassword(password: String) = door.asked {
        client.auth.updateUser {
            this.password = password
            data { put("has_password", true) }
        }
        Unit
    }

    override suspend fun providers(): Providers = door.asked {
        val answer = nobody.httpClient.get("$url/auth/v1/settings") { header("apikey", key) }
        val external = (json.parseToJsonElement(answer.bodyAsText()) as? JsonObject)?.get("external") as? JsonObject
        fun on(name: String) = (external?.get(name))?.jsonPrimitive?.booleanOrNull == true
        Providers(apple = on("apple"), google = on("google"))
    }

    override suspend fun openProvider(provider: Provider) = door.asked {
        verifier.deleteCodeVerifier()
        val page = client.auth.getOAuthUrl(if (provider == Provider.Apple) Apple else Google, redirectUrl = "${SupabaseDoor.SCHEME}://${SupabaseDoor.HOST}")
        // The library writes the secret for the way back on its own time. Android may close the app
        // as soon as the browser is in front, so it has to be on disk first.
        withTimeoutOrNull(5.seconds) { verifier.awaitSaved() } ?: throw BackendError(200, "not_saved", "The phone couldn't keep the sign-in's secret")
        open(page)
    }

    override suspend fun returned(link: Uri) = door.asked {
        if (link.scheme != SupabaseDoor.SCHEME || link.host != SupabaseDoor.HOST) return@asked
        door.settled()
        if (session.value is Session.SignedIn) return@asked
        // The service puts an error after ? or after #.
        val parts = Uri.parse("${SupabaseDoor.SCHEME}://${SupabaseDoor.HOST}?" + listOfNotNull(link.encodedQuery, link.encodedFragment).joinToString("&"))
        val refused = parts.getQueryParameter("error") ?: parts.getQueryParameter("error_code")
        if (refused != null) {
            verifier.deleteCodeVerifier()
            throw BackendError(400, if (refused == "access_denied") BackendError.CANCELED else refused, "The browser came back with $refused")
        }
        val code = parts.getQueryParameter("code") ?: return@asked
        if (verifier.loadCodeVerifier() == null) throw BackendError(400, "no_verifier", "This phone didn't ask for that sign-in")
        saved.signsIn()
        client.auth.exchangeCodeForSession(code)
    }

    override suspend fun signOut() {
        val token = (saved.stored.value as? Stored.Session)?.session?.accessToken
        // The phone forgets first, and all the way, also when the screen that asked is gone.
        withContext(NonCancellable) {
            saved.out()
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

    override suspend fun isOnboarded(): Boolean = door.signedIn { me ->
        val rows = door.rows(client.from("profiles").select(Columns.raw("onboarded_at")) { filter { eq("id", me) } }.data)
        val row = rows.firstOrNull() as? JsonObject ?: throw BackendError(404, BackendError.NO_PROFILE, "No profile")
        row["onboarded_at"]?.jsonPrimitive?.let { it.isString } == true
    }

    override suspend fun me(): Me? = door.signedIn { me ->
        door.rows(client.from("profiles").select(Columns.raw("display_name, username, avatar_url, filter_profanity")) { filter { eq("id", me) } }.data).firstOrNull()?.let { json.decodeFromJsonElement<Me>(it) }
    }

    override suspend fun completeProfile(username: String, displayName: String) = door.signedIn { me ->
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

    override suspend fun saveHeardFrom(answer: HeardFrom) = door.signedIn { me ->
        val row = buildJsonObject {
            put("user_id", me)
            put("heard_from", answer.key)
            put("answered_at", Instant.now().toString())
        }
        client.from("signup_answers").upsert(row) { onConflict = "user_id" }
        Unit
    }

    override suspend fun setAvatar(file: OwnPicture?): String? = door.signedIn { me ->
        val pictures = client.storage.from("avatars")
        val address = file?.let {
            pictures.upload("$me/${it.name}", it.bytes) { contentType = ContentType.parse(it.type) }
            pictures.publicUrl("$me/${it.name}")
        }
        client.from("profiles").update(buildJsonObject { put("avatar_url", address) }) { filter { eq("id", me) } }
        // An older file left behind bothers nobody.
        try {
            val older = pictures.list(me).map { it.name }.filter { it != file?.name }
            if (older.isNotEmpty()) pictures.delete(older.map { "$me/$it" })
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
        }
        address
    }

    // Your books

    override suspend fun library(): List<ShelfRow> = door.signedIn { me ->
        val columns = Columns.raw("${Reads.MY_SHELF_COLUMNS}, book:books(${Reads.SHELF_BOOK_COLUMNS})")
        val answer = client.from("user_books").select(columns) {
            filter { eq("user_id", me) }
            order("updated_at", Order.DESCENDING)
        }
        door.readable(door.rows(answer.data))
    }
}

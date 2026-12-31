package live.bookworms.app.data

import android.net.Uri
import android.os.Looper
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.ProcessLifecycleOwner
import io.ktor.client.engine.mock.MockEngine
import io.ktor.client.engine.mock.MockRequestHandleScope
import io.ktor.client.engine.mock.respond
import io.ktor.client.engine.mock.toByteArray
import io.ktor.client.request.HttpRequestData
import io.ktor.client.request.HttpResponseData
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.headersOf
import java.io.File
import java.io.IOException
import kotlin.time.Clock
import kotlin.time.Duration
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.minutes
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.HeardFrom
import live.bookworms.rules.Reads
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf

internal const val ME = "11111111-1111-4111-8111-111111111111"

/** The service's side of a test: answers by path, and what it was asked. */
class PretendService {
    class Asked(val request: HttpRequestData, val body: String) {
        val path: String = request.url.encodedPath
        fun param(name: String): String? = request.url.parameters[name]
        val bearer: String? = request.headers[HttpHeaders.Authorization]
        val type: String? = request.body.contentType?.toString()
    }

    val asked = mutableListOf<Asked>()
    var offline = false

    /** A request with this in its line never gets an answer. */
    var silentOn: String? = null
    private val answers = linkedMapOf<String, Pair<Int, String>>()

    /** The answer for every request whose "METHOD path?query" has [part] in it; the latest rule wins. */
    fun answer(part: String, body: String, status: Int = 200) {
        answers.remove(part)
        answers[part] = status to body
    }

    private val lost = mutableMapOf<String, Int>()

    /** Requests with this in their line get no answer once [after] of them were answered. */
    fun fail(part: String, after: Int) {
        lost[part] = after
    }

    fun asked(part: String): List<Asked> = synchronized(asked) { asked.filter { part in line(it.request) } }

    private fun line(request: HttpRequestData) = "${request.method.value} ${request.url.encodedPath}?${request.url.encodedQuery}"

    val engine = MockEngine { request -> reply(request) }

    private suspend fun MockRequestHandleScope.reply(request: HttpRequestData): HttpResponseData {
        val body = request.body.toByteArray().toString(Charsets.ISO_8859_1)
        synchronized(asked) { asked += Asked(request, body) }
        if (offline || lost.any { (part, after) -> part in line(request) && asked(part).size > after }) throw IOException("no network")
        if (silentOn?.let { it in line(request) } == true) awaitCancellation()
        val (status, text) = answers.entries.lastOrNull { it.key in line(request) }?.value ?: (404 to """{"message":"no answer for ${line(request)}"}""")
        return respond(text, HttpStatusCode.fromValue(status), headersOf(HttpHeaders.ContentType, "application/json"))
    }

    companion object {
        fun session(user: String = ME, password: Boolean = false, email: String = "sam@example.com", token: String = "access-1", refresh: String = "refresh-1") =
            """{"access_token":"$token","refresh_token":"$refresh","expires_in":3600,"token_type":"bearer",
               "user":{"id":"$user","aud":"authenticated","email":"$email","user_metadata":{"has_password":$password}}}"""
    }
}

@RunWith(RobolectricTestRunner::class)
class SupabaseBackendTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()
    private val keys = TestKeys()
    private val opened = mutableListOf<String>()

    private fun backend(followsTheApp: Boolean = false): SupabaseBackend = SupabaseBackend(
        url = "https://made-up.supabase.co",
        key = "sb_publishable_made_up",
        folder = folder.root,
        keys = keys,
        engine = service.engine,
        open = { opened += it },
        followsTheApp = followsTheApp,
    )

    private suspend fun Backend.waitFor(what: (Session) -> Boolean): Session = withTimeout(5_000) { session.first(what) }

    private suspend fun signedIn(): SupabaseBackend {
        service.answer("token?grant_type=password", PretendService.session())
        return backend().also {
            it.signIn("sam@example.com", "password1")
            it.waitFor { s -> s is Session.SignedIn }
        }
    }

    private suspend fun failure(work: suspend () -> Unit): Throwable {
        try {
            work()
        } catch (e: Throwable) {
            return e
        }
        fail("It should have failed")
        error("")
    }

    // Signing in

    @Test fun `a phone without a sign-in is signed out, with no reason`() = runBlocking {
        assertEquals(Session.SignedOut(ended = false), backend().waitFor { it != Session.Loading })
    }

    @Test fun `asks how to sign in as nobody, with the publishable key`() = runBlocking {
        service.answer("rpc/sign_in_method", "\"password\"")
        assertEquals(SignInMethod.Password, backend().signInMethod("sam@example.com"))
        assertEquals("""{"p_email":"sam@example.com"}""", service.asked("rpc/sign_in_method").single().body)
        assertEquals("sb_publishable_made_up", service.asked("rpc/sign_in_method").single().request.headers["apikey"])
        service.answer("rpc/sign_in_method", "\"code\"")
        assertEquals(SignInMethod.Code, backend().signInMethod("sam@example.com"))
    }

    @Test fun `a password signs in, and the app still knows you after it was closed`() = runBlocking {
        signedIn()
        assertEquals(Session.SignedIn(ME, "sam@example.com", hasPassword = false), backend().waitFor { it != Session.Loading })
    }

    @Test fun `a wrong password says so with its status`() = runBlocking {
        service.answer("token?grant_type=password", """{"code":400,"error_code":"invalid_credentials","msg":"Invalid login credentials"}""", 400)
        val error = failure { backend().signIn("sam@example.com", "nope") } as BackendError
        assertEquals(400, error.status)
        assertEquals("invalid_credentials", error.code)
    }

    @Test fun `a code is asked for by email, makes an account when there is none, and signs in`() = runBlocking {
        service.answer("auth/v1/otp", "{}")
        service.answer("auth/v1/verify", PretendService.session())
        val backend = backend()
        backend.sendCode("sam@example.com")
        assertTrue(""""create_user":true""" in service.asked("auth/v1/otp").single().body)
        backend.verify("sam@example.com", "123456")
        assertTrue(service.asked("auth/v1/verify").single().body.let { """"type":"email"""" in it && """"token":"123456"""" in it })
        assertEquals(ME, (backend.waitFor { it is Session.SignedIn } as Session.SignedIn).userId)
    }

    @Test fun `a new password is saved with the note that there is one`() = runBlocking {
        val backend = signedIn()
        service.answer("PUT /auth/v1/user", """{"id":"$ME","aud":"authenticated","email":"sam@example.com","user_metadata":{"has_password":true}}""")
        backend.setPassword("a new password")
        val body = service.asked("PUT /auth/v1/user").single().body
        assertTrue(body, """"password":"a new password"""" in body && """"has_password":true""" in body)
        assertTrue((backend.waitFor { it is Session.SignedIn && it.hasPassword } as Session.SignedIn).hasPassword)
    }

    @Test fun `a weak password keeps its code`() = runBlocking {
        val backend = signedIn()
        service.answer("PUT /auth/v1/user", """{"code":422,"error_code":"weak_password","msg":"Password is too weak","weak_password":{"reasons":["pwned"]}}""", 422)
        assertEquals(BackendError.WEAK_PASSWORD, (failure { backend.setPassword("password") } as BackendError).code)
    }

    // Google and Apple

    @Test fun `asks which buttons to show`() = runBlocking {
        service.answer("auth/v1/settings", """{"external":{"apple":true,"google":false,"email":true}}""")
        assertEquals(Providers(apple = true, google = false), backend().providers())
    }

    @Test fun `Google opens in the browser and the answer signs in, even after the app was closed`() = runBlocking {
        backend().openProvider(Provider.Google)
        val page = Uri.parse(opened.single())
        assertEquals("google", page.getQueryParameter("provider"))
        assertEquals("aurora://auth-callback", page.getQueryParameter("redirect_to"))
        assertEquals("s256", page.getQueryParameter("code_challenge_method")?.lowercase())

        service.answer("token?grant_type=pkce", PretendService.session())
        val again = backend()
        again.returned(Uri.parse("aurora://auth-callback?code=abc"))
        val body = service.asked("token?grant_type=pkce").single().body
        assertTrue(body, """"auth_code":"abc"""" in body && """"code_verifier":"""" in body)
        assertEquals(ME, (again.waitFor { it is Session.SignedIn } as Session.SignedIn).userId)
    }

    @Test fun `saying no in the browser is canceled`() = runBlocking {
        for (link in listOf("aurora://auth-callback?error=access_denied&error_description=no", "aurora://auth-callback#error=access_denied")) {
            assertEquals(BackendError.CANCELED, (failure { backend().returned(Uri.parse(link)) } as BackendError).code)
        }
    }

    @Test fun `an answer nobody asked for is an error, not a crash`() = runBlocking {
        assertTrue(failure { backend().returned(Uri.parse("aurora://auth-callback?code=abc")) } is BackendError)
        assertTrue(service.asked("grant_type=pkce").isEmpty())
    }

    @Test fun `a link while signed in changes nothing`() = runBlocking {
        val backend = signedIn()
        backend.returned(Uri.parse("aurora://auth-callback?code=abc"))
        backend.returned(Uri.parse("aurora://auth-callback?error=access_denied"))
        assertTrue(service.asked("grant_type=pkce").isEmpty())
        assertTrue(backend.session.value is Session.SignedIn)
    }

    @Test fun `a link from somewhere else is ignored`() = runBlocking {
        backend().returned(Uri.parse("aurora://books/1?code=abc"))
        assertTrue(service.asked.isEmpty())
    }

    // Staying signed in, and signing out

    /** The access token ran out while the app was closed, or has only [left] to go. */
    private fun age(left: Duration = -5.hours) = runBlocking {
        val file = File(folder.root, "session")
        val sealed = live.bookworms.app.auth.SealedFile(file, keys)
        val json = kotlinx.serialization.json.Json.parseToJsonElement(sealed.read()!!) as kotlinx.serialization.json.JsonObject
        val old = (Clock.System.now() + left).toString()
        sealed.write(kotlinx.serialization.json.JsonObject(json + ("expiresAt" to kotlinx.serialization.json.JsonPrimitive(old))).toString())
    }

    @Test fun `an old sign-in without a connection stays signed in`() = runBlocking {
        signedIn()
        age()
        service.offline = true
        val backend = backend()
        assertEquals(ME, (backend.waitFor { it != Session.Loading } as Session.SignedIn).userId)
        // And a question then is "no connection", never an answer meant for nobody.
        val error = failure { backend.library() } as BackendError
        assertTrue(error.isOffline)
        assertTrue(service.asked("user_books").isEmpty())
        assertTrue(backend.session.value is Session.SignedIn)
    }

    /** The library then asks for a new one, again and again, and says nothing until the old one runs out. */
    @Test fun `a sign-in about to run out, without a connection, is no reason to wait`() = runBlocking {
        signedIn()
        age(left = 10.minutes)
        service.offline = true
        // As in the app. Without it the library gives up on the sign-in after the first try.
        val backend = backend(followsTheApp = true)
        assertEquals(ME, (backend.waitFor { it != Session.Loading } as Session.SignedIn).userId)
        val error = withTimeout(8_000) { failure { backend.library() } } as BackendError
        assertTrue(error.isOffline)
        withTimeout(8_000) { backend.returned(Uri.parse("aurora://auth-callback?code=c")) }
        assertTrue(backend.session.value is Session.SignedIn)
    }

    @Test fun `a sign-in the service refuses to renew has ended`() = runBlocking {
        signedIn()
        age()
        service.answer("grant_type=refresh_token", """{"code":400,"error_code":"refresh_token_not_found","msg":"Invalid Refresh Token"}""", 400)
        val backend = backend()
        assertEquals(Session.SignedOut(ended = true), backend.waitFor { it is Session.SignedOut })
        assertFalse(File(folder.root, "session").exists())
    }

    @Test fun `a sign-in is renewed when it ran out`() = runBlocking {
        signedIn()
        age()
        service.answer("grant_type=refresh_token", PretendService.session(token = "access-2", refresh = "refresh-2"))
        service.answer("/user_books", "[]")
        backend().library()
        assertEquals("Bearer access-2", service.asked("/user_books").single().bearer)
    }

    @Test fun `signing out leaves nothing on the phone, connected or not`() = runBlocking {
        for (offline in listOf(false, true)) {
            service.offline = false
            service.answer("auth/v1/logout", "")
            val backend = signedIn()
            service.offline = offline
            backend.signOut()
            assertEquals(Session.SignedOut(ended = false), backend.waitFor { it is Session.SignedOut })
            assertEquals(emptyList<File>(), folder.root.walk().filter { it.isFile }.toList())
        }
    }

    @Test fun `the service is told, for this phone only, and nobody waits for its answer`() = runBlocking {
        val backend = signedIn()
        service.silentOn = "auth/v1/logout"
        withTimeout(2_000) { backend.signOut() }
        assertFalse(File(folder.root, "session").exists())
        withTimeout(5_000) { while (service.asked("auth/v1/logout").isEmpty()) delay(5) }
        val told = service.asked("auth/v1/logout").single()
        // Your other devices stay signed in.
        assertEquals("local", told.param("scope"))
        assertEquals("Bearer access-1", told.bearer)
        assertEquals("sb_publishable_made_up", told.request.headers["apikey"])
    }

    /**
     * The library starts watching for the app to come to the front only once its work on the sign-in
     * ends, which signing out does. It then finds the app in front, and reads the sign-in again.
     */
    @Test fun `the library doesn't sign you back in while you sign out`() {
        keys.takes = 20
        val inFront = ProcessLifecycleOwner.get().lifecycle as LifecycleRegistry
        inFront.currentState = Lifecycle.State.STARTED
        val work = CoroutineScope(Dispatchers.Default).async {
            repeat(40) {
                signedIn()
                service.answer("auth/v1/logout", "")
                service.answer("/user_books", "[]")
                // As after the app was closed and opened again.
                val backend = backend(followsTheApp = true)
                backend.waitFor { it is Session.SignedIn }
                backend.library()
                delay(50)
                backend.signOut()
                backend.waitFor { it is Session.SignedOut }
                // Long enough for the library to have read the sign-in again.
                delay(100)
                assertEquals("Time ${it + 1}", Session.SignedOut(ended = false), backend.session.value)
                assertFalse(File(folder.root, "session").exists())
            }
        }
        // The app's own thread goes on meanwhile.
        while (!work.isCompleted) {
            shadowOf(Looper.getMainLooper()).idle()
        }
        inFront.currentState = Lifecycle.State.CREATED
        runBlocking { work.await() }
    }

    @Test fun `signing out is finished when the screen that asked is gone`() = runBlocking {
        val backend = signedIn()
        service.silentOn = "auth/v1/logout"
        launch(start = CoroutineStart.UNDISPATCHED) { backend.signOut() }.cancel()
        backend.waitFor { it is Session.SignedOut }
        assertFalse(File(folder.root, "session").exists())
        assertEquals(Session.SignedOut(ended = false), backend().waitFor { it != Session.Loading })
    }

    // Your profile

    @Test fun `whether you're set up`() = runBlocking {
        val backend = signedIn()
        service.answer("/profiles", """[{"onboarded_at":null}]""")
        assertFalse(backend.isOnboarded())
        service.answer("/profiles", """[{"onboarded_at":"2026-12-29T00:00:00Z"}]""")
        assertTrue(backend.isOnboarded())
        assertEquals("eq.$ME", service.asked("/profiles").first().param("id"))
        assertEquals("Bearer access-1", service.asked("/profiles").first().bearer)
    }

    @Test fun `your name and picture`() = runBlocking {
        val backend = signedIn()
        service.answer("/profiles", """[{"display_name":"Sam","username":"sam","avatar_url":null}]""")
        assertEquals(Me("Sam", "sam", null), backend.me())
        service.answer("/profiles", "[]")
        assertNull(backend.me())
    }

    @Test fun `setting up saves the name and username, and says when one is taken`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/profiles", "")
        backend.completeProfile("sam", "Sam")
        val asked = service.asked("PATCH /rest/v1/profiles").single()
        assertEquals("eq.$ME", asked.param("id"))
        assertTrue(asked.body, """"username":"sam"""" in asked.body && """"display_name":"Sam"""" in asked.body && """"onboarded_at":"20""" in asked.body)
        service.answer("PATCH /rest/v1/profiles", """{"code":"23505","message":"duplicate key value violates unique constraint","details":null,"hint":null}""", 409)
        assertTrue(failure { backend.completeProfile("sam", "Sam") } is UsernameTaken)
    }

    @Test fun `how you heard about us is kept once for each person`() = runBlocking {
        val backend = signedIn()
        service.answer("/signup_answers", "", 201)
        backend.saveHeardFrom(HeardFrom.AppStore)
        val asked = service.asked("/signup_answers").single()
        assertEquals("user_id", asked.param("on_conflict"))
        assertTrue(asked.body, """"user_id":"$ME"""" in asked.body && """"heard_from":"app_store"""" in asked.body)
    }

    private fun listed(name: String) =
        """{"name":"$name","id":"$ME","updated_at":"2026-12-01T10:00:00.000Z","created_at":"2026-12-01T10:00:00.000Z","last_accessed_at":"2026-12-01T10:00:00.000Z","metadata":{"size":3}}"""

    @Test fun `a picture is kept in your folder, shown on your profile, and the older one goes`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /storage/v1/object/avatars/$ME/new.png", """{"Key":"avatars/$ME/new.png","Id":"1"}""")
        service.answer("PATCH /rest/v1/profiles", "")
        service.answer("POST /storage/v1/object/list/avatars", "[${listed("old.png")},${listed("new.png")}]")
        service.answer("DELETE /storage/v1/object/avatars", "[]")
        assertEquals("https://made-up.supabase.co/storage/v1/object/public/avatars/$ME/new.png", backend.setAvatar(OwnPicture("new.png", byteArrayOf(1, 2, 3))))
        assertEquals("image/png", service.asked("POST /storage/v1/object/avatars/$ME/new.png").single().type)
        assertTrue("""https://made-up.supabase.co/storage/v1/object/public/avatars/$ME/new.png""" in service.asked("PATCH /rest/v1/profiles").single().body)
        val removed = service.asked("DELETE /storage/v1/object/avatars").single().body
        assertTrue(removed, "old.png" in removed && "new.png" !in removed)
    }

    @Test fun `an older picture that can't be removed holds nothing up`() = runBlocking<Unit> {
        val backend = signedIn()
        service.answer("POST /storage/v1/object/avatars/$ME/new.png", """{"Key":"avatars/$ME/new.png","Id":"1"}""")
        service.answer("PATCH /rest/v1/profiles", "")
        backend.setAvatar(OwnPicture("new.png", byteArrayOf(1)))
    }

    @Test fun `a photo says that it's one`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /storage/v1/object/avatars/$ME/1.jpg", """{"Key":"avatars/$ME/1.jpg","Id":"1"}""")
        service.answer("PATCH /rest/v1/profiles", "")
        backend.setAvatar(OwnPicture("1.jpg", byteArrayOf(1), "image/jpeg"))
        assertEquals("image/jpeg", service.asked("POST /storage/v1/object/avatars/$ME/1.jpg").single().type)
    }

    @Test fun `a picture that's taken off leaves no file behind`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/profiles", "")
        service.answer("POST /storage/v1/object/list/avatars", "[${listed("old.png")}]")
        service.answer("DELETE /storage/v1/object/avatars", "[]")
        assertEquals(null, backend.setAvatar(null))
        assertEquals("""{"avatar_url":null}""", service.asked("PATCH /rest/v1/profiles").single().body)
        assertTrue("old.png" in service.asked("DELETE /storage/v1/object/avatars").single().body)
    }

    @Test fun `the older picture stays when the new one couldn't be shown`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /storage/v1/object/avatars/$ME/new.png", """{"Key":"avatars/$ME/new.png","Id":"1"}""")
        service.answer("PATCH /rest/v1/profiles", """{"code":"XX000","message":"no"}""", 500)
        try {
            backend.setAvatar(OwnPicture("new.png", byteArrayOf(1)))
            fail("It should have failed")
        } catch (_: BackendError) {
        }
        assertEquals(0, service.asked("/storage/v1/object/list").size)
    }

    // Your books

    private val book = """"book":{"id":"b1","title":"Piranesi","authors":["Susanna Clarke"],"cover_url":"https://covers/book.jpg"}"""

    @Test fun `asks for your books as the iPhone app and the website do`() = runBlocking {
        val backend = signedIn()
        service.answer("/user_books", "[]")
        assertEquals(emptyList<ShelfRow>(), backend.library())
        val asked = service.asked("/user_books").single()
        assertEquals("${Reads.MY_SHELF_COLUMNS}, book:books(${Reads.SHELF_BOOK_COLUMNS})".replace(" ", ""), asked.param("select")?.replace(" ", ""))
        assertEquals("eq.$ME", asked.param("user_id"))
        assertEquals("updated_at.desc", asked.param("order")?.removeSuffix(".nullslast"))
        assertEquals("Bearer access-1", asked.bearer)
    }

    @Test fun `your own cover wins over the book's`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/user_books",
            """[{"id":"c1","status":"reading","progress_percent":41.7,"updated_at":"2026-12-01","cover_url":"https://covers/mine.jpg",$book},
                {"id":"c2","status":"finished","progress_percent":100,"updated_at":"2026-12-01","rating":9,"cover_url":null,$book}]""",
        )
        val (first, second) = backend.library()
        assertEquals("https://covers/mine.jpg", first.coverUrl)
        assertEquals(41.7, first.percent, 0.0)
        assertEquals("https://covers/book.jpg", second.coverUrl)
        assertEquals(9, second.rating)
    }

    @Test fun `a book that can't be read is left out alone`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/user_books",
            """[{"id":"c1","status":"reading","updated_at":"2026-12-01",$book},
                {"id":"c2","status":"reading","updated_at":"2026-12-01","book":null},
                {"id":"c3","status":"a_new_one","progress_percent":null,"updated_at":"2026-12-01","book":{"id":"b2","title":"No author","authors":null}}]""",
        )
        assertEquals(listOf("c1", "c3"), backend.library().map { it.id })
        assertEquals(0.0, backend.library()[1].percent, 0.0)
    }

    @Test fun `books that can't be read, all of them, are never an empty library`() = runBlocking {
        val backend = signedIn()
        service.answer("/user_books", """[{"id":"c1","status":"reading","updated_at":"2026-12-01","book":null}]""")
        val error = failure { backend.library() } as BackendError
        assertFalse(error.isOffline)
    }

    @Test fun `an error is never an empty library`() = runBlocking {
        val backend = signedIn()
        service.answer("/user_books", """{"code":"57014","message":"canceling statement due to statement timeout"}""", 500)
        assertEquals(500, (failure { backend.library() } as BackendError).status)
        service.offline = true
        assertTrue((failure { backend.library() } as BackendError).isOffline)
    }

    // Your theme

    @Test fun `Night or Paper, and the glow`() = runBlocking {
        val backend = signedIn()
        service.answer("/user_settings", """[{"theme":"paper","backdrop_style":"none","backdrop_intensity":40,"icon_size":"large"}]""")
        assertEquals(Look("paper", "none", 40), backend.look())
        service.answer("/user_settings", "[]")
        assertEquals(Look("night", "cover", 100), backend.look())
    }

    @Test fun `your page's theme`() = runBlocking {
        val backend = signedIn()
        service.answer("/profile_pages", """[{"backdrop":"rain","accent":"sky","heading_font":"sans","accent_color":null,"backdrop_color":null,"app_wide":false,"card_style":"plain","card_color":null}]""")
        assertEquals(SavedTheme("rain", "sky", "sans", null, null, "plain", null, appWide = false), backend.pageTheme())
        assertEquals(Reads.PAGE_THEME_COLUMNS.replace(" ", ""), service.asked("/profile_pages").single().param("select")?.replace(" ", ""))
        service.answer("/profile_pages", "[]")
        assertNull(backend.pageTheme())
    }

    @Test fun `a theme glows with its own book first, then the Top 8`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/profile_space", """{"theme_book":{"id":"b2","title":"Two","cover_url":null,"note":"x"},"top_books":[{"id":"b1","title":"One","cover_url":"https://c/1.jpg"},{"id":"b2","title":"Two"},{"title":"broken"}]}""")
        assertEquals(listOf(GlowBook("b2", "Two", null), GlowBook("b1", "One", "https://c/1.jpg")), backend.glowBooks(ME))
        assertEquals("""{"p_user":"$ME"}""", service.asked("rpc/profile_space").single().body)
        service.answer("rpc/profile_space", """{"theme_book":null,"top_books":[]}""")
        assertEquals(emptyList<GlowBook>(), backend.glowBooks(ME))
        service.answer("rpc/profile_space", "null")
        assertEquals(emptyList<GlowBook>(), backend.glowBooks(ME))
    }
}

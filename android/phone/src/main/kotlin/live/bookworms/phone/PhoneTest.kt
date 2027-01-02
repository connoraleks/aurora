package live.bookworms.phone

import android.os.SystemClock
import android.util.Log
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import java.net.HttpURLConnection
import java.net.URL
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule

/** Somebody reader.mjs made. */
class Reader(val id: String, val email: String, val password: String)

/** A phone with the app on it as if it were just installed, and the local Supabase and website behind it. */
abstract class PhoneTest {
    protected val phone = Phone()
    private val told = InstrumentationRegistry.getArguments()
    private var tunnels = emptyList<Tunnel>()

    @get:Rule val pictures = KeepsPictures(phone) {
        tunnels.forEach(Tunnel::close)
        phone.startOver()
    }

    @Before fun startOver() {
        phone.startOver()
        tunnels = listOf(Phone.SUPABASE, Phone.WEBSITE).map(::Tunnel)
        // Three in a row: a phone that has just started, or changed networks, answers once and then not for a while.
        var answered = 0
        phone.until("the database never kept answering the phone", within = 180_000) {
            answered = if (answers()) answered + 1 else 0
            if (answered in 1..2) SystemClock.sleep(1_000)
            answered == 3
        }
        phone.open()
    }

    /**
     * What the app asks first is answered, the way the app asks it. A connection alone doesn't say so:
     * the first questions of a phone that has just started can go unanswered for a minute.
     */
    private fun answers(): Boolean {
        val asked = SystemClock.uptimeMillis()
        val problem = runCatching { send("POST", "rest/v1/rpc/sign_in_method", JSONObject(mapOf("p_email" to "nobody@example.com")), null, "127.0.0.1") }.exceptionOrNull()
        Log.i("phone", "The database ${if (problem == null) "answered" else "didn't answer ($problem)"} after ${SystemClock.uptimeMillis() - asked} ms")
        return problem == null
    }

    private fun told(name: String) = checkNotNull(told.getString(name)) { "phone-test.sh didn't tell the $name" }

    /** The one whose names in reader.mjs start with [who]. */
    protected fun reader(who: String): Reader {
        fun name(of: String) = if (who.isEmpty()) of else who + of.replaceFirstChar(Char::uppercase)
        return Reader(told(name("userId")), told(name("email")), told(name("password")))
    }

    protected fun signIn(reader: Reader) {
        phone.sees("Welcome in")
        phone.fill("Email", reader.email)
        phone.tap("Continue")
        phone.sees("Welcome back")
        phone.fill("Password", reader.password)
        phone.tap("Sign in")
    }

    /** From a tab's first page. */
    protected fun signOut() {
        phone.tap(By.desc("Settings"), Direction.UP)
        phone.sees("Profile")
        phone.toTheEnd()
        phone.tap(phone.button("Sign out"), Direction.UP)
        phone.sees("Sign out of Book Worms?")
        phone.tap(By.clickable(true).hasDescendant(By.text("Sign out")).hasAncestor(By.hasDescendant(By.text("Cancel"))))
        phone.sees("Welcome in")
    }

    /**
     * Done, on a page that's so many [pages] away from Home, and the next one picks up a phone of their own.
     * Signing out has its own tests, and took a slow phone most of a minute each time.
     */
    protected fun leave(pages: Int = 2) {
        repeat(pages) { phone.tap(By.desc("Back")) }
        phone.reaches(By.text("Arrange Home"))
        phone.asInstalled()
        phone.open()
    }

    /** What the service has of their copy. */
    protected fun copy(reader: Reader, title: String): JSONObject =
        JSONArray(asks("GET", "rest/v1/user_books?select=*,book:books!inner(title)&book.title=eq.${title.replace(" ", "%20")}&user_id=eq.${reader.id}", reader = reader)).getJSONObject(0)

    /** The rows [seenBy] is handed. */
    protected fun all(question: String, seenBy: Reader) = JSONArray(asks("GET", "rest/v1/$question", reader = seenBy)).let { found -> List(found.length(), found::getJSONObject) }

    /** A club one starts and another joins. It reads the [book] both are in. */
    protected fun clubOfTwo(name: String, book: String, owner: Reader, member: Reader): String {
        val club = asks("POST", "rest/v1/rpc/create_club", JSONObject(mapOf("p_name" to name)), owner).trim().trim('"')
        asks("POST", "rest/v1/club_invites", JSONObject(mapOf("club_id" to club)), owner)
        val code = all("club_invites?select=code&club_id=eq.$club", owner).single().getString("code")
        asks("POST", "rest/v1/rpc/redeem_club_invite", JSONObject(mapOf("p_code" to code)), member)
        asks("POST", "rest/v1/club_books", JSONObject(mapOf("club_id" to club, "book_id" to copy(owner, book).getString("book_id"), "status" to "current")), owner)
        return club
    }

    /** Asks the local Supabase as [reader], past the app. */
    protected fun asks(method: String, path: String, body: JSONObject? = null, reader: Reader): String {
        val session = JSONObject(send("POST", "auth/v1/token?grant_type=password", JSONObject(mapOf("email" to reader.email, "password" to reader.password)), null))
        return send(method, path, body, session.getString("access_token"))
    }

    /** What somebody [ask]s past the app is turned down. */
    protected fun assertRefused(what: String, ask: () -> Unit) = assertTrue(what, runCatching(ask).exceptionOrNull()?.message.orEmpty().contains(Regex(": 40[0-9] ")))

    /** The same as somebody without an account. */
    protected fun asksAsAnyone(method: String, path: String, body: JSONObject? = null): String = send(method, path, body, null)

    private fun send(method: String, path: String, body: JSONObject?, token: String?, host: String = Tunnel.COMPUTER): String {
        val line = URL("http://$host:${Phone.SUPABASE}/$path").openConnection() as HttpURLConnection
        line.requestMethod = method
        line.connectTimeout = 5_000
        line.readTimeout = 15_000
        line.setRequestProperty("apikey", told("key"))
        if (token != null) line.setRequestProperty("Authorization", "Bearer $token")
        if (body != null) {
            line.setRequestProperty("Content-Type", "application/json")
            line.doOutput = true
            line.outputStream.use { it.write(body.toString().toByteArray()) }
        }
        check(line.responseCode < 300) { "$method $path: ${line.responseCode} ${line.errorStream?.reader()?.readText()}" }
        return line.inputStream.reader().readText()
    }
}

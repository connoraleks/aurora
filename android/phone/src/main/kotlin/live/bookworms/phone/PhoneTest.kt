package live.bookworms.phone

import androidx.test.platform.app.InstrumentationRegistry
import java.net.HttpURLConnection
import java.net.URL
import org.json.JSONArray
import org.json.JSONObject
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
        phone.until("the database never answered the phone", within = 60_000) { answers() }
        tunnels = listOf(Phone.SUPABASE, Phone.WEBSITE).map(::Tunnel)
        phone.open()
    }

    /**
     * What the app asks first is answered. A connection alone doesn't say so: a phone that has just
     * started can still change its network, and the app's first question then goes unanswered.
     */
    private fun answers() = runCatching { send("POST", "rest/v1/rpc/sign_in_method", JSONObject(mapOf("p_email" to "nobody@example.com")), null) }.isSuccess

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

    /** What the service has of their copy. */
    protected fun copy(reader: Reader, title: String): JSONObject =
        JSONArray(asks("GET", "rest/v1/user_books?select=*,book:books!inner(title)&book.title=eq.${title.replace(" ", "%20")}&user_id=eq.${reader.id}", reader = reader)).getJSONObject(0)

    /** Asks the local Supabase as [reader], past the app. */
    protected fun asks(method: String, path: String, body: JSONObject? = null, reader: Reader): String {
        val session = JSONObject(send("POST", "auth/v1/token?grant_type=password", JSONObject(mapOf("email" to reader.email, "password" to reader.password)), null))
        return send(method, path, body, session.getString("access_token"))
    }

    private fun send(method: String, path: String, body: JSONObject?, token: String?): String {
        val line = URL("http://${Tunnel.COMPUTER}:${Phone.SUPABASE}/$path").openConnection() as HttpURLConnection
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

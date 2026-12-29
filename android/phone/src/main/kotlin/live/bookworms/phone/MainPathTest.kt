package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** What everybody does with the app, on a phone with a real (local) Supabase behind it. */
@RunWith(AndroidJUnit4::class)
class MainPathTest {
    private val phone = Phone()
    private val told = InstrumentationRegistry.getArguments()
    private var tunnel: Tunnel? = null

    @get:Rule val pictures = KeepsPictures(phone) {
        tunnel?.close()
        phone.startOver()
    }

    @Before fun startOver() {
        phone.startOver()
        phone.until("the phone has no network", within = 60_000) { phone.connected() }
        tunnel = Tunnel(Phone.SUPABASE)
        phone.open()
    }

    @Test fun aNewReaderSignsUpWithACodeAndSeesTheirPages() {
        val username = "t_" + UUID.randomUUID().toString().replace("-", "").take(16)
        val email = "$username@example.com"
        phone.sees("Welcome in")
        phone.fill("Email", email)
        phone.tap("Continue")
        phone.sees("Check your email")
        phone.fill("6-digit code", emailedCode(email))

        phone.sees("Add a password?")
        phone.fill("New password (at least 8 characters)", UUID.randomUUID().toString())
        phone.tap("Save password")
        phone.doesNotSee(By.text("Add a password?"))

        phone.sees("Set up your profile")
        phone.fill("Your name", "New Reader")
        phone.fill("Username", username)
        phone.tap("Continue")

        phone.sees("What you're reading, your streak and your friends' news will be here.")
        phone.tap("Library")
        phone.sees("Your library is empty.")
        phone.tap("You")
        phone.sees("New Reader")
        phone.sees("@$username")
        signOut()
    }

    @Test fun aReaderComesBackToTheirBooks() {
        val email = checkNotNull(told.getString("email"))
        phone.sees("Welcome in")
        phone.fill("Email", email)
        phone.tap("Continue")
        phone.sees("Welcome back")
        phone.fill("Password", checkNotNull(told.getString("password")))
        phone.tap("Sign in")

        phone.sees("What you're reading, your streak and your friends' news will be here.")
        phone.tap("Library")
        seesTheirBooks()
        assertTrue("Not Rainy window's blue: #%08x".format(phone.pageColor()), isBluish(phone.pageColor()))

        phone.tap("Social")
        phone.sees("Your friends, clubs and messages will be here.")
        phone.tap("You")
        phone.sees("Phone Reader")
        phone.until("no picture was kept") { phone.files().any(::isPicture) }
        phone.tap(By.desc("Search"))
        phone.sees("Finding books, people and clubs will be here.")
        phone.device.pressBack()
        phone.sees("What you're reading, your streak and your friends' news will be here.")

        phone.tap("Library")
        phone.reaches(COUNT)
        phone.closeInBackground()
        readOnElsewhere("Piranesi", 63.9)
        phone.open()
        // Not from last time: the app is still signed in, and asked.
        phone.reaches(By.desc("Piranesi by Susanna Clarke, 63%"))
        phone.reaches(COUNT)
        phone.doesNotSee(OUT_OF_DATE)

        phone.airplaneMode(true)
        phone.until("airplane mode is off") { !phone.connected() }
        phone.closeInBackground()
        phone.open()
        phone.reaches(OUT_OF_DATE)
        seesTheirBooks(piranesi = "63%")
        phone.airplaneMode(false)
        phone.until("the network never came back", within = 60_000) { phone.connected() }

        val theirs = listOf("Piranesi", "Susanna", checkNotNull(told.getString("userId")))
        for (words in theirs) assertFalse("The app keeps nothing with $words", phone.filesWith(words).isEmpty())
        assertTrue("The picture is gone already", phone.files().any(::isPicture))
        phone.tap("You")
        signOut()
        for (words in theirs + email) assertEquals("Left with $words in it", emptyList<String>(), phone.filesWith(words))
        assertEquals("Left behind", emptyList<String>(), phone.files().filter { "/no_backup/sign-in" in it || "/no_backup/copies" in it || isPicture(it) })
    }

    /** All four shelves, and what stands under a book on each. */
    private fun seesTheirBooks(piranesi: String = "41%") {
        for (words in listOf("Reading now", "Read", "Want to read", "Didn't finish")) {
            phone.reaches(By.text(words))
            for (book in SHELVES.getValue(words)) phone.reaches(By.desc(book.replace("41%", piranesi)))
        }
    }

    /** As when they read on their iPhone: this phone isn't told. */
    private fun readOnElsewhere(title: String, percent: Double) {
        val session = JSONObject(asks("POST", "auth/v1/token?grant_type=password", JSONObject(mapOf("email" to told.getString("email"), "password" to told.getString("password")))))
        val token = session.getString("access_token")
        val book = JSONArray(asks("GET", "rest/v1/user_books?select=id,book:books!inner(title)&book.title=eq.$title&user_id=eq.${told.getString("userId")}", token = token))
        asks("PATCH", "rest/v1/user_books?id=eq.${book.getJSONObject(0).getString("id")}", JSONObject(mapOf("progress_percent" to percent)), token)
    }

    /** Asks the local Supabase, past the app. */
    private fun asks(method: String, path: String, body: JSONObject? = null, token: String? = null): String {
        val line = URL("http://${Tunnel.COMPUTER}:${Phone.SUPABASE}/$path").openConnection() as HttpURLConnection
        line.requestMethod = method
        line.setRequestProperty("apikey", checkNotNull(told.getString("key")))
        if (token != null) line.setRequestProperty("Authorization", "Bearer $token")
        if (body != null) {
            line.setRequestProperty("Content-Type", "application/json")
            line.doOutput = true
            line.outputStream.use { it.write(body.toString().toByteArray()) }
        }
        check(line.responseCode < 300) { "$method $path: ${line.responseCode} ${line.errorStream?.reader()?.readText()}" }
        return line.inputStream.reader().readText()
    }

    private fun signOut() {
        phone.tap("Sign out")
        phone.sees("Sign out of Book Worms?")
        phone.tap(By.clickable(true).hasDescendant(By.text("Sign out")).hasAncestor(By.hasDescendant(By.text("Cancel"))))
        phone.sees("Welcome in")
    }

    /** The 6-digit code the local mail catcher got for this address. */
    private fun emailedCode(email: String): String {
        val mail = "http://${Tunnel.COMPUTER}:${Phone.MAILPIT}/api/v1"
        var code: String? = null
        phone.until("no code was emailed", within = 30_000) {
            val found = JSONObject(URL("$mail/search?query=to:$email").readText()).getJSONArray("messages")
            if (found.length() > 0) {
                val message = JSONObject(URL("$mail/message/${found.getJSONObject(0).getString("ID")}").readText())
                code = Regex("\\b\\d{6}\\b").find(message.getString("Text"))?.value
            }
            code != null
        }
        return code!!
    }

    private companion object {
        val COUNT = By.text("5 books, 1 read")
        val OUT_OF_DATE = By.text("These may be out of date. You're not connected.")

        /** reader.mjs makes these. */
        val SHELVES = mapOf(
            "Reading now" to listOf("Piranesi by Susanna Clarke, 41%", "Emma by Jane Austen, 0%"),
            "Read" to listOf("Middlemarch by George Eliot, 4.5 stars"),
            "Want to read" to listOf("Dracula by Bram Stoker"),
            "Didn't finish" to listOf("Ulysses by James Joyce"),
        )

        /** Coil's folder also holds a list of what's in it, which is there without a picture too. */
        fun isPicture(file: String) = "/cache/" in file && file.endsWith(".1")
    }
}

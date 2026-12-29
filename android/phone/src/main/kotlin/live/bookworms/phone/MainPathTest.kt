package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import java.net.URL
import java.util.UUID
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** What everybody does with the app, on a phone with a real (local) Supabase behind it. */
@RunWith(AndroidJUnit4::class)
class MainPathTest : PhoneTest() {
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

        phone.sees("Getting started")
        phone.tap("Library")
        phone.sees("Your library is empty.")
        phone.tap("You")
        phone.sees("New Reader")
        phone.sees("@$username")
        signOut()
    }

    @Test fun aReaderComesBackToTheirBooks() {
        val reader = reader("")
        signIn(reader)
        phone.sees("Log progress")
        phone.tap("Library")
        seesTheirBooks()
        assertTrue("Not Rainy window's blue: #%08x".format(phone.pageColor()), isBluish(phone.pageColor()))

        phone.tap("Social")
        phone.sees("Your friends, clubs and messages will be here.")
        phone.tap("You")
        phone.sees("Phone Reader")
        phone.until("no picture was kept") { phone.files().any(::isPicture) }
        phone.tap(By.desc("Search"))
        phone.sees("Find books, authors and comics, and your own books.")
        phone.device.pressBack()
        phone.sees("Log progress")

        phone.tap("Library")
        phone.reaches(COUNT)
        phone.closeInBackground()
        readOnElsewhere(reader, "Piranesi", 63.9)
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

        val theirs = listOf("Piranesi", "Susanna", reader.id)
        for (words in theirs) assertFalse("The app keeps nothing with $words", phone.filesWith(words).isEmpty())
        assertTrue("The picture is gone already", phone.files().any(::isPicture))
        phone.tap("You")
        signOut()
        for (words in theirs + reader.email) assertEquals("Left with $words in it", emptyList<String>(), phone.filesWith(words))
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
    private fun readOnElsewhere(reader: Reader, title: String, percent: Double) {
        asks("PATCH", "rest/v1/user_books?id=eq.${copy(reader, title).getString("id")}", JSONObject(mapOf("progress_percent" to percent)), reader)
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

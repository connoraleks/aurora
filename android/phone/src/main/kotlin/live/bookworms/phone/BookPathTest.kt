package live.bookworms.phone

import android.content.ContentValues
import android.provider.MediaStore
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.regex.Pattern
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Reading a book with the app: where you are in it, how long you read, and that you finished. */
@RunWith(AndroidJUnit4::class)
class BookPathTest : PhoneTest() {
    private val reader = reader("booked")

    @Test fun aReaderLogsTheirPlaceAndFinishes() {
        signIn(reader)
        phone.sees("Log progress")
        phone.tap("Library")
        phone.tap(By.desc("The Lantern Keeper by Mara Ellison, 20%"))
        phone.reaches(READING)

        // Where they are, with a note.
        phone.tap("Log progress")
        phone.fill("Page you're on", "120")
        phone.reaches(By.text("Saves as 38% · What the Gulls Knew"))
        phone.fill("Add a note (optional)", "The gulls!")
        // This can run past midnight, and the log stays on the day it was made.
        val day = LocalDate.now().format(DateTimeFormatter.ofPattern("EEEE", Locale.US))
        phone.tap("Save")
        phone.doesNotSee(By.text("Save"))
        phone.reaches(By.text("38%"))
        val log = JSONArray(asks("GET", "rest/v1/progress_events?select=page,note,chapter_label&user_id=eq.${reader.id}&order=created_at.desc&limit=1", reader = reader)).getJSONObject(0)
        assertEquals(listOf(120, "The gulls!", "What the Gulls Knew"), listOf(log.getInt("page"), log.getString("note"), log.getString("chapter_label")))

        // The page and what they were typing are still there after Android closed the app.
        phone.tap("Log progress")
        phone.fill("Add a note (optional)", "Not done yet")
        phone.closeInBackground()
        phone.open()
        phone.reaches(By.text("Not done yet"))
        phone.tap(By.desc("Cancel"))
        phone.sees("Discard what you wrote?")
        phone.tap("Discard")
        phone.reaches(READING)
        phone.reaches(By.text("38%"))

        // Timed, and not logged after all.
        phone.tap("Start timer")
        phone.sees(By.desc("Reading timer running, The Lantern Keeper"))
        phone.tap(By.desc("Stop and log"))
        phone.reaches(By.text("Saving ends the timer. Change the time if you stepped away."))
        phone.tap(By.desc("Cancel"))
        phone.sees(By.desc("Reading timer paused, The Lantern Keeper"))
        phone.tap(By.desc("Discard timer"))
        phone.sees("Discard this timer?")
        phone.tap("Discard")
        phone.doesNotSee(By.desc("Reading timer paused, The Lantern Keeper"))

        // The same on Home, where it's finished, and that is taken back.
        phone.device.pressBack()
        phone.tap("Home")
        phone.sees("CONTINUE READING")
        phone.reaches(By.text("38%"))
        phone.tap("Log progress")
        phone.tap("I finished the book")
        phone.tap("Undo")
        phone.reaches(By.text("38%"))
        phone.until("it isn't being read again") { copy(reader, "The Lantern Keeper").run { getString("status") == "reading" && getDouble("progress_percent") in 38.0..39.0 && isNull("finished_on") } }

        // That day is in their week, and what they logged is in their history until they delete it.
        phone.tap("See all stats")
        phone.tap(By.descStartsWith("$day: ").clickable(true))
        phone.reaches(By.text("Reading history"))
        phone.reaches(By.descStartsWith("$day, ").checked(true))
        phone.reaches(By.text("The gulls!"))
        // The book they logged last comes first.
        phone.tap(By.desc("Delete this entry"), Direction.UP)
        phone.sees("Delete this entry?")
        phone.tap("Delete")
        phone.doesNotSee(By.text("The gulls!"))
        phone.until("the entry is still there") { JSONArray(asks("GET", "rest/v1/progress_events?select=id&user_id=eq.${reader.id}&note=eq.The%20gulls!", reader = reader)).length() == 0 }
    }

    /** player-pictures.mjs drew them, and holds the website's reader to the same. */
    @Test fun aScreenshotOfThePlayerFillsInTheTime() {
        signIn(reader)
        phone.sees("Log progress")
        phone.tap("Library")
        phone.tap(By.desc("Salt Road by Ines Duarte, 0%"))
        phone.tap("Log progress")
        for ((picture, says) in mapOf(
            "dark" to "Read Chapter 12 · 14:03 in · 8h 7m left. Check it, then save.",
            "light" to "Read Chapter 3 · 2:06 in · 11h 25m left. Check it, then save.",
            "long" to "Read Chapter 27: The Long Night in Which · 9:58 in · 3h 14m left. Check it, then save.",
            "nothing" to "Couldn't find the chapter or time left. Screenshot the full player screen.",
            "fast" to "Read Epilogue · 1:15 in · 4h 20m left at 1.5×. Check it, then save.",
        )) {
            withPicture(picture) {
                phone.tap("Fill in from a screenshot")
                phone.sees(PHOTO, within = 30_000)
                phone.tap(PHOTO)
                phone.sees(By.text(says), within = 35_000)
            }
        }
        // 6:30 left of 12:30.
        phone.tap("Save")
        phone.doesNotSee(By.text("Save"))
        phone.reaches(By.text("48%"))
        assertTrue("It isn't kept", phone.files().none { it.endsWith(".png") })
    }

    @Test fun aReaderPutsTheirOwnPictureOnABook() {
        signIn(reader)
        phone.sees("Log progress")
        phone.tap("Library")
        // How far they are depends on which test came first.
        phone.tap(By.desc(Pattern.compile("The Lantern Keeper by Mara Ellison, .*")))
        phone.tap(By.desc("Choose cover art"))
        withPicture("light") {
            phone.tap("Upload your own")
            phone.sees(PHOTO, within = 30_000)
            phone.tap(PHOTO)
            phone.until("the picture never became the cover", within = 60_000) { cover()?.contains("/covers/${reader.id}/") == true }
        }
        phone.doesNotSee(By.text(Pattern.compile("Upload.*")))
        assertEquals("It's the one that's kept", listOf(cover()?.substringAfterLast('/')), pictures())

        phone.tap(By.desc("Choose cover art"))
        phone.tap("Go back to the standard cover")
        phone.until("the standard cover never came back") { cover() == null }
        phone.until("the picture is still kept") { pictures().isEmpty() }
    }

    @Test fun aReaderLooksBehindTheirNumbers() {
        signIn(reader(""))
        phone.sees("CONTINUE READING")
        phone.tap("See all stats")
        phone.tap("See all")
        phone.sees("Your books in numbers")
        phone.reaches(By.desc("George Eliot: 1 book, average 4.5 stars"))
        phone.tap(By.desc("4.5 stars: 1 book"), Direction.UP)
        phone.tap("Middlemarch")
        phone.reaches(By.desc("Status: Finished"))
        phone.device.pressBack()
        phone.doesNotSee(By.desc("Status: Finished"))
        phone.device.pressBack()
        phone.reaches(By.text("Ratings"), Direction.UP)
    }

    /** What the service says their copy shows, when they chose it. */
    private fun cover(): String? = copy(reader, "The Lantern Keeper").run { if (isNull("cover_url")) null else getString("cover_url") }

    /** The names of the cover pictures the service keeps for them. */
    private fun pictures(): List<String> = JSONArray(asks("POST", "storage/v1/object/list/covers", JSONObject(mapOf("prefix" to reader.id)), reader)).let { all -> List(all.length()) { all.getJSONObject(it).getString("name") } }

    /** The only picture on the phone, for as long as [work] takes. */
    private fun withPicture(name: String, work: () -> Unit) {
        val context = InstrumentationRegistry.getInstrumentation().context
        val picture = checkNotNull(context.contentResolver.insert(
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
            ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, "$name.png")
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
            },
        ))
        try {
            checkNotNull(context.contentResolver.openOutputStream(picture)).use { to -> context.assets.open("player/$name.png").use { it.copyTo(to) } }
            work()
        } finally {
            context.contentResolver.delete(picture, null, null)
        }
    }

    private companion object {
        val READING = By.desc("Status: Reading")

        /** One in Android's own photo picker: "Photo taken on Dec 29, 2026, 6:20 PM". */
        val PHOTO = By.desc(Pattern.compile("(?i).*\\btaken\\b.*"))
    }
}

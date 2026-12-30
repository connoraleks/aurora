package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** A line saved from a book, changed, and put on a picture the local website draws. */
@RunWith(AndroidJUnit4::class)
class QuotesPathTest : PhoneTest() {
    private val reader = reader("")

    @Test fun aReaderSavesAQuote() {
        signIn(reader)
        phone.tap("Library")
        phone.tap(By.descStartsWith("Piranesi by Susanna Clarke"))
        phone.tap("Quotes")
        phone.sees("Save a line you love")
        phone.tap("Add a quote")
        phone.sees("Save a quote")
        phone.fill("The passage", "The house is kind.")
        phone.fill("Add a note (optional)", "My favorite")
        phone.tap("Save")
        phone.doesNotSee(By.text("Save a quote"))
        phone.reaches(By.text("“The house is kind.”"))
        // Where they are in the book, which they didn't have to say. Another test reads on in it.
        kept().getJSONObject(0).run {
            assertEquals(copy(reader, "Piranesi").getDouble("progress_percent"), getDouble("percent"), 0.01)
            assertEquals("shelf", getString("visibility"))
            assertEquals("My favorite", getString("note"))
        }

        phone.tap(By.desc("Quote options"))
        phone.tap("Edit")
        phone.sees("Edit quote")
        phone.tap("Only me")
        phone.sees("Nobody else sees this quote.")
        phone.tap("Save")
        phone.doesNotSee(By.text("Edit quote"))
        phone.reaches(By.text("Only me"))
        assertEquals("private", kept().getJSONObject(0).getString("visibility"))

        phone.tap(By.desc("Quote options"))
        phone.tap("Share as picture")
        phone.sees(By.desc("The quote on a card"))
        phone.sees("Save to your photos")
        phone.tap(By.desc("Close"))
        phone.doesNotSee(By.text("Save to your photos"))

        phone.tap(By.desc("Quote options"))
        phone.tap("Delete")
        phone.sees("Delete this quote?")
        phone.tap("Delete")
        phone.reaches(By.text("Save a line you love"))
        assertTrue("It's still in the database", kept().length() == 0)
    }

    private fun kept() = JSONArray(asks("GET", "rest/v1/quotes?select=*&user_id=eq.${reader.id}", reader = reader))
}

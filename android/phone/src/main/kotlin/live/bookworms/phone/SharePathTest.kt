package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Their reading as pictures the local website draws: one kept in the phone's photos, one given to Android to share. */
@RunWith(AndroidJUnit4::class)
class SharePathTest : PhoneTest() {
    @Test fun aReaderSharesTheirReadingAsAPicture() {
        signIn(reader(""))
        phone.tap("See all stats")
        phone.tap("My latest finishes, stacked")
        phone.sees(By.desc("Your latest finished books as a stack of spines beside a ruler"))
        val before = photos()
        phone.tap("Save to your photos")
        phone.sees("Saved to your photos")
        phone.until("the picture isn't in the phone's photos: ${photos()}") { (photos() - before).singleOrNull()?.contains("width=1080, height=1080") == true }
        phone.tap(By.desc("Close"))
        phone.doesNotSee(By.text("Saved to your photos"))

        phone.device.pressBack()
        phone.tap("Library")
        phone.tap(By.desc("Middlemarch by George Eliot, 4.5 stars"))
        phone.tap("Share as picture")
        phone.tap("Share")
        phone.sees(By.pkg("com.android.intentresolver"))
        phone.device.pressBack()
        phone.sees("Save to your photos")

        // Signing out leaves the album alone, and nothing of theirs with the app.
        assertTrue("The pictures are gone already", phone.files().any(::isShared))
        phone.device.pressBack()
        phone.device.pressBack()
        phone.tap("You")
        signOut()
        assertEquals("Left behind", emptyList<String>(), phone.files().filter(::isShared))
        assertEquals(1, (photos() - before).size)
    }

    private fun isShared(file: String) = "/share-pictures/" in file

    /** What's in their album, a line for each picture. */
    private fun photos(): List<String> =
        phone.shell("content query --uri content://media/external/images/media --projection _id:relative_path:_display_name:width:height").lines().filter { "Pictures/Book Worms/" in it }.map { it.substringAfter(' ').substringAfter(' ') }
}

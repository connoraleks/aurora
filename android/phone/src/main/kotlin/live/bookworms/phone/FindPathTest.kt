package live.bookworms.phone

import android.content.ContentValues
import android.provider.MediaStore
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import java.util.regex.Pattern
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/** From an empty library to one with books: one found by its name, those of another app, and a series. */
@RunWith(AndroidJUnit4::class)
class FindPathTest : PhoneTest() {
    private val reader = reader("finding")

    @Test fun aReaderFindsABookAndBringsTheirLibrary() {
        signIn(reader)
        phone.sees("Getting started")
        phone.tap(By.desc("Add a book you're reading"))
        // In the website's catalog (e2e/outside-world.mjs), and in nobody's library.
        phone.fill("Search", "salt road")
        phone.tap(By.desc("Want to read The Salt Road"))
        phone.reaches(By.text(HOLDS_ADDED))
        phone.tap(By.desc("Reading it now? The Salt Road"))
        phone.until("it isn't being read") { copy(reader, "The Salt Road").getString("status") == "reading" }
        phone.closeKeyboard()
        phone.tap("Home")
        phone.sees("CONTINUE READING")

        phone.tap("Library")
        phone.reaches(By.desc("The Salt Road by Idris Okonjo, 0%"))
        phone.tap(By.desc("Search"))
        phone.fill("Search", "goodreads")
        phone.tap("Import from Goodreads and more")
        withExport {
            phone.tap("Choose Goodreads file")
            // Android's own list of files.
            phone.sees(By.text(EXPORT), within = 30_000)
            phone.tap(By.text(EXPORT))
            phone.sees(By.text("3 books in your Goodreads export"), within = 30_000)
        }
        phone.tap("Import 3 books")
        phone.reaches(By.text("Import finished"))
        // The one that was there already isn't added twice.
        phone.reaches(By.text(Pattern.compile("2 new books added, 1 you already had was filled in\\..*")))
        phone.device.pressBack()

        phone.tap("Library")
        phone.reaches(By.text("3 books, 1 read"))
        for (book in listOf("The Salt Road by Idris Okonjo, 0%", "The Winter Ferry by Lena Aalto, 4 stars", "Letters to Nobody by Tomas Reyes")) phone.reaches(By.desc(book))
        assertEquals("2026-03-14", copy(reader, "The Winter Ferry").getString("finished_on"))

        // A whole series at once, from its page.
        phone.tap(By.desc("Search"))
        phone.fill("Search", "harbor")
        phone.tap("The Harbor Books")
        phone.sees("Series · Ada Whitcombe")
        phone.tap("Add all 3 books")
        phone.reaches(By.text("3 books · 3 in your library"))
        phone.reaches(By.text("3. Lamplight"))
        for (book in listOf("Tidewater", "The Low Bridge", "Lamplight")) assertEquals("want_to_read", copy(reader, book).getString("status"))
    }

    /** What Goodreads gives you, in Downloads for as long as [work] takes. */
    private fun withExport(work: () -> Unit) {
        val files = InstrumentationRegistry.getInstrumentation().context.contentResolver
        val file = checkNotNull(files.insert(
            MediaStore.Downloads.EXTERNAL_CONTENT_URI,
            ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, EXPORT)
                put(MediaStore.Downloads.MIME_TYPE, "text/csv")
            },
        ))
        try {
            checkNotNull(files.openOutputStream(file)).use { it.write(BOOKS.toByteArray()) }
            work()
        } finally {
            files.delete(file, null, null)
        }
    }

    private companion object {
        val HOLDS_ADDED: Pattern = Pattern.compile(".*Added to Want to read.*", Pattern.DOTALL)
        const val EXPORT = "goodreads_library_export.csv"
        val BOOKS = """
            Book Id,Title,Author,Author l-f,Additional Authors,ISBN,ISBN13,My Rating,Average Rating,Publisher,Binding,Number of Pages,Year Published,Original Publication Year,Date Read,Date Added,Bookshelves,Bookshelves with positions,Exclusive Shelf,My Review,Spoiler,Private Notes,Read Count,Owned Copies
            1,The Winter Ferry,Lena Aalto,"Aalto, Lena",,"=""${'"'}"","=""${'"'}"",4,4.1,Test Press,Paperback,288,2018,2018,2026/03/14,2026/02/01,,,read,,,,1,1
            2,Letters to Nobody,Tomas Reyes,"Reyes, Tomas",,"=""${'"'}"","=""${'"'}"",0,3.9,Test Press,Hardcover,204,2020,2020,,2026/04/02,to-read,,to-read,,,,0,0
            3,The Salt Road,Idris Okonjo,"Okonjo, Idris",,"=""${'"'}"","=""${'"'}"",0,4.0,Test Press,Paperback,410,2019,2019,,2026/05/05,currently-reading,,currently-reading,,,,1,0
        """.trimIndent()
    }
}

package live.bookworms.app.book

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import androidx.compose.runtime.remember
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.waitUntilAtLeastOneExists
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.annotation.DelicateCoilApi
import coil3.asImage
import coil3.test.FakeImageLoaderEngine
import kotlinx.coroutines.awaitCancellation
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.BookRow
import live.bookworms.app.data.CoverOption
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.BookKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

/** Choosing what your copy shows. */
@OptIn(ExperimentalTestApi::class, DelicateCoilApi::class)
@RunWith(RobolectricTestRunner::class)
class CoverPictures {
    private fun art(top: Int, bottom: Int) = Bitmap.createBitmap(200, 300, Bitmap.Config.ARGB_8888).apply {
        Canvas(this).drawRect(0f, 0f, 200f, 300f, Paint().apply { shader = LinearGradient(0f, 0f, 0f, 300f, top, bottom, Shader.TileMode.CLAMP) })
    }

    @Before fun answers() {
        val covers = listOf(0xFF2F6F62 to 0xFFE3B34C, 0xFFB03A2E to 0xFF2B1B17, 0xFF3B5BA5 to 0xFFE87A5D, 0xFFF3B941 to 0xFF3B5BA5, 0xFF8E6BA8 to 0xFF20243A)
        val engine = FakeImageLoaderEngine.Builder().apply { covers.forEachIndexed { i, (top, bottom) -> intercept(address(i), art(top.toInt(), bottom.toInt()).asImage()) } }.build()
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(RuntimeEnvironment.getApplication()).components { add(engine) }.build())
    }

    @After fun reset() = SingletonImageLoader.reset()

    private fun address(i: Int) = "https://covers.example/$i.jpg"

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("The Lantern Keeper", "reading", 41.8, "Mara Ellison", id = "c1").copy(ownCoverUrl = address(1)))
        book = BookRow("book-c1", "The Lantern Keeper", authors = listOf("Mara Ellison"))
        details = BookDetails(publishedYear = 2020, pageCount = 272, genres = listOf(BookDetails.Genre("fantasy", "Fantasy")), description = "Mara keeps the last lantern on a coast the ships have forgotten.")
        covers = listOf(
            CoverOption(address(0), "Harbor House · 2021 · Paperback · 1,204 readers on Hardcover", "eng", recommended = true),
            CoverOption(address(1), "Harbor House · 2020 · Hardcover", "eng", current = true),
            CoverOption(address(2), "Tide & Co. · 2022", "eng"),
            CoverOption(address(3), "Costa Libros · 2023 · Tapa blanda", "spa"),
            CoverOption(address(4), "The Lantern Keeper", null),
        )
    }

    private fun draw(name: String, then: ComposeUiTest.() -> Unit) = picture(name, until = hasText("About this book"), then = {
        onNode(hasClickAction() and hasContentDescription("Choose cover art")).performClick()
        waitUntilAtLeastOneExists(hasText("Upload your own"), 5_000)
        then()
    }) {
        val copies = remember { copiesHere() }
        val places = remember { Places().apply { select(Tab.Library); open(BookKey("book-c1")) } }
        MainScreen(service, copies, Account(ME, "sam@example.com"), places) {}
    }

    @Test fun `every edition of a book`() = draw("covers") { waitUntilAtLeastOneExists(hasContentDescription("Current, Harbor House · 2020 · Hardcover"), 5_000) }

    @Test fun `while they're looked for`() {
        service.before = { if (it.startsWith("coverOptions")) awaitCancellation() }
        draw("covers-looking") { waitUntilAtLeastOneExists(hasContentDescription("Looking for covers"), 5_000) }
    }

    @Test fun `none are known, and your own is the standard one`() {
        service.covers = emptyList()
        service.books = service.books.map { it.copy(ownCoverUrl = null) }
        draw("covers-none") { waitUntilAtLeastOneExists(hasText("Open Library doesn't list", substring = true), 5_000) }
    }

    @Test fun `the page of a book with a cover`() = picture("covers-page", until = hasText("About this book")) {
        val copies = remember { copiesHere() }
        val places = remember { Places().apply { select(Tab.Library); open(BookKey("book-c1")) } }
        MainScreen(service, copies, Account(ME, "sam@example.com"), places) {}
    }
}

package live.bookworms.app.share

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasText
import java.io.ByteArrayOutputStream
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.library.Notes
import live.bookworms.app.settings.PublicPagePanel
import live.bookworms.app.settings.SettingsModel
import live.bookworms.rules.Moment
import live.bookworms.rules.ReadingPicture
import live.bookworms.rules.WrapLine
import live.bookworms.rules.WrapMonth
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

/** Your reading as a picture. The picture itself is the website's: here one stands in for it. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class SharePictures {
    @get:Rule val provider = ForgetsFolders()

    private val service = FakeBackend().apply {
        drawn = card(1080, 1080, Color.rgb(28, 24, 38), Color.rgb(243, 185, 65))
        wraps = listOf(
            WrapMonth(
                "2026-11", "November 2026", hasCovers = true,
                stats = listOf(WrapLine("books", "4 books finished"), WrapLine("pages", "812 pages read"), WrapLine("hours", "3 hours listened"), WrapLine("days", "17 days reading"), WrapLine("streak", "9 days in a row")),
            ),
        )
    }

    private fun studio() = PictureStudio(service, PictureFiles(RuntimeEnvironment.getApplication()), copiesHere(), ME)

    private fun draw(name: String, shown: SemanticsMatcher, then: ComposeUiTest.() -> Unit = {}, content: @Composable () -> Unit) = picture(name, until = shown, then = then, content = content)

    @Test fun `a picture to share`() = draw("share-picture", hasText("Save to your photos")) { SharePictureSheet(Moment.Streak(12), remember { studio() }) {} }

    @Test fun `your library card`() {
        val settings = SettingsModel(service, copiesHere(), ME, Notes())
        draw("share-library-card", hasText("Share")) { LibraryCardSheet("sam", remember { studio() }, { PublicPagePanel(settings) }) {} }
    }

    @Test fun `a cut-out`() {
        service.drawn = card(420, 1080, Color.rgb(250, 245, 233), Color.rgb(47, 111, 98))
        draw("share-cutout", hasText("Copy")) { SharePictureSheet(Moment.Reading(ReadingPicture.Bookmark), remember { studio() }) {} }
    }

    @Test fun `a picture that couldn't be drawn`() {
        service.before = { throw BackendError(null, "offline", "") }
        draw("share-failed", hasText("Try again")) { SharePictureSheet(Moment.Streak(12), remember { studio() }) {} }
    }

    @Test fun `a quote too long for a square`() =
        draw("share-long", hasText("That's too long", substring = true)) { SharePictureSheet(Moment.Quote("A light is a promise. ".repeat(40).trim(), "The Lantern Keeper", "Mara Ellison", null, "b1"), remember { studio() }) {} }

    @Test fun `the month in books`() = draw("share-month", hasText("4 books finished")) { MonthWrapSheet(remember { MonthWrapModel(service) { "2026-12-03" } }, remember { studio() }) {} }
}

/** Something like a picture the website draws. */
internal fun card(width: Int, height: Int, page: Int, mark: Int): ByteArray = ByteArrayOutputStream().also { out ->
    Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).apply {
        Canvas(this).run {
            drawRoundRect(0f, 0f, width.toFloat(), height.toFloat(), 40f, 40f, Paint().apply { color = page })
            drawCircle(width / 2f, height * 0.4f, width / 5f, Paint().apply { color = mark })
            drawRect(width * 0.2f, height * 0.75f, width * 0.8f, height * 0.8f, Paint().apply { color = mark })
        }
    }.compress(Bitmap.CompressFormat.PNG, 100, out)
}.toByteArray()

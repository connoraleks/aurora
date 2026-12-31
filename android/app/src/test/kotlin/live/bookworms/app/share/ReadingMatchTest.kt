package live.bookworms.app.share

import android.graphics.Color
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isNotEnabled
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.Moment
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

/** How well your ratings match a friend's, on a picture. */
class ReadingMatchTest : OnPicture() {
    private var closed = 0
    private val names = "Show our first names"
    private val toggle get() = page.onNode(button(names))

    private fun match() = turn.setContent { BookWormsTheme { ReadingMatchSheet("ana", studio) { closed++ } } }

    @Test fun `it names nobody until you switch that on, and then it's drawn again`() {
        match()
        there(hasText("Reading match"))
        there(hasText("It says \"Me\" and \"A friend\" unless you show your names.", substring = true))
        ready()
        toggle.assertIsOff()
        page.everyTargetIsBigEnough()
        val slow = CompletableDeferred<Unit>()
        service.before = { slow.await() }
        service.drawn = png(Color.BLUE)
        tap(names)
        there(hasText("Check that your friend is happy to be named.", substring = true))
        // The one before stays in its place, and can't be sent for the one you asked for.
        there(button("Share") and isNotEnabled())
        slow.complete(Unit)
        ready()
        assertEquals(listOf(Moment.Match("ana"), Moment.Match("ana", named = true)).map { "picture $it square night" }, pictures)
        tap("Share")
        assertArrayEquals(png(Color.BLUE), sent()!!.file().bytes())
        turn.emulateSavedInstanceStateRestore()
        ready()
        toggle.assertIsOn()
        assertEquals(2, pictures.size)
        tap("Close")
        until { closed == 1 }
    }

    @Test fun `with too few books you both rated it says so, and there's nothing to try again`() {
        val few = "You need three books you've both rated. Rate a few your friend has read."
        service.before = { throw BackendError(422, "website", "", forReader = few) }
        match()
        there(hasText(few))
        gone(button("Try again"))
        gone(button("Share"))
    }
}

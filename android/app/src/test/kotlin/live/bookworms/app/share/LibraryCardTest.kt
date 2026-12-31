package live.bookworms.app.share

import android.content.Intent
import android.graphics.Color
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isNotEnabled
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Look
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.Moment
import live.bookworms.rules.PictureLook
import live.bookworms.rules.PictureShape
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import org.robolectric.Shadows.shadowOf

/** Your library card, front and back, with your name or without. */
class LibraryCardTest : OnPicture() {
    private var closed = 0
    private val name = "Show my name"

    private fun card(look: Look = Look()) = turn.setContent { BookWormsTheme(look) { LibraryCardSheet("sam", studio) { closed++ } } }

    @Test fun `it opens on the front with your name, and is turned over`() {
        card()
        there(hasText("Library card"))
        ready()
        picked("Front")
        page.onNode(button(name)).assertIsOn()
        there(picture("Your library card, with your name, on a picture"))
        page.everyTargetIsBigEnough()
        tap("Back")
        ready()
        there(picture("The back of your library card, with your latest finishes stamped in, on a picture to share"))
        there(hasText("Private books stay off. Switch off your name", substring = true))
        assertEquals(listOf("picture ${Moment.LibraryCard("sam")} square night", "picture ${Moment.CheckoutCard("sam")} square night"), pictures)
        turn.emulateSavedInstanceStateRestore()
        picked("Back")
        assertEquals(2, pictures.size)
        tap("Close")
        until { closed == 1 }
    }

    @Test fun `without your name the one with it can't be sent, and its link says nothing of you`() {
        card()
        ready()
        val slow = CompletableDeferred<Unit>()
        service.before = { slow.await() }
        service.drawn = png(Color.BLUE)
        tap(name)
        page.onNode(button(name)).assertIsOff()
        there(hasText("It doesn't name you.", substring = true))
        page.onNode(button("Share")).assert(isNotEnabled())
        slow.complete(Unit)
        ready()
        tap("Share")
        sent()!!.let {
            assertArrayEquals(png(Color.BLUE), it.file().bytes())
            assertEquals("https://bookworms.live", it.getStringExtra(Intent.EXTRA_TEXT))
        }
    }

    @Test fun `with your name your page goes along`() {
        card()
        tap("Share")
        assertEquals("https://bookworms.live/people/sam", sent()!!.getStringExtra(Intent.EXTRA_TEXT))
    }

    @Test fun `it opens in the app's own look, and other pictures keep theirs`() {
        studio.pick(PictureStyle(PictureShape.Tall, PictureLook.Night))
        card(Look("paper"))
        ready()
        assertEquals("picture ${Moment.LibraryCard("sam")} tall paper", pictures.single())
        tap("Night")
        until { pictures.last() == "picture ${Moment.LibraryCard("sam")} tall night" }
        tap("Paper")
        until { pictures.size == 3 }
        assertEquals(PictureLook.Night, studio.style.value?.look)
        tap("Back")
        until { pictures.last() == "picture ${Moment.CheckoutCard("sam")} tall paper" }
    }

    @Test fun `the link alone goes also when there's no picture`() {
        service.before = { throw BackendError(null, "offline", "") }
        card()
        there(button("Try again"))
        gone(button("Share"))
        there(hasText("Or send only the link to your page."))
        tap("Share my profile")
        assertEquals("https://bookworms.live/people/sam", sent()!!.getStringExtra(Intent.EXTRA_TEXT))
    }
}

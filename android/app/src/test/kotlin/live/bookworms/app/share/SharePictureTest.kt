package live.bookworms.app.share

import android.content.ActivityNotFoundException
import android.content.ClipboardManager
import android.content.Intent
import android.graphics.Color
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.isNotEnabled
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.Moment
import live.bookworms.rules.ReadingPicture
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements
import org.robolectric.shadows.ShadowInstrumentation

class SharePictureTest : OnPicture() {
    private val streak = Moment.Streak(12)
    private val bookmark = Moment.Reading(ReadingPicture.Bookmark)
    private val red = png(Color.RED)
    private val blue = png(Color.BLUE)
    private fun close() {
        tap("Close")
        gone(hasText("Share as picture"))
    }
    private val failed = "The picture couldn't be drawn. Try again."

    @Test fun `the picture, what it shows, and what you can do with it`() {
        show(streak)
        there(picture("A 12-day reading streak on a picture"))
        there(hasText("Share as picture"))
        there(hasText("The picture shows your streak and the last four weeks. It doesn't name you."))
        assertEquals(listOf("picture $streak square night"), pictures)
        gone(button("Copy"))
        page.everyTargetIsBigEnough()
        tap("Share")
        val sent = sent()!!
        assertArrayEquals(red, sent.file().bytes())
        assertEquals("reading-streak.png", sent.file().lastPathSegment)
        assertEquals("https://bookworms.live", sent.getStringExtra(Intent.EXTRA_TEXT))
    }

    @Test fun `a book's picture brings its page along`() {
        show(Moment.Finished("b1", "Dune"))
        tap("Share")
        assertEquals("https://bookworms.live/books/b1", sent()!!.getStringExtra(Intent.EXTRA_TEXT))
    }

    @Test fun `a passage too long for a square says so, and isn't asked for`() {
        val long = Moment.Quote("a tide ".repeat(130).trim(), "Piranesi", null, null, "b1")
        show(long)
        there(hasText("That's too long for a square card", substring = true))
        gone(button("Share"))
        gone(button("Try again"))
        assertEquals(emptyList<String>(), pictures)
        tap("Tall (stories)")
        ready()
        gone(hasText("That's too long", substring = true))
        assertEquals(1, pictures.size)
        tap("Square")
        there(hasText("That's too long for a square card", substring = true))
        gone(button("Share"))
        gone(picture(long.alt))
    }

    @Test @Config(fontScale = 2f, qualifiers = "w320dp-h700dp-xhdpi")
    fun `at the largest text everything can still be tapped`() {
        show(bookmark)
        ready()
        page.everyTargetIsBigEnough()
    }

    @Test fun `the last one asked for is the one that shows and goes out`() {
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it.endsWith("square paper")) slow.await() }
        show(streak)
        ready()
        tap("Paper")
        // The one before stays to look at, and can't be sent for the one you asked for.
        there(button("Share") and isNotEnabled())
        there(button("Save to your photos") and isNotEnabled())
        there(picture(streak.alt))
        service.drawn = blue
        tap("Tall (stories)")
        ready()
        slow.complete(Unit)
        page.waitForIdle()
        tap("Share")
        assertArrayEquals(blue, sent()!!.file().bytes())
        assertEquals(listOf("square night", "square paper", "tall paper"), pictures.map { it.substringAfterLast(") ").takeLast(12).trim() })
    }

    @Test fun `an app that was given one can still read it after another was drawn`() {
        show(streak)
        tap("Share")
        val given = sent()!!.file()
        service.drawn = blue
        tap("Paper")
        ready()
        tap("Share")
        assertNotEquals(given, sent()!!.file())
        assertArrayEquals(red, given.bytes())
    }

    @Test fun `turning the phone keeps it, and asks for nothing twice`() {
        val slow = CompletableDeferred<Unit>()
        service.before = { slow.await() }
        show(streak)
        until { pictures.isNotEmpty() }
        turn.emulateSavedInstanceStateRestore()
        slow.complete(Unit)
        ready()
        turn.emulateSavedInstanceStateRestore()
        ready()
        assertEquals(1, pictures.size)
    }

    @Test fun `after Android closed the app the bookmark is the one you had`() {
        show(bookmark)
        tap("Night")
        ready()
        next = studio()
        turn.emulateSavedInstanceStateRestore()
        until { pictures.size == 3 }
        assertTrue("$pictures", pictures.last().endsWith("square night"))
    }

    @Test fun `the shape and look stay for the next picture`() {
        show(streak)
        tap("Tall (stories)")
        tap("Paper")
        ready()
        close()
        next = studio()
        moment = Moment.Year(2026)
        picked("Tall (stories)")
        picked("Paper")
        until { pictures.last() == "picture ${Moment.Year(2026)} tall paper" }
        assertEquals("only that one", 1, pictures.count { "Year" in it })
    }

    @Test fun `a bookmark opens in Paper and has one shape, and its look isn't kept for the others`() {
        show(bookmark)
        picked("Paper")
        gone(button("Square"))
        ready("Copy")
        tap("Night")
        until { pictures.size == 2 }
        assertEquals(listOf("paper", "night"), pictures.map { it.substringAfterLast(" ") })
        ready("Copy")
        moment = streak
        picked("Night")
        moment = bookmark
        picked("Paper")
    }

    @Test fun `the bookmark can be copied, to paste over a photo`() {
        show(bookmark)
        tap("Copy")
        there(button("Copied"))
        assertTrue(page.onNode(button("Copied")).alive())
        val copied = page.activity.getSystemService(ClipboardManager::class.java).primaryClip!!.getItemAt(0).uri
        tap("Night")
        ready("Copy")
        close()
        assertArrayEquals(red, copied.bytes())
    }

    @Test fun `it's saved to your photos, and says so`() {
        val album = album()
        show(streak)
        tap("Save to your photos")
        there(button("Saved to your photos") and isNotEnabled())
        assertTrue(page.onNode(button("Saved to your photos")).alive())
        assertArrayEquals(red, album.file.readBytes())
        // Another picture is another one to save.
        tap("Paper")
        ready("Save to your photos")
    }

    @Test fun `when your photos won't take it, it says so and the picture stays`() {
        val album = album().apply { full = true }
        show(streak)
        tap("Save to your photos")
        there(hasText("The picture couldn't be saved. Try again."))
        there(picture(streak.alt))
        album.full = false
        tap("Save to your photos")
        there(button("Saved to your photos"))
        gone(hasText("The picture couldn't be saved. Try again."))
    }

    @Test fun `with nothing to draw it says why, and there's nothing to share`() {
        service.before = { throw BackendError(422, "website", "", forReader = "There's no streak to share yet.") }
        show(streak)
        there(hasText("There's no streak to share yet."))
        assertTrue(page.onNode(hasText("There's no streak to share yet.")).alive())
        for (name in listOf("Share", "Save to your photos", "Try again")) gone(button(name))
    }

    @Test fun `when the website couldn't draw it and says to try again, you can`() {
        service.before = { throw BackendError(500, "website", "", forReader = failed) }
        show(streak)
        there(hasText(failed))
        service.before = {}
        tap("Try again")
        ready()
    }

    @Test fun `without a connection it can be tried again`() {
        service.before = { throw BackendError(null, "offline", "") }
        show(streak)
        there(hasText("The picture couldn't be drawn. Check your connection and try again."))
        service.before = {}
        tap("Try again")
        ready()
        gone(hasText("couldn't be drawn", substring = true))
    }

    @Test fun `what isn't a picture isn't handed on`() {
        service.drawn = "<html>".toByteArray()
        show(streak)
        there(hasText(failed))
        gone(button("Share"))
    }

    @Test fun `with no room on the phone it says so`() {
        File(RuntimeEnvironment.getApplication().cacheDir, "share-pictures").writeText("in the way")
        show(streak)
        there(hasText(failed))
    }

    @Test @Config(shadows = [NobodyThere::class])
    fun `with no app to share with it says so`() {
        show(streak)
        tap("Share")
        there(hasText("There's no app here to share it with."))
        there(button("Share") and isEnabled())
    }

    @Test fun `closed and opened again it's drawn anew`() {
        show(streak)
        ready()
        close()
        assertNull(studio.drawing.value.image)
        moment = streak
        ready()
        assertEquals(2, pictures.size)
    }

    @Implements(android.app.Instrumentation::class)
    class NobodyThere : ShadowInstrumentation() {
        @Implementation
        override fun execStartActivity(
            who: android.content.Context?, contextThread: android.os.IBinder?, token: android.os.IBinder?, target: android.app.Activity?, intent: Intent?, requestCode: Int, options: android.os.Bundle?,
        ): android.app.Instrumentation.ActivityResult? = if (intent?.action == Intent.ACTION_CHOOSER) throw ActivityNotFoundException() else super.execStartActivity(who, contextThread, token, target, intent, requestCode, options)
    }
}

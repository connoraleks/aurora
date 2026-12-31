package live.bookworms.app.settings

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performScrollTo
import androidx.test.core.app.ApplicationProvider
import java.io.File
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.shell.AcknowledgementsKey
import live.bookworms.app.shell.NoticeKey
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

/** Whose work is in the app, and its licenses. */
class AcknowledgementsTest : OnSettings() {
    private val notices = Notices.of(ApplicationProvider.getApplicationContext())

    // Out of date? Run: npm run notices:android

    @Test fun `every library in the release build is there`() {
        val shipped = System.getProperty("libraries")!!.split(",")
        assertTrue("$shipped", shipped.size > 100)
        val named = notices.libraries.flatMap { it.modules }
        assertEquals("No notice for these", emptyList<String>(), shipped.filter { library -> named.none { library.startsWith(it) } })
        assertEquals("No longer in the app", emptyList<String>(), named.filter { module -> shipped.none { it.startsWith(module) } })
    }

    @Test fun `every font is there`() {
        val fonts = File("src/main/res/font").list()!!.toList()
        assertEquals(emptyList<String>(), fonts.filter { font -> notices.fonts.none { notice -> notice.files.any { "font/$font".startsWith(it) } } })
    }

    @Test fun `each has its license in full`() {
        for (notice in notices.libraries + notices.fonts) assertTrue(notice.name, notices.text(notice).length > 500)
        val okio = notices.text(notices.libraries.single { it.name == "Okio" })
        assertTrue("TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION" in okio && "END OF TERMS AND CONDITIONS" in okio)
        assertTrue("Jan Tennert" in notices.text(notices.libraries.single { it.name == "supabase-kt" }))
    }

    @Test fun `one opens its license, and leads to its project`() {
        open()
        tap("Acknowledgements")
        appears("Book Worms is built with open-source software that other people made and shared. Tap one to read its license.")
        heading("Fonts, drawings and definitions").performScrollTo().assertIsDisplayed()
        tap("Ktor")
        appears("TERMS AND CONDITIONS FOR USE")
        assertEquals(NoticeKey("Ktor"), places.stack(places.tab).last())
        heading("Ktor").assertIsDisplayed()
        page.onNode(hasText("Apache-2.0")).assertIsDisplayed()
        tap("Project page")
        assertEquals("https://github.com/ktorio/ktor", shadowOf(page.activity).nextStartedActivity.dataString)
        page.runOnIdle { places.back() }
        appears("Libraries the website uses")
        tap("Libraries the website uses")
        assertEquals("https://bookworms.live/acknowledgements", shadowOf(page.activity).nextStartedActivity.dataString)
    }

    @Test fun `back from a license you're where you were in the list`() {
        open()
        tap("Acknowledgements")
        appears("Libraries the website uses")
        val last = notices.fonts.last().name
        tap(last)
        appears("Project page")
        page.runOnIdle { places.back() }
        until { page.onAllNodes(hasText("Libraries the website uses")).fetchSemanticsNodes().isNotEmpty() && page.onAllNodes(hasText("Project page")).fetchSemanticsNodes().isEmpty() }
        button(last).assertIsDisplayed()
    }

    @Test fun `every row is big enough, also with the largest text`() {
        RuntimeEnvironment.setFontScale(2f)
        places.open(AcknowledgementsKey)
        show()
        appears("Tap one to read its license.")
        page.everyTargetIsBigEnough()
    }
}

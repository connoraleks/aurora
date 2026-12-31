package live.bookworms.app.friends

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.MyPage
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import live.bookworms.rules.PagePanels
import live.bookworms.rules.Panel
import live.bookworms.rules.Prompt
import live.bookworms.rules.PromptAnswer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private const val LINE = "Your status"
private const val PIN = "Pin it so it stays"

/** The steps of Customize your page that are words and order, each saved by itself. */
class PageStepsTest : OnYourPage() {
    // The status

    @Test fun `a status counts its letters and says until when it shows`() {
        open(PageStep.Status, PIN)
        assertTrue(has(hasText("A line under your name, like an away message. It disappears after 7 days unless you pin it.")))
        toggle(PIN).assertIsNotEnabled()
        write(LINE, "Up late")
        appears("Shows until Jan 7. 7/80")
        toggle(PIN).assertIsEnabled().performClick()
        appears("Stays until you change it. 7/80")
        page.everyTargetIsBigEnough()
        assertEquals(listOf("""savePage {"status_text":"Up late","status_pinned":true}"""), save())
    }

    @Test fun `it stops at eighty letters`() {
        open(PageStep.Status, PIN)
        write(LINE, "a".repeat(90))
        appears("80/80")
    }

    @Test fun `the week goes on from when you wrote it, and starts again with other words`() {
        service.myPage = MyPage("Up late", "${before(2 * 24 * 60)}")
        open(PageStep.Status, "Shows until Jan 5. 7/80")
        write(LINE, "Up later")
        appears("Shows until Jan 7. 8/80")
        write(LINE, "Up late")
        appears("Shows until Jan 5. 7/80")
    }

    @Test fun `one that stopped says how to show it again`() {
        service.myPage = MyPage("Up late", "${before(8 * 24 * 60)}")
        open(PageStep.Status, "It stopped showing on Dec 30. Change it, or pin it to show it again.")
        // As it is there's nothing to save: it wouldn't show it again.
        button("Save").assertIsNotEnabled()
        toggle(PIN).performClick()
        appears("Stays until you change it. 7/80")
        button("Save").assertIsEnabled()
    }

    @Test fun `without words nothing is pinned`() {
        service.myPage = MyPage("Up late", "${before(60)}", pinned = true)
        open(PageStep.Status, "Stays until you change it")
        toggle(PIN).assertIsOn()
        write(LINE, "  ")
        appears("A line under your name")
        toggle(PIN).assertIsOff().assertIsNotEnabled()
        assertEquals(listOf("""savePage {"status_text":null,"status_pinned":false}"""), save())
    }

    // What every step has

    @Test fun `closing with something changed asks first, and offers to save it`() {
        open(PageStep.Status, PIN)
        write(LINE, "Up late")
        appears("7/80")
        called("Cancel").performClick()
        until { has(hasText("Save your changes?")) }
        page.onAllNodes(hasText("Save") and hasClickAction()).onLast().performClick()
        until { step == null }
        assertEquals(listOf("""savePage {"status_text":"Up late","status_pinned":false}"""), sent)
    }

    @Test fun `with nothing changed it closes, and what you took back isn't a change`() {
        service.myPage = MyPage("Up late", "${before(60)}")
        open(PageStep.Status, "7/80")
        write(LINE, "Up later")
        write(LINE, "Up late ")
        page.waitForIdle()
        called("Cancel").performClick()
        until { step == null }
        assertEquals(emptyList<String>(), sent)
    }

    @Test fun `it can't be changed before it's loaded`() {
        service.before = { if (it == "myPage") throw lost }
        open(PageStep.Status, "Couldn't load your page. Check your connection and try again.")
        assertFalse(has(hasSetTextAction()))
        button("Save").assertIsNotEnabled()
        service.before = {}
        button("Try again").performClick()
        appears(PIN)
        button("Save").assertIsNotEnabled()
        write(LINE, "Up late")
        button("Save").assertIsEnabled()
    }

    @Test fun `what didn't save says so and keeps what you wrote`() {
        open(PageStep.Status, PIN)
        write(LINE, "Up late")
        service.before = { if (it.startsWith("savePage")) throw BackendError(500, "XX000", "no") }
        button("Save").performClick()
        appears(BookActions.DIDNT_SAVE)
        assertEquals("Up late", field(LINE).fetchSemanticsNode().config.getOrNull(SemanticsProperties.EditableText)?.text)
        service.before = {}
        write(LINE, "Up late again")
        goes(BookActions.DIDNT_SAVE)
        save()
        assertEquals("Up late again", service.myPage.status)
    }

    @Test fun `while it's saving nothing can be changed`() {
        val gate = CompletableDeferred<Unit>()
        open(PageStep.Status, PIN)
        write(LINE, "Up late")
        appears("7/80")
        service.before = { if (it.startsWith("savePage")) gate.await() }
        button("Save").performClick()
        until { service.asked.any { it.startsWith("savePage") } }
        toggle(PIN).assertIsNotEnabled()
        page.onNode(hasText(LINE)).assertIsNotEnabled()
        gate.complete(Unit)
        until { step == null }
    }

    @Test fun `what you wrote is there after Android closed the app`() {
        service.myPage = MyPage("Up late", "${before(60)}")
        open(PageStep.Status, "7/80")
        write(LINE, "Up later")
        toggle(PIN).performClick()
        appears("Stays until you change it. 8/80")
        turn.emulateSavedInstanceStateRestore()
        appears("Stays until you change it. 8/80")
        assertEquals("Up later", field(LINE).fetchSemanticsNode().config.getOrNull(SemanticsProperties.EditableText)?.text)
        assertEquals(listOf("""savePage {"status_text":"Up later","status_pinned":true}"""), save())
    }

    @Test fun `only its own part of the page is saved, over what changed elsewhere meanwhile`() {
        open(PageStep.Status, PIN)
        write(LINE, "Up late")
        // The answer gets lost, so what your page has is asked again before the next try.
        service.before = { if (it.startsWith("savePage") || it == "myPage") throw BackendError(504, "timeout", "") }
        button("Save").performClick()
        appears(BookActions.DIDNT_SAVE)
        service.before = {}
        service.myPage = service.myPage.copy(panels = PagePanels(hidden = listOf(Panel.Quotes)))
        save()
        assertEquals(listOf(Panel.Quotes), service.myPage.panels.hidden)
    }

    // Questions

    @Test fun `a question is picked from those you haven't answered, three at most`() {
        open(PageStep.Questions, "Pick a question")
        assertTrue(has(hasText("Pick up to 3 and answer each in a line. Anyone who can see your profile sees your answers.")))
        button("Pick a question").performClick()
        pick("My reading snack")
        until { has(isHeading() and hasText("My reading snack")) }
        write("My reading snack", "Toast")
        tap("Add another question")
        assertFalse("one you have isn't offered again", has(hasText("My reading snack") and hasClickAction() and !hasSetTextAction()))
        pick("Where I read best")
        until { has(isHeading() and hasText("Where I read best")) }
        write("Where I read best", "The bath")
        tap("Add another question")
        pick("Next on my list")
        appears("That's all three. Remove one to swap it out.")
        assertFalse(has(hasText("Add another question")))
        page.everyTargetIsBigEnough()
        assertEquals("one without an answer isn't kept", listOf("""savePage {"prompts":[{"key":"snack","answer":"Toast"},{"key":"where","answer":"The bath"}]}"""), save())
    }

    @Test fun `one is taken off, and comes back empty`() {
        service.myPage = MyPage(answers = listOf(PromptAnswer(Prompt.Snack, "Toast"), PromptAnswer(Prompt.Where, "The bath")))
        open(PageStep.Questions, "My reading snack")
        called("Remove: My reading snack").performClick()
        until { !has(isHeading() and hasText("My reading snack")) }
        assertEquals("The bath", field("Where I read best").fetchSemanticsNode().config.getOrNull(SemanticsProperties.EditableText)?.text)
        tap("Add another question")
        pick("My reading snack")
        until { has(isHeading() and hasText("My reading snack")) }
        assertEquals("", field("My reading snack").fetchSemanticsNode().config.getOrNull(SemanticsProperties.EditableText)?.text)
        assertEquals(listOf("""savePage {"prompts":[{"key":"where","answer":"The bath"}]}"""), save())
    }

    @Test fun `an answer is a hundred and forty letters at most`() {
        service.myPage = MyPage(answers = listOf(PromptAnswer(Prompt.Snack, "Toast")))
        open(PageStep.Questions, "My reading snack")
        write("My reading snack", "a".repeat(200))
        assertEquals(140, field("My reading snack").fetchSemanticsNode().config.getOrNull(SemanticsProperties.EditableText)?.length)
        save()
        assertEquals(140, service.myPage.answers.single().answer.length)
    }

    // The order

    @Test fun `every panel in your order, moved, switched off and saved together`() {
        open(PageStep.Arrange, "Theme book")
        assertEquals(12, moves().size)
        assertEquals("2 Top 8 Your all-time favorites, in order", moves()[1])
        assertTrue(has(hasText("Drag the handles to put the panels in order, and switch off the ones you don't want. Hiding only tidies your page: who can see your library is still in Settings, Privacy.")))
        called("Move Top 8").performClick()
        pick("Move up")
        until { moves().first() == "1 Top 8 Your all-time favorites, in order" }
        toggle("Show Questions").assertIsOn().performClick()
        until { moves()[3] == "4 Questions Hidden from your page" }
        page.everyTargetIsBigEnough()
        val order = (listOf(Panel.TopBooks, Panel.ThemeBook) + Panel.entries.drop(2)).joinToString(",") { "\"${it.key}\"" }
        assertEquals(listOf("""savePage {"panel_order":[$order],"panels_hidden":["prompts"]}"""), save())
    }

    @Test fun `a panel is dragged by its handle`() {
        open(PageStep.Arrange, "Theme book")
        val high = called("Move Theme book").getUnclippedBoundsInRoot().run { bottom - top }
        called("Move Theme book").performTouchInput { swipe(center, center + Offset(0f, (high * 1.9f).toPx()), 400) }
        until { moves().first().startsWith("1 Top 8") }
        assertEquals("2 Theme book The one book that sums you up", moves()[1])
        assertEquals(emptyList<String>(), sent)
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("savePage")) gate.await() }
        button("Save").performClick()
        until { service.asked.any { it.startsWith("savePage") } }
        called("Move Theme book").performClick()
        pick("Move up")
        page.waitForIdle()
        assertTrue("not while it's being saved", moves().first().startsWith("1 Top 8"))
        gate.complete(Unit)
        until { step == null }
    }

    @Test fun `the steps have the names of the page they're opened from`() {
        for (one in listOf(PageStep.Status to "Status line", PageStep.Questions to "Questions", PageStep.Arrange to "Arrange your page")) assertEquals(one.second, one.first.title)
        open(PageStep.Arrange, "Theme book")
        page.onNode(isHeading() and hasText("Arrange your page")).assertIsDisplayed()
        page.onNode(hasContentDescription("Show Guestbook")).performScrollTo().assertIsOn()
    }
}

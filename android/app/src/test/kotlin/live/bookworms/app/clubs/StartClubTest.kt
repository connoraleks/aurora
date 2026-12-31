package live.bookworms.app.clubs

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StartClubTest : OnClubs() {
    private var open by mutableStateOf(true)
    private fun show() = onClubs { if (open) StartClubSheet(yourClubs, notes, { opened += "club $it" }) { open = false } }
    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun made() = service.asked.filter { it.startsWith("createClub") }

    @Test fun `a name is all it takes, and then it opens`() {
        show()
        appears("Start a club")
        button("Create club").assertIsNotEnabled()
        field("Club name").performTextInput("  Night Owls ")
        button("Create club").assertIsEnabled()
        page.everyTargetIsBigEnough()
        button("Create club").performClick()
        until { opened == listOf("club club-Night Owls") }
        assertFalse(open)
        assertEquals(listOf("createClub Night Owls, null"), made())
    }

    @Test fun `with what it's about`() {
        show()
        field("Club name").performTextInput("Night Owls")
        field("What's it about? (optional)").performTextInput("One chapter after ten.\nNo spoilers.")
        button("Create club").performClick()
        until { !open }
        assertEquals(listOf("createClub Night Owls, One chapter after ten.\nNo spoilers."), made())
    }

    @Test fun `too long says by how much, and isn't sent`() {
        show()
        field("Club name").performTextInput("a".repeat(81))
        button("Create club").performClick()
        appears("That's 81 characters. A club's name can have 80.")
        field("Club name").performTextReplacement("a".repeat(80))
        goes("That's 81 characters")
        field("What's it about? (optional)").performTextInput("b".repeat(1001))
        button("Create club").performClick()
        appears("That's 1,001 characters. This can have 1,000.")
        assertTrue(made().isEmpty())
        field("What's it about? (optional)").performTextReplacement("b".repeat(1000))
        button("Create club").performClick()
        until { !open }
        assertEquals(1, made().size)
    }

    @Test fun `two taps make one`() {
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("createClub")) gate.await() }
        show()
        field("Club name").performTextInput("Night Owls")
        val tap = button("Create club").fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread { tap(); tap() }
        page.waitForIdle()
        assertTrue(open)
        gate.complete(Unit)
        until { !open }
        assertEquals(1, made().size)
        assertEquals(listOf("club club-Night Owls"), opened)
    }

    @Test fun `one that failed keeps what you wrote`() {
        service.before = { if (it.startsWith("createClub")) throw BackendError(500, "XX000", "no") }
        show()
        field("Club name").performTextInput("Night Owls")
        button("Create club").performClick()
        appears("Couldn't create the club. Try again.")
        service.before = {}
        button("Create club").performClick()
        until { opened == listOf("club club-Night Owls") }
    }

    @Test fun `what you wrote isn't dropped without asking`() {
        show()
        field("Club name").performTextInput("Night Owls")
        called("Cancel").performClick()
        appears("Discard what you wrote?")
        dialog("Keep writing").performClick()
        assertTrue(open)
        called("Cancel").performClick()
        dialog("Discard").performClick()
        until { !open }
        assertTrue(opened.isEmpty() && made().isEmpty())
    }

    @Test fun `it's there when the phone turned`() {
        show()
        field("Club name").performTextInput("Night Owls")
        turn.emulateSavedInstanceStateRestore()
        assertTrue(has(hasText("Night Owls")))
    }

    @Test fun `closed while it's made, it isn't opened over what you do now`() {
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("createClub")) gate.await() }
        show()
        field("Club name").performTextInput("Night Owls")
        button("Create club").performClick()
        called("Cancel").performClick()
        dialog("Discard").performClick()
        until { !open }
        gate.complete(Unit)
        until { yourClubs.lists.value?.clubs.orEmpty().any { it.name == "Night Owls" } }
        assertTrue(opened.isEmpty())
        page.runOnIdle { open = true }
        appears("Create club")
        called("Cancel").performClick()
        until { !open }
        assertTrue("nor later, when the sheet is opened again", opened.isEmpty())
    }
}

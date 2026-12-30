package live.bookworms.app.settings

import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.test.espresso.Espresso
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.UsernameTaken
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.shell.FirstPage
import live.bookworms.app.shell.GenresKey
import live.bookworms.app.shell.SettingsKey
import live.bookworms.app.shell.Tab
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** What you say about yourself, at the top of Settings. */
class ProfileCardTest : OnSettings() {
    private val offline = BackendError(null, "offline", "")

    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun shows(words: String) = page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty()

    init {
        service.profile = service.profile.copy(bio = "Slow burns", genres = listOf("Mystery", "Cozy crime"))
    }

    @Test fun `it says what you said, and who sees it`() {
        open()
        field("Name").assertTextContains("Sam Reed")
        field("Username").assertTextContains("sam")
        field("Bio").assertTextContains("Slow burns")
        button("Favorite genres").performScrollTo().assertTextContains("Mystery, Cozy crime")
        page.onNode(hasText("are visible to people signed in to Book Worms", substring = true)).performScrollTo().assertIsDisplayed()
        page.onAllNodes(hasText("Save")).assertCountEquals(0)
    }

    @Test fun `a new name is on your page at once`() {
        open()
        field("Name").performTextReplacement("Sam R")
        until { sent == listOf("saveProfile name=Sam R") }
        page.runOnIdle { places.select(Tab.You) }
        appears("Sam R")
    }

    @Test fun `a bio stops at 500 letters`() {
        open()
        field("Bio").performTextReplacement("a".repeat(600))
        until { sent == listOf("saveProfile bio=${"a".repeat(500)}") }
    }

    @Test fun `a new username waits for Save`() {
        open()
        field("Username").performTextReplacement("sam_reads")
        until { page.onAllNodes(hasClickAction() and hasText("Save")).fetchSemanticsNodes().isNotEmpty() }
        assertEquals(listOf<String>(), sent)
        button("Save").performClick()
        until { sent == listOf("saveProfile username=sam_reads") }
        until { page.onAllNodes(hasClickAction() and hasText("Save")).fetchSemanticsNodes().isEmpty() }
        page.runOnIdle { places.select(Tab.You) }
        appears("@sam_reads")
    }

    @Test fun `the keyboard's button saves it too, and a taken one says so`() {
        service.before = { if (it.startsWith("save")) throw UsernameTaken() }
        open()
        field("Username").performTextReplacement("mia")
        field("Username").performImeAction()
        appears("That username is taken.")
        button("Save").assertIsEnabled()
        field("Username").assertTextContains("mia")
    }

    @Test fun `Back asks before a username is lost`() {
        open()
        field("Username").performTextReplacement("sam_reads")
        until { page.onAllNodes(hasClickAction() and hasText("Save")).fetchSemanticsNodes().isNotEmpty() }
        called("Back").performClick()
        appears("Save your changes?")
        button("Keep editing").performClick()
        goes("Save your changes?")
        field("Username").assertTextContains("sam_reads")
        Espresso.pressBack()
        appears("Save your changes?")
        button("Discard").performClick()
        until { places.stack(Tab.Home).size == 1 }
        page.runOnIdle { places.open(SettingsKey) }
        appears("Who can see my reading")
        field("Username").assertTextContains("sam")
        assertEquals(listOf<String>(), sent)
    }

    @Test fun `Save in that question saves and leaves, or stays and says why`() {
        service.before = { if (it.startsWith("save")) throw UsernameTaken() }
        open()
        field("Username").performTextReplacement("mia")
        until { page.onAllNodes(hasClickAction() and hasText("Save")).fetchSemanticsNodes().isNotEmpty() }
        called("Back").performClick()
        appears("Save your changes?")
        dialog("Save").performClick()
        appears("That username is taken.")
        assertEquals(listOf(FirstPage(Tab.Home), SettingsKey), places.stack(Tab.Home).toList())
        service.before = {}
        called("Back").performClick()
        appears("Save your changes?")
        dialog("Save").performClick()
        until { places.stack(Tab.Home).size == 1 }
    }

    @Test fun `an empty name isn't saved, and is back when you return`() {
        open()
        field("Name").performTextClearance()
        appears("Add a name.")
        called("Back").performClick()
        until { places.stack(Tab.Home).size == 1 }
        page.runOnIdle { places.open(SettingsKey) }
        appears("Who can see my reading")
        field("Name").assertTextContains("Sam Reed")
        assertEquals(listOf<String>(), sent)
    }

    @Test fun `what you typed comes back after the phone turned or Android closed the app`() {
        open()
        field("Username").performTextReplacement("sam_reads")
        until { page.onAllNodes(hasClickAction() and hasText("Save")).fetchSemanticsNodes().isNotEmpty() }
        turn.emulateSavedInstanceStateRestore()
        appears("Who can see my reading")
        field("Username").assertTextContains("sam_reads")
        assertTrue(shows("Save"))
    }

    @Test fun `genres are picked with a tap, and saved by themselves`() {
        open()
        tap("Favorite genres")
        appears("They show on your profile")
        button("Mystery").assertIsSelected()
        button("Cozy crime").assertIsSelected()
        button("Horror").assertIsNotSelected()
        page.onNode(hasText("2 of 12 picked")).performScrollTo().assertIsDisplayed()
        tap("Horror")
        tap("Mystery")
        until { sent == listOf("saveProfile genres=Cozy crime+Horror") }
        called("Back").performClick()
        appears("Who can see my reading")
        button("Favorite genres").performScrollTo().assertTextContains("Cozy crime, Horror")
    }

    @Test fun `a username that's half typed isn't saved with your genres`() {
        open()
        field("Username").performTextReplacement("sam_r")
        tap("Favorite genres")
        appears("They show on your profile")
        tap("Horror")
        until { sent == listOf("saveProfile genres=Mystery+Cozy crime+Horror") }
        page.onAllNodes(hasClickAction() and hasText("Save")).assertCountEquals(0)
        called("Back").performClick()
        appears("Who can see my reading")
        field("Username").assertTextContains("sam_r")
        assertTrue(shows("Save"))
    }

    @Test fun `one of your own, and no more than twelve`() {
        service.profile = service.profile.copy(genres = (1..11).map { "Genre $it" })
        places.open(SettingsKey)
        places.open(GenresKey)
        show()
        appears("11 of 12 picked")
        button("Add").performScrollTo().assertIsNotEnabled()
        field("Add your own").performTextInput("solarpunk")
        button("Add").performScrollTo().assertIsEnabled().performClick()
        appears("That's all 12. Tap one to take it off.")
        button("Solarpunk").assertIsSelected()
        field("Add your own").assertTextContains("")
        button("Horror").assertIsNotEnabled()
        button("Add").assertIsNotEnabled()
        until { sent.lastOrNull()?.endsWith("+Solarpunk") == true }
    }

    @Test fun `without genres it says None, and what couldn't be saved can be tried again there`() {
        service.profile = service.profile.copy(genres = listOf())
        service.before = { if (it.startsWith("save")) throw offline }
        open()
        button("Favorite genres").performScrollTo().assertTextContains("None")
        tap("Favorite genres")
        appears("0 of 12 picked")
        tap("Poetry")
        appears("Couldn't save your genres. Tap Save to try again.")
        button("Poetry").assertIsSelected()
        service.before = {}
        button("Save").performClick()
        goes("Couldn't save your genres.")
        assertEquals("saveProfile genres=Poetry", sent.last())
    }

    @Test
    @Config(qualifiers = "w360dp-h640dp-xhdpi")
    fun `everything to tap is big enough, also with the largest text`() {
        RuntimeEnvironment.setFontScale(2f)
        open()
        field("Username").performScrollTo().performTextReplacement("sam_reads")
        until { page.onAllNodes(hasClickAction() and hasText("Save")).fetchSemanticsNodes().isNotEmpty() }
        page.everyTargetIsBigEnough()
        tap("Favorite genres")
        appears("They show on your profile")
        page.everyTargetIsBigEnough()
    }
}

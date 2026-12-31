package live.bookworms.app.friends

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.data.Someone
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PersonPageTest : OnPeople() {
    private var left = 0
    private val models = mutableMapOf<String, PersonModel>()

    /** It stays when the phone turns, as in the app. */
    private fun model(username: String) = models.getOrPut(username) { PersonModel(service, store, copies, ME, username) }
    private fun show(id: String) = shows { PersonPage(model("${id}_reads"), store, { left++ }) { opened += "back" } }
    private fun kept(id: String) = runBlocking { copies.read(ME, FriendStore.pageOf("${id}_reads"), Someone.serializer()) }
    private fun more(name: String) {
        called("More").performClick()
        pick(name)
    }

    @Test fun `it says who they are, and which clubs you share`() {
        service.people = service.people.map { if (it.person.id == "ana") it.copy(clubs = listOf("Tidewater", "Night Owls")) else it }
        show("ana")
        appears("Mostly sea stories.")
        page.onNode(isHeading() and hasText("Ana Reyes")).assertIsDisplayed()
        page.onNode(hasText("@ana_reads")).assertIsDisplayed()
        page.onNode(hasText("You're both in Tidewater and Night Owls.")).assertIsDisplayed()
        page.everyTargetIsBigEnough()
    }

    @Test fun `somebody new can be asked, and the request taken back`() {
        show("priya")
        appears("Add friend")
        button("Add friend").performClick()
        appears("Cancel request")
        until { "addFriend priya" in service.asked }
        until { runCatching { button("Cancel request").assertIsEnabled() }.isSuccess }
        button("Cancel request").performClick()
        appears("Add friend")
        assertEquals(emptyList<String>(), service.youAsked - "tom")
    }

    @Test fun `a request that's still on its way can't be taken back yet`() {
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addFriend")) hold.await() }
        show("priya")
        appears("Add friend")
        button("Add friend").performClick()
        appears("Cancel request")
        button("Cancel request").assertIsNotEnabled()
        hold.complete(Unit)
        until { runCatching { button("Cancel request").assertIsEnabled() }.isSuccess }
    }

    @Test fun `somebody who takes no requests can't be asked`() {
        show("quiet")
        appears("@quiet_reads")
        page.waitForIdle()
        assertFalse(has(hasText("Add friend")))
    }

    @Test fun `after you accept, what they let you see is asked again`() {
        show("ines")
        appears("Accept request")
        page.onNode(hasText("Decline")).assertIsDisplayed()
        service.people = service.people.map { if (it.person.id == "ines") it.copy(bio = "Now you see this.") else it }
        button("Accept request").performClick()
        appears("Now you see this.")
        assertFalse(has(hasText("Decline")))
        assertTrue("ines" in service.friendIds)
    }

    @Test fun `a request can be turned down`() {
        show("ines")
        appears("Decline")
        button("Decline").performClick()
        appears("Add friend")
        assertFalse("ines" in service.askedYou)
    }

    @Test fun `ending a friendship asks first`() {
        show("ana")
        appears("Mostly sea stories.")
        more("Unfriend")
        appears("Unfriend Ana Reyes?")
        page.onNode(hasText("They aren't told, and you can add them again later.")).assertIsDisplayed()
        dialog("Cancel").performClick()
        goes("Unfriend Ana Reyes?")
        assertTrue("ana" in service.friendIds)
        more("Unfriend")
        dialog("Unfriend").performClick()
        appears("Add friend")
        assertFalse("ana" in service.friendIds)
    }

    @Test fun `only a friend can be unfriended`() {
        show("priya")
        appears("Add friend")
        called("More").performClick()
        appears("Report")
        assertFalse(has(hasText("Unfriend")))
    }

    @Test fun `blocking asks first, and then the page and its copy go`() {
        show("ana")
        appears("Mostly sea stories.")
        until { kept("ana") != null }
        more("Block")
        appears("You won't see each other anywhere in Book Worms, and any friendship ends. They aren't told.")
        dialog("Block").performClick()
        until { left == 1 }
        assertEquals(listOf("ana", "zed"), service.blockedIds)
        until { kept("ana") == null }
    }

    @Test fun `a block you said yes to while they're still being accepted isn't lost`() {
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("acceptFriend")) hold.await() }
        show("ines")
        appears("Accept request")
        button("Accept request").performClick()
        until { service.asked.any { it.startsWith("acceptFriend") } }
        more("Block")
        dialog("Block").performClick()
        goes("Block Ines Duarte?")
        hold.complete(Unit)
        until { left == 1 }
        assertTrue("ines" in service.blockedIds)
        assertFalse("ines" in service.friendIds)
    }

    @Test fun `a block that didn't save leaves the page, and says so`() {
        show("ana")
        appears("Mostly sea stories.")
        service.before = { if (it.startsWith("block ")) throw lost }
        more("Block")
        dialog("Block").performClick()
        appears("You're offline.")
        assertEquals(0, left)
        dialog("OK").performClick()
        page.onNode(hasText("Ana Reyes")).assertIsDisplayed()
    }

    @Test fun `somebody can be reported`() {
        show("ana")
        appears("Mostly sea stories.")
        more("Report")
        appears("Report Ana Reyes")
        page.onNode(hasText("Spam") and hasClickAction()).performClick()
        button("Send report").performScrollTo().performClick()
        appears("Reported. Thanks.")
        assertTrue(service.asked.any { it.startsWith("report ana spam") })
    }

    @Test fun `nobody by that name leaves no copy`() {
        runBlocking { copies.write(ME, FriendStore.pageOf("gone_reads"), Someone.serializer(), reader("gone", "Gone Girl")) }
        show("gone")
        appears("Profile not found")
        page.onNode(hasText("They may have changed their username.")).assertIsDisplayed()
        assertFalse(has(hasText("Gone Girl")))
        assertFalse(has(says("More")))
        until { kept("gone") == null }
    }

    @Test fun `without a connection the last copy shows, and says so`() {
        runBlocking { copies.write(ME, FriendStore.pageOf("ana_reads"), Someone.serializer(), service.people[0]) }
        service.before = { throw lost }
        show("ana")
        appears("Mostly sea stories.")
        appears("These may be out of date. You're not connected.")
    }

    @Test fun `without a connection or a copy it can be tried again`() {
        service.before = { throw lost }
        show("ana")
        appears("You're not connected. Connect to see this page.")
        service.before = {}
        button("Try again").performClick()
        appears("Mostly sea stories.")
    }

    @Test fun `a change that failed is put back and told`() {
        show("priya")
        appears("Add friend")
        service.before = { if (it.startsWith("addFriend")) throw BackendError(500, "500", "no") }
        button("Add friend").performClick()
        appears("That didn't save.")
        dialog("OK").performClick()
        page.onNode(hasText("Add friend")).assertIsDisplayed()
        assertTrue(BookActions.DIDNT_SAVE.startsWith("That didn't save."))
    }

    @Test fun `an open question stays when the phone turns`() {
        show("ana")
        appears("Mostly sea stories.")
        more("Block")
        appears("Block Ana Reyes?")
        turn.emulateSavedInstanceStateRestore()
        appears("Block Ana Reyes?")
        assertNull(service.asked.find { it.startsWith("block ") })
    }
}

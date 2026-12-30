package live.bookworms.app.settings

import android.content.Intent
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.shell.SettingsKey
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Who you are here, how you get in, and how you leave. */
class AccountCardTest : OnSettings() {
    private val offline = BackendError(null, "offline", "")
    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private val typed = "New password (at least 8 characters)"

    private fun deleting() {
        open()
        tap("Delete account…")
        appears("Type sam to confirm")
    }

    @Test fun `it says who you are and how you get in`() {
        open()
        page.onNode(hasText("sam@example.com")).performScrollTo().assertIsDisplayed()
        page.onNode(hasText("Sign in with your password or a code sent to your email.")).performScrollTo().assertIsDisplayed()
        page.runOnIdle { service.session.value = Session.SignedIn(ME, "sam@example.com", false) }
        appears("You sign in with a code sent to your email. Add a password to sign in without waiting for it.")
        button("Set a password").assertIsEnabled()
        page.onAllNodes(hasText("Change password")).assertCountEquals(0)
    }

    @Test fun `without a connection your account is there all the same`() {
        service.before = { throw offline }
        places.open(SettingsKey)
        show()
        appears("Connect to see your settings.")
        page.onNode(hasText("sam@example.com")).performScrollTo().assertIsDisplayed()
        tap("Delete account…")
        appears("You're offline.")
        button("OK").performClick()
        tap("Sign out")
        appears("Sign out of Book Worms?")
    }

    @Test fun `signing out asks first`() {
        open()
        tap("Sign out")
        appears("Sign out of Book Worms?")
        button("Cancel").performClick()
        goes("Sign out of Book Worms?")
        assertEquals(0, signedOut)
        tap("Sign out")
        appears("Sign out of Book Worms?")
        dialog("Sign out").performClick()
        assertEquals(1, signedOut)
    }

    @Test fun `a first password, and then it can be changed`() {
        service.session.value = Session.SignedIn(ME, "sam@example.com", false)
        open()
        tap("Set a password")
        appears("Sign in faster next time, on any device.")
        button("Save password").assertIsNotEnabled()
        field(typed).performTextInput("a long one")
        button("Save password").assertIsEnabled().performClick()
        appears("Change password")
        goes("Sign in faster next time")
        assertEquals("setPassword", service.asked.last())
    }

    @Test fun `a password that won't do says so, and it stays while the phone turns`() {
        service.before = { if (it == "setPassword") throw BackendError(422, BackendError.WEAK_PASSWORD, "weak") }
        open()
        tap("Change password")
        appears("Sign in faster next time")
        field(typed).performTextInput("password")
        button("Save password").performClick()
        appears("Pick a less common password.")
        turn.emulateSavedInstanceStateRestore()
        appears("Sign in faster next time")
        button("Save password").assertIsEnabled()
        service.before = { if (it == "setPassword") throw BackendError(422, BackendError.SAME_PASSWORD, "same") }
        button("Save password").performClick()
        goes("Sign in faster next time")
    }

    @Test fun `deleting says what goes and what stays, and waits for your username`() {
        deleting()
        for (line in listOf(
            "Your profile, library, progress, reviews, goals and settings are erased. This can't be undone.",
            "Clubs you own pass to the longest-standing admin or member. Clubs with nobody else are deleted.",
            "Your discussion comments stay in their clubs, shown as from a deleted account.",
        )) page.onNode(hasText(line)).performScrollTo().assertIsDisplayed()
        page.onAllNodes(hasText("Apple", substring = true)).assertCountEquals(0)
        button("Delete my account").assertIsNotEnabled()
        field("Type sam to confirm").performTextInput("mia")
        button("Delete my account").assertIsNotEnabled()
        field("Type sam to confirm").performTextReplacement(" @Sam ")
        button("Delete my account").performScrollTo().assertIsEnabled().performClick()
        until { signedOut == 1 }
        assertEquals("deleteAccount", service.asked.last { !it.startsWith("me") })
    }

    @Test fun `somebody who came with Apple is told what's left to do there`() {
        service.withApple = true
        deleting()
        appears("Apple Account")
        tap("Signed in with Apple? Take Book Worms off your Apple Account yourself, under Apple Account → Sign in with Apple.")
        assertEquals("https://account.apple.com/account/manage", shadowOf(page.activity).nextStartedActivity.let { if (it.action == Intent.ACTION_CHOOSER) null else it.dataString })
    }

    @Test fun `what can't be deleted is still there, and says so`() {
        service.before = { if (it == "deleteAccount") throw offline }
        deleting()
        field("Type sam to confirm").performTextInput("sam")
        button("Delete my account").performScrollTo().performClick()
        appears("Couldn't delete your account. Check your connection and try again.")
        assertEquals(0, signedOut)
        button("Delete my account").assertIsEnabled()
    }

    @Test fun `when the answer got lost it looks whether you're still there`() {
        service.after = { if (it == "deleteAccount") throw offline }
        service.before = { if (it == "profile" && "deleteAccount" in service.asked) throw BackendError(404, "no_profile", "No profile") }
        deleting()
        field("Type sam to confirm").performTextInput("sam")
        button("Delete my account").performScrollTo().performClick()
        until { signedOut == 1 }
    }

    @Test fun `once tapped it can't be tapped again`() {
        val held = CompletableDeferred<Unit>()
        service.before = { if (it == "deleteAccount") held.await() }
        deleting()
        field("Type sam to confirm").performTextInput("sam")
        button("Delete my account").performScrollTo().performClick()
        appears("Deleting…")
        button("Deleting…").assertIsNotEnabled()
        held.complete(Unit)
        until { signedOut == 1 }
        assertEquals(1, service.asked.count { it == "deleteAccount" })
    }

    @Test
    @Config(qualifiers = "w360dp-h640dp-xhdpi")
    fun `everything to tap is big enough, also with the largest text`() {
        RuntimeEnvironment.setFontScale(2f)
        service.withApple = true
        deleting()
        appears("Apple Account")
        page.everyTargetIsBigEnough()
        called("Cancel").performClick()
        goes("Type sam to confirm")
        tap("Change password")
        appears("Sign in faster next time")
        page.everyTargetIsBigEnough()
        assertFalse(service.asked.contains("deleteAccount"))
    }
}

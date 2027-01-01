package live.bookworms.app.clubs

import android.content.Intent
import androidx.compose.ui.test.hasText
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubShare
import live.bookworms.rules.ClubStage
import live.bookworms.rules.VoteStatus
import live.bookworms.rules.WebLinks
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Share, on a club's open round. */
class ShowingClubTest : OnVote() {
    private fun vote(status: VoteStatus = VoteStatus.Voting, stage: ClubStage = ClubStage.Voting) {
        // (The vote resets the club, so what it shows comes after.)
        open(status)
        service.withShowing(stage)
        later { showing.load() }
    }

    private fun shared() = has(hasText("Share"))
    private fun share() = button("Share").press()
    private val sheet = "Share as picture"

    @Test fun `who runs the club shares the vote, as a picture or only the link`() {
        vote()
        appears("Share")
        page.everyTargetIsBigEnough()
        share()
        appears(sheet)
        appears("It never shows members' names, who suggested what, or how the vote is going.")
        until { service.asked.any { it.startsWith("picture ClubShowing(clubId=tide, club=Tidewater, upNext=false, code=$SHARED)") } }
        assertEquals(listOf("shareClubLink tide"), asked("shareClubLink"))
        assertTrue(has(hasText(ClubShare.LINK_PROMPT)))
        button(ClubShare.LINK).press()
        val sent = shadowOf(page.activity).nextStartedActivity.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)!!
        assertEquals(WebLinks.join(SHARED), sent.getStringExtra(Intent.EXTRA_TEXT))
        called("Close").press()
        goes(sheet)
        share()
        appears(sheet)
    }

    @Test fun `nominations are shared too`() {
        vote(VoteStatus.Nominating, ClubStage.Nominating)
        appears("Share")
    }

    @Test fun `a member has it only once the club lets everyone`() {
        open(VoteStatus.Voting)
        service.withShowing()
        role(ClubRole.Member)
        later { showing.load() }
        until { asked("clubShowing").size > 1 }
        appears("On the ballot")
        assertFalse(shared())
        service.membersShare = setOf("tide")
        later { showing.load() }
        appears("Share")
    }

    @Test fun `it isn't there with no books, nor while you look back`() {
        vote()
        appears("Share")
        called("Step 1, Nominate").press()
        until { !shared() }
        called("Step 2, Vote").press()
        appears("Share")
        service.withShowing(books = emptyList())
        later { showing.load() }
        until { !shared() }
    }

    @Test fun `it comes with the first book, and goes with the round`() {
        more = { it.copy(nominations = emptyList()) }
        open(VoteStatus.Nominating)
        service.withShowing(ClubStage.Nominating, emptyList())
        later { showing.load() }
        appears("No nominations yet")
        assertFalse(shared())
        service.withShowing(ClubStage.Nominating)
        later { model.nominate(there()!!.round.id, "b-Emma", null) }
        appears("Share")
        service.withShowing(ClubStage.UpNext)
        later { model.cancel(there()!!.round.id) }
        appears("Start a round")
        assertFalse(shared())
    }

    @Test fun `a second tap does nothing`() {
        vote()
        appears("Share")
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("shareClubLink")) gate.await() }
        share()
        share()
        page.runOnIdle { gate.complete(Unit) }
        appears(sheet)
        assertEquals(1, asked("shareClubLink").size)
    }

    @Test fun `it opens once when the phone turned meanwhile, and stays when it turns again`() {
        vote()
        appears("Share")
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("shareClubLink")) gate.await() }
        share()
        turn.emulateSavedInstanceStateRestore()
        page.runOnIdle { gate.complete(Unit) }
        appears(sheet)
        turn.emulateSavedInstanceStateRestore()
        appears(sheet)
        called("Close").press()
        goes(sheet)
        turn.emulateSavedInstanceStateRestore()
        page.waitForIdle()
        assertFalse(has(says(sheet)))
    }

    @Test fun `a link that comes once you've gone somewhere else opens nothing`() {
        vote()
        appears("Share")
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("shareClubLink")) gate.await() }
        share()
        page.runOnIdle { onIt = false }
        page.waitForIdle()
        page.runOnIdle { gate.complete(Unit) }
        page.waitForIdle()
        page.runOnIdle { onIt = true }
        appears("Share")
        page.waitForIdle()
        assertFalse(has(says(sheet)))
    }

    @Test fun `what went wrong is said once`() {
        vote()
        appears("Share")
        fails("shareClubLink", broken)
        share()
        appears("The link couldn't be made.")
        dialog("OK").press()
        goes("The link couldn't be made.")
        assertFalse(has(says(sheet)))
        role(ClubRole.Member)
        service.before = {}
        share()
        appears("Only the owner and admins can share this.")
        until { !shared() }
    }

    @Config(qualifiers = "w320dp-h1600dp-xhdpi", fontScale = 2f)
    @Test fun `with large text it stands under the round's name`() {
        vote()
        appears("Share")
        page.everyTargetIsBigEnough()
        val name = page.onNode(hasText("February pick")).fetchSemanticsNode()
        assertTrue(button("Share").fetchSemanticsNode().positionInRoot.y >= name.positionInRoot.y + name.size.height / 2)
    }
}

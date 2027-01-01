package live.bookworms.app.clubs

import androidx.compose.ui.test.hasText
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.BroughtList
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.WishlistsKey
import live.bookworms.rules.VoteStatus
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** The lists a club brings. */
@RunWith(RobolectricTestRunner::class)
class WishlistPictures {
    private fun lists(name: String, yours: BroughtList?, until: String, more: FakeBackend.() -> Unit = {}) {
        val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withWishes(yours).apply { me = Me("Sam Reed", "sam") }.apply(more)
        picture(name, until = hasText(until, substring = true)) {
            MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(WishlistsKey("tide")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
        }
    }

    @Test fun `with yours brought`() = lists("club-wishlists", BroughtList(ME, "s-sea"), "Piranesi")
    @Test fun `before you brought one`() = lists("club-wishlists-bring", null, "private books aside.")
    @Test fun `while the club takes nominations`() = lists("club-wishlists-vote", BroughtList(ME, "s-sea"), "see nominations") { votes = FakeBackend().withVote(VoteStatus.Nominating).votes.mapValues { (_, all) -> all.map { its -> its.copy(nominations = its.nominations.filter { it.book != HILD }) } } }
}

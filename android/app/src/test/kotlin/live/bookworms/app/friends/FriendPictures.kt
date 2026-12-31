package live.bookworms.app.friends

import androidx.compose.ui.test.hasText
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.library.Notes
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class FriendPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPeople().apply { me = Me("Sam Reed", "sam") }
    private val copies = copiesHere()
    private val store = FriendStore(service, copies, ME, Notes()) { NOON }
    private val doors = PeopleDoors(person = {}, book = {}, people = {})

    private fun somebody(id: String) = PersonModel(service, store, copies, ME, "${id}_reads")

    @Test fun `the Friends page, in the app`() = picture("social-friends", until = hasText("Ines Duarte")) {
        MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply { select(Tab.Social) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    @Test fun `the list of people`() =
        picture("people", until = hasText("Priya Nair")) { PeoplePage(store, PeopleModel(service), "sam", doors, find = false, now = { NOON }) {} }

    @Test fun `somebody who asked you`() {
        service.people = service.people.map { if (it.person.id == "ines") it.copy(bio = "Slow reader of long books. Mostly sea stories and anything with a map in the front.", clubs = listOf("Tidewater", "Night Owls")) else it }
        picture("person-asks", until = hasText("Accept request")) { PersonPage(somebody("ines"), store, {}) {} }
    }

    @Test fun `nobody by that name`() = picture("person-gone", until = hasText("Profile not found")) { PersonPage(somebody("gone"), store, {}) {} }
}

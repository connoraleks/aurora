package live.bookworms.app.friends

import androidx.compose.ui.test.hasText
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.library.Notes
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class FriendPictures {
    private val service = FakeBackend().withPeople()
    private val store = FriendStore(service, copiesHere(), ME, Notes()) { NOON }
    private val doors = PeopleDoors(person = {}, book = {}, people = {})

    @Test fun `the list of people`() =
        picture("people", until = hasText("Priya Nair")) { PeoplePage(store, PeopleModel(service), "sam", doors, find = false, now = { NOON }) {} }
}

package live.bookworms.app.friends

import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextInput
import java.time.LocalDateTime
import java.time.ZoneId
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.TheirBookcase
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

    private val nowhere = PersonDoors({}, { _, _, _ -> }, {}, { _, _ -> })

    private fun somebody(id: String) = PersonModel(service, store, copies, ME, "${id}_reads")

    @Test fun `the Friends page, in the app`() = picture("social-friends", until = hasText("Ines Duarte")) {
        MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply { select(Tab.Social) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    @Test fun `the list of people`() =
        picture("people", until = hasText("Priya Nair")) { PeoplePage(store, PeopleModel(service), "sam", doors, find = false, now = { NOON }) {} }

    @OptIn(ExperimentalTestApi::class)
    @Test fun `people in Search`() = picture("search-people", until = hasText("Add another way"), then = {
        onNode(hasClickAction() and hasText("People")).performScrollTo().performClick()
        onNode(hasSetTextAction()).performTextInput("an")
        waitUntil(timeoutMillis = 5_000) { mainClock.advanceTimeBy(100); waitForIdle(); onAllNodes(hasText("Priya Nair")).fetchSemanticsNodes().isNotEmpty() }
    }) {
        service.people = service.people.map { if (it.person.id == "priya") it.copy(person = it.person.copy(displayName = "Priya Nair", username = "an_owl")) else if (it.person.id == "ines") it.copy(person = it.person.copy(displayName = "Ines Moran")) else it }
        MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply { select(Tab.Search) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    @Test fun `somebody who asked you`() {
        service.people = service.people.map { if (it.person.id == "ines") it.copy(bio = "Slow reader of long books. Mostly sea stories and anything with a map in the front.", clubs = listOf("Tidewater", "Night Owls")) else it }
        picture("person-asks", until = hasText("Accept request")) { PersonPage(somebody("ines"), store, nowhere, { null }, {}) {} }
    }

    @Test fun `nobody by that name`() = picture("person-gone", until = hasText("Profile not found")) { PersonPage(somebody("gone"), store, nowhere, { null }, {}) {} }

    /** Ana, who keeps her books by year on walnut, with a cat among them. */
    private fun ana() = service.anaShows { it.copy(bookcase = TheirBookcase(arrange = "year", shelf = "walnut", back = "wood", keepsakes = JsonArray(listOf(JsonPrimitive("cat"))))) }

    @Test fun `a friend who shows their library`() {
        ana()
        picture("person", until = hasText("Reads most in 2026")) { PersonPage(somebody("ana"), store, nowhere, { null }, {}) {} }
    }

    @Test fun `their bookcase`() {
        ana()
        picture("person-bookcase", until = hasText("Reads most in 2026"), then = {
            onNode(hasScrollToNodeAction()).performScrollToNode(hasText("Want to read"))
        }) { PersonPage(somebody("ana"), store, nowhere, { null }, {}) {} }
    }

    @Test fun `a library that isn't shared`() = picture("person-hidden", until = hasText("Ana Reyes' library isn't shared with you.")) { PersonPage(somebody("ana"), store, nowhere, { null }, {}) {} }
}

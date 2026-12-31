package live.bookworms.app.book

import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.friends.ActivityStore
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.library.Notes

/** The others, for a book's page. What a tap leads to goes to [opened]. */
fun crowdOf(service: FakeBackend, notes: Notes, opened: MutableList<Any> = mutableListOf(), covers: Boolean = true): BookCrowd {
    val copies = copiesHere()
    val friends = FriendStore(service, copies, ME, notes)
    val doors = PeopleDoors({ opened += "person $it" }, { opened += "book $it" }, { opened += "people $it" }, { id, shown -> opened += "review $id $shown" }, { opened += "guestbook $it" }, { who, key -> opened += "trophy ${who?.id} $key" })
    return BookCrowd(ActivityStore(service, friends, copies, ME, notes), friends, doors, covers)
}

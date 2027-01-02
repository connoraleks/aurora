package live.bookworms.app.book

import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.emptyFlow
import live.bookworms.app.clubs.ClubDoors
import live.bookworms.app.clubs.ClubStore
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.copiesHere
import live.bookworms.app.friends.ActivityStore
import live.bookworms.app.friends.BuddyStore
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.LendingDoors
import live.bookworms.app.friends.LendingHere
import live.bookworms.app.friends.LendingStore
import live.bookworms.app.friends.NotesStore
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.messages.MessageDoors

/** The others, for a book's page. What a tap leads to goes to [opened]. */
fun crowdOf(service: FakeBackend, notes: Notes, opened: MutableList<Any> = mutableListOf(), covers: Boolean = true, moves: Flow<Unit> = emptyFlow(), now: () -> Instant = Instant::now): BookCrowd {
    val copies = copiesHere()
    val friends = FriendStore(service, copies, ME, notes)
    val doors = PeopleDoors({ opened += "person $it" }, { opened += "book $it" }, { opened += "people $it" }, { id, shown -> opened += "review $id $shown" }, { opened += "guestbook $it" }, { who, key -> opened += "trophy ${who?.id} $key" }, { opened += "buddy read $it" }, LendingDoors({ opened += "friends' lending" }, { opened += "borrow $it" }, { opened += "your lending" }, { opened += "library" }), { id, _ -> opened += "shelf $id" }, MessageDoors({ opened += "chat $it" }, { opened += "write to ${it.id}" }))
    val none: (String) -> Unit = { opened += "club's $it" }
    val clubs = ClubDoors({ opened += "club $it" }, none, none, none, {}, {}, {}, none, none, none, none, { _, _ -> }, none, { club, book -> opened += "talk of $club about $book" }, none, { _, _ -> }, none, none, none, none, none, none, none, none, { _, _ -> }) { Outcome.Saved }
    return BookCrowd(ActivityStore(service, friends, copies, ME, notes), friends, doors, covers, ClubStore(service, copies, ME, notes), clubs, MutableStateFlow(service.you.let { Me(it.displayName, it.username) }), NotesStore(service, friends, notes, moves, now), BuddyStore(service, friends, ME, notes, moves, now), LendingHere(LendingStore(service, friends, notes, moves, {}, now), hidden = false) { now().atZone(ZoneId.systemDefault()).toLocalDate().toString() }, { opened += it }, now)
}

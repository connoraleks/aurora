package live.bookworms.app.notifications

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.withPeople
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.rules.Badges
import live.bookworms.rules.Notification
import live.bookworms.rules.Seen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What's new for you, how much of it, and reading it. */
class NotificationStoreTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withPeople().withNews()
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val notes = Notes()
    private var clock = NOON
    private lateinit var friends: FriendStore
    private val grown = mutableListOf<Badges>()
    private var cheersRead = 0

    private fun store(): NotificationStore {
        friends = main.kept(FriendStore(service, copies, ME, notes) { clock })
        return main.kept(NotificationStore(service, friends, copies, ME, notes) { clock }).also { store ->
            main.launch { store.grown.collect { grown += it } }
            main.launch { store.cheersRead.collect { cheersRead++ } }
        }
    }

    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val late = BackendError(504, "timeout", "")

    private fun opened(work: suspend CoroutineScope.(NotificationStore) -> Unit) = runBlocking {
        val store = store().apply { load() }
        yield()
        service.asked.clear()
        grown.clear()
        work(store)
    }

    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun fails(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    private val NotificationStore.rows get() = now.value.rows.orEmpty()
    private val NotificationStore.fresh get() = rows.filter { it.isUnread }.map { it.id }
    private val NotificationStore.count get() = now.value.badges
    private fun NotificationStore.row(id: String): Notification = rows.single { it.id == id }
    private val all = listOf("n-reply", "n-cheer", "n-asks", "n-note", "n-poll")

    // Asking

    @Test fun `the list and how much is new, the newest first`() = opened { store ->
        assertEquals(all + "n-meets" + "n-gone", store.rows.map { it.id })
        assertEquals(all, store.fresh)
        assertEquals(Badges(5, 1, mapOf("tide" to 2), 0), store.count)
        assertNull(store.now.value.old)
    }

    @Test fun `nothing is known before the first answer`() {
        assertNull(store().now.value.rows)
    }

    @Test fun `not again right away, unless somebody asks`() = opened { store ->
        store.load()
        assertEquals(emptyList<String>(), service.asked)
        store.load(force = true)
        assertEquals(setOf("notifications 60", "badges"), service.asked.filter { it == "badges" || it.startsWith("notifications") }.toSet())
        clock = NOON.plusSeconds(11)
        service.asked.clear()
        store.load()
        assertTrue("badges" in service.asked)
    }

    @Test fun `last time's list shows first, and stays when it can't be asked`() = runBlocking {
        store().load()
        until { File(folder.root, "copies").walk().any { "notifications" in it.name && it.extension == "json" } }
        service.before = { throw lost }
        val again = store()
        until { again.now.value.rows != null }
        assertEquals(all, again.fresh)
        again.load()
        assertEquals(all, again.fresh)
        assertEquals(Old.Offline, again.now.value.old)
    }

    @Test fun `a list that couldn't be asked isn't an empty one`() = runBlocking {
        service.before = { throw broken }
        val store = store().apply { load() }
        assertNull(store.now.value.rows)
        assertEquals(Old.Failed, store.now.value.old)
        service.before = {}
        store.load()
        assertEquals(all, store.fresh)
        assertNull(store.now.value.old)
    }

    @Test fun `that there was nothing last time isn't shown before it's asked`() = runBlocking {
        service.notifications = emptyList()
        store().load()
        fails("notifications", lost)
        val store = store().apply { load() }
        assertNull(store.now.value.rows)
        assertEquals(Old.Offline, store.now.value.old)
    }

    @Test fun `one of the two that fails leaves the other`() = opened { store ->
        service.notifications = service.notifications.drop(1)
        fails("badges", broken)
        store.load(force = true)
        assertEquals(all.drop(1), store.fresh)
        assertEquals(5, store.count.unread)
        assertEquals(Old.Failed, store.now.value.old)
    }

    // Whoever you blocked

    @Test fun `nobody you blocked is in it or counted, not even among others`() = opened { store ->
        service.blockedIds = listOf("leo")
        friends.load(force = true)
        assertEquals(listOf("n-reply", "n-asks", "n-note", "n-poll"), store.fresh)
        assertEquals(4, store.count.unread)
        assertEquals(listOf("n-meets"), store.rows.filterNot { it.isUnread }.map { it.id })
        assertEquals(setOf("n-reply", "n-asks", "n-note", "n-poll", "n-meets"), store.rows.map { it.id }.toSet())
    }

    @Test fun `news of whoever you blocked is read, or it would count once it's older than the list`() = opened { store ->
        service.blockedIds = listOf("leo")
        friends.load(force = true)
        store.load(force = true)
        until { service.asked.any { it.startsWith("markRead") } }
        assertEquals(listOf("markRead n-cheer"), service.asked.filter { it.startsWith("markRead") })
        service.notifications += List(60) { news("n-old-$it", "poll", at = "2026-12-31T11:59:30+00:00", read = true) }
        store.load(force = true)
        assertTrue(store.rows.none { it.id == "n-cheer" })
        assertEquals(4, service.notifications.count { it.isUnread })
        assertEquals(4, store.count.unread)
        assertEquals(1, service.asked.count { it.startsWith("markRead") })
    }

    @Test fun `nothing is said when that fails, and it stays out of the count`() = opened { store ->
        service.blockedIds = listOf("leo")
        fails("markRead", broken)
        friends.load(force = true)
        store.load(force = true)
        until { service.asked.any { it.startsWith("markRead") } }
        yield()
        assertNull(notes.now.value)
        assertEquals(4, store.count.unread)
    }

    @Test fun `nothing shows before it's known whom you blocked`() = runBlocking {
        service.before = { if (it == "friendships") throw lost }
        val store = store().apply { load() }
        assertNull(store.now.value.rows)
        assertEquals(Old.Offline, store.now.value.old)
    }

    // Reading

    @Test fun `one that's read isn't new at once, nor counted`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("markRead")) answer.await() }
        store.read(store.row("n-reply"))
        assertEquals(all - "n-reply", store.fresh)
        assertEquals(Badges(4, 1, mapOf("tide" to 1), 0), store.count)
        answer.complete(Unit)
        until { service.notifications.count { it.isUnread } == 4 }
        yield()
        assertEquals(Badges(4, 1, mapOf("tide" to 1), 0), store.count)
        assertEquals(listOf("markRead n-reply"), service.asked)
    }

    @Test fun `it's new again when that didn't save, with a word`() = opened { store ->
        fails("markRead", broken)
        store.read(store.row("n-reply"))
        until { notes.now.value != null }
        assertEquals("Couldn't mark that read. Try again.", notes.now.value?.text)
        assertEquals(all, store.fresh)
        assertEquals(Badges(5, 1, mapOf("tide" to 2), 0), store.count)
    }

    @Test fun `without a connection it says so`() = opened { store ->
        fails("markRead", lost)
        store.read(store.row("n-reply"))
        until { notes.now.value != null }
        assertEquals(BookActions.OFFLINE, notes.now.value?.text)
        assertEquals(all, store.fresh)
    }

    @Test fun `an answer that got lost is asked for once more, and counted once`() = opened { store ->
        var tries = 0
        service.after = { if (it.startsWith("markRead") && tries++ == 0) throw late }
        store.read(store.row("n-reply"))
        until { tries == 2 }
        yield()
        assertEquals(all - "n-reply", store.fresh)
        assertEquals(4, store.count.unread)
        assertNull(notes.now.value)
    }

    @Test fun `a list asked for while one is being read doesn't bring it back, and isn't counted twice`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("markRead")) answer.await() }
        store.read(store.row("n-reply"))
        val asks = launch { store.load(force = true) }
        yield()
        answer.complete(Unit)
        asks.join()
        assertEquals(all - "n-reply", store.fresh)
        assertEquals(4, store.count.unread)
    }

    @Test fun `what came in since is counted too`() = opened { store ->
        service.notifications += news("n-new", "guestbook", at = "2026-12-31T11:59:00+00:00")
        store.read(store.row("n-reply"))
        until { "badges" in service.asked }
        yield()
        assertEquals(5, store.count.unread)
        assertTrue("n-new" in store.fresh)
    }

    @Test fun `tapped twice it's asked once, and one that's read isn't asked at all`() = opened { store ->
        val row = store.row("n-reply")
        store.read(row)
        store.read(row)
        store.read(store.row("n-meets"))
        yield()
        assertEquals(1, service.asked.count { it.startsWith("markRead") })
    }

    @Test fun `all of it, also what isn't in the list`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.notifications += news("n-more", "poll", club = "tide")
        store.load(force = true)
        service.before = { if (it.startsWith("markRead")) answer.await() }
        store.readAll()
        assertEquals(emptyList<String>(), store.fresh)
        assertEquals(Badges(), store.count)
        answer.complete(Unit)
        until { service.notifications.none { it.isUnread } }
        assertTrue("markRead all" in service.asked)
    }

    @Test fun `all of it is new again when that didn't save`() = opened { store ->
        fails("markRead", broken)
        store.readAll()
        until { notes.now.value != null }
        assertEquals("Couldn't mark those read. Try again.", notes.now.value?.text)
        assertEquals(all, store.fresh)
        assertEquals(5, store.count.unread)
    }

    @Test fun `a page that shows it reads it, and says nothing when that fails`() = opened { store ->
        store.seen(Seen.Club("tide"))
        assertEquals(all - "n-poll", store.fresh)
        store.seen(Seen.Discussion("cb-salt"))
        store.seen(Seen.Friends)
        assertEquals(listOf("n-cheer", "n-note"), store.fresh)
        until { service.notifications.count { it.isUnread } == 2 }
        assertEquals(Badges(2, 0, emptyMap(), 0), store.count)
        fails("markSeen", broken)
        service.notifications += news("n-duel", "duel_challenge")
        store.load(force = true)
        store.seen(Seen.Friends)
        yield()
        assertTrue("n-duel" in store.fresh)
        assertNull(notes.now.value)
    }

    // Cheers

    @Test fun `a cheer that's read here is put away on Home`() = opened { store ->
        store.read(store.row("n-poll"))
        yield()
        assertEquals(0, cheersRead)
        store.read(store.row("n-cheer"))
        until { cheersRead == 1 }
    }

    @Test fun `cheers put away on Home are read here`() = opened { store ->
        service.clearCheers()
        store.cheersCleared()
        assertEquals(all - "n-cheer", store.fresh)
        assertEquals(4, store.count.unread)
    }

    // More of it

    @Test fun `what grew is told, and what was read isn't`() = opened { store ->
        store.read(store.row("n-asks"))
        store.load(force = true)
        yield()
        assertEquals(emptyList<Badges>(), grown)
        service.notifications += listOf(news("n-duel", "duel_challenge"), news("n-club", "club_invite", club = "coast"))
        store.load(force = true)
        until { grown.isNotEmpty() }
        assertEquals(listOf(Badges(2, 1, mapOf("coast" to 1), 0)), grown)
    }
}

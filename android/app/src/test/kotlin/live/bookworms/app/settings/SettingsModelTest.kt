package live.bookworms.app.settings

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.MainNow
import live.bookworms.app.data.AccountSettings
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Profile
import live.bookworms.app.data.ProfileChanges
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SettingsModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend()
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val notes = Notes()
    private fun opened(who: String = ME) = main.kept(SettingsModel(service, copies, who, notes, obeyed::add))
    private val obeyed = mutableListOf<Boolean>()
    private val sent get() = service.asked.filter { it.startsWith("save") }
    private val offline = BackendError(null, "offline", "")
    private val refused = BackendError(400, "no", "")
    private fun mine(settings: AccountSettings, profile: Profile = service.profile) = Mine(profile, settings)

    /** Somebody is on the page, so it says what went wrong itself. */
    private fun watching(model: SettingsModel, work: suspend () -> Unit) = runBlocking {
        val page = CoroutineScope(Dispatchers.Unconfined)
        page.launch { model.problem.collect {} }
        try {
            work()
        } finally {
            page.cancel()
        }
    }

    @Test fun `your account's, and last time's before it answers`() = runBlocking {
        service.settings = AccountSettings(iconSize = "large")
        val first = opened()
        assertNull("nothing is made up", first.now.value)
        first.load()
        assertEquals(mine(AccountSettings(iconSize = "large")), first.now.value)
        service.before = { throw offline }
        val next = opened()
        assertEquals("large", next.now.value?.settings?.iconSize)
        next.load()
        assertEquals("large", next.now.value?.settings?.iconSize)
        assertEquals(Old.Offline, next.trouble.value)
        assertNull("not someone else's", opened("someone else").now.value)
    }

    @Test fun `somebody who never chose has the usual ones`() = runBlocking {
        service.settings = null
        assertEquals(mine(AccountSettings()), opened().apply { load() }.now.value)
    }

    @Test fun `without an answer it says so, until there is one`() = runBlocking {
        service.before = { throw refused }
        val model = opened().apply { load() }
        assertNull(model.now.value)
        assertEquals(Old.Failed, model.trouble.value)
        service.before = {}
        model.load()
        assertNull(model.trouble.value)
        assertEquals(mine(AccountSettings()), model.now.value)
    }

    @Test fun `a choice shows at once, is saved by itself and is kept`() = runBlocking {
        val model = opened().apply { load() }
        val answered = CompletableDeferred<Unit>()
        service.before = { answered.await() }
        model.set(Setting.WhoSees, JsonPrimitive("friends"))
        assertEquals("friends", model.now.value?.settings?.shelfVisibility)
        answered.complete(Unit)
        assertEquals(listOf("saveSetting shelf_visibility friends"), sent)
        assertEquals("friends", opened().now.value?.settings?.shelfVisibility)
        model.set(Setting.WhoSees, JsonPrimitive("friends"))
        assertEquals("the same again is nothing to save", 1, sent.size)
    }

    @Test fun `a mix of formats is kept as nothing`() = runBlocking {
        service.settings = AccountSettings(defaultFormat = "ebook")
        val model = opened().apply { load() }
        model.set(Setting.Format, JsonNull)
        assertNull(model.now.value?.settings?.defaultFormat)
        assertEquals(listOf("saveSetting default_format null"), sent)
    }

    @Test fun `strong language is a choice on your profile`() = runBlocking {
        val model = opened().apply { load() }
        model.set(Setting.FilterWords, JsonPrimitive(false))
        assertEquals(false, model.now.value?.profile?.filterProfanity)
        assertEquals(listOf("saveProfile filter=false"), sent)
    }

    @Test fun `the last of quick changes stands, and the ones between aren't sent`() = runBlocking {
        val model = opened().apply { load() }
        val answered = CompletableDeferred<Unit>()
        service.before = { answered.await() }
        model.set(Setting.WhoSees, JsonPrimitive("friends"))
        model.set(Setting.WhoSees, JsonPrimitive("everyone"))
        model.set(Setting.WhoSees, JsonPrimitive("only_me"))
        assertEquals("only_me", model.now.value?.settings?.shelfVisibility)
        answered.complete(Unit)
        assertEquals(listOf("saveSetting shelf_visibility friends", "saveSetting shelf_visibility only_me"), sent)
        assertEquals("only_me", service.settings?.shelfVisibility)
    }

    @Test fun `back to what it was, before the first change was answered`() = runBlocking {
        val model = opened().apply { load() }
        val answered = CompletableDeferred<Unit>()
        service.before = { answered.await() }
        model.set(Setting.Reading, JsonPrimitive(false))
        model.set(Setting.Reading, JsonPrimitive(true))
        answered.complete(Unit)
        assertEquals(true, model.now.value?.settings?.showReadingNow)
        assertEquals(true, service.settings?.showReadingNow)
    }

    @Test fun `one that can't be saved goes back and says why, and the others stay`() {
        val model = opened().apply { load() }
        service.before = { if ("messages_from" in it) throw refused else if ("shelf_visibility" in it) throw offline }
        watching(model) {
            model.set(Setting.Messages, JsonPrimitive("nobody"))
            assertEquals(Setting.Messages to "Couldn't save who can message you. Try again.", model.problem.value)
            model.set(Setting.Requests, JsonPrimitive("nobody"))
            assertNull("a new pick takes the words away", model.problem.value)
            model.set(Setting.WhoSees, JsonPrimitive("only_me"))
            assertEquals(Setting.WhoSees to "Couldn't save who can see your reading. You're offline. Check your connection and try again.", model.problem.value)
        }
        assertEquals(mine(AccountSettings(friendRequestsFrom = "nobody")), model.now.value)
        assertNull(notes.now.value)
    }

    @Test fun `with the page gone a note says it`() {
        val model = opened().apply { load() }
        service.before = { throw offline }
        model.set(Setting.Picks, JsonPrimitive(false))
        assertEquals("Couldn't save Picked for you. You're offline. Check your connection and try again.", notes.now.value?.text)
        assertNull("only once", model.problem.value)
    }

    @Test fun `when the answer got lost, it asks before it says anything`() = watching(opened()) {
        val model = opened().apply { load() }
        service.after = { throw offline }
        model.set(Setting.Shield, JsonPrimitive(false))
        assertEquals(false, model.now.value?.settings?.spoilerShield)
        assertNull(model.problem.value)
        assertEquals("settings", service.asked.last())
    }

    @Test fun `an answer from before a change doesn't take it back`() {
        val model = opened().apply { load() }
        val late = CompletableDeferred<Unit>()
        val answers = ArrayDeque(listOf(AccountSettings(), AccountSettings(iconSize = "large")))
        service.before = {
            if (it == "settings") {
                late.await()
                service.settings = answers.removeFirst()
            }
        }
        model.load()
        model.set(Setting.Icons, JsonPrimitive("large"))
        late.complete(Unit)
        assertTrue("both were asked for", answers.isEmpty())
        assertEquals("large", model.now.value?.settings?.iconSize)
    }

    @Test fun `what changed elsewhere comes in, also when you changed something meanwhile`() {
        val model = opened().apply { load() }
        service.settings = AccountSettings(shelfVisibility = "only_me")
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it == "settings") slow.await() }
        model.load()
        model.set(Setting.Icons, JsonPrimitive("large"))
        slow.complete(Unit)
        assertEquals(AccountSettings(shelfVisibility = "only_me", iconSize = "large"), model.now.value?.settings)
        assertEquals("asked once more", 3, service.asked.count { it == "settings" })
    }

    @Test fun `what you say about yourself comes along when it was saved`() {
        val model = opened().apply { load() }
        model.saw(ProfileChanges(displayName = "Sam R"))
        assertEquals("Sam R", model.now.value?.profile?.displayName)
        assertEquals("Sam R", opened().now.value?.profile?.displayName)
    }

    @Test fun `and so does your picture, also when it's taken off`() {
        val model = opened().apply { load() }
        model.pictured("https://pictures.example/new.png")
        assertEquals("https://pictures.example/new.png", model.now.value?.profile?.avatarUrl)
        assertEquals("https://pictures.example/new.png", opened().now.value?.profile?.avatarUrl)
        model.pictured(null)
        assertNull(model.now.value?.profile?.avatarUrl)
    }

    // Usage stats and crash reports

    @Test fun `what the account says about stats is obeyed, and not what the phone remembers`() = runBlocking {
        service.settings = AccountSettings(shareUsageStats = false)
        opened().load()
        assertEquals(listOf(false), obeyed)
        service.before = { throw offline }
        assertEquals(false, opened().apply { load() }.now.value?.settings?.shareUsageStats)
        assertEquals("a copy may be old", listOf(false), obeyed)
    }

    @Test fun `switching them off is obeyed before it's saved, and taken back when it can't be`() = runBlocking {
        val model = opened().apply { load() }
        obeyed.clear()
        val answered = CompletableDeferred<Unit>()
        service.before = {
            answered.await()
            throw refused
        }
        model.set(Setting.Stats, JsonPrimitive(false))
        assertEquals(listOf(false), obeyed)
        answered.complete(Unit)
        assertEquals(listOf(false, true), obeyed)
        assertEquals(true, model.now.value?.settings?.shareUsageStats)
        assertEquals("Couldn't save your choice about usage stats. Try again.", notes.now.value?.text)
    }

    @Test fun `once it's saved there's nothing more to obey, nor when something else changed`() = runBlocking {
        val model = opened().apply { load() }
        obeyed.clear()
        model.set(Setting.Stats, JsonPrimitive(false))
        assertEquals(listOf("saveSetting share_usage_stats false"), sent)
        model.set(Setting.Reading, JsonPrimitive(false))
        assertEquals(listOf(false), obeyed)
    }
}

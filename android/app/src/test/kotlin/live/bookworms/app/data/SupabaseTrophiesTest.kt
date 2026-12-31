package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Trophy
import live.bookworms.rules.Unlock
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and saves about achievements, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseTrophiesTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()

    private suspend fun signedIn(): SupabaseBackend {
        service.answer("token?grant_type=password", PretendService.session())
        val backend = SupabaseBackend(
            url = "https://made-up.supabase.co", key = "sb_publishable_made_up", folder = folder.root, keys = TestKeys(),
            engine = service.engine, open = {}, languages = { "en-US" }, followsTheApp = false,
        )
        backend.signIn("sam@example.com", "password1")
        withTimeout(5_000) { backend.session.first { it is Session.SignedIn } }
        return backend
    }

    private fun json(text: String) = Json.parseToJsonElement(text)
    private fun body(part: String) = json(service.asked(part).single().body)
    private val here = ZoneId.systemDefault().id
    private val at = "2026-12-20T10:00:00+00:00"

    @Test fun `how far somebody is with each`() = runBlocking {
        val backend = signedIn()
        fun row(key: String, more: String) = """{"key":"$key","category":"milestones","position":3,"hidden":false,$more}"""
        service.answer(
            "rpc/achievement_board",
            listOf(
                row("bookworm", """"thresholds":[1,10,25],"yearly":false,"value":12,"levels":[1,2],"earned_at":"$at","pinned":true"""),
                row("page_turner", """"thresholds":[1000],"yearly":false,"value":"312.5","levels":[],"earned_at":null,"pinned":false"""),
                row("odd", """"thresholds":"many","yearly":false,"value":1,"levels":[],"earned_at":null,"pinned":false"""),
            ).toString(),
        )
        assertEquals(
            listOf(Trophy("bookworm", "milestones", listOf(1, 10, 25), value = 12.0, levels = listOf(1, 2), earnedAt = at, pinned = true), Trophy("page_turner", "milestones", listOf(1000), value = 312.5)),
            backend.trophies("ana"),
        )
        assertEquals(json("""{"p_user":"ana","p_tz":"$here"}"""), body("rpc/achievement_board"))
    }

    @Test fun `new ones, with what each took`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/sync_achievements", """[{"key":"bookworm","level":2,"earned_at":"$at","backfilled":false},{"key":"goal_getter","level":2026,"earned_at":"$at","backfilled":true},{"key":"moon","level":1,"earned_at":"$at","backfilled":false}]""")
        service.answer("/rest/v1/achievements", """[{"key":"bookworm","thresholds":[1,10,25],"yearly":false},{"key":"goal_getter","thresholds":[1],"yearly":true}]""")
        assertEquals(listOf(Unlock("bookworm", 2, 3, false, 10), Unlock("goal_getter", 2026, 1, true, 1, backfilled = true), Unlock("moon", 1, 1, false, 1)), backend.newTrophies())
        assertEquals(json("""{"p_tz":"$here"}"""), body("rpc/sync_achievements"))
        assertEquals("key,thresholds,yearly", service.asked("/rest/v1/achievements").single().param("select")?.replace(" ", ""))
    }

    @Test fun `nothing new asks no more`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/sync_achievements", "[]")
        assertTrue(backend.newTrophies().isEmpty())
        assertTrue(service.asked("/rest/v1/achievements").isEmpty())
    }

    @Test fun `what one took is known, or none is told`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/sync_achievements", """[{"key":"bookworm","level":2,"earned_at":"$at","backfilled":false}]""")
        service.answer("/rest/v1/achievements", """{"message":"no"}""", 500)
        try {
            backend.newTrophies()
        } catch (_: BackendError) {
            return@runBlocking
        }
        fail("It should have failed")
    }

    @Test fun `seen, and pinned`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/mark_achievements_seen", "", 204)
        service.answer("rpc/set_pinned_achievements", "", 204)
        backend.trophiesSeen()
        assertEquals(1, service.asked("rpc/mark_achievements_seen").size)
        backend.pinTrophies(listOf("bookworm", "critic"))
        assertEquals(json("""{"p_keys":["bookworm","critic"]}"""), body("rpc/set_pinned_achievements"))
    }
}

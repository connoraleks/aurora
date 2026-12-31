package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.AppVersions
import live.bookworms.rules.NewsAction
import live.bookworms.rules.NewsItem
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the website says is new. */
@RunWith(RobolectricTestRunner::class)
class SupabaseNewsTest {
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

    @Test fun `what's new for Android, and since when you're here`() = runBlocking {
        val backend = signedIn()
        service.answer("api/v1/whats-new", """{"releases":[{"id":"2026-12-29g","liveAt":"2026-12-29T16:30:00Z","items":[{"title":"Your pages an hour","how":"Open Stats.","icon":"chart","feature":"reading-speed","headline":true,"action":{"label":"Open Stats","to":"stats"}},{"title":"More","how":"Look.","icon":"a new one"}]}],"joinedAt":"2026-12-20T10:00:00.000Z"}""")
        val news = backend.news()
        assertEquals("2026-12-20T10:00:00.000Z", news.joinedAt)
        assertEquals(
            listOf(NewsItem("Your pages an hour", "Open Stats.", "chart", NewsAction("Open Stats", "stats"), headline = true), NewsItem("More", "Look.", "a new one")),
            news.releases.single().items,
        )
        assertEquals("android", service.asked("api/v1/whats-new").single().param("platform"))
    }

    @Test fun `a release this version can't read is left out`() = runBlocking {
        val backend = signedIn()
        service.answer("api/v1/whats-new", """{"releases":[{"id":"b","liveAt":"2026-12-29T16:30:00Z"},{"id":"a","liveAt":"2026-12-28T16:30:00Z","items":[{"title":"T","how":"H"}]}],"joinedAt":null}""")
        val news = backend.news()
        assertEquals(listOf("a"), news.releases.map { it.id })
        assertNull(news.joinedAt)
    }

    @Test fun `the newest app there is`() = runBlocking {
        val backend = signedIn()
        service.answer("api/v1/app-version", """{"ios":{"version":"1.4.0","oldest":"1.0.0"},"android":{"version":"1.1","oldest":"1.0","url":"https://play.example/app"},"web":"abc"}""")
        assertEquals(AppVersions.Latest("1.1", "1.0", "https://play.example/app"), backend.newestApp())
    }

    @Test fun `before there is one for Android`() = runBlocking {
        val backend = signedIn()
        service.answer("api/v1/app-version", """{"ios":{"version":"1.4.0","oldest":"1.0.0"},"web":null}""")
        assertNull(backend.newestApp())
        service.answer("api/v1/app-version", """{"android":{"version":null,"oldest":"0.1","url":"https://play.example/app"}}""")
        assertNull(backend.newestApp()?.version)
    }
}

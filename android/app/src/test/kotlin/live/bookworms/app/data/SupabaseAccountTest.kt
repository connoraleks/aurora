package live.bookworms.app.data

import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.NotifyCategory
import live.bookworms.rules.NotifyChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What Settings asks and saves, compared with what the iPhone app sends (AccountAPI.swift). */
@RunWith(RobolectricTestRunner::class)
class SupabaseAccountTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()

    private suspend fun signedIn(session: String = PretendService.session()): SupabaseBackend {
        service.answer("token?grant_type=password", session)
        val backend = SupabaseBackend(
            url = "https://made-up.supabase.co", key = "sb_publishable_made_up", folder = folder.root, keys = TestKeys(),
            engine = service.engine, open = {}, languages = { "en-US" }, followsTheApp = false,
        )
        backend.signIn("sam@example.com", "password1")
        withTimeout(5_000) { backend.session.first { it is Session.SignedIn } }
        return backend
    }

    private fun one(part: String) = service.asked(part).single()

    private val everything = Json { encodeDefaults = true }

    private fun json(text: String) = Json.parseToJsonElement(text)

    /** The one row that was sent. */
    private fun sent(part: String) = json(one(part).body).let { (it as? JsonArray)?.single() ?: it }

    @Test fun `your profile, as you see it in Settings`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/profiles", """[{"username":"sam","display_name":"Sam","bio":null,"avatar_url":"https://a.example/sam.png","favorite_genres":["Mystery"],"filter_profanity":false}]""")
        assertEquals(Profile("sam", "Sam", null, "https://a.example/sam.png", listOf("Mystery"), false), backend.profile())
        assertEquals("eq.$ME", one("/rest/v1/profiles").param("id"))
        assertEquals("username,display_name,bio,avatar_url,favorite_genres,filter_profanity", one("/rest/v1/profiles").param("select")?.replace(" ", ""))
    }

    @Test fun `only what changed on your profile is sent`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/profiles", "", 204)
        backend.saveProfile(ProfileChanges(displayName = "Sam R", bio = ""))
        assertEquals("eq.$ME", one("PATCH /rest/v1/profiles").param("id"))
        assertEquals(json("""{"display_name":"Sam R","bio":null}"""), sent("PATCH /rest/v1/profiles"))
        backend.saveProfile(ProfileChanges(username = "samr", bio = "Slow burns", genres = listOf("Horror"), filterProfanity = false))
        assertEquals(
            json("""{"username":"samr","bio":"Slow burns","favorite_genres":["Horror"],"filter_profanity":false}"""),
            json(service.asked("PATCH /rest/v1/profiles").last().body),
        )
    }

    @Test fun `a username somebody else has`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/profiles", """{"code":"23505","message":"duplicate key"}""", 409)
        try {
            backend.saveProfile(ProfileChanges(username = "ana"))
            fail("It should have failed")
        } catch (_: UsernameTaken) {
        }
    }

    @Test fun `whether to ask you to invite somebody`() = runBlocking {
        val backend = signedIn()
        service.answer("/rpc/invite_prompt_state", """[{"has_logged":true,"done":false}]""")
        assertEquals(Invitation(hasLogged = true, done = false), backend.invitation())
    }

    @Test fun `closing that is kept for each person, and leaves how you heard about us alone`() = runBlocking {
        val backend = signedIn()
        service.answer("/signup_answers", "", 201)
        backend.closeInvitation()
        assertEquals("user_id", one("/signup_answers").param("on_conflict"))
        val row = sent("/signup_answers").jsonObject
        assertEquals(setOf("user_id", "invite_prompt_done_at"), row.keys)
        assertEquals(ME, row.getValue("user_id").jsonPrimitive.content)
        Instant.parse(row.getValue("invite_prompt_done_at").jsonPrimitive.content)
        Unit
    }

    @Test fun `whether Make it yours was open, also before there's anything to remember`() = runBlocking {
        val backend = signedIn()
        for ((answer, had) in listOf("[]" to false, """[{"make_it_yours_seen_at":null}]""" to false, """[{"make_it_yours_seen_at":"2026-12-30T10:00:00+00:00"}]""" to true)) {
            service.answer("/signup_answers", answer)
            assertEquals(answer, had, backend.hadMakeItYours())
        }
        assertEquals("eq.$ME", service.asked("/signup_answers").last().param("user_id"))
        assertEquals("make_it_yours_seen_at", service.asked("/signup_answers").last().param("select"))
    }

    @Test fun `that it was open is kept, and leaves the rest alone`() = runBlocking {
        val backend = signedIn()
        service.answer("/signup_answers", "", 201)
        backend.sawMakeItYours()
        val row = sent("/signup_answers").jsonObject
        assertEquals(setOf("user_id", "make_it_yours_seen_at"), row.keys)
        Instant.parse(row.getValue("make_it_yours_seen_at").jsonPrimitive.content)
        Unit
    }

    @Test fun `your settings, or nothing when you never chose any`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/user_settings", """[{"theme":"paper","icon_size":"large","default_format":"ebook","shelf_visibility":"only_me","show_reading_now":false,"public_page":true,"notify":{"clubs":{"email":true}},"time_zone":"Asia/Tokyo"}]""")
        assertEquals(AccountSettings(iconSize = "large", defaultFormat = "ebook", shelfVisibility = "only_me", showReadingNow = false, publicPage = true, notify = json("""{"clubs":{"email":true}}"""), timeZone = "Asia/Tokyo"), backend.settings())
        assertTrue(one("/rest/v1/user_settings").param("select")!!.endsWith(",public_page,notify,time_zone"))
        assertEquals("eq.$ME", one("/rest/v1/user_settings").param("user_id"))
        service.answer("/rest/v1/user_settings", "[]")
        assertNull(backend.settings())
    }

    @Test fun `somebody who never chose has what the website gives them`() {
        assertEquals(Json.decodeFromJsonElement<AccountSettings>(answers("account-defaults").single()), AccountSettings())
        // Whether anyone can open your page is kept apart on the website, and so are your news and where you are.
        assertEquals(JsonObject(answers("account-defaults").single().jsonObject + mapOf("public_page" to JsonPrimitive(false), "notify" to JsonObject(emptyMap()), "time_zone" to JsonNull)), everything.encodeToJsonElement(AccountSettings.serializer(), AccountSettings()))
    }

    @Test fun `one choice is saved by itself, so another phone's stay as they are`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/user_settings", "", 201)
        backend.saveSetting("shelf_visibility", JsonPrimitive("friends"))
        assertEquals("user_id", one("POST /rest/v1/user_settings").param("on_conflict"))
        assertTrue("merge-duplicates" in one("POST /rest/v1/user_settings").request.headers["Prefer"].orEmpty())
        assertEquals(json("""{"user_id":"$ME","shelf_visibility":"friends"}"""), sent("POST /rest/v1/user_settings"))
        backend.saveSetting("default_format", JsonNull)
        assertTrue("a mix is kept as nothing", "\"default_format\":null" in service.asked("POST /rest/v1/user_settings").last().body)
    }

    @Test fun `a switch for news changes only its part of what's there now`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/user_settings", "", 201)
        service.answer("GET /rest/v1/user_settings", """[{"notify":{"meetings":{"push":false},"later":{"fax":1}}}]""")
        backend.saveNotify(NotifyCategory.Meetings, NotifyChannel.Email, false)
        assertEquals("notify", one("GET /rest/v1/user_settings").param("select"))
        assertEquals("eq.$ME", one("GET /rest/v1/user_settings").param("user_id"))
        assertEquals(json("""{"user_id":"$ME","notify":{"meetings":{"push":false,"email":false},"later":{"fax":1}}}"""), sent("POST /rest/v1/user_settings"))
        assertEquals("user_id", one("POST /rest/v1/user_settings").param("on_conflict"))
        service.answer("GET /rest/v1/user_settings", "[]")
        backend.saveNotify(NotifyCategory.Clubs, NotifyChannel.Email, true)
        assertTrue("who never chose anything can", """"notify":{"clubs":{"email":true}}""" in service.asked("POST /rest/v1/user_settings").last().body)
    }

    @Test fun `where you are is saved by itself too`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/user_settings", "", 201)
        backend.saveTimeZone("Europe/Paris")
        assertEquals(json("""{"user_id":"$ME","time_zone":"Europe/Paris"}"""), sent("POST /rest/v1/user_settings"))
    }

    @Test fun `everything it has about you, as the website's file`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/me/export", """{"profile":{}}""")
        assertEquals("""{"profile":{}}""", backend.myData().decodeToString())
    }

    @Test fun `a note to us says where it came from`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/feedback", "", 201)
        backend.sendFeedback(Feedback("The picker is slow", "Settings", "0.1.0", "Pixel 9, Android 16"))
        assertEquals(json("""{"body":"The picker is slow","platform":"android","screen":"Settings","app_version":"0.1.0","device":"Pixel 9, Android 16"}"""), sent("POST /rest/v1/feedback"))
    }

    private fun joined(with: String, listed: Boolean) =
        PretendService.session().replace("\"user_metadata\"", (if (listed) "\"app_metadata\":{\"provider\":\"email\",\"providers\":[\"email\",\"$with\"]}," else "\"app_metadata\":{\"provider\":\"$with\"},") + "\"user_metadata\"")

    @Test fun `it knows who joined with Apple`() = runBlocking {
        assertTrue(signedIn(joined("apple", listed = true)).joinedWithApple())
    }

    @Test fun `also when Apple was the only way in`() = runBlocking {
        assertTrue(signedIn(joined("apple", listed = false)).joinedWithApple())
    }

    @Test fun `Google isn't Apple`() = runBlocking {
        assertEquals(false, signedIn(joined("google", listed = true)).joinedWithApple())
        assertEquals(false, signedIn().joinedWithApple())
    }

    @Test fun `only the people who run it hear of reports`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/is_operator", "false")
        assertNull(backend.openReports())
        assertEquals(0, service.asked("rpc/operator_open_report_count").size)
        service.answer("rpc/is_operator", "true")
        service.answer("rpc/operator_open_report_count", "3")
        assertEquals(3, backend.openReports())
    }

    private fun listed(name: String) = """{"name":"$name","id":"$ME","updated_at":"2026-12-01T10:00:00Z","created_at":"2026-12-01T10:00:00Z","last_accessed_at":"2026-12-01T10:00:00Z","metadata":null}"""

    @Test fun `deleting takes your pictures first, then everything else`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /storage/v1/object/list/avatars", "[${listed("me.png")}]")
        service.answer("POST /storage/v1/object/list/covers", "[${listed("b1.jpg")},${listed("b2.jpg")}]")
        service.answer("DELETE /storage/v1/object/avatars", "[]")
        service.answer("DELETE /storage/v1/object/covers", "[]")
        service.answer("rpc/delete_my_account", "", 204)
        backend.deleteAccount()
        assertTrue("$ME/me.png" in one("DELETE /storage/v1/object/avatars").body)
        assertTrue("$ME/b1.jpg" in one("DELETE /storage/v1/object/covers").body && "$ME/b2.jpg" in one("DELETE /storage/v1/object/covers").body)
        val asked = service.asked.map { it.request.url.encodedPath }
        assertTrue(asked.indexOf("/rest/v1/rpc/delete_my_account") > asked.indexOf("/storage/v1/object/covers"))
    }

    @Test fun `a picture that won't go is no reason to keep the account`() = runBlocking {
        val backend = signedIn()
        service.answer("/storage/v1/", """{"message":"down","error":"down","statusCode":"500"}""", 500)
        service.answer("rpc/delete_my_account", "", 204)
        backend.deleteAccount()
        assertEquals(1, service.asked("rpc/delete_my_account").size)
        service.answer("rpc/delete_my_account", """{"message":"no","code":"P0001"}""", 400)
        try {
            backend.deleteAccount()
            fail("It should have failed")
        } catch (e: BackendError) {
            assertEquals("P0001", e.code)
        }
    }
}

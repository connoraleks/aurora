package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.DailyAverage
import live.bookworms.rules.FinishGoal
import live.bookworms.rules.GoalChoice
import live.bookworms.rules.GoalUnit
import live.bookworms.rules.HomeCard
import live.bookworms.rules.HomeOrder
import live.bookworms.rules.PaceGoal
import live.bookworms.rules.PaceUnit
import live.bookworms.rules.ShelfGoal
import live.bookworms.rules.UpcomingGoal
import live.bookworms.rules.WeekAverage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and saves about your goals and Home's order, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseGoalsTest {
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

    private suspend fun failure(work: suspend () -> Unit): BackendError {
        try {
            work()
        } catch (e: BackendError) {
            return e
        }
        fail("It should have failed")
        error("")
    }

    private fun json(text: String) = Json.parseToJsonElement(text)

    /** What was sent, each time. A single row can go as a list of one. */
    private fun sent(part: String) = service.asked(part).map { asked -> json(asked.body).let { (it as? JsonArray)?.single() ?: it } }

    private fun one(part: String) = service.asked(part).single()

    @Test fun `your goals come with your stats`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/stats",
            """{"today":"2026-12-29","rings":[{"key":"today","label":"Today","value":10,"target":30,"fraction":0.3,"closed":false,"caption":"10 of 30 minutes","unit":"minutes"}],
                "upcomingGoal":{"year":2027,"goal":{"unit":"pages","target":5000}},
                "finishGoals":[{"userBookId":"c1","bookId":"b1","finishBy":"2027-01-10","remind":true,"club":null},{"userBookId":"c2","bookId":"b2","finishBy":"2027-01-14","remind":false,"club":{"id":"k1","name":"Early Birds"}}],
                "shelfGoals":[{"shelfId":"s1","finishBy":"2027-03-20"},{"shelfId":"s2","finishBy":null}],
                "paceGoal":{"unit":"minutes","from":18,"target":22,"endsOn":"2027-01-31"},"weekAverages":[{"endsOn":"2026-12-22","pages":12,"minutes":18},{"endsOn":"2026-12-29","pages":14,"minutes":21}],
                "dailyAverage":{"pages":13,"minutes":19},"dailyGoal":25,"dailyGoalUnit":"minutes","dailyGoalMinutes":45,"weekDaysGoal":6}""",
        )
        val stats = backend.stats(ZoneId.of("UTC"))
        assertEquals(ReadingStats.Ring("today", "Today", 0.3, false, "10 of 30 minutes", value = 10, target = 30, unit = "minutes"), stats.rings.single())
        assertEquals(UpcomingGoal(2027, GoalChoice(GoalUnit.Pages, 5_000)), stats.upcomingGoal)
        assertEquals(listOf(FinishGoal("c1", "b1", "2027-01-10", true), FinishGoal("c2", "b2", "2027-01-14", false, FinishGoal.Club("k1", "Early Birds"))), stats.finishGoals)
        assertEquals(listOf(ShelfGoal("s1", "2027-03-20"), ShelfGoal("s2")), stats.shelfGoals)
        assertEquals(PaceGoal(PaceUnit.Minutes, 18, 22, "2027-01-31"), stats.paceGoal)
        assertEquals(listOf(WeekAverage("2026-12-22", 12, 18), WeekAverage("2026-12-29", 14, 21)), stats.weekAverages)
        assertEquals(DailyAverage(13, 19), stats.dailyAverage)
        assertEquals(DailyGoal(25, "minutes", 45, 6), stats.daily)
    }

    @Test fun `without any it's the usual day and week`() {
        val none = ReadingStats("2026-12-29")
        assertEquals(DailyGoal(20, "pages", 30, 5), none.daily)
        assertEquals(DailyAverage(0, 0), none.dailyAverage)
        assertNull(none.upcomingGoal)
        assertNull(none.paceGoal)
    }

    @Test fun `a year's goal is set, or taken away by sending nothing for it`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/set_reading_goal", "")
        backend.setYearGoal(2027, GoalChoice(GoalUnit.Pages, 5_000))
        backend.setYearGoal(2026, null)
        assertEquals(listOf(json("""{"p_year":2027,"p_unit":"pages","p_target":5000}"""), json("""{"p_year":2026,"p_unit":"books","p_target":null}""")), sent("rpc/set_reading_goal"))
    }

    @Test fun `closing the card that asks for one is kept with the year, and nothing else changes`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/signup_answers", "", 201)
        backend.closeGoalPrompt(2027)
        assertEquals("user_id", service.asked("POST /rest/v1/signup_answers").single().param("on_conflict"))
        assertEquals(listOf(json("""{"user_id":"$ME","goal_prompt_closed_for":2027}""")), sent("POST /rest/v1/signup_answers"))
    }

    @Test fun `a day's goal is saved in one go, with only what changed`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/user_settings", "")
        backend.saveDailyGoal(DailyGoal(pages = 25, unit = "pages"))
        backend.saveDailyGoal(DailyGoal(minutes = 45, weekDays = 6))
        assertEquals("user_id", service.asked("POST /rest/v1/user_settings").first().param("on_conflict"))
        assertEquals(
            listOf(json("""{"user_id":"$ME","daily_goal_pages":25,"daily_goal_unit":"pages"}"""), json("""{"user_id":"$ME","daily_goal_minutes":45,"week_days_goal":6}""")),
            sent("POST /rest/v1/user_settings"),
        )
    }

    @Test fun `a day to finish a book by, and none`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/finish_goals", "")
        service.answer("DELETE /rest/v1/finish_goals", "")
        backend.setFinishBy("c1", "2027-01-10", remind = true)
        backend.removeFinishBy("c1")
        assertEquals(listOf(json("""{"user_book_id":"c1","finish_by":"2027-01-10","remind":true}""")), sent("POST /rest/v1/finish_goals"))
        assertEquals("user_book_id", one("POST /rest/v1/finish_goals").param("on_conflict"))
        assertEquals("eq.c1", one("DELETE /rest/v1/finish_goals").param("user_book_id"))
    }

    @Test fun `a book that's gone, or not yours, can't have a day`() = runBlocking {
        val backend = signedIn()
        for (code in listOf("23503", "42501")) {
            service.answer("POST /rest/v1/finish_goals", """{"code":"$code","message":"no"}""", 409)
            assertEquals(BackendError.GONE, failure { backend.setFinishBy("c1", "2027-01-10", remind = true) }.code)
        }
    }

    @Test fun `a goal to read a shelf, a new one or one you have`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/save_shelf_goal", "\"s9\"")
        service.answer("DELETE /rest/v1/shelf_goals", "")
        assertEquals("s9", backend.saveShelfGoal(null, "Prize winners", listOf("c1", "c2"), "2027-03-20"))
        backend.saveShelfGoal("s1", null, null, null)
        backend.removeShelfGoal("s1")
        val (new, had) = service.asked("rpc/save_shelf_goal").map { json(it.body) }
        assertEquals(json("""{"p_name":"Prize winners","p_books":["c1","c2"],"p_finish_by":"2027-03-20"}"""), new)
        assertEquals(json("""{"p_shelf":"s1"}"""), had)
        assertEquals("eq.s1", one("DELETE /rest/v1/shelf_goals").param("collection_id"))
    }

    @Test fun `a shelf goal says why it can't be saved`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/save_shelf_goal", """{"code":"23503","message":"no such shelf"}""", 409)
        assertEquals(BackendError.GONE, failure { backend.saveShelfGoal("s1", null, null, null) }.code)
        service.answer("rpc/save_shelf_goal", """{"code":"23505","message":"duplicate key"}""", 409)
        assertEquals("23505", failure { backend.saveShelfGoal(null, "Cozy", listOf("c1"), null) }.code)
    }

    @Test fun `reading a little more, and not anymore`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/pace_goals", "")
        service.answer("DELETE /rest/v1/pace_goals", "")
        backend.savePaceGoal(PaceGoal(PaceUnit.Minutes, 18, 22, "2027-01-31"))
        backend.removePaceGoal()
        assertEquals(listOf(json("""{"user_id":"$ME","unit":"minutes","from_amount":18,"target":22,"ends_on":"2027-01-31"}""")), sent("POST /rest/v1/pace_goals"))
        assertEquals("user_id", one("POST /rest/v1/pace_goals").param("on_conflict"))
        assertEquals("eq.$ME", one("DELETE /rest/v1/pace_goals").param("user_id"))
    }

    @Test fun `Home's order, as it's kept with your account`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/user_settings", """[{"home_order":["clubs","current"],"home_hidden":["league"]}]""")
        assertEquals(HomeOrder.of(listOf("clubs", "current"), listOf("league")), backend.homeOrder())
        assertEquals("home_order,home_hidden", one("GET /rest/v1/user_settings").param("select")?.replace(" ", ""))
        assertEquals("eq.$ME", one("GET /rest/v1/user_settings").param("user_id"))
        service.answer("GET /rest/v1/user_settings", "[]")
        assertEquals(HomeOrder(), backend.homeOrder())
    }

    @Test fun `the usual order is kept as none`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/user_settings", "")
        backend.saveHomeOrder(HomeOrder(hidden = setOf(HomeCard.Next)))
        backend.saveHomeOrder(HomeOrder.of(listOf("week", "league", "friends", "current", "also"), emptyList()))
        val (usual, own) = sent("POST /rest/v1/user_settings")
        assertEquals(json("""{"user_id":"$ME","home_order":[],"home_hidden":["next"]}"""), usual)
        assertEquals(json("""{"user_id":"$ME","home_order":["week","league","friends","current","also","clubs","next"],"home_hidden":[]}"""), own)
    }
}

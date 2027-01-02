package live.bookworms.rules

import java.time.LocalDate
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class YearGoalsTest {
    @Serializable
    private data class Years(val year: Int, val goal: GoalChoice? = null, val upcoming: UpcomingGoal? = null)

    private val books = GoalChoice(GoalUnit.Books, 24)
    private fun year(goal: GoalChoice?) = GoalYear(2026, goal)
    private fun next(goal: GoalChoice?) = GoalYear(2027, goal, later = true)

    @Test
    fun `the card for a new goal stands in December and January, whatever the phone kept`() {
        fun asks(today: String) = YearGoals.asks(2027, LocalDate.parse(today))
        assertEquals(listOf(2027, 2027, 2027, 2027), listOf("2026-12-01", "2026-12-31", "2027-01-01", "2027-01-31").map(::asks))
        assertEquals(List(4) { null }, listOf("2026-11-30", "2027-02-01", "2027-12-01", "2025-12-31").map(::asks))
        assertNull(YearGoals.asks(null, LocalDate.parse("2027-01-01")))
        assertEquals(listOf(2028, 2027, null, null), listOf("2027-12-01", "2027-01-31", "2027-02-01", "2027-11-30").map { YearGoals.askable(LocalDate.parse(it)) })
    }

    @Test
    fun `the card says what the website's says`() = replay<Boolean, String>("goal-prompt-text", YearGoals::promptText)

    @Test
    fun `a goal is named as on the website`() = replay<GoalChoice, String>("goal-target") { it.text }

    @Test
    fun `this year comes first, or next year when only that can have one`() = replay<Years, Int>("goal-year-first") {
        YearGoals.first(YearGoals.years(it.year, it.goal, it.upcoming)).year
    }

    @Test
    fun `a goal in something this app doesn't know is no goal`() {
        assertEquals(null, GoalChoice("chapters", 3).known)
        assertEquals(listOf(year(null)), YearGoals.years(2026, GoalChoice("chapters", 3), null))
    }

    @Test
    fun `a new one starts from a number that suits what it counts, and finds the one you left`() {
        var draft = GoalDraft.of(null)
        assertEquals(GoalUnit.Books to 12, draft.unit to draft.target)
        draft = draft.copy(target = 20).counting(GoalUnit.Pages)
        assertEquals(5_000, draft.target)
        draft = draft.copy(target = 6_000).counting(GoalUnit.Hours)
        assertEquals(100, draft.target)
        assertEquals(20, draft.counting(GoalUnit.Books).target)
        assertEquals(6_000, draft.counting(GoalUnit.Pages).target)
        assertEquals(24, GoalDraft.of(books).counting(GoalUnit.Pages).counting(GoalUnit.Books).target)
        assertEquals(24, GoalDraft.of(books).copy(target = 24).counting(GoalUnit.Books).target)
    }

    @Test
    fun `it can only be saved with a number it allows`() {
        assertEquals(null, GoalDraft.of(null).copy(target = null).choice)
        assertEquals(null, GoalDraft.of(null).copy(target = 0).choice)
        assertEquals(null, GoalDraft.of(null).copy(target = 1_001).choice)
        assertEquals(GoalChoice(GoalUnit.Books, 1_000), GoalDraft.of(null).copy(target = 1_000).choice)
        assertEquals(500_000 to 5_000, GoalUnit.Pages.most to GoalUnit.Hours.most)
    }

    @Test
    fun `about how many a month that is`() {
        fun perMonth(unit: GoalUnit, target: Int?) = GoalDraft.of(GoalChoice(unit, 1)).copy(target = target).perMonth
        assertEquals("2.5", perMonth(GoalUnit.Books, 30))
        assertEquals("1", perMonth(GoalUnit.Books, 12))
        assertEquals("0.1", perMonth(GoalUnit.Books, 1))
        assertEquals("417", perMonth(GoalUnit.Pages, 5_000))
        assertEquals("8.3", perMonth(GoalUnit.Hours, 100))
        assertEquals("41,667", perMonth(GoalUnit.Pages, 500_000))
        assertEquals(null, perMonth(GoalUnit.Books, null))
    }

    @Test
    fun `only the years you changed are saved, or the one you look at when it has none yet`() {
        val (none, some) = GoalDraft.of(null) to GoalDraft.of(books)
        assertFalse(some.changed)
        assertTrue(some.copy(target = 25).changed)
        assertTrue(some.counting(GoalUnit.Pages).changed)
        assertEquals(listOf(2026), YearGoals.toSave(mapOf(2026 to none, 2027 to none), shown = 2026))
        assertEquals(listOf(2027), YearGoals.toSave(mapOf(2026 to some, 2027 to none.copy(target = 3)), shown = 2026))
        assertEquals(listOf(2026, 2027), YearGoals.toSave(mapOf(2027 to none.copy(target = 3), 2026 to some.copy(target = 3)), shown = 2027))
        assertEquals("nothing to save", emptyList<Int>(), YearGoals.toSave(mapOf(2026 to some, 2027 to none), shown = 2026))
    }
}

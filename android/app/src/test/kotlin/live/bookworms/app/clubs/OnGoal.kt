package live.bookworms.app.clubs

import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performTextReplacement
import java.time.Instant
import live.bookworms.app.data.GoalRow
import live.bookworms.app.data.ME
import live.bookworms.rules.ClubGoal
import org.junit.Assert.assertFalse

/** The page of Tidewater's goal, on July 1 when nothing else is said. */
abstract class OnGoal : OnTide() {
    protected var year: Int? = null
    protected val model by lazy { ClubGoalModel(service, club, store, "tide", year, notes) { time } }

    protected fun on(day: String) {
        time = Instant.parse("${day}T12:00:00Z")
        service.itIs = time
    }

    protected fun open(vararg rows: GoalRow = arrayOf(SIXTY), day: String = "2026-07-01", prepare: () -> Unit = {}) {
        service.withGoal(*rows)
        on(day)
        prepare()
        later { yourClubs.load() }
        inRoom { ClubGoalPage(model, club, ME, clubDoors) { opened += "back" } }
        page.waitForIdle()
    }

    /** What's set for that year, such as "60 books". */
    protected fun set(year: Int) = service.goals["tide"].orEmpty().find { it.year == year }?.goal?.let { ClubGoal.amount(it.kind, it.target) }

    protected fun number() = page.onNode(hasSetTextAction())
    protected fun type(number: String) = this.number().performTextReplacement(number)
    protected fun reads() = number().fetchSemanticsNode().config.getOrNull(SemanticsProperties.EditableText)?.text

    protected fun without(words: String) = assertFalse(words, has(hasText(words, substring = true)))
}

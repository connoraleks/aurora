package live.bookworms.app.settings

import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.LocalDate
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.finish.FinishStyle
import live.bookworms.rules.FinishMoment

/** What plays when you finish a book, and a way to see it (FinishMomentSection on the iPhone). */
@Composable
internal fun FinishCard(finish: FinishStyle, today: () -> LocalDate) = Column {
    val style by finish.style.collectAsStateWithLifecycle()
    val buzzes by finish.buzzes.collectAsStateWithLifecycle()
    val problem by finish.problem.collectAsStateWithLifecycle()
    val plays = style != FinishMoment.None
    SettingsCard(
        "Finishing a book",
        { PickRow("Celebrate with", style, FinishMoment.entries, style.hint, problem) { finish.pick(it, today().toString()) } },
        if (plays) ({ SwitchRow("Buzz as it lands", null, buzzes, finish::buzz) }) else null,
        if (plays) ({ ActionRow(null, "See it again", lead = false) { finish.see(today().toString()) } }) else null,
        note = if (plays) "Plays when you finish a book today. Saved to your account, so the website matches. The buzz is for this device only." else "Saved to your account, so the website matches.",
    )
}

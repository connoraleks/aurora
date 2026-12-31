package live.bookworms.app.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.shareWords
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.WebLinks

/** How it goes on Android, where the picture is picked in Log progress. On the iPhone it's shared to the app (src/domain/audible-screenshot.ts). */
internal object AudibleSteps {
    val STEPS = listOf(
        "In Audible, open the player: the screen with the chapter and time left.",
        "Take a screenshot.",
        "Open the audiobook in Book Worms and tap Log progress.",
        "Pick Audiobook, then tap Fill in from a screenshot and choose it.",
        "Check the time it filled in and save. You can delete the screenshot then.",
    )

    /** What it may say instead, and what helps. */
    val PROBLEMS = listOf(
        "Couldn't read that picture" to "Try another screenshot, or type the time.",
        "Couldn't find the chapter or time left" to "Take the screenshot on the player, the screen with the chapter and time left, not your library.",
        "Add the audiobook's length to finish" to "Type the length in once. It's on the book's page in Audible, and Book Worms remembers it for next time.",
    )
}

/** How to log from a screenshot of Audible (AudibleAutoLogView on the iPhone). */
@Composable
internal fun AudiblePage(say: (String) -> Unit, back: () -> Unit) = SubPage(back, "Log Audible from a screenshot") {
    val app = LocalContext.current
    val muted = Theme.colors.inkMuted
    Text("Save your place in an Audible audiobook with a screenshot of its player. The screenshot is read on your phone, and only your place is saved.", color = muted, style = Theme.callout)
    TitledCard("How") {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            AudibleSteps.STEPS.forEachIndexed { i, step ->
                Row(Modifier.clearAndSetSemantics { contentDescription = "Step ${i + 1}. $step" }, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("${i + 1}", Modifier.widthIn(min = 16.dp), color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.Bold))
                    Text(step, style = Theme.callout)
                }
            }
        }
    }
    TitledCard("Not working?") {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            for ((said, help) in AudibleSteps.PROBLEMS) Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("“$said”", style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                Text(help, color = muted, style = Theme.callout)
            }
        }
    }
    GlassPanel { ActionRow(R.drawable.share, "Send these steps to a friend", lead = false) { if (!app.shareWords("Log Audible listening in Book Worms from a screenshot\n${WebLinks.AUDIBLE}")) say(NO_SHARING) } }
}

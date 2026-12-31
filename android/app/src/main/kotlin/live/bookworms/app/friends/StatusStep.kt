package live.bookworms.app.friends

import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.maxLengthTrim
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.ui.text.input.KeyboardCapitalization
import java.time.ZoneId
import live.bookworms.app.data.MyPage
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.SwitchRow
import live.bookworms.rules.StatusLine

private val Most = InputTransformation.maxLengthTrim(StatusLine.LONGEST)

/** The line under your name, and whether it stays. */
@Composable
internal fun StatusStep(parts: PageParts, close: () -> Unit) = StepSheet(PageStep.Status, parts.your, parts.notes, close) { page ->
    val line = rememberTextFieldState(page.now.status)
    val words = StatusLine.clean(page.now.status)
    FormPart(note(page.now, page.saved, parts), page.wrong) {
        GlassField(
            line, "Ch. 32 of Wind and Truth, do not talk to me", name = "Your status", enabled = page.still, lines = 3, least = 1, typed = Most, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences),
            onChange = { "${line.text}".let { now -> if (now != page.now.status) page.change { it.copy(status = now) } } },
        )
        SwitchRow("Pin it so it stays", null, page.now.pinned && words.isNotEmpty(), { on -> page.change { it.copy(pinned = on) } }, enabled = page.still && words.isNotEmpty())
    }
}

/** How long it shows, or why it doesn't. The week starts again only with other words. */
private fun note(now: MyPage, saved: MyPage, parts: PageParts): String {
    val words = StatusLine.clean(now.status)
    val since = saved.statusAt.takeIf { words == saved.status }
    val length = "${now.status.length}/${StatusLine.LONGEST}"
    return when {
        words.isEmpty() -> "A line under your name, like an away message. It disappears after 7 days unless you pin it."
        now.pinned -> "Stays until you change it. $length"
        else -> StatusLine.stopped(since, parts.now(), ZoneId.systemDefault()) ?: "${StatusLine.until(since, parts.now(), ZoneId.systemDefault())}. $length"
    }
}

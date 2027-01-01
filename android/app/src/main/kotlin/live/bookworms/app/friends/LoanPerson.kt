package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Beside
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Theme
import live.bookworms.rules.Meetings
import live.bookworms.rules.Person

/** Whom you may not see is this. */
internal const val A_FRIEND = "A friend"

/** Somebody who waits for a book or has one, at their place in line ([number]), with what can be done beside them or, without the room, under them. */
@Composable
internal fun LoanPerson(person: Person?, title: String, detail: String?, number: Int? = null, actions: (@Composable () -> Unit)? = null) = Box(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
    val who = @Composable {
        LoanFace(person, Modifier.semantics(mergeDescendants = true) {}, number) {
            Text(title, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            if (detail != null) Text(detail, color = Theme.colors.inkMuted, style = Theme.footnote)
        }
    }
    if (actions == null) who() else Beside(Modifier.fillMaxWidth(), gap = 12.dp, under = 4.dp) {
        who()
        Pills { actions() }
    }
}

@Composable
internal fun LoanFace(person: Person?, modifier: Modifier = Modifier, number: Int? = null, words: @Composable ColumnScope.() -> Unit) = Row(modifier.heightIn(min = 40.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
    if (number != null) Text("$number", color = Theme.colors.inkMuted, style = Theme.callout.copy(fontFeatureSettings = "tnum"))
    Avatar(person?.avatarUrl, person?.displayName ?: A_FRIEND, Modifier.size(40.dp))
    Column(Modifier.weight(1f, fill = false), Arrangement.spacedBy(2.dp), content = words)
}

/** A field with its name over it, for a few words of at most so [many] characters. More is pointed out, and kept. */
@Composable
internal fun LoanWords(label: String, many: Int, text: TextFieldState, placeholder: String, hint: String? = null, enabled: Boolean = true) {
    val wrong = Meetings.tooLong(text.words, many)
    FormPart(hint, wrong) {
        // The field says it to TalkBack.
        Text(label, Modifier.clearAndSetSemantics {}, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        GlassField(text, placeholder, name = label, lines = 5, least = 1, wrong = wrong != null, enabled = enabled, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
    }
}

/** What's typed, as it's sent. */
internal val TextFieldState.words get() = text.trim().toString()
